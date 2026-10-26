import Foundation

/// The complete setup of a Scarlett 6i6 Gen 1.
///
/// The device cannot report its routing or mixer state (reads return defaults), so this
/// struct is the source of truth. `requests()` produces every write needed to put the
/// device into this state; `requests(changedFrom:)` only the ones that differ.
public struct ScarlettState: Codable, Equatable, Sendable {
    public static let outputCount = 6       // Line 1–4, S/PDIF L/R
    public static let captureCount = 6
    public static let mixerInputCount = 18
    public static let mixCount = Source.mixCount
    public static let gainRange: ClosedRange<Double> = -128...6

    public enum ClockSource: String, Codable, Sendable {
        case `internal`, spdif
        var wireValue: UInt8 { self == .internal ? 1 : 2 }
    }

    public struct Output: Codable, Equatable, Sendable {
        public var source: Source
        public var volume: Double  // dB, -128...6
        public var mute: Bool

        public init(source: Source, volume: Double = 0, mute: Bool = false) {
            self.source = source
            self.volume = volume
            self.mute = mute
        }
    }

    public struct Inputs: Codable, Equatable, Sendable {
        public enum Impedance: String, Codable, Sendable { case line, hiZ }
        public enum Level: String, Codable, Sendable { case lo, hi }

        public var impedance: [Impedance]  // inputs 1–2
        public var pad: [Bool]             // inputs 1–2, true = -10 dB
        public var gain: [Level]           // inputs 3–4

        public init(impedance: [Impedance] = [.line, .line], pad: [Bool] = [false, false],
                    gain: [Level] = [.lo, .lo]) {
            self.impedance = impedance
            self.pad = pad
            self.gain = gain
        }
    }

    public struct Mixer: Codable, Equatable, Sendable {
        public var inputs: [Source]   // 18 mixer input slots
        public var gains: [[Double]]  // [input][mix A–H], dB, -128 = silent

        public init(inputs: [Source], gains: [[Double]]) {
            self.inputs = inputs
            self.gains = gains
        }
    }

    public var clock: ClockSource
    /// Outputs whose level follows the front-panel monitor knob (MixControl "monset").
    /// `nil` leaves the device's setting alone: the write is untested on this unit, and a
    /// related memory read hangs it.
    public var knobOutputs: [Bool]?
    public var masterVolume: Double
    public var masterMute: Bool
    public var outputs: [Output]
    public var capture: [Source]
    public var mixer: Mixer
    public var inputs: Inputs

    public init(clock: ClockSource, knobOutputs: [Bool]?, masterVolume: Double, masterMute: Bool,
                outputs: [Output], capture: [Source], mixer: Mixer, inputs: Inputs) {
        self.clock = clock
        self.knobOutputs = knobOutputs
        self.masterVolume = masterVolume
        self.masterMute = masterMute
        self.outputs = outputs
        self.capture = capture
        self.mixer = mixer
        self.inputs = inputs
    }

    /// Straight-through routing: computer playback 1–6 to the outputs, hardware inputs to
    /// the computer, mixer inputs as in Linux `matrix_mux_init`, every mixer gain silent.
    /// The monitor knob assignment is left as the device has it.
    public static var `default`: ScarlettState {
        ScarlettState(
            clock: .internal,
            knobOutputs: nil,
            masterVolume: 0,
            masterMute: false,
            outputs: (1...outputCount).map { Output(source: .pcm($0)) },
            capture: (1...4).map(Source.analog) + (1...2).map(Source.spdif),
            mixer: Mixer(
                inputs: (1...4).map(Source.analog) + (1...2).map(Source.spdif) + (1...12).map(Source.pcm),
                gains: Array(repeating: Array(repeating: gainRange.lowerBound, count: mixCount),
                             count: mixerInputCount)),
            inputs: Inputs())
    }

    // MARK: Validation

    public enum ValidationError: Error, CustomStringConvertible {
        case count(String, expected: Int, got: Int)
        case source(String, Source)
        case range(String, Double)

        public var description: String {
            switch self {
            case .count(let f, let e, let g): return "\(f): expected \(e) entries, got \(g)"
            case .source(let f, let s): return "\(f): source \(s.name) not allowed here"
            case .range(let f, let v): return "\(f): \(v) dB outside -128...6"
            }
        }
    }

    public func validate() throws {
        func count(_ field: String, _ n: Int, _ expected: Int) throws {
            if n != expected { throw ValidationError.count(field, expected: expected, got: n) }
        }
        func gain(_ field: String, _ v: Double) throws {
            if !Self.gainRange.contains(v) { throw ValidationError.range(field, v) }
        }

        try count("outputs", outputs.count, Self.outputCount)
        if let knobOutputs { try count("knobOutputs", knobOutputs.count, Self.outputCount) }
        try count("capture", capture.count, Self.captureCount)
        try count("mixer.inputs", mixer.inputs.count, Self.mixerInputCount)
        try count("mixer.gains", mixer.gains.count, Self.mixerInputCount)
        try count("inputs.impedance", inputs.impedance.count, 2)
        try count("inputs.pad", inputs.pad.count, 2)
        try count("inputs.gain", inputs.gain.count, 2)

        try gain("masterVolume", masterVolume)
        for (i, o) in outputs.enumerated() {
            try gain("outputs[\(i)].volume", o.volume)
        }
        for (i, row) in mixer.gains.enumerated() {
            try count("mixer.gains[\(i)]", row.count, Self.mixCount)
            for (m, g) in row.enumerated() { try gain("mixer.gains[\(i)][\(m)]", g) }
        }
        for (i, s) in mixer.inputs.enumerated() where !s.isValidMixerInput {
            throw ValidationError.source("mixer.inputs[\(i)]", s)
        }
    }

    // MARK: Requests

    /// Every write needed to put the device into this state, in a fixed order.
    public func requests() throws -> [Request] {
        try validate()
        var r: [Request] = []

        // Monitor knob assignment: bitmask of outputs, CS_MEM wValue 0x000a on the mixer unit,
        // 4 bytes (MixControl setMonitorGainSet).
        if let knobOutputs {
            let knobMask = knobOutputs.enumerated().reduce(UInt32(0)) { $1.element ? $0 | 1 << $1.offset : $0 }
            r.append(Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x0a,
                             data: (0..<4).map { UInt8(truncatingIfNeeded: knobMask >> (8 * $0)) }))
        }

        // Outputs: mute switch writes 1 = muted (Linux inverts the ALSA switch).
        // Output n uses channel n+1 on the gain unit; channel 0 is the master.
        r.append(.s16(unit: Unit.outputGain, control: 0x01, channel: 0, masterMute ? 1 : 0))
        r.append(.s16(unit: Unit.outputGain, control: 0x02, channel: 0, Self.wire(dB: masterVolume)))
        for (i, o) in outputs.enumerated() {
            let ch = UInt8(i + 1)
            r.append(.s16(unit: Unit.outputGain, control: 0x01, channel: ch, o.mute ? 1 : 0))
            r.append(.s16(unit: Unit.outputGain, control: 0x02, channel: ch, Self.wire(dB: o.volume)))
            r.append(.s16(unit: Unit.outputSource, control: 0x00, channel: UInt8(i), o.source.wireValue))
        }

        for (i, s) in capture.enumerated() {
            r.append(.s16(unit: Unit.captureSource, control: 0x00, channel: UInt8(i), s.wireValue))
        }

        for (i, s) in mixer.inputs.enumerated() {
            r.append(.s16(unit: Unit.matrixInput, control: 0x06, channel: UInt8(i), s.wireValue))
            // MixControl uses control 0x01 here; Linux's untested 6i6 table uses 0x00.
            for (m, g) in mixer.gains[i].enumerated() {
                r.append(.s16(unit: Unit.mixer, control: 0x01, channel: UInt8(i << 3 | m),
                              Self.wire(dB: g)))
            }
        }

        for (i, z) in inputs.impedance.enumerated() {
            r.append(.s16(unit: Unit.inputSwitches, control: 0x09, channel: UInt8(i + 1), z == .hiZ ? 1 : 0))
        }
        for (i, p) in inputs.pad.enumerated() {
            r.append(.s16(unit: Unit.inputSwitches, control: 0x0b, channel: UInt8(i + 1), p ? 1 : 0))
        }
        for (i, g) in inputs.gain.enumerated() {
            r.append(.s16(unit: Unit.inputSwitches, control: 0x08, channel: UInt8(i + 3), g == .hi ? 1 : 0))
        }

        r.append(Request(unit: Unit.clockSource, control: 0x01, channel: 0, data: [clock.wireValue]))
        return r
    }

    /// Only the writes whose value differs from `old`.
    public func requests(changedFrom old: ScarlettState) throws -> [Request] {
        let before = Dictionary(try old.requests().map { (Key($0), $0.data) }, uniquingKeysWith: { $1 })
        return try requests().filter { before[Key($0)] != $0.data }
    }

    /// dB to the device's signed 1/256 dB format, clamped to the valid range.
    static func wire(dB: Double) -> Int16 {
        let clamped = min(max(dB, gainRange.lowerBound), gainRange.upperBound)
        return Int16(max(Double(Int16.min), (clamped * 256).rounded()))
    }

    private struct Key: Hashable {
        let kind: UInt8, unit: UInt8, wValue: UInt16
        init(_ r: Request) { kind = r.kind.rawValue; unit = r.unit; wValue = r.wValue }
    }
}
