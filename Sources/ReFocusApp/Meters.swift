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

/// The meters' colour zones, in dBFS: green to −6, hot (yellow) to −3, then red, close to
/// clipping. Neighbouring zones blend over a dB or two.
enum MeterZones {
    /// The monitor buttons' green at full brightness: more saturated than the system green.
    static let good = Color(hue: 0.33, saturation: 0.85, brightness: 1)
    static let hot = Color.yellow
    static let clipping = Color.red

    /// Gradient stops along a meter, with `position` placing a level on it (0 bottom, 1 top).
    static func gradient(position at: (Double) -> Double) -> Gradient {
        Gradient(stops: [
            .init(color: good, location: 0),
            .init(color: good, location: at(-6.5)),
            .init(color: hot, location: at(-5.5)),
            .init(color: hot, location: at(-3.5)),
            .init(color: clipping, location: at(-2.5)),
            .init(color: clipping, location: 1),
        ])
    }

    /// The zone colour at a level, for peak lines and readouts.
    static func color(_ dB: Double) -> Color {
        dB > -3 ? clipping : dB > -6 ? hot : good
    }
}

/// Vertical peak meter on the faders' scale (`LevelScale`, so the fader's marks read on it
/// too), coloured by `MeterZones`, with a held-peak line and a clip light on top.
struct LevelMeter: View {
    let level: Double?    // linear 0...1; nil when the device has no meter for this source
    let tick: Int         // advances the peak hold once per meter poll
    let clipped: Bool

    @State private var hold = PeakHold()
    @Environment(\.zoom) private var zoom
    private var peak: Double? { hold.dB.isFinite ? hold.dB : nil }

    private static let floor = LevelScale.range.lowerBound
    static let clipHeight = 5.0
    static let clipGap = 2.0

    var body: some View {
        VStack(spacing: Self.clipGap * zoom) {
            RoundedRectangle(cornerRadius: 1.5 * zoom)
                .fill(clipped ? Color.red : Color.black.opacity(0.35))
                .frame(height: Self.clipHeight * zoom)
                .shadow(color: clipped ? .red.opacity(0.95) : .clear, radius: 3 * zoom)
                .shadow(color: clipped ? .red.opacity(0.6) : .clear, radius: 7 * zoom)
            GeometryReader { geo in
                let h = geo.size.height
                ZStack(alignment: .bottom) {
                    Capsule().fill(.black.opacity(0.35))
                    let bar = LinearGradient(gradient: MeterZones.gradient(position: LevelScale.position), startPoint: .bottom, endPoint: .top)
                        .frame(height: h)
                        .mask(alignment: .bottom) { Rectangle().frame(height: h * fraction(level.map(Meters.dBFS))) }
                        .clipShape(Capsule())
                    // Glow, as in Control 2: blurred copies of the bar, so it takes the bar's
                    // colour at each height.
                    bar.blur(radius: 7 * zoom).opacity(0.55)
                    bar.blur(radius: 3 * zoom).opacity(0.9)
                    bar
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

    private func fraction(_ dB: Double?) -> Double { dB.map(LevelScale.position) ?? 0 }

    static func peakColor(_ dB: Double) -> Color { MeterZones.color(dB) }
}

/// Meters for one or two sources, reading the shared store. Clicking clears their clip lights.
struct SourceMeters: View {
    @Environment(MixerModel.self) private var model
    let sources: [Source]
    @Environment(\.zoom) private var zoom

    static let width = 14.0
    /// From the group's top and bottom edges to the meter bars' (outline padding, plus the
    /// clip light at the top): to line the bars up with a fader's track.
    static let barInsetTop = padding + LevelMeter.clipHeight + LevelMeter.clipGap
    static let barInsetBottom = padding
    private static let padding = 2.0

    var body: some View {
        let store = model.meters
        // Mono and stereo groups are the same width, in one thin outline. The gap leaves each
        // stereo bar a whole number of points (14 − 2×2 padding − 2 gap = 2 × 4), so left and
        // right draw alike instead of falling on half pixels.
        HStack(spacing: 2 * zoom) {
            // The incoming level, before the fader, as MixControl's meters.
            ForEach(Array(sources.enumerated()), id: \.offset) { _, s in
                LevelMeter(level: store.values?.level(of: s, on: model.device),
                           tick: store.tick,
                           clipped: store.clipped.contains(s))
            }
        }
        .padding(Self.padding * zoom)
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
    @State private var peak = -Double.infinity

    var body: some View {
        let store = model.meters
        DBReadout(text: formatDB(peak))
            .foregroundStyle(peak > -60 ? LevelMeter.peakColor(peak) : .secondary)
            .contentShape(Rectangle())
            // Restart from the current level, so it doesn't flash −∞ until the next reading.
            .onTapGesture { peak = current ?? -.infinity }
            .onChange(of: store.tick) {
                if let top = current, top > peak { peak = top }
            }
    }

    private var current: Double? {
        sources.compactMap { model.meters.values?.level(of: $0, on: model.device).map(Meters.dBFS) }.max()
    }
}

/// A dB value in the strips' readout size, always as wide as the widest value ("−00.0") and
/// right-aligned, so it doesn't shift as the value changes.
struct DBReadout: View {
    let text: String

    var body: some View {
        ZStack(alignment: .trailing) {
            Text("−00.0").hidden()
            Text(text)
        }
        // A point under the caption size, so two readouts and the link button share a strip
        // with room around them.
        .zoomedFont(size: 9, monospacedDigit: true)
        .fixedSize()
    }
}
