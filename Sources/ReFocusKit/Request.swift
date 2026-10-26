/// A single UAC2 class request to the 6i6 control interface.
///
/// Encoding follows Linux `sound/usb/mixer_scarlett.c`: recipient is interface 0,
/// `wIndex = unit << 8`, `wValue = control << 8 | channel`.
public struct Request: Equatable, Sendable, CustomStringConvertible {
    public enum Kind: UInt8, Sendable {
        case cur = 0x01  // UAC2_CS_CUR
        case mem = 0x03  // UAC2_CS_MEM
    }

    public var kind: Kind
    public var unit: UInt8
    public var control: UInt8
    public var channel: UInt8
    public var data: [UInt8]

    public static let controlInterface: UInt8 = 0

    public var wValue: UInt16 { UInt16(control) << 8 | UInt16(channel) }
    public var wIndex: UInt16 { UInt16(unit) << 8 | UInt16(Self.controlInterface) }

    public init(kind: Kind = .cur, unit: UInt8, control: UInt8, channel: UInt8, data: [UInt8]) {
        self.kind = kind
        self.unit = unit
        self.control = control
        self.channel = channel
        self.data = data
    }

    /// Little-endian signed 16-bit value, the format of every routing, gain and switch control.
    public static func s16(unit: UInt8, control: UInt8, channel: UInt8, _ value: Int16) -> Request {
        let v = UInt16(bitPattern: value)
        return Request(unit: unit, control: control, channel: channel,
                       data: [UInt8(v & 0xff), UInt8(v >> 8)])
    }

    public var description: String {
        let hex = data.map { String(format: "%02x", $0) }.joined(separator: " ")
        return String(format: "%@ unit 0x%02x wValue 0x%04x data [%@]",
                      kind == .cur ? "CUR" : "MEM", unit, wValue, hex)
    }
}

/// Unit numbers on the 6i6 control interface.
enum Unit {
    static let inputSwitches: UInt8 = 0x01
    static let outputGain: UInt8 = 0x0a
    static let clockSource: UInt8 = 0x28
    static let sampleRate: UInt8 = 0x29
    static let matrixInput: UInt8 = 0x32
    static let outputSource: UInt8 = 0x33
    static let captureSource: UInt8 = 0x34
    /// The mixer unit: matrix gains (CS_CUR) and device memory requests (CS_MEM) such as
    /// sync status, monitor knob state and save-to-flash. MixControl reads its ID from the
    /// USB descriptors.
    static let mixer: UInt8 = 0x3c
}
