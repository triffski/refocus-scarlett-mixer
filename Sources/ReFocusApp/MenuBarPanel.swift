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
            Divider()
            MonitorButtons(large: true)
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
            // As the window's device badge: the rate beside the clock dot.
            if model.connected, let status = model.status {
                Text(formatRate(status.sampleRate)).font(.caption).foregroundStyle(.secondary)
            }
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
            MonitorOutputButtons(large: true, showsLinks: true)
            let knob = model.knobDrivesMonitor ? model.meters.knob : nil
            LevelSlider(dB: knob.map { .constant($0.level) } ?? model.binding(\.monitor.level))
                .tint(LevelDial.levelColor(dB: knob?.level ?? model.state.monitor.level))
                .disabled(model.knobDrivesMonitor || !model.monitorHasOutputs)
                .animation(.easeInOut(duration: GlowToggleStyle.fade), value: model.monitorHasOutputs)
        }
    }

    private var outputs: some View {
        VStack(alignment: .leading, spacing: 16) {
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
        // Always the level that applies: with the whole pair on the monitor, the monitor's
        // level (the same control as above); otherwise the pair's own.
        let monitored = [pair.left, pair.right].allSatisfy(model.state.monitor.outputs.contains)
        let knob = model.knobDrivesMonitor ? model.meters.knob : nil
        let level: Binding<Double> = monitored
            ? knob.map { .constant($0.level) } ?? model.binding(\.monitor.level)
            : Binding(
                get: { model.state.outputs[pair.left].volume },
                set: { v in
                    model.binding(\.outputs[pair.left].volume).wrappedValue = v
                    model.binding(\.outputs[pair.right].volume).wrappedValue = v
                })
        // Always the pair's own mute, which adds to the monitor's: muting one pair leaves the
        // others alone.
        let mute = Binding(
            get: { model.state.outputs[pair.left].mute },
            set: { on in
                model.binding(\.outputs[pair.left].mute).wrappedValue = on
                model.binding(\.outputs[pair.right].mute).wrappedValue = on
            })
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(pair.title).font(.callout)
                Spacer()
                Text((monitored ? "Monitor  " : "") + formatDB(level.wrappedValue) + " dB")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            StereoBar(levels: [pair.left, pair.right].map { self.level(of: $0) })
            HStack(spacing: 8) {
                LevelSlider(dB: level)
                    .tint(monitored ? LevelDial.levelColor(dB: level.wrappedValue) : nil)
                    .disabled(monitored && model.knobDrivesMonitor)
                Toggle(isOn: mute) {
                    Image(systemName: mute.wrappedValue ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 18)
                }
                .toggleStyle(GlowToggleStyle(tint: .red))
                .help("Mute \(pair.title)")
            }
            .padding(.top, 4)
        }
    }

    /// What leaves the output: its source's meter (outputs have no meters of their own)
    /// with the output's level, dim and mutes applied.
    private func level(of output: Int) -> Double? {
        var state = model.state
        // With the hardware knob driving the monitor, its readings stand in for the controls.
        if model.knobDrivesMonitor, let knob = model.meters.knob {
            state.monitor.level = knob.level
            state.monitor.mute = knob.mute
            state.monitor.dim = knob.dim
        }
        let gain = state.outputGain(output)
        return model.meters.values?.level(of: state.outputs[output].source, on: model.device)
            .map { gain.isFinite ? $0 * pow(10, gain / 20) : 0 }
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
                        LinearGradient(gradient: MeterZones.gradient(position: { ($0 + 60) / 60 }), startPoint: .leading, endPoint: .trailing)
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
            set: { dB = $0 < -60 ? ScarlettState.gainRange.lowerBound : snapDB($0) }), in: -61...0)
            .controlSize(.small)
    }
}
