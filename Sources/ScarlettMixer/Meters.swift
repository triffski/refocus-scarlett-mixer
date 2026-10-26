import Foundation
import Observation
import ScarlettKit
import SwiftUI

/// Live meter values plus held peaks and latched clips, per source. Clips persist across
/// mix tabs until clicked, as MixControl's red overload lights did.
@MainActor
@Observable
final class MeterStore {
    var values: Meters?
    /// The 18i20's hardware knob, while the front panel controls the monitor.
    var knob: MonitorKnob?
    private(set) var peaks: [Source: Double] = [:]  // held peak, dBFS
    private(set) var clipped: Set<Source> = []

    @ObservationIgnored private var peakTimes: [Source: Date] = [:]

    static let holdTime = 1.5          // seconds a peak is held
    static let fallRate = 20.0         // dB per second after the hold
    /// Linear peak treated as an over (the 6i6 read 0xfffe while clipping).
    static let clipLevel = 0.9995

    func ingest(_ m: Meters, device: DeviceModel, now: Date = .now, interval: Double) {
        values = m
        for source in device.sources where source != .off {
            guard let v = m.level(of: source, on: device) else { continue }
            let dB = Meters.dBFS(v)
            let held = peaks[source] ?? -.infinity
            if dB >= held {
                peaks[source] = dB
                peakTimes[source] = now
            } else if now.timeIntervalSince(peakTimes[source] ?? now) > Self.holdTime {
                peaks[source] = max(dB, held - Self.fallRate * interval)
            }
            if v >= Self.clipLevel { clipped.insert(source) }
        }
    }

    func clear() {
        values = nil
        knob = nil
        peaks = [:]
        peakTimes = [:]
    }

    func clearClip(_ sources: [Source]) { clipped.subtract(sources) }
    func clearAllClips() { clipped = [] }
}

/// Vertical peak meter, −60...0 dBFS, green to yellow to red like Focusrite Control 2's,
/// with a held-peak line and a clip light on top.
struct LevelMeter: View {
    let level: Double?    // linear 0...1; nil when the device has no meter for this source
    let peak: Double?     // held peak, dBFS
    let clipped: Bool

    private static let floor = -60.0
    private static let clipHeight = 5.0

    var body: some View {
        VStack(spacing: 2) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(clipped ? Color.red : Color.black.opacity(0.35))
                .frame(height: Self.clipHeight)
                .shadow(color: clipped ? .red.opacity(0.95) : .clear, radius: 3)
                .shadow(color: clipped ? .red.opacity(0.6) : .clear, radius: 7)
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().fill(.black.opacity(0.35))
                    LinearGradient(colors: [.green, .green, .yellow, .red], startPoint: .bottom, endPoint: .top)
                        .frame(height: h)
                        .mask(alignment: .bottom) { Rectangle().frame(height: h * fraction(level.map(Meters.dBFS))) }
                        .clipShape(Capsule())
                        .compositingGroup()
                        .shadow(color: .green.opacity(0.9), radius: 3)  // glow, as in Control 2
                        .shadow(color: .green.opacity(0.55), radius: 7)
                    if let peak, peak > Self.floor {
                        Rectangle()
                            .fill(peakColor(peak))
                            .frame(height: 2)
                            .shadow(color: peakColor(peak).opacity(0.95), radius: 2)
                            .shadow(color: peakColor(peak).opacity(0.6), radius: 5)
                            .offset(y: -(h * fraction(peak) - 1))
                    }
                }
            }
        }
        .opacity(level == nil ? 0.3 : 1)
        .accessibilityHidden(true)
    }

    private func fraction(_ dB: Double?) -> Double {
        guard let dB, dB.isFinite else { return 0 }
        return min(max((dB - Self.floor) / -Self.floor, 0), 1)
    }

    private func peakColor(_ dB: Double) -> Color {
        dB > -3 ? .red : dB > -12 ? .yellow : .green
    }
}

/// Meters for one or two sources, reading the shared store. Clicking clears their clip lights.
struct SourceMeters: View {
    @Environment(MixerModel.self) private var model
    let sources: [Source]

    static let width = 14.0

    var body: some View {
        let store = model.meters
        // Mono and stereo groups are the same width, in one thin outline.
        HStack(spacing: 1.5) {
            ForEach(Array(sources.enumerated()), id: \.offset) { _, s in
                LevelMeter(level: store.values?.level(of: s, on: model.device),
                           peak: store.peaks[s],
                           clipped: store.clipped.contains(s))
            }
        }
        .padding(2)
        .frame(width: Self.width)
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { store.clearClip(sources) }
        .help(sources.contains(where: store.clipped.contains) ? "Clear clip" : "")
    }
}
