import ReFocusKit
import SwiftUI

/// Every hardware output and every channel sent to the computer, with its source.
/// A grid rather than a Form so the rows shrink with the window.
struct RoutingView: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20 * zoom) {
                // Analog output pairs side by side (main outputs, then the second pair to its
                // right), falling back to one column when the window is narrow.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.columnWidth * zoom), spacing: 20 * zoom, alignment: .top)],
                          alignment: .leading, spacing: 20 * zoom) {
                    ForEach(model.device.outputPairs.filter(\.isAnalog), id: \.left) { pair in
                        OutputPairSection(pair: pair)
                    }
                }

                // Computer inputs beside the digital outputs (S/PDIF, then ADAT).
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20 * zoom) {
                        computerInputs.frame(minWidth: Self.columnWidth * zoom)
                        digitalOutputs.frame(minWidth: Self.columnWidth * zoom)
                    }
                    VStack(alignment: .leading, spacing: 20 * zoom) {
                        digitalOutputs
                        computerInputs
                    }
                }
            }
            .padding(16 * zoom)
            // Routing reaches the device only while it's connected.
            .disabled(!model.connected)
            .opacity(model.connected ? 1 : 0.45)
            .frame(maxWidth: 1100 * zoom, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Routing")
    }

    private static let columnWidth = 400.0

    private var digitalOutputs: some View {
        VStack(alignment: .leading, spacing: 20 * zoom) {
            ForEach(model.device.outputPairs.filter { !$0.isAnalog }, id: \.left) { pair in
                OutputPairSection(pair: pair)
            }
        }
    }

    private var computerInputs: some View {
        RoutingSection(title: "Computer Inputs") {
            ForEach(0..<model.device.captureCount, id: \.self) { i in
                GridRow {
                    Text("\(i + 1)").lineLimit(1).frame(width: nameWidth * zoom, alignment: .leading)
                    SourcePicker(title: "Computer input \(i + 1)", source: model.binding(\.capture[i]),
                                 choices: model.device.sources)
                        .labelsHidden()
                        .fixedSize()
                        .gridCellColumns(4)
                }
            }
        }
    }
}

private struct OutputPairSection: View {
    let pair: DeviceModel.OutputPair

    var body: some View {
        RoutingSection(title: pair.title) {
            OutputRow(index: pair.left, name: "L")
            OutputRow(index: pair.right, name: "R")
        }
    }
}

private let nameWidth = 40.0

private struct RoutingSection<Rows: View>: View {
    @Environment(\.zoom) private var zoom
    let title: String
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * zoom) {
            Text(title).zoomedFont(.headline)
            Grid(alignment: .leading, horizontalSpacing: 10 * zoom, verticalSpacing: 10 * zoom) {
                rows
            }
            .padding(12 * zoom)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10 * zoom, style: .continuous))
        }
    }
}

private struct OutputRow: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom
    let index: Int
    let name: String

    var body: some View {
        GridRow {
            Text(name).lineLimit(1).frame(width: nameWidth * zoom, alignment: .leading)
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
    @Environment(\.zoom) private var zoom
    @Binding var dB: Double
    @Binding var mute: Bool
    let name: String

    var body: some View {
        // Continuous slider (a stepped one draws a tick per dB); rounded in the binding.
        Slider(value: sliderValue, in: -61...0)
            .frame(minWidth: 60 * zoom)
            .gridColumnAlignment(.leading)
        Text(formatDB(dB) + " dB")
            .monospacedDigit()
            .foregroundStyle(dB <= ScarlettState.gainRange.lowerBound ? .secondary : .primary)
            .frame(width: 60 * zoom, alignment: .trailing)
        Toggle(isOn: $mute) {
            Image(systemName: mute ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .frame(width: 18 * zoom)
        }
        .toggleStyle(GlowToggleStyle(tint: .red))
        .help("Mute \(name)")
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { dB < -60 ? -61 : dB },
            set: { dB = $0 < -60 ? ScarlettState.gainRange.lowerBound : snapDB($0) })
    }
}
