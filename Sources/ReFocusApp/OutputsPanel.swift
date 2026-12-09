import ReFocusKit
import SwiftUI

/// Right-hand panel, as in Focusrite Control 2, with MixControl's monitor section:
/// which outputs follow it, level, dim, mutes and front-panel knob control.
struct OutputsPanel: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    static let dialSize = 104.0
    /// The output buttons narrow with the dial (178 pt beside a 120 pt dial before).
    static let buttonRowWidth = 154.0

    var body: some View {
        VStack(alignment: .leading, spacing: 16 * zoom) {
            HStack(alignment: .firstTextBaseline) {
                Text("Monitor").zoomedFont(.title3, weight: .semibold)
                Spacer(minLength: 0)
                // MixControl's monitor presets: which outputs follow the monitor controls.
                HeaderMenu(title: "Presets") {
                    Picker("Monitor outputs", selection: model.binding(\.monitor.outputs)) {
                        ForEach(Self.presets(for: model.device), id: \.outputs) { preset in
                            Text(preset.title).tag(preset.outputs)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .zoomedFont(.callout)
                .foregroundStyle(.secondary)
            }

            MonitorOutputButtons(showsLinks: true)
                .frame(width: Self.buttonRowWidth * zoom)
            .frame(maxWidth: .infinity)

            // On an 18i20 with the front panel in control, mirror the hardware knob and
            // switches (read-only), as MixControl did.
            let knob = model.knobDrivesMonitor ? model.meters.knob : nil
            LevelDial(dB: knob.map { .constant($0.level) } ?? model.binding(\.monitor.level))
                .frame(width: Self.dialSize * zoom, height: Self.dialSize * zoom)
                // The ring is open at the bottom: pull the buttons below up so the arc sits
                // as far from them as from the buttons above.
                .padding(.bottom, -LevelDial.openGap(size: Self.dialSize) * zoom)
                .frame(maxWidth: .infinity)
                .disabled(model.knobDrivesMonitor || !model.monitorHasOutputs)
                .opacity(model.monitorHasOutputs ? 1 : 0.45)
                .animation(.easeInOut(duration: GlowToggleStyle.fade), value: model.monitorHasOutputs)

            MonitorButtons()
            // Same size and width as the output buttons above.
            .frame(width: Self.buttonRowWidth * zoom)
            .frame(maxWidth: .infinity)

            if model.device.hasDigitalKnob {
                Toggle("Front panel", isOn: Binding(
                    get: { model.state.monitor.knobControl ?? false },
                    set: { model.binding(\.monitor.knobControl).wrappedValue = $0 }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
            }

            Spacer()

            DeviceStatusBox()
        }
        .padding(16 * zoom)
    }

    /// The first one, two, ... analogue pairs, then none.
    static func presets(for device: DeviceModel) -> [(title: String, outputs: [Int])] {
        let pairs = device.outputPairs.filter(\.isAnalog)
        var list = pairs.indices.map { k -> (title: String, outputs: [Int]) in
            let outputs = pairs[...k].flatMap { [$0.left, $0.right] }.sorted()
            let title = k == 0 ? pairs[0].title
                : k == pairs.count - 1 ? "All Analogue Outputs"
                : "Outputs 1–\(outputs.count)"
            return (title, outputs)
        }
        list.append(("None", []))
        return list
    }

}

/// Tooltips for the monitor buttons, shared by the Monitor panel and the menu bar panel.
enum MonitorHelp {
    static let muteLeft = "Mute L (monitored outputs)"
    static let mute = "Mute L/R (monitored outputs)"
    static let muteRight = "Mute R (monitored outputs)"
    static let dim = "−\(Int(ScarlettState.dimAmount)) dB (monitored outputs)"

    /// Mono sums through the mixer, so it needs a mix on a monitored output.
    static func mono(available: Bool) -> String {
        available ? "Mono (mixes on monitored outputs)" : "Route a mix to a monitored output"
    }
}

/// Which analogue outputs follow the monitor controls: one button per output pair ("1–2"),
/// or one per output for a pair that's unlinked. Used by the Monitor panel and the menu bar
/// panel.
struct MonitorOutputButtons: View {
    /// The menu bar panel's taller size.
    var large = false
    /// Link buttons to split a pair into single outputs.
    var showsLinks = false
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    var body: some View {
        // Two pairs to a row, in plain rows, not a lazy grid, so the buttons slide with the
        // panel.
        let pairs = Array(model.device.outputPairs.filter(\.isAnalog).enumerated())
        VStack(spacing: 6 * zoom) {
            ForEach(Array(stride(from: 0, to: pairs.count, by: 2)), id: \.self) { start in
                HStack(spacing: 6 * zoom) {
                    ForEach(pairs[start..<min(start + 2, pairs.count)], id: \.offset) { k, pair in
                        pairButtons(k, pair)
                    }
                }
            }
        }
    }

    private func pairButtons(_ k: Int, _ pair: DeviceModel.OutputPair) -> some View {
        let name = pair.title
        let linked = model.state.isMonitorPairLinked(k)
        return HStack(spacing: 4 * zoom) {
            if linked {
                button("\(pair.left + 1)–\(pair.right + 1)", follows([pair.left, pair.right]), help: name)
            } else {
                button("\(pair.left + 1)", follows([pair.left]), help: "\(name) L")
                button("\(pair.right + 1)", follows([pair.right]), help: "\(name) R")
            }
            if showsLinks {
                LinkButton(isOn: Binding(
                    get: { linked },
                    set: { on in withAnimation(.smooth(duration: 0.3)) { model.setMonitorPairLinked(k, on) } }),
                           ring: false)
                    .help(linked ? "Unlink \(pair.left + 1) and \(pair.right + 1)"
                                 : "Link \(pair.left + 1) and \(pair.right + 1)")
            }
        }
    }

    private func button(_ title: String, _ isOn: Binding<Bool>, help: String) -> some View {
        StripToggle(title: title, isOn: isOn, tint: LevelDial.color(at: 1), offTint: LevelDial.color(at: 1),
                    glow: 1.3, large: large, help: help)
    }

    /// On when all of `outputs` follow the monitor; switches them together.
    private func follows(_ outputs: [Int]) -> Binding<Bool> {
        Binding(
            get: { outputs.allSatisfy(model.state.monitor.outputs.contains) },
            set: { on in
                var outs = Set(model.state.monitor.outputs)
                if on { outs.formUnion(outputs) } else { outs.subtract(outputs) }
                model.binding(\.monitor.outputs).wrappedValue = outs.sorted()
            })
    }
}

/// The monitor's mute strip (L, Mute, R), then Dim and Mono: shared by the Monitor panel and
/// the menu bar panel.
struct MonitorButtons: View {
    /// The menu bar panel's taller size.
    var large = false
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    var body: some View {
        let knob = model.knobDrivesMonitor ? model.meters.knob : nil
        // Greyed out with no outputs selected: they would act on nothing.
        return VStack(spacing: 6 * zoom) {
            // The mutes as one strip: left, both, right.
            HStack(spacing: 6 * zoom) {
                StripToggle(title: "L", isOn: model.binding(\.monitor.muteLeft), tint: .red, glow: 1.3,
                            large: large, help: MonitorHelp.muteLeft)
                StripToggle(title: "Mute", isOn: knob.map { .constant($0.mute) } ?? model.binding(\.monitor.mute),
                            tint: .red, glow: 1.3, large: large, help: MonitorHelp.mute)
                    .disabled(model.knobDrivesMonitor)
                StripToggle(title: "R", isOn: model.binding(\.monitor.muteRight), tint: .red, glow: 1.3,
                            large: large, help: MonitorHelp.muteRight)
            }
            HStack(spacing: 6 * zoom) {
                StripToggle(title: "Dim", isOn: knob.map { .constant($0.dim) } ?? model.binding(\.monitor.dim),
                            tint: .amber, large: large, bright: true, help: MonitorHelp.dim)
                    .disabled(model.knobDrivesMonitor)
                // Sums through the mixer, so it needs a mix on a monitored output.
                StripToggle(title: "Mono", isOn: model.binding(\.monitor.mono), tint: .pfl, glow: 1.3, large: large,
                            help: MonitorHelp.mono(available: !model.state.monitoredMixes.isEmpty))
                    .disabled(model.state.monitoredMixes.isEmpty)
            }
        }
        .disabled(!model.monitorHasOutputs)
        .animation(.easeInOut(duration: GlowToggleStyle.fade), value: model.monitorHasOutputs)
    }
}

/// A flat ring dial: drag up/down to change, double-click for 0 dB.
struct LevelDial: View {
    @Binding var dB: Double
    var range: ClosedRange<Double> = -60...0

    private static let sweep = 0.75  // 270° of arc
    private static let inset = 6.0
    private static let lineWidth = 8.0
    @Environment(\.zoom) private var zoom

    /// How much more empty space a dial of this size has below its arc than above it: the
    /// top of the ring nearly meets the frame, the open ends stop well short of the bottom.
    static func openGap(size: Double) -> Double {
        let r = size / 2 - inset
        let top = inset - lineWidth / 2
        let ends = size / 2 + r * sin(Double.pi / 4) + lineWidth / 2
        return (size - ends) - top
    }
    @State private var dragStart: Double?

    var body: some View {
        ZStack {
            arc(to: 1).stroke(.quaternary, style: StrokeStyle(lineWidth: Self.lineWidth * zoom, lineCap: .round))
            arc(to: fraction)
                .stroke(levelColor.gradient, style: StrokeStyle(lineWidth: Self.lineWidth * zoom, lineCap: .round))
                .shadow(color: levelColor.opacity(0.45), radius: 3 * zoom)
                .shadow(color: levelColor.opacity(0.2), radius: 7 * zoom)
            VStack(spacing: 0) {
                Text(formatDB(dB)).zoomedFont(.title2, weight: .medium, monospacedDigit: true)
                Text("dB").zoomedFont(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Self.inset * zoom)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { v in
                let start = dragStart ?? fraction
                dragStart = start
                setFraction(start - v.translation.height / (200 * zoom))
            }
            .onEnded { _ in dragStart = nil })
        .onTapGesture(count: 2) { dB = 0 }
        .accessibilityElement()
        .accessibilityLabel("Monitor level")
        .accessibilityValue(formatDB(dB) + " dB")
        .accessibilityAdjustableAction { dir in
            setFraction(fraction + (dir == .increment ? 1 : -1) / (range.upperBound - range.lowerBound))
        }
    }

    private var fraction: Double {
        dB < range.lowerBound ? 0 : (dB - range.lowerBound) / (range.upperBound - range.lowerBound)
    }

    /// The ring's colour for the current level.
    private var levelColor: Color { Self.levelColor(dB: dB, range: range) }

    /// The ring's colour at a level, toned down like the lit buttons (which apply their own
    /// dimming to `color(at:)`). The menu bar's monitor slider uses it too.
    static func levelColor(dB: Double, range: ClosedRange<Double> = -60...0) -> Color {
        let f = dB < range.lowerBound ? 0 : (dB - range.lowerBound) / (range.upperBound - range.lowerBound)
        return color(at: f, brightness: 0.95 * 0.8)
    }

    /// Red at −∞, yellow halfway, green at full level, evenly in between.
    static func color(at fraction: Double, brightness: Double = 0.95) -> Color {
        Color(hue: 0.33 * fraction, saturation: 0.85, brightness: brightness)
    }

    private func setFraction(_ f: Double) {
        let f = min(max(f, 0), 1)
        dB = f <= 0 ? ScarlettState.gainRange.lowerBound
            : snapDB(range.lowerBound + f * (range.upperBound - range.lowerBound))
    }

    private func arc(to f: Double) -> some Shape {
        Circle()
            .trim(from: 0, to: Self.sweep * f)
            .rotation(.degrees(135))
    }
}

/// The device's state at a glance, as MixControl's status panel had it: which interface,
/// its firmware and serial number, sample rate, clock source and whether the clock is locked.
private struct DeviceStatusBox: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    var body: some View {
        let status = model.connected ? model.status : nil
        Grid(alignment: .leading, horizontalSpacing: 10 * zoom, verticalSpacing: 5 * zoom) {
            row("Device", model.connected ? "\(model.device.id.rawValue) 1st Gen" : "None")
            row("Firmware", model.info?.firmware ?? "—")
            row("Serial", model.info?.serial ?? "—")
            row("Sample rate", status.map { Self.rate($0.sampleRate) } ?? "—")
            row("Clock", model.connected ? Self.clock(model.state.clock) : "—")
            GridRow {
                label("Sync")
                if let status {
                    HStack(spacing: 5 * zoom) {
                        Text(status.locked ? "Locked" : "Not locked")
                        Circle().fill(status.locked ? Color.green : Color.orange)
                            .frame(width: 6 * zoom, height: 6 * zoom)
                    }
                } else {
                    Text("—")
                }
            }
        }
        .zoomedFont(.caption)
        .padding(10 * zoom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous).strokeBorder(.separator))
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            label(title)
            Text(value)
        }
    }

    private func label(_ title: String) -> some View {
        Text(title).foregroundStyle(.secondary)
    }

    private static func rate(_ hz: Int) -> String {
        hz % 1000 == 0 ? "\(hz / 1000) kHz" : String(format: "%.1f kHz", Double(hz) / 1000)
    }

    private static func clock(_ clock: ScarlettState.ClockSource) -> String {
        switch clock {
        case .internal: "Internal"
        case .spdif: "S/PDIF"
        case .adat: "ADAT"
        }
    }
}
