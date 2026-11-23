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
        stride(from: 0, to: bytes.count - 1, by: 2).map { i -> Double in
            let raw = UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8
            return Double(raw) / Double(UInt16.max)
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

/// The 18i20's digital monitor knob and its Mute/Dim switches, as MixControl's
/// `updateMonitorControls` reads them.
public struct MonitorKnob: Equatable, Sendable {
    public var level: Double  // dB, 0 = fully up
    public var mute: Bool
    public var dim: Bool

    public init(level: Double, mute: Bool, dim: Bool) {
        self.level = level
        self.mute = mute
        self.dim = dim
    }

    /// CS_MEM 0x0004, 4 bytes: byte 0 = attenuation in dB, byte 2 = mute, byte 3 = dim
    /// (MixControl passes them to setGainFromHW / setMuteFromHW / setDimFromHW).
    static func decode(_ b: [UInt8]) -> MonitorKnob? {
        guard b.count >= 4 else { return nil }
        return MonitorKnob(level: -Double(b[0]), mute: b[2] != 0, dim: b[3] != 0)
    }
}

extension Scarlett {
    /// Reads the monitor knob. Only models with a digital knob (the 18i20) answer this; it
    /// hangs the 6i6, so other models return nil without sending anything. Untested.
    public func readMonitorKnob(for device: DeviceModel) throws -> MonitorKnob? {
        guard device.hasDigitalKnob else { return nil }
        return MonitorKnob.decode(try transport.read(
            Request(kind: .mem, unit: Unit.mixer, control: 0x00, channel: 0x04, data: []), length: 4))
    }
}
