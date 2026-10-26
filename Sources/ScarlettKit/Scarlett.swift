/// Holds the last state written to the device and applies new ones.
///
/// The first `apply` writes everything, because the device's real state is unknown.
/// Later calls write only what changed.
public final class Scarlett {
    public let transport: Transport
    public private(set) var current: ScarlettState?

    public init(transport: Transport) {
        self.transport = transport
    }

    /// Writes `state` to the device. Returns the requests sent.
    @discardableResult
    public func apply(_ state: ScarlettState, full: Bool = false) throws -> [Request] {
        let requests: [Request]
        if let current, !full {
            requests = try state.requests(changedFrom: current)
        } else {
            requests = try state.requests()
        }
        for r in requests {
            try transport.write(r)
        }
        current = state
        return requests
    }

    /// Persists the device's current settings to its flash so they survive power-cycling.
    /// Same request as MixControl's saveSettingsToFlash; not yet run against this unit.
    public func saveToHardware() throws {
        try transport.write(Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x5a,
                                    data: [0xa5]))
    }

    /// Whether the device is locked to its clock source. One of the few reads that reflect
    /// live state.
    public func isClockLocked() throws -> Bool {
        let b = try transport.read(Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x02,
                                           data: []), length: 1)
        return b.first == 1
    }

    /// Front-panel monitor knob position in dB (0 = fully up), as MixControl's getMonPot reads it.
    public func monitorKnobLevel() throws -> Int {
        let b = try transport.read(Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x04,
                                           data: []), length: 4)
        return -Int(b.first ?? 0)
    }

    public func sampleRate() throws -> Int {
        let b = try transport.read(Request(unit: Unit.sampleRate, control: 0x01, channel: 0, data: []),
                                   length: 4)
        return b.enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
    }
}
