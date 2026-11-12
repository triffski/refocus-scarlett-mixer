import Foundation
import Observation
import ReFocusKit
import SwiftUI

/// Live meter values and latched clips, per source. Clips persist across mix tabs until
/// clicked, as MixControl's red overload lights did. Peak hold lives in each meter, on the
/// level it displays.
@MainActor
@Observable
final class MeterStore {
    var values: Meters?
    /// The 18i20's hardware knob, while the front panel controls the monitor.
    var knob: MonitorKnob?
    private(set) var clipped: Set<Source> = []
    /// Bumped on every poll so meters advance their peak hold even when levels are steady.
    private(set) var tick = 0

    /// Linear peak treated as an over (the 6i6 read 0xfffe while clipping).
    static let clipLevel = 0.9995

    func ingest(_ m: Meters, device: DeviceModel) {
        values = m
        tick &+= 1
        for source in device.sources where source != .off {
            if let v = m.level(of: source, on: device), v >= Self.clipLevel { clipped.insert(source) }
        }
    }

    func clear() {
        values = nil
        knob = nil
    }

    func clearClip(_ sources: [Source]) { clipped.subtract(sources) }
    func clearAllClips() { clipped = [] }
}

/// Peak hold on a displayed level: rises at once, holds, then falls. Because it follows what
/// the meter shows, moving a fader leaves the old peak in place until it falls away.
struct PeakHold {
    static let holdTime = 1.5   // seconds a peak is held
    static let fallRate = 20.0  // dB per second after the hold

    private(set) var dB = -Double.infinity
    private var heldAt = Date.distantPast
    private var lastUpdate: Date?

    mutating func update(_ level: Double, now: Date = .now) {
        let interval = lastUpdate.map { now.timeIntervalSince($0) } ?? 0
        lastUpdate = now
        if level >= dB {
            dB = level
            heldAt = now
        } else if now.timeIntervalSince(heldAt) > Self.holdTime {
            dB = max(level, dB - Self.fallRate * interval)
        }
    }
}

/// Vertical peak meter, −60...0 dBFS, green to yellow to red like Focusrite Control 2's,
/// with a held-peak line and a clip light on top.
struct LevelMeter: View {
    let level: Double?    // linear 0...1; nil when the device has no meter for this source
    let tick: Int         // advances the peak hold once per meter poll
    let clipped: Bool

    @State private var hold = PeakHold()
    @Environment(\.zoom) private var zoom
    private var peak: Double? { hold.dB.isFinite ? hold.dB : nil }

    private static let floor = -60.0
    private static let clipHeight = 5.0

    var body: some View {
        VStack(spacing: 2 * zoom) {
            RoundedRectangle(cornerRadius: 1.5 * zoom)
                .fill(clipped ? Color.red : Color.black.opacity(0.35))
                .frame(height: Self.clipHeight * zoom)
                .shadow(color: clipped ? .red.opacity(0.95) : .clear, radius: 3 * zoom)
                .shadow(color: clipped ? .red.opacity(0.6) : .clear, radius: 7 * zoom)
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().fill(.black.opacity(0.35))
                    LinearGradient(colors: [.green, .green, .yellow, .red], startPoint: .bottom, endPoint: .top)
                        .frame(height: h)
                        .mask(alignment: .bottom) { Rectangle().frame(height: h * fraction(level.map(Meters.dBFS))) }
                        .clipShape(Capsule())
                        .compositingGroup()
                        .shadow(color: .green.opacity(0.9), radius: 3 * zoom)  // glow, as in Control 2
                        .shadow(color: .green.opacity(0.55), radius: 7 * zoom)
                    if let peak, peak > Self.floor {
                        Rectangle()
                            .fill(Self.peakColor(peak))
                            .frame(height: 2 * zoom)
                            .shadow(color: Self.peakColor(peak).opacity(0.95), radius: 2 * zoom)
                            .shadow(color: Self.peakColor(peak).opacity(0.6), radius: 5 * zoom)
                            .offset(y: -(h * fraction(peak) - zoom))
                    }
                }
            }
        }
        .opacity(level == nil ? 0.3 : 1)
        .accessibilityHidden(true)
        .onChange(of: tick) { hold.update(level.map(Meters.dBFS) ?? -.infinity) }
    }

    private func fraction(_ dB: Double?) -> Double {
        guard let dB, dB.isFinite else { return 0 }
        return min(max((dB - Self.floor) / -Self.floor, 0), 1)
    }

    static func peakColor(_ dB: Double) -> Color {
        dB > -3 ? .red : dB > -12 ? .yellow : .green
    }
}

/// Meters for one or two sources, reading the shared store. Clicking clears their clip lights.
struct SourceMeters: View {
    @Environment(MixerModel.self) private var model
    let sources: [Source]
    /// Post-fader offset in dB per source (−∞ = silent); nil shows the incoming level.
    /// Clip lights always reflect the incoming signal, where clipping happens.
    var gains: [Double]? = nil
    @Environment(\.zoom) private var zoom

    static let width = 14.0

    var body: some View {
        let store = model.meters
        // Mono and stereo groups are the same width, in one thin outline.
        HStack(spacing: 1.5 * zoom) {
            ForEach(Array(sources.enumerated()), id: \.offset) { i, s in
                let g = gains.map { $0.indices.contains(i) ? $0[i] : 0 } ?? 0
                LevelMeter(level: store.values?.level(of: s, on: model.device).map { $0 * pow(10, g / 20) },
                           tick: store.tick,
                           clipped: store.clipped.contains(s))
            }
        }
        .padding(2 * zoom)
        .frame(width: Self.width * zoom)
        .overlay(RoundedRectangle(cornerRadius: 3 * zoom).strokeBorder(Color.white.opacity(0.14), lineWidth: zoom))
        .contentShape(Rectangle())
        .onTapGesture { store.clearClip(sources) }
        .help(sources.contains(where: store.clipped.contains) ? "Clear clip" : "")
    }
}

/// The highest level a strip's meters have shown, held until clicked, as MixControl's
/// maximum-level readout; coloured as the meter's peak line.
struct PeakReadout: View {
    @Environment(MixerModel.self) private var model
    let sources: [Source]
    /// Post-fader offset in dB per source, as for `SourceMeters`.
    var gains: [Double]? = nil
    @State private var peak = -Double.infinity

    var body: some View {
        let store = model.meters
        Text(formatDB(peak))
            .zoomedFont(.caption, monospacedDigit: true)
            .foregroundStyle(peak > -60 ? LevelMeter.peakColor(peak) : .secondary)
            .contentShape(Rectangle())
            .onTapGesture { peak = -.infinity }
            .onChange(of: store.tick) {
                let levels = sources.enumerated().compactMap { i, s -> Double? in
                    let g = gains.map { $0.indices.contains(i) ? $0[i] : 0 } ?? 0
                    return store.values?.level(of: s, on: model.device).map { Meters.dBFS($0) + g }
                }
                if let top = levels.max(), top > peak { peak = top }
            }
    }
}
