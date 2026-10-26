import Foundation

/// Peak meters, as MixControl reads them: CS_MEM GET on the mixer unit, wValue 0 (hardware
/// inputs), 1 (mix buses) and 3 (playback). Values are linear, 0...1 of full scale.
/// The device returns only as many values as it has, whatever length is asked for.
public struct Meters: Equatable, Sendable {
    public var inputs: [Double]    // analog, then S/PDIF, then ADAT
    public var mixes: [Double]     // mono mix buses
    public var playback: [Double]  // playback channels the device meters

    public init(inputs: [Double] = [], mixes: [Double] = [], playback: [Double] = []) {
        self.inputs = inputs
        self.mixes = mixes
        self.playback = playback
    }

    /// The meter for a source on the given model, if the device reports one.
    public func level(of source: Source, on device: DeviceModel) -> Double? {
        func at(_ a: [Double], _ i: Int) -> Double? { a.indices.contains(i) ? a[i] : nil }
        switch source {
        case .off: return nil
        case .analog(let n): return at(inputs, n - 1)
        case .spdif(let n): return at(inputs, device.analogCount + n - 1)
        case .adat(let n): return at(inputs, device.analogCount + device.spdifCount + n - 1)
        case .pcm(let n): return at(playback, n - 1)
        case .mix(let n): return at(mixes, n)
        }
    }

    /// Peak value to dBFS (−∞ for silence).
    public static func dBFS(_ linear: Double) -> Double {
        linear > 0 ? 20 * log10(linear) : -.infinity
    }

    static func decode(_ bytes: [UInt8]) -> [Double] {
        stride(from: 0, to: bytes.count - 1, by: 2).map {
            Double(UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8) / Double(UInt16.max)
        }
    }
}

extension Scarlett {
    /// Reads all three meter groups. Safe on the 6i6; unlike CS_MEM 0x0004 these do not
    /// hang it.
    public func readMeters(for device: DeviceModel) throws -> Meters {
        func read(_ wValue: UInt8, values: Int) throws -> [Double] {
            Meters.decode(try transport.read(
                Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: wValue, data: []),
                length: 2 * values))
        }
        return Meters(inputs: try read(0x00, values: DeviceModel.mixerInputCount),
                      mixes: try read(0x01, values: device.mixCount),
                      playback: try read(0x03, values: device.pcmCount))
    }
}
