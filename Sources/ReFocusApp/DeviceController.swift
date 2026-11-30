import ReFocusKit

struct DeviceStatus: Sendable {
    var locked: Bool
    var sampleRate: Int
}

/// What the connected interface says about itself on USB.
struct DeviceInfo: Sendable, Equatable {
    var firmware: String?
    var serial: String?
}

/// Owns the USB connection. All device I/O runs here, off the main thread.
///
/// When the device goes away (a request fails), the connection is dropped; the next
/// `connectIfNeeded` makes a fresh `Scarlett`, whose first `apply` writes everything.
actor DeviceController {
    private var scarlett: Scarlett?
    private var model: DeviceModel?

    /// The connected model, and whether this call made a new connection (which has no
    /// applied state yet; `info` is set only then).
    func connectIfNeeded() -> (model: DeviceModel?, isNew: Bool, info: DeviceInfo?) {
        if let model, scarlett != nil { return (model, false, nil) }
        guard let transport = try? USBTransport() else { return (nil, false, nil) }
        scarlett = Scarlett(transport: transport)
        model = transport.model
        return (transport.model, true, DeviceInfo(firmware: transport.firmware, serial: transport.serial))
    }

    /// Writes what differs from the last applied state, or everything after a reconnect.
    func apply(_ state: ScarlettState) throws -> Int {
        try withDevice { try $0.apply(state).count }
    }

    func status() throws -> DeviceStatus {
        try withDevice { DeviceStatus(locked: try $0.isClockLocked(), sampleRate: try $0.sampleRate()) }
    }

    func meters() throws -> Meters {
        try withDevice { s in
            guard let model else { throw ScarlettError.deviceNotFound }
            return try s.readMeters(for: model)
        }
    }

    func monitorKnob() throws -> MonitorKnob? {
        try withDevice { s in
            guard let model else { throw ScarlettError.deviceNotFound }
            return try s.readMonitorKnob(for: model)
        }
    }

    func saveToHardware() throws {
        try withDevice { try $0.saveToHardware() }
    }

    private func withDevice<T>(_ body: (Scarlett) throws -> T) throws -> T {
        guard let scarlett else { throw ScarlettError.deviceNotFound }
        do {
            return try body(scarlett)
        } catch {
            self.scarlett = nil
            self.model = nil
            throw error
        }
    }
}
