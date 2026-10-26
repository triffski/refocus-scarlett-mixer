import ScarlettKit
import SwiftUI

/// Every hardware output and every channel sent to the computer, with its source.
/// A grid rather than a Form so the rows shrink with the window.
struct RoutingView: View {
    @Environment(MixerModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(model.device.outputPairs, id: \.left) { pair in
                    RoutingSection(title: pair.title) {
                        OutputRow(index: pair.left, name: "L")
                        OutputRow(index: pair.right, name: "R")
                    }
                }

                RoutingSection(title: "Computer Inputs") {
                    ForEach(0..<model.device.captureCount, id: \.self) { i in
                        GridRow {
                            Text("\(i + 1)").frame(width: nameWidth, alignment: .leading)
                            SourcePicker(title: "Computer input \(i + 1)", source: model.binding(\.capture[i]),
                                         choices: model.device.sources)
                                .labelsHidden()
                                .fixedSize()
                                .gridCellColumns(4)
                        }
                    }
                }

                RoutingSection(title: "All Outputs") {
                    GridRow {
                        Text("Master").frame(width: nameWidth, alignment: .leading)
                        Color.clear.frame(width: 1, height: 1)
                        LevelRow(dB: model.binding(\.masterVolume), mute: model.binding(\.masterMute),
                                 name: "all outputs")
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Routing")
    }
}

private let nameWidth = 40.0

private struct RoutingSection<Rows: View>: View {
    let title: String
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 10) {
                rows
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }
}

private struct OutputRow: View {
    @Environment(MixerModel.self) private var model
    let index: Int
    let name: String

    var body: some View {
        GridRow {
            Text(name).frame(width: nameWidth, alignment: .leading)
            SourcePicker(title: model.device.outputName(index), source: model.binding(\.outputs[index].source),
                         choices: model.device.sources)
                .labelsHidden()
                .fixedSize()
            if model.state.monitor.outputs.contains(index) {
                Label("Monitor", systemImage: "dial.medium")
                    .foregroundStyle(.secondary)
                    .gridCellColumns(3)
            } else {
                LevelRow(dB: model.binding(\.outputs[index].volume), mute: model.binding(\.outputs[index].mute),
                         name: model.device.outputName(index))
            }
        }
    }
}

/// Slider, dB readout and mute button; spans three grid columns.
private struct LevelRow: View {
    @Binding var dB: Double
    @Binding var mute: Bool
    let name: String

    var body: some View {
        // Continuous slider (a stepped one draws a tick per dB); rounded in the binding.
        Slider(value: sliderValue, in: -61...0)
            .frame(minWidth: 60)
            .gridColumnAlignment(.leading)
        Text(formatDB(dB) + " dB")
            .monospacedDigit()
            .foregroundStyle(dB <= ScarlettState.gainRange.lowerBound ? .secondary : .primary)
            .frame(width: 60, alignment: .trailing)
        Toggle(isOn: $mute) {
            Image(systemName: mute ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 18)
        }
        .toggleStyle(.button)
        .tint(.orange)
        .help("Mute \(name)")
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { dB < -60 ? -61 : dB },
            set: { dB = $0 < -60 ? ScarlettState.gainRange.lowerBound : $0.rounded() })
    }
}
