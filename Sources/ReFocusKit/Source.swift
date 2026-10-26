/// A signal source that can feed an output, a capture channel or a mixer input.
///
/// Wire values depend on the model (see `DeviceModel.wireValue`). JSON uses short names:
/// "off", "pcm1", "analog3", "spdif2", "adat5", "mixA".
public enum Source: Hashable, Sendable {
    case off
    case pcm(Int)     // 1-based, playback from the computer
    case analog(Int)  // 1-based
    case spdif(Int)   // 1 = L, 2 = R
    case adat(Int)    // 1-based
    case mix(Int)     // 0-based mono mix bus: 0 = Mix A L, 1 = Mix A R, ...

    /// Human-readable label for menus.
    public var displayName: String {
        switch self {
        case .off: "Off"
        case .pcm(let n): "Playback \(n)"
        case .analog(let n): "Analogue \(n)"
        case .spdif(let n): "S/PDIF \(n == 1 ? "L" : "R")"
        case .adat(let n): "ADAT \(n)"
        case .mix(let n): "\(ScarlettState.stereoMixName(n / 2)): (\(n % 2 == 0 ? "L" : "R"))"
        }
    }

    /// As `displayName`, with the setup's own names for the mixes.
    public func displayName(in state: ScarlettState) -> String {
        if case .mix(let n) = self { "\(state.mixName(n / 2)): (\(n % 2 == 0 ? "L" : "R"))" } else { displayName }
    }

    public var name: String {
        switch self {
        case .off: "off"
        case .pcm(let n): "pcm\(n)"
        case .analog(let n): "analog\(n)"
        case .spdif(let n): "spdif\(n)"
        case .adat(let n): "adat\(n)"
        case .mix(let n): "mix" + String(UnicodeScalar(UInt8(65 + n)))
        }
    }

    public init?(name: String) {
        let s = name.lowercased()
        func number(after prefix: String) -> Int? {
            s.hasPrefix(prefix) ? Int(s.dropFirst(prefix.count)).flatMap { $0 > 0 ? $0 : nil } : nil
        }
        if s == "off" {
            self = .off
        } else if let n = number(after: "pcm") {
            self = .pcm(n)
        } else if let n = number(after: "analog") {
            self = .analog(n)
        } else if let n = number(after: "spdif") {
            self = .spdif(n)
        } else if let n = number(after: "adat") {
            self = .adat(n)
        } else if s.hasPrefix("mix"), s.count == 4, let c = s.last?.asciiValue, (97...122).contains(c) {
            self = .mix(Int(c) - 97)
        } else {
            return nil
        }
    }

    /// The partner of a stereo pair member (odd/even), if this kind of source pairs up.
    public var stereoPartner: Source? {
        switch self {
        case .pcm(let n): .pcm(n % 2 == 1 ? n + 1 : n - 1)
        case .analog(let n): .analog(n % 2 == 1 ? n + 1 : n - 1)
        case .spdif(let n): .spdif(n == 1 ? 2 : 1)
        case .adat(let n): .adat(n % 2 == 1 ? n + 1 : n - 1)
        case .mix(let n): .mix(n % 2 == 0 ? n + 1 : n - 1)
        case .off: nil
        }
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
