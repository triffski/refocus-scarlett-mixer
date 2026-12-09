import Foundation

/// The complete setup of a 1st-generation Scarlett.
///
/// The device cannot report its routing or mixer state (reads return defaults), so this
/// struct is the source of truth. `requests()` produces every write needed to put the
/// device into this state; `requests(changedFrom:)` only the ones that differ.
public struct ScarlettState: Equatable, Sendable {
    public static let gainRange: ClosedRange<Double> = -128...6
    public static let dimAmount = 20.0
    public static let mixerInputCount = DeviceModel.mixerInputCount
    public static let linkPairCount = mixerInputCount / 2

    public enum ClockSource: String, Codable, Sendable {
        case `internal`, spdif, adat
        var wireValue: UInt8 {
            switch self {
            case .internal: 1
            case .spdif: 2
            case .adat: 3
            }
        }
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

    public struct Mixer: Codable, Equatable, Sendable {
        public var inputs: [Source]   // 18 mixer input slots
        public var gains: [[Double]]  // [input][mono bus], dB, -128 = silent

        public init(inputs: [Source], gains: [[Double]]) {
            self.inputs = inputs
            self.gains = gains
        }
    }

    /// MixControl's monitor section: a software level, dim and mutes applied to a chosen set
    /// of analog outputs, optionally handed to the front-panel knob.
    public struct Monitor: Codable, Equatable, Sendable {
        public var outputs: [Int]     // output indices that follow the monitor controls
        public var level: Double      // dB
        public var dim: Bool
        public var mute: Bool
        public var muteLeft: Bool
        public var muteRight: Bool
        /// Front-panel knob controls `outputs` (CS_MEM 0x000a mask). nil leaves the device's
        /// setting alone; the write is untested.
        public var knobControl: Bool?
        /// Left and right summed on the monitored outputs (see `applyMono`).
        public var mono: Bool
        /// Per analog output pair: whether its two outputs join and leave the monitor
        /// together. nil until first changed: then a pair counts as linked unless only one of
        /// its outputs is on the monitor (see `isMonitorPairLinked`).
        public var linkedPairs: [Bool]?

        public init(outputs: [Int] = [0, 1], level: Double = 0, dim: Bool = false, mute: Bool = false,
                    muteLeft: Bool = false, muteRight: Bool = false, knobControl: Bool? = nil,
                    mono: Bool = false, linkedPairs: [Bool]? = nil) {
            self.outputs = outputs
            self.level = level
            self.dim = dim
            self.mute = mute
            self.muteLeft = muteLeft
            self.muteRight = muteRight
            self.knobControl = knobControl
            self.mono = mono
            self.linkedPairs = linkedPairs
        }

        /// Mono and pair links came later; files without them load with Mono off and links
        /// worked out from the outputs on the monitor.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            outputs = try c.decode([Int].self, forKey: .outputs)
            level = try c.decode(Double.self, forKey: .level)
            dim = try c.decode(Bool.self, forKey: .dim)
            mute = try c.decode(Bool.self, forKey: .mute)
            muteLeft = try c.decode(Bool.self, forKey: .muteLeft)
            muteRight = try c.decode(Bool.self, forKey: .muteRight)
            knobControl = try c.decodeIfPresent(Bool.self, forKey: .knobControl)
            mono = try c.decodeIfPresent(Bool.self, forKey: .mono) ?? false
            linkedPairs = try c.decodeIfPresent([Bool].self, forKey: .linkedPairs)
        }
    }

    /// Whether analog output pair `k` (counting analog pairs only) joins and leaves the
    /// monitor as a pair.
    public func isMonitorPairLinked(_ k: Int) -> Bool {
        if let links = monitor.linkedPairs, links.indices.contains(k) { return links[k] }
        let pairs = device.outputPairs.filter(\.isAnalog)
        guard pairs.indices.contains(k) else { return true }
        return monitor.outputs.contains(pairs[k].left) == monitor.outputs.contains(pairs[k].right)
    }

    /// Links or unlinks analog output pair `k`. Linking a pair with one side on the monitor
    /// puts both on it.
    public mutating func setMonitorPairLinked(_ k: Int, _ linked: Bool) {
        let pairs = device.outputPairs.filter(\.isAnalog)
        guard pairs.indices.contains(k) else { return }
        var links = pairs.indices.map(isMonitorPairLinked)
        links[k] = linked
        monitor.linkedPairs = links
        let p = pairs[k]
        if linked, monitor.outputs.contains(p.left) || monitor.outputs.contains(p.right) {
            monitor.outputs = Array(Set(monitor.outputs).union([p.left, p.right])).sorted()
        }
    }

    /// Stereo mixes feeding an output on the monitor: the ones Mono sums.
    public var monitoredMixes: Set<Int> {
        Set(monitor.outputs.compactMap { i -> Int? in
            if case .mix(let bus) = outputs[i].source { bus / 2 } else { nil }
        })
    }

    /// Monitor Mono. The device has no mono switch, so each mix feeding a monitored output
    /// gets, from every input, half its left gain plus half its right on both buses: L and R
    /// summed at −6 dB. Outputs fed straight from playback or an input stay stereo, and
    /// other outputs on the same mix hear it in mono too.
    mutating func applyMono() {
        let off = Self.gainRange.lowerBound
        func amplitude(_ dB: Double) -> Double { dB <= off ? 0 : pow(10, dB / 20) }
        for k in monitoredMixes {
            let (l, r) = Self.buses(ofStereoMix: k)
            for i in mixer.gains.indices where r < mixer.gains[i].count {
                let a = (amplitude(mixer.gains[i][l]) + amplitude(mixer.gains[i][r])) / 2
                let dB = a > 1e-6 ? 20 * log10(a) : off
                let g = dB < off + 1 ? off : min(dB, Self.gainRange.upperBound)
                mixer.gains[i][l] = g
                mixer.gains[i][r] = g
            }
        }
    }

    public var model: DeviceModel.ID
    public var clock: ClockSource
    public var masterVolume: Double
    public var masterMute: Bool
    public var outputs: [Output]
    public var capture: [Source]
    public var mixer: Mixer
    /// One flag per `device.switches` entry.
    public var switches: [Bool]
    /// Stereo mix design that `mixer.gains` is derived from (see `applyStereoMixes`).
    public var stereoMixes: [StereoMix]?
    /// Mixer slot pairs (1+2, 3+4, ...) treated as one stereo channel in every mix.
    public var linkedPairs: [Bool]
    public var monitor: Monitor
    /// User names for mixer channels, by slot (a linked pair uses its first slot's); nil
    /// shows the source's own title. ReFocus's own: the device doesn't store names.
    public var channelNames: [String?] = Array(repeating: nil, count: mixerInputCount)
    /// User names for the stereo mixes, by mix; nil (or missing) is "Mix A" and so on.
    public var mixNames: [String?] = []

    /// A stereo mix's name: the user's, or "Mix A" and so on.
    public func mixName(_ k: Int) -> String {
        (mixNames.indices.contains(k) ? mixNames[k] : nil) ?? Self.stereoMixName(k)
    }

    /// Names a stereo mix; nil or empty goes back to "Mix A" and so on.
    public mutating func renameMix(_ k: Int, to name: String?) {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        while mixNames.count <= k { mixNames.append(nil) }
        mixNames[k] = name?.isEmpty == false ? name : nil
    }

    public var device: DeviceModel { .model(model) }

    /// Straight-through routing: playback to the outputs, hardware inputs to the computer,
    /// mixer inputs as Linux `matrix_mux_init`, stereo sources linked, every channel at 0 dB in
    /// every mix (the mixes reach no output until routed).
    public static func defaultState(for device: DeviceModel) -> ScarlettState {
        let mixerInputs = device.defaultMixerInputs
        var s = ScarlettState(
            model: device.id,
            clock: .internal,
            masterVolume: 0,
            masterMute: false,
            outputs: (0..<device.outputCount).map {
                Output(source: $0 < device.pcmCount ? .pcm($0 + 1) : .off)
            },
            capture: device.defaultCapture,
            mixer: Mixer(inputs: mixerInputs,
                         gains: Array(repeating: Array(repeating: gainRange.lowerBound, count: device.mixCount),
                                      count: mixerInputCount)),
            switches: Array(repeating: false, count: device.switches.count),
            stereoMixes: defaultStereoMixes(for: mixerInputs, count: device.stereoMixCount),
            linkedPairs: defaultLinks(for: mixerInputs),
            monitor: Monitor())
        for p in s.linkedPairs.indices where s.linkedPairs[p] { s.centreBalance(p) }
        s.applyStereoMixes()
        return s
    }

    /// The 6i6 default, the model this project was built and tested on.
    public static var `default`: ScarlettState { defaultState(for: .s6i6) }

    /// Pairs whose slots hold the two halves of a stereo source (Playback 1+2, S/PDIF L+R).
    static func defaultLinks(for inputs: [Source]) -> [Bool] {
        (0..<linkPairCount).map { p in
            switch (inputs[2 * p], inputs[2 * p + 1]) {
            case (.pcm(let a), .pcm(let b)), (.spdif(let a), .spdif(let b)), (.adat(let a), .adat(let b)):
                a % 2 == 1 && b == a + 1
            default:
                false
            }
        }
    }

    // MARK: Validation

    public enum ValidationError: Error, CustomStringConvertible {
        case count(String, expected: Int, got: Int)
        case source(String, Source)
        case range(String, Double)
        case output(String, Int)

        public var description: String {
            switch self {
            case .count(let f, let e, let g): "\(f): expected \(e) entries, got \(g)"
            case .source(let f, let s): "\(f): source \(s.name) not available here"
            case .range(let f, let v): "\(f): \(v) dB outside -128...6"
            case .output(let f, let i): "\(f): output \(i) cannot follow the monitor controls"
            }
        }
    }

    public func validate() throws {
        let d = device
        func count(_ field: String, _ n: Int, _ expected: Int) throws {
            if n != expected { throw ValidationError.count(field, expected: expected, got: n) }
        }
        func gain(_ field: String, _ v: Double) throws {
            if !Self.gainRange.contains(v) { throw ValidationError.range(field, v) }
        }

        try count("outputs", outputs.count, d.outputCount)
        try count("capture", capture.count, d.captureCount)
        try count("mixer.inputs", mixer.inputs.count, Self.mixerInputCount)
        try count("mixer.gains", mixer.gains.count, Self.mixerInputCount)
        try count("switches", switches.count, d.switches.count)
        try count("linkedPairs", linkedPairs.count, Self.linkPairCount)
        if let stereoMixes {
            try count("stereoMixes", stereoMixes.count, d.stereoMixCount)
            for (k, mix) in stereoMixes.enumerated() {
                try count("stereoMixes[\(k)].channels", mix.channels.count, Self.mixerInputCount)
            }
        }

        try gain("masterVolume", masterVolume)
        try gain("monitor.level", monitor.level)
        for (i, o) in outputs.enumerated() {
            try gain("outputs[\(i)].volume", o.volume)
            if !d.isValid(o.source) { throw ValidationError.source("outputs[\(i)]", o.source) }
        }
        for (i, s) in capture.enumerated() where !d.isValid(s) {
            throw ValidationError.source("capture[\(i)]", s)
        }
        for (i, row) in mixer.gains.enumerated() {
            try count("mixer.gains[\(i)]", row.count, d.mixCount)
            for (m, g) in row.enumerated() { try gain("mixer.gains[\(i)][\(m)]", g) }
        }
        for (i, s) in mixer.inputs.enumerated() where !d.mixerInputSources.contains(s) {
            throw ValidationError.source("mixer.inputs[\(i)]", s)
        }
        for i in monitor.outputs where !d.analogOutputs.contains(i) {
            throw ValidationError.output("monitor.outputs", i)
        }
    }

    // MARK: Requests

    /// Every write needed to put the device into this state, in a fixed order.
    /// An output's own volume and mute as written to the device: outputs on the monitor
    /// take its level, dim and mutes.
    public func outputSetting(_ i: Int) -> (volume: Double, mute: Bool) {
        let o = outputs[i]
        guard monitor.outputs.contains(i) else { return (o.volume, o.mute) }
        return (monitor.level - (monitor.dim ? Self.dimAmount : 0),
                o.mute || monitor.mute || (i % 2 == 0 ? monitor.muteLeft : monitor.muteRight))
    }

    /// The gain in dB between an output's source and what leaves the output, including the
    /// master volume and mutes; −∞ when muted. The device has no meters after its outputs'
    /// gain, so this turns a source meter into an output one.
    public func outputGain(_ i: Int) -> Double {
        let (volume, mute) = outputSetting(i)
        return mute || masterMute ? -.infinity : volume + masterVolume
    }

    public func requests() throws -> [Request] {
        try validate()
        let d = device
        var r: [Request] = []
        var derived = self
        derived.applyStereoMixes()
        if monitor.mono { derived.applyMono() }

        // Monitor knob assignment: bitmask of outputs, CS_MEM wValue 0x000a on the mixer unit,
        // 4 bytes (MixControl setMonitorGainSet).
        if d.hasDigitalKnob, let knob = monitor.knobControl {
            let mask = knob ? monitor.outputs.reduce(UInt32(0)) { $0 | 1 << $1 } : 0
            r.append(Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x0a,
                             data: (0..<4).map { UInt8(truncatingIfNeeded: mask >> (8 * $0)) }))
        }

        // Outputs: mute switch writes 1 = muted. Output n uses channel n+1 on the gain unit;
        // channel 0 is the master. Outputs on the monitor take its level, dim and mutes.
        r.append(.s16(unit: Unit.outputGain, control: 0x01, channel: 0, masterMute ? 1 : 0))
        r.append(.s16(unit: Unit.outputGain, control: 0x02, channel: 0, Self.wire(dB: masterVolume)))
        for (i, o) in outputs.enumerated() {
            let (volume, mute) = outputSetting(i)
            let ch = UInt8(i + 1)
            r.append(.s16(unit: Unit.outputGain, control: 0x01, channel: ch, mute ? 1 : 0))
            r.append(.s16(unit: Unit.outputGain, control: 0x02, channel: ch, Self.wire(dB: volume)))
            r.append(.s16(unit: Unit.outputSource, control: 0x00, channel: UInt8(i), d.wireValue(o.source)))
        }

        for (i, s) in capture.enumerated() {
            r.append(.s16(unit: Unit.captureSource, control: 0x00, channel: UInt8(i), d.wireValue(s)))
        }

        for (i, s) in mixer.inputs.enumerated() {
            r.append(.s16(unit: Unit.matrixInput, control: 0x06, channel: UInt8(i), d.wireValue(s)))
            // MixControl uses control 0x01 here; Linux's 6i6 table uses 0x00. Confirmed on a 6i6.
            for (m, g) in derived.mixer.gains[i].enumerated() {
                r.append(.s16(unit: Unit.mixer, control: 0x01, channel: UInt8(i << 3 | m),
                              Self.wire(dB: g)))
            }
        }

        for (sw, on) in zip(d.switches, switches) {
            let control: UInt8 = switch sw {
            case .instrument: 0x09
            case .pad: 0x0b
            case .highGain: 0x08
            }
            r.append(.s16(unit: Unit.inputSwitches, control: control, channel: UInt8(sw.input), on ? 1 : 0))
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

// MARK: Coding

extension ScarlettState: Codable {
    enum CodingKeys: String, CodingKey {
        case model, clock, masterVolume, masterMute, outputs, capture, mixer, switches
        case stereoMixes, linkedPairs, monitor, channelNames, mixNames
    }

    /// Fields added after the first presets fall back to defaults, so older files still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let model = try c.decodeIfPresent(DeviceModel.ID.self, forKey: .model) ?? .s6i6
        let device = DeviceModel.model(model)
        self.model = model
        clock = try c.decode(ClockSource.self, forKey: .clock)
        masterVolume = try c.decode(Double.self, forKey: .masterVolume)
        masterMute = try c.decode(Bool.self, forKey: .masterMute)
        outputs = try c.decode([Output].self, forKey: .outputs)
        capture = try c.decode([Source].self, forKey: .capture)
        mixer = try c.decode(Mixer.self, forKey: .mixer)
        switches = try c.decodeIfPresent([Bool].self, forKey: .switches)
            ?? Array(repeating: false, count: device.switches.count)
        stereoMixes = try c.decodeIfPresent([StereoMix].self, forKey: .stereoMixes)
        monitor = try c.decodeIfPresent(Monitor.self, forKey: .monitor) ?? Monitor()
        linkedPairs = try c.decodeIfPresent([Bool].self, forKey: .linkedPairs)
            ?? Self.defaultLinks(for: mixer.inputs)
        let names = try c.decodeIfPresent([String?].self, forKey: .channelNames) ?? []
        channelNames = (0..<Self.mixerInputCount).map { names.indices.contains($0) ? names[$0] : nil }
        mixNames = try c.decodeIfPresent([String?].self, forKey: .mixNames) ?? []
        // A linked pair still carrying the unlinked stereo pans (-1 / +1) was linked before
        // balance existed; centre it rather than leave it hard left.
        for p in linkedPairs.indices where linkedPairs[p] {
            let carried = stereoMixes?.contains {
                $0.channels.indices.contains(2 * p + 1)
                    && $0.channels[2 * p].pan == -1 && $0.channels[2 * p + 1].pan == 1
            } ?? false
            if carried { centreBalance(p) }
        }
    }
}
