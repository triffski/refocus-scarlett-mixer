/// Per-model layout of the 1st-generation Scarlett interfaces.
///
/// Counts and source numbering come from Linux `sound/usb/mixer_scarlett.c` (its
/// `opt_master` offsets) and agree with MixControl's per-model router tables. Only the
/// 6i6 has been tested against hardware.
public struct DeviceModel: Hashable, Sendable {
    public enum ID: String, Codable, CaseIterable, Sendable {
        case s6i6 = "6i6", s8i6 = "8i6", s18i6 = "18i6", s18i8 = "18i8", s18i20 = "18i20"
    }

    public struct OutputPair: Hashable, Sendable {
        public let left: Int          // output index; right is left + 1
        public let title: String      // e.g. "Main Out/Phones 1": what the pair feeds
        public let note: String?
        public let isAnalog: Bool     // analog line outputs can follow the monitor controls
        public var right: Int { left + 1 }
    }

    public enum Switch: Hashable, Sendable {
        case instrument(input: Int)   // Line / Inst (Hi-Z), CUR unit 0x01 ctl 0x09
        case pad(input: Int)          // -10 dB pad, ctl 0x0b
        case highGain(input: Int)     // Lo / Hi level, ctl 0x08

        public var input: Int {
            switch self {
            case .instrument(let n), .pad(let n), .highGain(let n): n
            }
        }
    }

    public let id: ID
    public let productID: Int
    public let tested: Bool
    public let pcmCount: Int
    public let analogCount: Int
    public let spdifCount: Int
    public let adatCount: Int
    public let mixCount: Int          // mono mix buses
    public let captureCount: Int      // channels recorded by the computer
    public let outputPairs: [OutputPair]
    public let switches: [Switch]
    /// Linux `matrix_mux_init`: default source wire values for the 18 mixer inputs.
    let defaultMixerInputWires: [Int16]

    public var name: String { "Scarlett \(id.rawValue) (1st Gen)" }

    /// Whether the monitor knob is digital: assignable to outputs (CS_MEM 0x000a) and
    /// readable (CS_MEM 0x0004). MixControl's `canHWControl()` is true only for the 18i20.
    /// On the other models the knob is analog after the converters: on the 6i6 the mask
    /// has no effect (tested) and the position read hangs the device.
    public var hasDigitalKnob: Bool { id == .s18i20 }
    public var outputCount: Int { outputPairs.count * 2 }
    public var stereoMixCount: Int { mixCount / 2 }
    public static let mixerInputCount = 18

    // Wire offsets, as Linux `opt_master.offsets`.
    var analogBase: Int { pcmCount }
    var spdifBase: Int { pcmCount + analogCount }
    var adatBase: Int { spdifBase + spdifCount }
    var mixBase: Int { adatBase + adatCount }

    public static func byProductID(_ pid: Int) -> DeviceModel? {
        all.first { $0.productID == pid }
    }

    public static func model(_ id: ID) -> DeviceModel {
        all.first { $0.id == id }!
    }

    public static let all: [DeviceModel] = [s6i6, s8i6, s18i6, s18i8, s18i20]

    private static func pairs(_ list: [(String, String?, Bool)]) -> [OutputPair] {
        list.enumerated().map { OutputPair(left: $0.offset * 2, title: $0.element.0, note: $0.element.1,
                                           isAnalog: $0.element.2) }
    }

    public static let s6i6 = DeviceModel(
        id: .s6i6, productID: 0x8012, tested: true,
        pcmCount: 12, analogCount: 4, spdifCount: 2, adatCount: 0, mixCount: 8, captureCount: 6,
        // Each headphone jack plays an analog pair (Headphones 1 = outputs 1–2, Headphones 2
        // = outputs 3–4, both tested), with only its own analog knob.
        outputPairs: pairs([("Main Out/Phones 1", "Headphones 1 carries the same signal.", true),
                            ("Line Out 3–4/Phones 2", "Headphones 2 carries the same signal.", true),
                            ("S/PDIF", nil, false)]),
        switches: [.instrument(input: 1), .pad(input: 1), .instrument(input: 2), .pad(input: 2),
                   .highGain(input: 3), .highGain(input: 4)],
        defaultMixerInputWires: [12, 13, 14, 15, 16, 17, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])

    public static let s8i6 = DeviceModel(
        id: .s8i6, productID: 0x8002, tested: false,
        pcmCount: 12, analogCount: 4, spdifCount: 2, adatCount: 0, mixCount: 6, captureCount: 8,
        outputPairs: pairs([("Main Outputs", nil, true), ("Headphones", nil, true), ("S/PDIF", nil, false)]),
        switches: [.instrument(input: 1), .instrument(input: 2), .pad(input: 3), .pad(input: 4)],
        defaultMixerInputWires: [12, 13, 14, 15, 16, 17, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])

    public static let s18i6 = DeviceModel(
        id: .s18i6, productID: 0x8004, tested: false,
        pcmCount: 6, analogCount: 8, spdifCount: 2, adatCount: 8, mixCount: 6, captureCount: 18,
        outputPairs: pairs([("Main Outputs", nil, true), ("Headphones", nil, true), ("S/PDIF", nil, false)]),
        switches: [.instrument(input: 1), .instrument(input: 2)],
        defaultMixerInputWires: [6, 7, 8, 9, 10, 11, 12, 13, 16, 17, 18, 19, 20, 21, 14, 15, 0, 1])

    public static let s18i8 = DeviceModel(
        id: .s18i8, productID: 0x8014, tested: false,
        pcmCount: 8, analogCount: 8, spdifCount: 2, adatCount: 8, mixCount: 8, captureCount: 18,
        outputPairs: pairs([("Main Outputs", nil, true), ("Headphones 1", nil, true),
                            ("Headphones 2", nil, true), ("S/PDIF", nil, false)]),
        switches: [.instrument(input: 1), .pad(input: 1), .instrument(input: 2), .pad(input: 2),
                   .pad(input: 3), .pad(input: 4)],
        defaultMixerInputWires: [8, 9, 10, 11, 12, 13, 14, 15, 18, 19, 20, 21, 22, 23, 16, 17, 0, 1])

    public static let s18i20 = DeviceModel(
        id: .s18i20, productID: 0x800c, tested: false,
        pcmCount: 20, analogCount: 8, spdifCount: 2, adatCount: 8, mixCount: 8, captureCount: 18,
        outputPairs: pairs([("Main Outputs", nil, true), ("Line 3–4", nil, true), ("Line 5–6", nil, true),
                            ("Line 7–8", nil, true), ("Line 9–10", nil, true), ("S/PDIF", nil, false),
                            ("ADAT 1–2", nil, false), ("ADAT 3–4", nil, false), ("ADAT 5–6", nil, false),
                            ("ADAT 7–8", nil, false)]),
        switches: [],
        defaultMixerInputWires: [20, 21, 22, 23, 24, 25, 26, 27, 30, 31, 32, 33, 34, 35, 28, 29, 0, 1])

    // MARK: Sources

    /// Every source an output or capture channel can take, in menu order.
    public var sources: [Source] {
        [.off] + (0..<pcmCount).map { .pcm($0 + 1) }
            + (0..<analogCount).map { .analog($0 + 1) }
            + (0..<spdifCount).map { .spdif($0 + 1) }
            + (0..<adatCount).map { .adat($0 + 1) }
            + (0..<mixCount).map(Source.mix)
    }

    /// Sources a mixer input slot can take (no mix buses).
    public var mixerInputSources: [Source] { sources.filter { if case .mix = $0 { false } else { true } } }

    public func isValid(_ s: Source) -> Bool { sources.contains(s) }

    public func wireValue(_ s: Source) -> Int16 {
        switch s {
        case .off: -1
        case .pcm(let n): Int16(n - 1)
        case .analog(let n): Int16(analogBase + n - 1)
        case .spdif(let n): Int16(spdifBase + n - 1)
        case .adat(let n): Int16(adatBase + n - 1)
        case .mix(let n): Int16(mixBase + n)
        }
    }

    public func source(wireValue v: Int16) -> Source? {
        let v = Int(v)
        switch v {
        case -1: return .off
        case 0..<analogBase: return .pcm(v + 1)
        case analogBase..<spdifBase: return .analog(v - analogBase + 1)
        case spdifBase..<adatBase: return .spdif(v - spdifBase + 1)
        case adatBase..<mixBase: return .adat(v - adatBase + 1)
        case mixBase..<(mixBase + mixCount): return .mix(v - mixBase)
        default: return nil
        }
    }

    public var defaultMixerInputs: [Source] { defaultMixerInputWires.compactMap { source(wireValue: $0) } }

    /// Analog inputs first, then S/PDIF, then ADAT, then playback, up to `captureCount`.
    public var defaultCapture: [Source] {
        let hw = (0..<analogCount).map { Source.analog($0 + 1) } + (0..<spdifCount).map { Source.spdif($0 + 1) }
            + (0..<adatCount).map { Source.adat($0 + 1) }
        return Array((hw + (0..<pcmCount).map { Source.pcm($0 + 1) }).prefix(captureCount))
    }

    /// Output names, e.g. "Main Out/Phones 1 L".
    public func outputName(_ i: Int) -> String {
        let pair = outputPairs[i / 2]
        return "\(pair.title) \(i % 2 == 0 ? "L" : "R")"
    }

    /// Indices of analog line outputs, which the monitor controls can follow.
    public var analogOutputs: [Int] {
        outputPairs.filter(\.isAnalog).flatMap { [$0.left, $0.right] }
    }
}
