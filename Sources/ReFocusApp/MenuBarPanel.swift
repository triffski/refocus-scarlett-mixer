import AppKit
import ReFocusKit
import SwiftUI

/// The menu bar panel: monitor controls, each analogue output's level, mute and meter, and
/// presets, without opening the window.
struct MenuBarPanel: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            monitor
            Divider()
            outputs
            if let update = UpdateChecker.shared.available {
                Divider()
                Link("ReFocus \(update.version) is available", destination: update.url)
                    .font(.callout)
            }
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
        .disabled(model.awaitingConfirmation != nil)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(model.connected ? model.device.name : "Not connected").font(.headline)
            Spacer()
            Circle()
                .fill(model.connected ? (model.status?.locked == false ? Color.orange : .green) : .secondary)
                .frame(width: 7, height: 7)
        }
    }

    private var monitor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Monitor").font(.subheadline.weight(.semibold))
                Spacer()
                Text(formatDB(model.state.monitor.level) + " dB")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            let knob = model.knobDrivesMonitor ? model.meters.knob : nil
            LevelSlider(dB: knob.map { .constant($0.level) } ?? model.binding(\.monitor.level))
                .disabled(model.knobDrivesMonitor)
            HStack(spacing: 6) {
                StripToggle(title: "Mute", isOn: knob.map { .constant($0.mute) } ?? model.binding(\.monitor.mute),
                            tint: .red, large: true, help: "Mute")
                    .disabled(model.knobDrivesMonitor)
                StripToggle(title: "Dim", isOn: knob.map { .constant($0.dim) } ?? model.binding(\.monitor.dim),
                            tint: .amber, large: true, help: "Dim")
                    .disabled(model.knobDrivesMonitor)
                StripToggle(title: "Mono", isOn: model.binding(\.monitor.mono), tint: .pfl, large: true,
                            help: "Mono")
                    .disabled(model.state.monitoredMixes.isEmpty)
            }
        }
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.device.outputPairs.filter(\.isAnalog), id: \.left) { pair in
                OutputPairRow(pair: pair)
            }
        }
    }

    private var footer: some View {
        HStack {
            Menu("Presets") {
                Button("Open Preset…") { openPreset() }
                Divider()
                Button("Save to Hardware") { Task { await model.saveToHardware() } }
                    .disabled(!model.connected)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Button("Open ReFocus") {
                openWindow(id: "main")
                NSApp.activate()
            }
            SettingsLink { Image(systemName: "gearshape") }
                .help("Settings")
            Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
                .help("Quit ReFocus")
        }
        .buttonStyle(.borderless)
    }

    private func openPreset() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(ScarlettState.self, from: data),
              (try? state.validate()) != nil
        else { return }
        model.replaceState(state)
    }
}

/// One analogue output pair: its name, a stereo meter of what it plays, and a level and mute
/// for both sides, or "Monitor" when the monitor controls drive it.
private struct OutputPairRow: View {
    @Environment(MixerModel.self) private var model
    let pair: DeviceModel.OutputPair

    var body: some View {
        let onMonitor = model.state.monitor.outputs.contains(pair.left)
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(pair.title).font(.callout)
                Spacer()
                if onMonitor {
                    Text("Monitor").font(.callout).foregroundStyle(.secondary)
                } else {
                    Text(formatDB(model.state.outputs[pair.left].volume) + " dB")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            StereoBar(levels: [pair.left, pair.right].map { level(of: $0) })
            if !onMonitor {
                HStack(spacing: 8) {
                    LevelSlider(dB: Binding(
                        get: { model.state.outputs[pair.left].volume },
                        set: { v in
                            model.binding(\.outputs[pair.left].volume).wrappedValue = v
                            model.binding(\.outputs[pair.right].volume).wrappedValue = v
                        }))
                    Toggle(isOn: Binding(
                        get: { model.state.outputs[pair.left].mute },
                        set: { on in
                            model.binding(\.outputs[pair.left].mute).wrappedValue = on
                            model.binding(\.outputs[pair.right].mute).wrappedValue = on
                        })) {
                        Image(systemName: model.state.outputs[pair.left].mute
                              ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 18)
                    }
                    .toggleStyle(GlowToggleStyle(tint: .red))
                    .help("Mute \(pair.title)")
                }
            }
        }
    }

    /// The meter of the output's source: outputs have no meters of their own.
    private func level(of output: Int) -> Double? {
        model.meters.values?.level(of: model.state.outputs[output].source, on: model.device)
    }
}

/// Two thin horizontal peak meters, −60...0 dBFS, coloured as the mixer's.
private struct StereoBar: View {
    let levels: [Double?]

    var body: some View {
        VStack(spacing: 2) {
            ForEach(levels.indices, id: \.self) { i in
                GeometryReader { geo in
                    let f = fraction(levels[i])
                    ZStack(alignment: .leading) {
                        Capsule().fill(.black.opacity(0.35))
                        LinearGradient(colors: [.green, .green, .yellow, .red], startPoint: .leading, endPoint: .trailing)
                            .mask(alignment: .leading) { Rectangle().frame(width: geo.size.width * f) }
                            .clipShape(Capsule())
                    }
                }
                .frame(height: 3)
            }
        }
        .opacity(levels.allSatisfy { $0 == nil } ? 0.3 : 1)
    }

    private func fraction(_ level: Double?) -> Double {
        guard let level else { return 0 }
        let dB = Meters.dBFS(level)
        return dB.isFinite ? min(max((dB + 60) / 60, 0), 1) : 0
    }
}

/// A level slider whose bottom step is off, as on the Routing page.
private struct LevelSlider: View {
    @Binding var dB: Double

    var body: some View {
        Slider(value: Binding(
            get: { dB < -60 ? -61 : dB },
            set: { dB = $0 < -60 ? ScarlettState.gainRange.lowerBound : $0.rounded() }), in: -61...0)
            .controlSize(.small)
    }
}
