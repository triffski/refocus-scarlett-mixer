import ReFocusKit
import SwiftUI

struct DeviceView: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.sceneCommands) private var commands
    @Environment(\.zoom) private var zoom

    var body: some View {
        // The shortcuts in a second column when there's room, else below the settings.
        GeometryReader { geo in
            if geo.size.width >= Self.twoColumnWidth * zoom {
                HStack(alignment: .top, spacing: 0) {
                    Form { settings }
                        .formStyle(.grouped)
                    Form { shortcuts }
                        .formStyle(.grouped)
                        .frame(width: 320 * zoom)
                }
            } else {
                Form {
                    settings
                    shortcuts
                }
                .formStyle(.grouped)
            }
        }
        .navigationTitle("Device")
    }

    /// Narrower than this, the shortcuts go below the settings.
    private static let twoColumnWidth = 680.0

    private var shortcuts: some View {
        Section("Shortcuts") {
            ForEach(Self.shortcutList, id: \.0) { action, keys in
                LabeledContent(action) { Text(keys).foregroundStyle(.secondary) }
            }
        }
    }

    private static let shortcutList = [
        ("Mixer", "⌘1"), ("Routing", "⌘2"), ("Device", "⌘3"),
        ("Open Preset", "⌘O"), ("Save Preset", "⌘S"),
        ("Save to Hardware", "⇧⌘S"), ("Reset to Default Setup", "⌘D"),
        ("Zoom In", "⌘+"), ("Zoom Out", "⌘−"), ("Actual Size", "⌘0"), ("Settings", "⌘,"),
        ("0 dB Reset", "Double-click fader/knob"), ("Centre Reset", "Double-click pan"),
        ("Mute/Solo Exclusive", "⌘-click M/S"), ("Clear Clipping", "Click LED"),
    ]

    @ViewBuilder
    private var settings: some View {
        Section("Status") {
            LabeledContent("Device") {
                HStack(spacing: 6) {
                    Text(model.connected ? model.device.name : "Not connected")
                    if model.connected && !model.device.tested {
                        Text("Untested")
                            .zoomedFont(.caption, weight: .semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(.orange.opacity(0.25), in: Capsule())
                    }
                }
            }
            if let firmware = model.info?.firmware {
                LabeledContent("Firmware", value: firmware)
            }
            if let serial = model.info?.serial {
                LabeledContent("Serial", value: serial)
                    .textSelection(.enabled)
            }
            if let status = model.status {
                LabeledContent("Sync") {
                    Label(status.locked ? "Locked" : "Not locked",
                          systemImage: status.locked ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(status.locked ? .green : .orange)
                }
            }
            if let error = model.lastError {
                LabeledContent("Error", value: error)
                    .foregroundStyle(.red)
            }
        }

        Section("Clock") {
            if !model.sampleRates.isEmpty {
                let rate = model.currentSampleRate ?? Double(model.status?.sampleRate ?? 48000)
                LabeledContent("Sample rate") {
                    MenuPicker(title: "Sample rate", selection: Binding(
                        get: { rate },
                        set: { model.setSampleRate($0) }), label: Self.format(rate)) {
                        ForEach(model.sampleRates, id: \.self) { rate in
                            Text(Self.format(rate)).tag(rate)
                        }
                    }
                }
            } else if let status = model.status {
                LabeledContent("Sample rate", value: "\(status.sampleRate / 1000) kHz")
            }
            LabeledContent("Sync source") {
                MenuPicker(title: "Sync source", selection: model.binding(\.clock),
                           label: Self.name(model.state.clock)) {
                    Text(Self.name(.internal)).tag(ScarlettState.ClockSource.internal)
                    Text(Self.name(.spdif)).tag(ScarlettState.ClockSource.spdif)
                    if model.device.adatCount > 0 {
                        Text(Self.name(.adat)).tag(ScarlettState.ClockSource.adat)
                    }
                }
            }
        }

        // Also on the mixer strips; here for inputs that aren't on any strip.
        let inputs = InputSwitch.inputs(on: model.device)
        if !inputs.isEmpty {
            Section("Input Switches") {
                // Two columns: Instrument, then Pad or High gain (no input has both), so the
                // checkboxes line up down the list.
                let columns = Self.switchColumns.filter { kinds in
                    inputs.contains { n in kinds.contains { InputSwitch.index(of: $0, input: n, on: model.device) != nil } }
                }
                ForEach(inputs, id: \.self) { n in
                    LabeledContent("Analogue \(n)") {
                        HStack(spacing: 16) {
                            ForEach(columns, id: \.self) { kinds in
                                Group {
                                    if let kind = kinds.first(where: { InputSwitch.index(of: $0, input: n, on: model.device) != nil }),
                                       let i = InputSwitch.index(of: kind, input: n, on: model.device) {
                                        Toggle(kind.help, isOn: model.binding(\.switches[i]))
                                            .toggleStyle(.checkbox)
                                    } else {
                                        Color.clear.frame(height: 1)
                                    }
                                }
                                .frame(width: Self.switchColumnWidth(kinds), alignment: .leading)
                            }
                        }
                    }
                }
            }
        }

        Section("Setup") {
            Button("Save to Hardware…") { commands?.saveToHardware() }
                .disabled(!model.connected)
            Button("Reset to Default Setup…", role: .destructive) { commands?.resetToDefault() }
        }
    }

    private static let switchColumns: [[InputSwitch.Kind]] = [[.instrument], [.pad, .highGain]]

    /// Wide enough for the widest checkbox and label in the column, in the body font.
    private static func switchColumnWidth(_ kinds: [InputSwitch.Kind]) -> Double {
        let font = NSFont.preferredFont(forTextStyle: .body)
        let label = kinds.map { ($0.help as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        return (label + 24).rounded(.up)
    }

    private static func format(_ rate: Double) -> String {
        rate.truncatingRemainder(dividingBy: 1000) == 0
            ? "\(Int(rate / 1000)) kHz" : String(format: "%.1f kHz", rate / 1000)
    }

    private static func name(_ clock: ScarlettState.ClockSource) -> String {
        switch clock {
        case .internal: "Internal"
        case .spdif: "S/PDIF"
        case .adat: "ADAT"
        }
    }
}
