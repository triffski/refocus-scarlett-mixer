import ReFocusKit
import SwiftUI

/// Focusrite Control 2-style mixer with MixControl's features: one stereo mix at a time,
/// mono or linked-stereo channel strips, and the mix master strip on the right.
struct MixerView: View {
    @Environment(MixerModel.self) private var model
    @Binding var mix: Int
    @AppStorage("showOffChannels") private var showOffChannels = false
    @Environment(\.zoom) private var zoom

    var body: some View {
        VStack(spacing: 0) {
            RoutedToBar(mix: mix)
            Divider()
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 6 * zoom) {
                        ForEach(visibleStrips, id: \.self) { slot in
                            ChannelStripView(mix: mix, slot: slot, switchRows: switchRows)
                                // Linking slides a strip's partner in under it, from the left;
                                // unlinking slides it back out. Left strips sit on top.
                                .transition(.offset(x: -(ChannelStripView.width + 6) * zoom))
                                .zIndex(-Double(slot))
                        }
                    }
                    .padding(12 * zoom)
                }
                .scrollIndicators(.visible)
                Divider()
                MixStripView(mix: mix, switchRows: switchRows)
                    .padding(12 * zoom)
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
    @Environment(\.zoom) private var zoom
    let index: Int
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let color = mixColor(index)
        Button(action: action) {
            HStack(spacing: 8 * zoom) {
                Capsule().fill(color).frame(width: 3 * zoom, height: 14 * zoom)
                Text(title)
                    .zoomedFont(.body)
                    .lineLimit(1)
                    .fixedSize()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10 * zoom)
            .padding(.vertical, 5 * zoom)
            .frame(minWidth: 64 * zoom, maxWidth: 160 * zoom)
            .background {
                RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous)
                    .fill(selected ? color.opacity(0.18) : Color.clear)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous)
                    .strokeBorder(selected ? color : Color.clear, lineWidth: 1.5 * zoom)
            }
            .overlay(alignment: .top) {
                if !selected {
                    Rectangle().fill(color.opacity(0.7)).frame(height: 1.5 * zoom).padding(.horizontal, 2 * zoom)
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
    @Environment(\.zoom) private var zoom

    var body: some View {
        HStack(spacing: 8 * zoom) {
            HStack(spacing: 6 * zoom) {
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
                    .zoomedFont(.callout)
                    .padding(.horizontal, 10 * zoom)
                    .padding(.vertical, 3 * zoom)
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
                    Section(model.state.mixName(mix)) {
                        ForEach(model.device.outputPairs, id: \.left) { pair in
                            Toggle(pair.title, isOn: Binding(
                                get: { model.isRouted(mix: mix, to: pair) },
                                set: { model.route(mix: mix, to: pair, $0) }))
                        }
                    }
                }
                .formStyle(.grouped)
                .frame(width: 260 * zoom)
            }
            Spacer()
        }
        .frame(height: 24 * zoom)  // same height with or without routing chips
        .padding(.horizontal, 16 * zoom)
        .padding(.vertical, 8 * zoom)
    }
}

private struct ChannelStripView: View {
    static let headerBackground = Color(white: 0.095)
    static let width = 104.0
    /// Pulls the fader up towards the pan control, closer than the strip's spacing.
    static let faderGap = -6.0
    static let chevronWidth = 12.0
    /// Between the M/S/PFL/Link buttons, across and down alike.
    static let buttonSpacing = 4.0

    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom
    let mix: Int
    let slot: Int
    let switchRows: Int
    @State private var editingName = false

    var body: some View {
        let linked = model.isLinked(slot: slot)
        let source = model.state.mixer.inputs[slot]
        let title = linked ? Source.pairTitle(source, model.state.mixer.inputs[slot + 1], in: model.state)
            : source.stripTitle(in: model.state)
        let sourceTitle = "\(title.0) \(title.1)".trimmingCharacters(in: .whitespaces)
        let strip: WritableKeyPath<ScarlettState, ChannelStrip> = \.stereoMixes![mix].channels[slot]
        let audible = model.state.stereoMixes![mix].isAudible(slot: slot, linked: model.state.linkedPairs)
        VStack(spacing: 10 * zoom) {
            StripHeader(tint: source.tint) {
                HStack(spacing: 0) {
                    // Balances the chevron, so the name stays centred on the strip.
                    Color.clear.frame(width: Self.chevronWidth * zoom)
                    // One line ("Playback 11–12").
                    InlineName(name: model.state.channelNames[slot], placeholder: sourceTitle,
                               style: .subheadline, size: 10.5, editing: $editingName) {
                        model.rename(slot: slot, to: $0)
                    }
                    .help(model.state.channelNames[slot] == nil ? "" : sourceTitle)
                    Menu {
                        Button("Rename…") { editingName = true }
                        Divider()
                        Picker("Input", selection: inputBinding(linked: linked)) {
                            SourceMenuItems(choices: model.device.mixerInputSources)
                        }
                        .pickerStyle(.inline)
                    } label: {
                        Image(systemName: "chevron.down")
                            .zoomedFont(size: 9, weight: .bold)
                            .foregroundStyle(.secondary)
                            .frame(width: Self.chevronWidth * zoom, height: 24 * zoom)
                            .contentShape(Rectangle())
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Input")
                }
            }

            VStack(spacing: 6 * zoom) {
                if switchRows > 0 {
                    SwitchLEDs(inputs: model.switchInputs(slot: slot))
                        .frame(height: SwitchLEDs.height(rows: switchRows) * zoom, alignment: .top)
                }
                PanSlider(pan: model.binding(strip.appending(path: \.pan)))
                    .padding(.horizontal, 4 * zoom)
                    .help(linked ? "Balance" : "Pan")
            }
            .padding(.bottom, Self.faderGap * zoom)

            HStack(spacing: 2 * zoom) {
                VerticalFader(dB: model.binding(strip.appending(path: \.level)),
                              tint: audible ? source.tint : .gray)
                // Post-fader, so the meters show what each channel adds to the mix.
                SourceMeters(sources: linked ? [source, model.state.mixer.inputs[slot + 1]] : [source],
                             gains: (linked ? [slot, slot + 1] : [slot]).map {
                                 model.state.stereoMixes![mix].meterGain(slot: $0, linked: model.state.linkedPairs)
                             })
                    .padding(.vertical, VerticalFader.thumbHeight * zoom / 2)  // match the fader track's insets
            }
            .frame(maxHeight: .infinity)

            Text(formatDB(model.state.stereoMixes![mix].channels[slot].level))
                .zoomedFont(.caption, monospacedDigit: true)
                .foregroundStyle(.secondary)

            VStack(spacing: Self.buttonSpacing * zoom) {
                HStack(spacing: Self.buttonSpacing * zoom) {
                    StripToggle(title: "M", isOn: model.binding(strip.appending(path: \.mute)),
                                tint: .red, help: "Mute")
                    StripToggle(title: "S", isOn: model.binding(strip.appending(path: \.solo)),
                                tint: .solo, help: "Solo")
                }
                HStack(spacing: Self.buttonSpacing * zoom) {
                    StripToggle(title: "PFL", isOn: Binding(
                        get: { model.listenSlot == slot },
                        set: { _ in model.toggleListen(slot: slot) }),
                                tint: .amber, help: "Pre-fade listen")
                        .disabled(model.listenPair == nil)
                    Toggle(isOn: Binding(get: { linked }, set: { on in
                        withAnimation(.smooth(duration: 0.3)) { model.setLinked(slot / 2, on) }
                    })) {
                        Image(systemName: "link").zoomedFont(size: 11, weight: .semibold).frame(maxWidth: .infinity)
                    }
                    .toggleStyle(GlowToggleStyle(tint: .amber))
                    .help(linked ? "Unlink" : "Link with \(slot % 2 == 0 ? "next" : "previous") channel")
                }
            }
        }
        .padding(8 * zoom)
        .frame(width: Self.width * zoom)  // mono and stereo alike, so linking doesn't shift strips
        .background(.background.secondary)
        .clipShape(RoundedRectangle(cornerRadius: 10 * zoom, style: .continuous))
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
    @Environment(\.zoom) private var zoom
    let mix: Int
    let switchRows: Int
    @State private var editingName = false

    var body: some View {
        let defaultName = ScarlettState.stereoMixName(mix)
        VStack(spacing: 10 * zoom) {
            StripHeader(tint: mixColor(mix)) {
                InlineName(name: model.state.mixNames.indices.contains(mix) ? model.state.mixNames[mix] : nil,
                           placeholder: defaultName, style: .headline, editing: $editingName) {
                    model.renameMix(mix, to: $0)
                }
                .help(model.state.mixName(mix) == defaultName ? "" : defaultName)
            }
            // Aligns the fader with the channel faders, below their switches and pan.
            VStack(spacing: 6 * zoom) {
                if switchRows > 0 {
                    Color.clear.frame(height: SwitchLEDs.height(rows: switchRows) * zoom)
                }
                Color.clear.frame(height: PanSlider.height * zoom)
            }
            .padding(.bottom, ChannelStripView.faderGap * zoom)
            HStack(spacing: 2 * zoom) {
                VerticalFader(dB: level, tint: model.state.stereoMixes![mix].mute ? .gray : mixColor(mix))
                let (l, r) = ScarlettState.buses(ofStereoMix: mix)
                SourceMeters(sources: [.mix(l), .mix(r)])
                    .padding(.vertical, VerticalFader.thumbHeight * zoom / 2)
            }
            .frame(maxHeight: .infinity)
            Text(formatDB(level.wrappedValue))
                .zoomedFont(.caption, monospacedDigit: true)
                .foregroundStyle(.secondary)
            VStack(spacing: ChannelStripView.buttonSpacing * zoom) {
                StripToggle(title: "Mute", isOn: model.binding(\.stereoMixes![mix].mute),
                            tint: .red, help: "Mute mix")
                // An invisible copy of the channels' second button row keeps the faders level.
                HStack(spacing: ChannelStripView.buttonSpacing * zoom) {
                    StripToggle(title: "PFL", isOn: .constant(false), tint: .clear, help: "")
                    Toggle(isOn: .constant(false)) { Image(systemName: "link").zoomedFont(size: 11, weight: .semibold).frame(maxWidth: .infinity) }
                        .toggleStyle(GlowToggleStyle(tint: .amber))
                }
                .hidden()
            }
        }
        .padding(8 * zoom)
        .frame(width: 110 * zoom)
        .background(.background.secondary)
        .clipShape(RoundedRectangle(cornerRadius: 10 * zoom, style: .continuous))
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
    @Environment(\.zoom) private var zoom
    let tint: Color
    @ViewBuilder var content: Content

    static var height: Double { 36 }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: Self.height * zoom)
            .padding(.horizontal, 8 * zoom)
            .background(ChannelStripView.headerBackground)  // darker header, as in Control 2
            .padding(.horizontal, -8 * zoom)
            .padding(.top, -8 * zoom)
            .overlay(alignment: .bottom) {
                Rectangle().fill(tint).frame(height: 2 * zoom)
                    .shadow(color: tint.opacity(0.9), radius: 3 * zoom)
                    .shadow(color: tint.opacity(0.45), radius: 8 * zoom)
            }
    }
}

/// The analog input switches (Inst, Pad, Hi Gain) of a strip's source, as clickable LEDs:
/// one per row on a mono strip, left and right either side of the name on a linked pair.
/// The switches belong to the hardware input, so they show the same on every mix.
struct SwitchLEDs: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom
    /// Analog input number for each side of the strip (nil: not an analog input).
    let inputs: [Int?]

    static let rowHeight = 14.0
    static let rowSpacing = 4.0

    /// At 100%; scale by the zoom.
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
        VStack(spacing: Self.rowSpacing * zoom) {
            ForEach(Self.kinds(for: inputs, on: model.device), id: \.self) { kind in
                if inputs.count == 1 {
                    HStack(spacing: 5 * zoom) {
                        led(kind, side: 0)
                        label(kind)
                    }
                } else {
                    HStack(spacing: 5 * zoom) {
                        led(kind, side: 0)
                        label(kind).frame(minWidth: 44 * zoom)
                        led(kind, side: 1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func label(_ kind: Kind) -> some View {
        Text(kind.title)
            .zoomedFont(size: 9, weight: .semibold)
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    @ViewBuilder
    private func led(_ kind: Kind, side: Int) -> some View {
        if let n = inputs[side], let i = Self.index(of: kind, input: n, on: model.device) {
            LED(isOn: model.binding(\.switches[i]), color: kind.color)
                .help("Analogue \(n): \(kind.help)")
        } else {
            Color.clear.frame(width: LED.size * zoom, height: LED.size * zoom)
        }
    }
}

/// A small round lamp that toggles on click and glows when lit.
private struct LED: View {
    @Environment(\.zoom) private var zoom
    @Binding var isOn: Bool
    let color: Color
    static let size = 9.0

    var body: some View {
        Button { isOn.toggle() } label: {
            Circle()
                .fill(isOn ? color : color.opacity(0.18))
                .overlay(Circle().strokeBorder(.black.opacity(0.4), lineWidth: 0.5 * zoom))
                .shadow(color: color.opacity(isOn ? 0.9 : 0), radius: 2.5 * zoom)
                .shadow(color: color.opacity(isOn ? 0.45 : 0), radius: 6 * zoom)
                .frame(width: Self.size * zoom, height: Self.size * zoom)
                .padding(3 * zoom)  // a bigger target than the lamp
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-3 * zoom)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A name that is edited where it is shown: click it (the pointer is a text cursor over it)
/// and type; Return or clicking away saves, Esc cancels. Empty goes back to the placeholder.
struct InlineName: View {
    @Environment(\.zoom) private var zoom
    /// The user's name, or nil to show the placeholder.
    let name: String?
    let placeholder: String
    let style: Font.TextStyle
    /// Overrides the style's size (at 100%).
    var size: Double? = nil
    @Binding var editing: Bool
    let commit: (String) -> Void

    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if editing {
                TextField(placeholder, text: $draft)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.center)
                    .focused($focused)
                    .onSubmit(finish)
                    .onExitCommand { editing = false }
                    .onAppear {
                        draft = name ?? ""
                        // On the next pass: the field isn't in the window yet, so focusing
                        // it now is ignored and a second click was needed.
                        DispatchQueue.main.async { focused = true }
                    }
                    .onChange(of: focused) { _, now in if !now { finish() } }
            } else {
                // One line, shrunk to fit.
                Text(name ?? placeholder)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = true }
            }
        }
        .modifier(NameFont(style: style, size: size))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in inside ? NSCursor.iBeam.push() : NSCursor.pop() }
    }

    private func finish() {
        guard editing else { return }
        commit(draft)
        editing = false
    }
}

private struct NameFont: ViewModifier {
    let style: Font.TextStyle
    let size: Double?

    func body(content: Content) -> some View {
        if let size {
            content.zoomedFont(size: size, weight: style.defaultWeight)
        } else {
            content.zoomedFont(style)
        }
    }
}
