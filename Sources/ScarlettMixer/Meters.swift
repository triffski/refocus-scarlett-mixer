import Observation
import ScarlettKit
import SwiftUI

@MainActor
@Observable
final class MeterStore {
    var values: Meters?
    /// The 18i20's hardware knob, while the front panel controls the monitor.
    var knob: MonitorKnob?
}

/// Vertical peak meter, −60...0 dBFS, green to yellow to red like Focusrite Control 2's.
struct LevelMeter: View {
    /// Linear peak, 0...1; nil when the device reports no meter for this source.
    let level: Double?

    private static let floor = -60.0

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let fill = h * fraction
            ZStack(alignment: .bottom) {
                Capsule().fill(.black.opacity(0.35))
                LinearGradient(colors: [.green, .green, .yellow, .red],
                               startPoint: .bottom, endPoint: .top)
                    .frame(height: h)
                    .mask(alignment: .bottom) { Rectangle().frame(height: fill) }
                    .clipShape(Capsule())
            }
        }
        .frame(width: 5)
        .opacity(level == nil ? 0.3 : 1)
        .accessibilityHidden(true)
    }

    private var fraction: Double {
        guard let level, level > 0 else { return 0 }
        let dB = Meters.dBFS(level)
        return min(max((dB - Self.floor) / -Self.floor, 0), 1)
    }
}

/// Meters for one or two sources, reading the shared store.
struct SourceMeters: View {
    @Environment(MixerModel.self) private var model
    let sources: [Source]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(sources.enumerated()), id: \.offset) { _, s in
                LevelMeter(level: model.meters.values?.level(of: s, on: model.device))
            }
        }
    }
}
