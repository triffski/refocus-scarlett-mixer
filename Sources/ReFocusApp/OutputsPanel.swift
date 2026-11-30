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

            // Plain rows, not a lazy grid, so the buttons slide with the panel.
            let outputs = model.device.analogOutputs
            VStack(spacing: 6 * zoom) {
                ForEach(Array(stride(from: 0, to: outputs.count, by: 4)), id: \.self) { start in
                    HStack(spacing: 6 * zoom) {
                        ForEach(outputs[start..<min(start + 4, outputs.count)], id: \.self) { i in
                            StripToggle(title: "\(i + 1)", isOn: follows(i), tint: LevelDial.color(at: 1),
                                        offTint: LevelDial.color(at: 1), glow: 1.3,
                                        help: model.device.outputName(i))
                        }
                    }
                }
            }
            .frame(width: Self.buttonRowWidth * zoom)
            .frame(maxWidth: .infinity)

            // On an 18i20 with the front panel in control, mirror the hardware knob and
            // switches (read-only), as MixControl did.
            let knob = model.knobDrivesMonitor ? model.meters.knob : nil
            LevelDial(dB: knob.map { .constant($0.level) } ?? model.binding(\.monitor.level))
                .frame(width: Self.dialSize * zoom, height: Self.dialSize * zoom)
                .frame(maxWidth: .infinity)
                .disabled(model.knobDrivesMonitor)

            Grid(horizontalSpacing: 6 * zoom, verticalSpacing: 6 * zoom) {
                GridRow {
                    StripToggle(title: "Mute", isOn: knob.map { .constant($0.mute) } ?? model.binding(\.monitor.mute),
                                tint: .red, large: true, help: "Mute")
                    StripToggle(title: "Dim", isOn: knob.map { .constant($0.dim) } ?? model.binding(\.monitor.dim),
                                tint: .amber, large: true, help: "−\(Int(ScarlettState.dimAmount)) dB")
                }
                .disabled(model.knobDrivesMonitor)
                GridRow {
                    StripToggle(title: "L", isOn: model.binding(\.monitor.muteLeft), tint: .red, large: true,
                                help: "Mute left")
                    StripToggle(title: "R", isOn: model.binding(\.monitor.muteRight), tint: .red, large: true,
                                help: "Mute right")
                }
                GridRow {
                    // Sums through the mixer, so it needs a mix on a monitored output.
                    StripToggle(title: "Mono", isOn: model.binding(\.monitor.mono), tint: .pfl, large: true,
                                help: "Mono")
                        .gridCellColumns(2)
                        .disabled(model.state.monitoredMixes.isEmpty)
                }
            }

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

    private func follows(_ output: Int) -> Binding<Bool> {
        Binding(
            get: { model.state.monitor.outputs.contains(output) },
            set: { on in
                var outs = Set(model.state.monitor.outputs)
                if on { outs.insert(output) } else { outs.remove(output) }
                model.binding(\.monitor.outputs).wrappedValue = outs.sorted()
            })
    }
}

/// A flat ring dial: drag up/down to change, double-click for 0 dB.
struct LevelDial: View {
    @Binding var dB: Double
    var range: ClosedRange<Double> = -60...0

    private static let sweep = 0.75  // 270° of arc
    @Environment(\.zoom) private var zoom
    @State private var dragStart: Double?

    var body: some View {
        ZStack {
            arc(to: 1).stroke(.quaternary, style: StrokeStyle(lineWidth: 8 * zoom, lineCap: .round))
            arc(to: fraction)
                .stroke(levelColor.gradient, style: StrokeStyle(lineWidth: 8 * zoom, lineCap: .round))
                .shadow(color: levelColor.opacity(0.45), radius: 3 * zoom)
                .shadow(color: levelColor.opacity(0.2), radius: 7 * zoom)
            VStack(spacing: 0) {
                Text(formatDB(dB)).zoomedFont(.title2, weight: .medium, monospacedDigit: true)
                Text("dB").zoomedFont(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(6 * zoom)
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

    /// Red at −∞ through orange and yellow to green at full level, weighted so most of the
    /// usable range is green.
    private var levelColor: Color { Self.color(at: fraction) }

    /// Red at −∞ through to green at full level.
    static func color(at fraction: Double) -> Color {
        Color(hue: 0.33 * (1 - pow(1 - fraction, 2)), saturation: 0.85, brightness: 0.95)
    }

    private func setFraction(_ f: Double) {
        let f = min(max(f, 0), 1)
        dB = f <= 0 ? ScarlettState.gainRange.lowerBound
            : (range.lowerBound + f * (range.upperBound - range.lowerBound)).rounded()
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
                        Circle().fill(status.locked ? Color.green : Color.orange)
                            .frame(width: 6 * zoom, height: 6 * zoom)
                        Text(status.locked ? "Locked" : "Not locked")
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
