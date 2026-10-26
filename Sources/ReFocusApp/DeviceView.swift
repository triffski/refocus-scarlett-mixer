import ReFocusKit
import SwiftUI

struct DeviceView: View {
    @Environment(MixerModel.self) private var model
    @State private var confirmSave = false
    @State private var confirmReset = false

    var body: some View {
        Form {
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
            let inputs = Array(Set(model.device.switches.map(\.input))).sorted()
            if !inputs.isEmpty {
                Section("Input Switches") {
                    ForEach(inputs, id: \.self) { n in
                        LabeledContent("Analogue \(n)") {
                            HStack(spacing: 16) {
                                ForEach(SwitchLEDs.Kind.allCases, id: \.self) { kind in
                                    if let i = SwitchLEDs.index(of: kind, input: n, on: model.device) {
                                        Toggle(kind.help, isOn: model.binding(\.switches[i]))
                                            .toggleStyle(.checkbox)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Section("Setup") {
                Button("Save to Hardware…") { confirmSave = true }
                    .disabled(!model.connected)
                Button("Reset to Default Setup…", role: .destructive) { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Device")
        .confirmationDialog("Save the current setup to the \(model.device.name)?", isPresented: $confirmSave) {
            Button("Save to Hardware") { Task { await model.saveToHardware() } }
        }
        .confirmationDialog("Reset to the default setup?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetToDefault() }
        }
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
