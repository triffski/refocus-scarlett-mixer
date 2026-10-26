import ReFocusKit
import SwiftUI

/// Focusrite Control 2-style mixer with MixControl's features: one stereo mix at a time,
/// mono or linked-stereo channel strips, and the mix master strip on the right.
struct MixerView: View {
    @Environment(MixerModel.self) private var model
    @Binding var mix: Int
    @AppStorage("showOffChannels") private var showOffChannels = false

    var body: some View {
        VStack(spacing: 0) {
            RoutedToBar(mix: mix)
            Divider()
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(visibleStrips, id: \.self) { slot in
                            ChannelStripView(mix: mix, slot: slot, switchRows: switchRows)
                        }
                    }
                    .padding(12)
                }
                .scrollIndicators(.visible)
                Divider()
                MixStripView(mix: mix, switchRows: switchRows)
                    .padding(12)
            }
        }
    }

    /// Every strip reserves room for the most switch rows any visible strip needs, so the
    /// faders stay level.
    private var switchRows: Int {
        visibleStrips.map { SwitchLEDs.kinds(for: model.switchInputs(slot: $0), on: model.device).count }.max() ?? 0
    }

    /// First slot of every visible strip: one per linked pair, one per unlinked slot.
    private var visibleStrips: [Int] {
        (0..<ScarlettState.mixerInputCount).filter { slot in
            if slot % 2 == 1 && model.isLinked(slot: slot) { return false }
            let slots = model.isLinked(slot: slot) ? [slot, slot + 1] : [slot]
            return showOffChannels || slots.contains { model.state.mixer.inputs[$0] != .off }
        }
    }
}

/// Mix tab with a colour bar, as Focusrite Control 2 shows them; sits in the header row.
struct MixTab: View {
    let index: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let color = mixColor(index)
        Button(action: action) {
            HStack(spacing: 8) {
                Capsule().fill(color).frame(width: 3, height: 14)
                Text(ScarlettState.stereoMixName(index))
                    .font(.body)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minWidth: 64, maxWidth: 160)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? color.opacity(0.18) : Color.clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? color : Color.clear, lineWidth: 1.5)
            }
            .overlay(alignment: .top) {
                if !selected {
                    Rectangle().fill(color.opacity(0.7)).frame(height: 1.5).padding(.horizontal, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(selected ? .primary : .secondary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct RoutedToBar: View {
    @Environment(MixerModel.self) private var model
    let mix: Int
    @State private var editing = false

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("Routed to")
                Image(systemName: "arrow.right")
            }
            .foregroundStyle(.secondary)
            let routed = model.device.outputPairs.filter { model.isRouted(mix: mix, to: $0) }
            if routed.isEmpty {
                Text("Nothing").foregroundStyle(.tertiary)
            }
            ForEach(routed, id: \.left) { pair in
                Text(pair.title)
                    .font(.callout)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(mixColor(mix).opacity(0.2), in: Capsule())
                    .overlay(Capsule().strokeBorder(mixColor(mix).opacity(0.6)))
            }
            Button {
                editing = true
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("Edit routing")
            .popover(isPresented: $editing, arrowEdge: .bottom) {
                Form {
                    Section(ScarlettState.stereoMixName(mix)) {
                        ForEach(model.device.outputPairs, id: \.left) { pair in
                            Toggle(pair.title, isOn: Binding(
                                get: { model.isRouted(mix: mix, to: pair) },
                                set: { model.route(mix: mix, to: pair, $0) }))
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 260)
            }
            Spacer()
            Menu("Copy Mix To") {
                ForEach(0..<model.device.stereoMixCount, id: \.self) { k in
                    if k != mix {
                        Button(ScarlettState.stereoMixName(k)) { model.copyMix(from: mix, to: k) }
                    }
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .frame(height: 24)  // same height with or without routing chips
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct ChannelStripView: View {
    static let headerBackground = Color(white: 0.095)
    static let width = 104.0
    /// Pulls the fader up towards the pan control, closer than the strip's spacing.
    static let faderGap = -6.0

    @Environment(MixerModel.self) private var model
    let mix: Int
    let slot: Int
    let switchRows: Int

    var body: some View {
        let linked = model.isLinked(slot: slot)
        let source = model.state.mixer.inputs[slot]
        let title = linked ? Source.pairTitle(source, model.state.mixer.inputs[slot + 1]) : source.stripTitle
        let strip: WritableKeyPath<ScarlettState, ChannelStrip> = \.stereoMixes![mix].channels[slot]
        let audible = model.state.stereoMixes![mix].isAudible(slot: slot, linked: model.state.linkedPairs)
        VStack(spacing: 10) {
            StripHeader(tint: source.tint) {
                Menu {
                    Picker("Input", selection: inputBinding(linked: linked)) {
                        SourceMenuItems(choices: model.device.mixerInputSources)
                    }
                    .pickerStyle(.inline)
                } label: {
                    VStack(spacing: 0) {
                        Text(title.0)
                        Text(title.1)
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            }

            VStack(spacing: 6) {
                if switchRows > 0 {
                    SwitchLEDs(inputs: model.switchInputs(slot: slot))
                        .frame(height: SwitchLEDs.height(rows: switchRows), alignment: .top)
                }
                PanSlider(pan: model.binding(strip.appending(path: \.pan)))
                    .padding(.horizontal, 4)
                    .help(linked ? "Balance" : "Pan")
            }
            .padding(.bottom, Self.faderGap)

            HStack(spacing: 2) {
                VerticalFader(dB: model.binding(strip.appending(path: \.level)),
                              tint: audible ? source.tint : .gray)
                // Post-fader, so the meters show what each channel adds to the mix.
                SourceMeters(sources: linked ? [source, model.state.mixer.inputs[slot + 1]] : [source],
                             gains: (linked ? [slot, slot + 1] : [slot]).map {
                                 model.state.stereoMixes![mix].meterGain(slot: $0, linked: model.state.linkedPairs)
                             })
                    .padding(.vertical, VerticalFader.thumbHeight / 2)  // match the fader track's insets
            }
            .frame(maxHeight: .infinity)

            Text(formatDB(model.state.stereoMixes![mix].channels[slot].level))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                StripToggle(title: "M", isOn: model.binding(strip.appending(path: \.mute)),
                            tint: .red, help: "Mute")
                StripToggle(title: "S", isOn: model.binding(strip.appending(path: \.solo)),
                            tint: .solo, help: "Solo")
            }
            HStack(spacing: 4) {
                StripToggle(title: "PFL", isOn: Binding(
                    get: { model.listenSlot == slot },
                    set: { _ in model.toggleListen(slot: slot) }),
                            tint: .amber, help: "Pre-fade listen")
                    .disabled(model.listenPair == nil)
                Toggle(isOn: Binding(get: { linked }, set: { model.setLinked(slot / 2, $0) })) {
                    Image(systemName: "link").frame(maxWidth: .infinity)
                }
                .toggleStyle(GlowToggleStyle(tint: .amber))
                .help(linked ? "Unlink" : "Link with \(slot % 2 == 0 ? "next" : "previous") channel")
            }
        }
        .padding(8)
        .frame(width: Self.width)  // mono and stereo alike, so linking doesn't shift strips
        .background(.background.secondary)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .opacity(source == .off ? 0.5 : 1)
    }

    /// For a linked pair, choosing the first source also sets its stereo partner.
    private func inputBinding(linked: Bool) -> Binding<Source> {
        Binding(
            get: { model.state.mixer.inputs[slot] },
            set: { new in
                model.binding(\.mixer.inputs[slot]).wrappedValue = new
                if linked, let partner = new.stereoPartner,
                   model.device.mixerInputSources.contains(partner) {
                    model.binding(\.mixer.inputs[slot + 1]).wrappedValue = partner
                }
            })
    }
}

private struct MixStripView: View {
    @Environment(MixerModel.self) private var model
    let mix: Int
    let switchRows: Int

    var body: some View {
        VStack(spacing: 10) {
            StripHeader(tint: mixColor(mix)) {
                Text(ScarlettState.stereoMixName(mix)).font(.headline)
            }
            // Aligns the fader with the channel faders, below their switches and pan.
            VStack(spacing: 6) {
                if switchRows > 0 {
                    Color.clear.frame(height: SwitchLEDs.height(rows: switchRows))
                }
                Color.clear.frame(height: 14)
            }
            .padding(.bottom, ChannelStripView.faderGap)
            HStack(spacing: 2) {
                VerticalFader(dB: level, tint: model.state.stereoMixes![mix].mute ? .gray : mixColor(mix))
                let (l, r) = ScarlettState.buses(ofStereoMix: mix)
                SourceMeters(sources: [.mix(l), .mix(r)])
                    .padding(.vertical, VerticalFader.thumbHeight / 2)
            }
            .frame(maxHeight: .infinity)
            Text(formatDB(level.wrappedValue))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            StripToggle(title: "Mute", isOn: model.binding(\.stereoMixes![mix].mute),
                        tint: .red, help: "Mute mix")
            // An invisible copy of the channels' second button row keeps the faders level.
            HStack(spacing: 4) {
                StripToggle(title: "PFL", isOn: .constant(false), tint: .clear, help: "")
                Toggle(isOn: .constant(false)) { Image(systemName: "link").frame(maxWidth: .infinity) }
                    .toggleStyle(GlowToggleStyle(tint: .amber))
            }
            .hidden()
        }
        .padding(8)
        .frame(width: 110)
        .background(.background.secondary)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var level: Binding<Double> {
        Binding(
            get: { model.state.stereoMixes![mix].level ?? 0 },
            set: { model.binding(\.stereoMixes![mix].level).wrappedValue = $0 })
    }
}

/// Strip header: a darker band of fixed height running to the strip's edges, content centred
/// vertically, with the strip's colour line underneath. Shared by channel and mix strips so
/// their faders line up.
private struct StripHeader<Content: View>: View {
    let tint: Color
    @ViewBuilder var content: Content

    static var height: Double { 50 }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .padding(.horizontal, 8)
            .background(ChannelStripView.headerBackground)  // darker header, as in Control 2
            .padding(.horizontal, -8)
            .padding(.top, -8)
            .overlay(alignment: .bottom) {
                Rectangle().fill(tint).frame(height: 2)
                    .shadow(color: tint.opacity(0.9), radius: 3)
                    .shadow(color: tint.opacity(0.45), radius: 8)
            }
    }
}

/// The analog input switches (Inst, Pad, Hi Gain) of a strip's source, as clickable LEDs:
/// one per row on a mono strip, left and right either side of the name on a linked pair.
/// The switches belong to the hardware input, so they show the same on every mix.
struct SwitchLEDs: View {
    @Environment(MixerModel.self) private var model
    /// Analog input number for each side of the strip (nil: not an analog input).
    let inputs: [Int?]

    static let rowHeight = 14.0
    static let rowSpacing = 4.0

    static func height(rows: Int) -> Double {
        Double(rows) * rowHeight + Double(max(0, rows - 1)) * rowSpacing
    }

    /// The kinds of switch any of `inputs` has, in a fixed order.
    static func kinds(for inputs: [Int?], on device: DeviceModel) -> [Kind] {
        Kind.allCases.filter { kind in
            inputs.contains { n in n.map { index(of: kind, input: $0, on: device) != nil } ?? false }
        }
    }

    enum Kind: CaseIterable {
        case instrument, pad, highGain

        var title: String {
            switch self {
            case .instrument: "INST"
            case .pad: "PAD"
            case .highGain: "HI GAIN"
            }
        }

        /// As the hardware's front-panel LEDs.
        var color: Color {
            switch self {
            case .instrument: .green
            case .pad: .red
            case .highGain: .amber
            }
        }

        var help: String {
            switch self {
            case .instrument: "Instrument (Hi-Z)"
            case .pad: "Pad"
            case .highGain: "High gain"
            }
        }

        func matches(_ s: DeviceModel.Switch) -> Bool {
            switch (self, s) {
            case (.instrument, .instrument), (.pad, .pad), (.highGain, .highGain): true
            default: false
            }
        }
    }

    static func index(of kind: Kind, input: Int, on device: DeviceModel) -> Int? {
        device.switches.firstIndex { $0.input == input && kind.matches($0) }
    }

    var body: some View {
        VStack(spacing: Self.rowSpacing) {
            ForEach(Self.kinds(for: inputs, on: model.device), id: \.self) { kind in
                if inputs.count == 1 {
                    HStack(spacing: 5) {
                        led(kind, side: 0)
                        label(kind)
                    }
                } else {
                    HStack(spacing: 5) {
                        led(kind, side: 0)
                        label(kind).frame(minWidth: 44)
                        led(kind, side: 1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func label(_ kind: Kind) -> some View {
        Text(kind.title)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    @ViewBuilder
    private func led(_ kind: Kind, side: Int) -> some View {
        if let n = inputs[side], let i = Self.index(of: kind, input: n, on: model.device) {
            LED(isOn: model.binding(\.switches[i]), color: kind.color)
                .help("Analogue \(n): \(kind.help)")
        } else {
            Color.clear.frame(width: LED.size, height: LED.size)
        }
    }
}

/// A small round lamp that toggles on click and glows when lit.
private struct LED: View {
    @Binding var isOn: Bool
    let color: Color
    static let size = 9.0

    var body: some View {
        Button { isOn.toggle() } label: {
            Circle()
                .fill(isOn ? color : color.opacity(0.18))
                .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 0.5))
                .shadow(color: color.opacity(isOn ? 0.9 : 0), radius: 2.5)
                .shadow(color: color.opacity(isOn ? 0.45 : 0), radius: 6)
                .frame(width: Self.size, height: Self.size)
                .padding(3)  // a bigger target than the lamp
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-3)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
