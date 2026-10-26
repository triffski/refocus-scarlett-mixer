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
                                .font(.caption.weight(.semibold))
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
                    Picker("Sample rate", selection: Binding(
                        get: { model.currentSampleRate ?? Double(model.status?.sampleRate ?? 48000) },
                        set: { model.setSampleRate($0) })) {
                        ForEach(model.sampleRates, id: \.self) { rate in
                            Text(rate.truncatingRemainder(dividingBy: 1000) == 0
                                 ? "\(Int(rate / 1000)) kHz" : String(format: "%.1f kHz", rate / 1000))
                                .tag(rate)
                        }
                    }
                } else if let status = model.status {
                    LabeledContent("Sample rate", value: "\(status.sampleRate / 1000) kHz")
                }
                Picker("Sync source", selection: model.binding(\.clock)) {
                    Text("Internal").tag(ScarlettState.ClockSource.internal)
                    Text("S/PDIF").tag(ScarlettState.ClockSource.spdif)
                    if model.device.adatCount > 0 {
                        Text("ADAT").tag(ScarlettState.ClockSource.adat)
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
}
