/// A signal source that can feed an output, a capture channel or a mixer input.
///
/// Wire values follow the Linux 6i6 table: Off = -1, PCM 1–12 = 0–11, Analog 1–4 = 12–15,
/// S/PDIF 1–2 = 16–17, Mix A–H = 18–25. JSON uses short names: "off", "pcm1", "analog3",
/// "spdif2", "mixA".
public enum Source: Hashable, Sendable {
    case off
    case pcm(Int)     // 1...12, playback from the computer
    case analog(Int)  // 1...4
    case spdif(Int)   // 1...2
    case mix(Int)     // 0...7 = Mix A...H

    public static let pcmCount = 12
    public static let analogCount = 4
    public static let spdifCount = 2
    public static let mixCount = 8

    public var wireValue: Int16 {
        switch self {
        case .off: return -1
        case .pcm(let n): return Int16(n - 1)
        case .analog(let n): return Int16(12 + n - 1)
        case .spdif(let n): return Int16(16 + n - 1)
        case .mix(let n): return Int16(18 + n)
        }
    }

    public init?(wireValue v: Int16) {
        switch v {
        case -1: self = .off
        case 0..<12: self = .pcm(Int(v) + 1)
        case 12..<16: self = .analog(Int(v) - 11)
        case 16..<18: self = .spdif(Int(v) - 15)
        case 18..<26: self = .mix(Int(v) - 18)
        default: return nil
        }
    }

    public var isValid: Bool {
        switch self {
        case .off: return true
        case .pcm(let n): return (1...Self.pcmCount).contains(n)
        case .analog(let n): return (1...Self.analogCount).contains(n)
        case .spdif(let n): return (1...Self.spdifCount).contains(n)
        case .mix(let n): return (0..<Self.mixCount).contains(n)
        }
    }

    /// Mixer inputs can take hardware and PCM sources but not mix buses.
    public var isValidMixerInput: Bool {
        if case .mix = self { return false }
        return isValid
    }

    public var name: String {
        switch self {
        case .off: return "off"
        case .pcm(let n): return "pcm\(n)"
        case .analog(let n): return "analog\(n)"
        case .spdif(let n): return "spdif\(n)"
        case .mix(let n): return "mix" + String(UnicodeScalar(UInt8(65 + n)))
        }
    }

    public init?(name: String) {
        let s = name.lowercased()
        func number(after prefix: String) -> Int? {
            s.hasPrefix(prefix) ? Int(s.dropFirst(prefix.count)) : nil
        }
        if s == "off" {
            self = .off
        } else if let n = number(after: "pcm") {
            self = .pcm(n)
        } else if let n = number(after: "analog") {
            self = .analog(n)
        } else if let n = number(after: "spdif") {
            self = .spdif(n)
        } else if s.hasPrefix("mix"), s.count == 4, let c = s.last?.asciiValue, (97...104).contains(c) {
            self = .mix(Int(c) - 97)
        } else {
            return nil
        }
        guard isValid else { return nil }
    }
}

extension Source: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        guard let v = Source(name: s) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "unknown source \"\(s)\"")
        }
        self = v
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(name)
    }
}
