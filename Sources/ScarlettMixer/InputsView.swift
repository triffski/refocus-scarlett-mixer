import ScarlettKit
import SwiftUI

/// Input strips, laid out like Focusrite Control 2's Inputs page, with the model's
/// switches (MixControl's Line/Inst, Pad and Hi/Lo Gain).
struct InputsView: View {
    @Environment(MixerModel.self) private var model

    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(inputs, id: \.self) { source in
                    InputStrip(source: source, switches: switches(for: source))
                }
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .navigationTitle("Inputs")
    }

    private var inputs: [Source] {
        let d = model.device
        return (0..<d.analogCount).map { .analog($0 + 1) } + (0..<d.spdifCount).map { .spdif($0 + 1) }
            + (0..<d.adatCount).map { .adat($0 + 1) }
    }

    private func switches(for source: Source) -> [Int] {
        guard case .analog(let n) = source else { return [] }
        return model.device.switches.indices.filter { model.device.switches[$0].input == n }
    }
}

private struct InputStrip: View {
    @Environment(MixerModel.self) private var model
    let source: Source
    let switches: [Int]

    var body: some View {
        VStack(spacing: 6) {
            Text(source.displayName)
                .font(.headline)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(source.tint).frame(height: 2)
                }
            Spacer(minLength: 24)
            ForEach(switches, id: \.self) { i in
                StripToggle(title: title(model.device.switches[i]), isOn: model.binding(\.switches[i]),
                            tint: .green, help: title(model.device.switches[i]))
            }
        }
        .padding(10)
        .frame(width: 104, height: 200)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func title(_ s: DeviceModel.Switch) -> String {
        switch s {
        case .instrument: "Inst"
        case .pad: "Pad"
        case .highGain: "Hi Gain"
        }
    }
}
