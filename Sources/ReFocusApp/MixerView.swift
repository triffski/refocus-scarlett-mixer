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
                    HStack(spacing: ChannelStripView.gap * zoom) {
                        ForEach(visibleStrips, id: \.self) { slot in
                            ChannelStripView(mix: mix, slot: slot, switchRow: switchRow,
                                             pairing: pairing(slot))
                                // Linking slides a strip's partner in under it, from the left;
                                // unlinking slides it back out. Left strips sit on top.
                                .transition(.offset(x: -(ChannelStripView.width + ChannelStripView.gap) * zoom))
                                .zIndex(-Double(slot))
                        }
                    }
                    .padding(12 * zoom)
                }
                .scrollIndicators(.visible)
                Divider()
                MixStripView(mix: mix, switchRow: switchRow)
                    .padding(12 * zoom)
            }
        }
    }

    /// Every strip keeps a line for input switches when any visible strip has some, so the
    /// faders stay level.
    private var switchRow: Bool {
        visibleStrips.contains { !StripSwitches.kinds(for: model.switchInputs(slot: $0), on: model.device).isEmpty }
    }

    /// Whether a strip sits beside its unlinked partner, with the link button in the gap
    /// between them.
    private func pairing(_ slot: Int) -> ChannelStripView.Pairing {
        guard !model.isLinked(slot: slot) else { return .alone }
        let strips = visibleStrips
        if slot % 2 == 0 { return strips.contains(slot + 1) ? .left : .alone }
        return strips.contains(slot - 1) ? .right : .alone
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
                    // Hangs off the arrow, which doesn't move as routing chips come and go.
                    .popover(isPresented: $editing, arrowEdge: .bottom) { editor }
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
            Spacer()
        }
        .frame(height: 24 * zoom)  // same height with or without routing chips
        .padding(.horizontal, 16 * zoom)
        .padding(.vertical, 8 * zoom)
        // Routing reaches the device only while it's connected.
        .disabled(!model.connected)
        .opacity(model.connected ? 1 : 0.45)
    }

    private var editor: some View {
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
}

private struct ChannelStripView: View {
    static let headerBackground = Color(white: 0.095)
    static let width = 104.0
    /// Room above and below the pan control, beyond the strip's spacing.
    static let panSpace = 6.0
    /// Pulls the fader up towards the pan control (a third of the gap that was there).
    static let faderLift = 10.0
    /// Pulls the dB readout up under the fader, and the extra room below it.
    static let readoutLift = 8.0
    static let readoutBelow = 4.0
    /// Between the button row and the input switch line.
    static let switchSpacing = 11.0
    /// Between the M/S/PFL buttons, and above the switch line.
    static let buttonSpacing = 4.0
    static let spacing = 10.0
    static let padding = 8.0
    static let readoutHeight = 16.0
    /// Between the fader level and the peak beside it.
    static let readoutSpacing = 8.0
    static let buttonHeight = 19.0
    static let linkSize = 18.0
    /// Clear space between the link button and the notches around it: the gap between strips.
    static let linkRing = gap
    /// Gap between strips; the link button sits in it.
    static let gap = 6.0

    /// The strip's place in its link pair: the left or right of an unlinked pair shown side
    /// by side (the link button sits in the gap between them), or on its own (linked, or its
    /// partner hidden), with the link button inside it.
    enum Pairing { case left, right, alone }

    /// Height of the link button's centre above the strip's foot: level with the dB readout.
    static func linkCentre(switchRow: Bool) -> Double {
        padding + (switchRow ? StripSwitches.height + switchSpacing : 0) + buttonHeight + spacing
            + readoutBelow + readoutHeight / 2
    }

    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom
    let mix: Int
    let slot: Int
    let switchRow: Bool
    let pairing: Pairing
    @State private var editingName = false

    var body: some View {
        let linked = model.isLinked(slot: slot)
        let source = model.state.mixer.inputs[slot]
        let title = linked ? Source.pairTitle(source, model.state.mixer.inputs[slot + 1], in: model.state)
            : source.stripTitle(in: model.state)
        let sourceTitle = "\(title.0) \(title.1)".trimmingCharacters(in: .whitespaces)
        let strip: WritableKeyPath<ScarlettState, ChannelStrip> = \.stereoMixes![mix].channels[slot]
        let audible = model.state.stereoMixes![mix].isAudible(slot: slot, linked: model.state.linkedPairs)
        VStack(spacing: Self.spacing * zoom) {
            StripHeader(tint: source.tint) {
                // One line ("Playback 11–12"), the full width of the strip.
                InlineName(name: model.state.channelNames[slot], placeholder: sourceTitle,
                           style: .subheadline, size: 10.5, editing: $editingName) {
                    model.rename(slot: slot, to: $0)
                }
                .help(model.state.channelNames[slot] == nil ? "" : sourceTitle)
            }
            // The input menu: a small round button sitting on the colour line, under the name.
            .overlay(alignment: .bottom) {
                Menu {
                    Button("Rename…") { editingName = true }
                    Divider()
                    Picker("Input", selection: inputBinding(linked: linked)) {
                        SourceMenuItems(choices: model.device.mixerInputSources)
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "chevron.down")
                        .zoomedFont(size: 8, weight: .bold)
                        .foregroundStyle(.secondary)
                        .frame(width: 14 * zoom, height: 14 * zoom)
                        .background(Self.headerBackground, in: Circle())
                        .overlay(Circle().strokeBorder(source.tint, lineWidth: 1.5 * zoom))
                        .contentShape(Circle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Input")
                .offset(y: 6 * zoom)  // centred on the 2 pt line at the header's foot
            }

            // As wide as the colour line above it.
            PanSlider(pan: model.binding(strip.appending(path: \.pan)))
                .help("Pan")
                .padding(.top, Self.panSpace * zoom)
                .padding(.bottom, (Self.panSpace - Self.faderLift) * zoom)

            HStack(spacing: 2 * zoom) {
                VerticalFader(dB: model.binding(strip.appending(path: \.level)),
                              tint: audible ? source.tint : .gray)
                SourceMeters(sources: meterSources(linked: linked))
                    .faderAligned()
            }
            .frame(maxHeight: .infinity)

            // dB readout; the link button sits beside it, inside the strip when it has no
            // partner beside it.
            // Always full size: the widest pair ("−28.4 −12.3") fits beside the link button.
            HStack(spacing: 0) {
                DBReadout(text: formatDB(model.state.stereoMixes![mix].channels[slot].level))
                    .foregroundStyle(.secondary)
                PeakReadout(sources: meterSources(linked: linked))
                    .id(mix)  // each mix has its own peak
                    .padding(.leading, Self.readoutSpacing * zoom)
                if pairing == .alone {
                    Spacer(minLength: 2 * zoom)
                    linkButton(linked: linked)
                }
            }
            .frame(height: Self.readoutHeight * zoom)
            .padding(.top, -Self.readoutLift * zoom)
            .padding(.bottom, Self.readoutBelow * zoom)

            VStack(spacing: Self.switchSpacing * zoom) {
                HStack(spacing: Self.buttonSpacing * zoom) {
                    StripToggle(title: "M", isOn: model.binding(strip.appending(path: \.mute)), tint: .red,
                                commandClick: { model.setExclusive(\.mute, slot: slot, mix: mix) },
                                help: "Mute")
                    StripToggle(title: "S", isOn: model.binding(strip.appending(path: \.solo)), tint: .solo,
                                commandClick: { model.setExclusive(\.solo, slot: slot, mix: mix) },
                                help: "Solo")
                    StripToggle(title: "PFL", isOn: Binding(
                        get: { model.listenSlot == slot },
                        set: { _ in model.toggleListen(slot: slot) }),
                                tint: .pfl, help: "Pre-fade listen")
                        .disabled(model.listenPair == nil)
                }
                if switchRow {
                    StripSwitches(inputs: model.switchInputs(slot: slot))
                        .frame(height: StripSwitches.height * zoom)
                }
            }
        }
        .padding(Self.padding * zoom)
        .frame(width: Self.width * zoom)  // mono and stereo alike, so linking doesn't shift strips
        .background(.background.secondary)
        // Notched where the link button sits in the gap beside a partner strip.
        .clipShape(NotchedStrip(cornerRadius: 10 * zoom,
                                notchLeading: pairing == .right, notchTrailing: pairing == .left,
                                notchRadius: (Self.linkSize / 2 + Self.linkRing) * zoom,
                                notchOutset: Self.gap / 2 * zoom,
                                notchCentreFromBottom: Self.linkCentre(switchRow: switchRow) * zoom,
                                filletRadius: 2.5 * zoom))
        // The pair's link button, centred in the gap to this (left) strip's right.
        .overlay(alignment: .bottomTrailing) {
            if pairing == .left {
                linkButton(linked: false)
                    .offset(x: (Self.linkSize / 2 + Self.linkRing + Self.gap / 2) * zoom,
                            y: -(Self.linkCentre(switchRow: switchRow) - Self.linkSize / 2 - Self.linkRing) * zoom)
            }
        }
        .opacity(source == .off ? 0.5 : 1)
    }

    private func meterSources(linked: Bool) -> [Source] {
        linked ? [model.state.mixer.inputs[slot], model.state.mixer.inputs[slot + 1]] : [model.state.mixer.inputs[slot]]
    }

    private func linkButton(linked: Bool) -> some View {
        LinkButton(isOn: Binding(get: { linked }, set: { on in
            withAnimation(.smooth(duration: 0.3)) { model.setLinked(slot / 2, on) }
        }))
        .help(linked ? "Unlink" : "Link with \(slot % 2 == 0 ? "next" : "previous") channel")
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
    let switchRow: Bool
    @State private var editingName = false

    var body: some View {
        let defaultName = ScarlettState.stereoMixName(mix)
        let (l, r) = ScarlettState.buses(ofStereoMix: mix)
        VStack(spacing: ChannelStripView.spacing * zoom) {
            StripHeader(tint: mixColor(mix)) {
                InlineName(name: model.state.mixNames.indices.contains(mix) ? model.state.mixNames[mix] : nil,
                           placeholder: defaultName, style: .headline, editing: $editingName) {
                    model.renameMix(mix, to: $0)
                }
                .help(model.state.mixName(mix) == defaultName ? "" : defaultName)
            }
            // Aligns the fader with the channel faders, below their pan.
            Color.clear.frame(height: PanSlider.height * zoom)
                .padding(.top, ChannelStripView.panSpace * zoom)
                .padding(.bottom, (ChannelStripView.panSpace - ChannelStripView.faderLift) * zoom)
            HStack(spacing: 2 * zoom) {
                VerticalFader(dB: level, tint: model.state.stereoMixes![mix].mute ? .gray : mixColor(mix))
                SourceMeters(sources: [.mix(l), .mix(r)])
                    .faderAligned()
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: ChannelStripView.readoutSpacing * zoom) {
                DBReadout(text: formatDB(level.wrappedValue))
                    .foregroundStyle(.secondary)
                PeakReadout(sources: [.mix(l), .mix(r)])
                    .id(mix)
            }
                .frame(height: ChannelStripView.readoutHeight * zoom)
                .padding(.top, -ChannelStripView.readoutLift * zoom)
                .padding(.bottom, ChannelStripView.readoutBelow * zoom)
            VStack(spacing: ChannelStripView.switchSpacing * zoom) {
                StripToggle(title: "Mute", isOn: model.binding(\.stereoMixes![mix].mute),
                            tint: .red, help: "Mute mix")
                if switchRow {
                    Color.clear.frame(height: StripSwitches.height * zoom)
                }
            }
        }
        .padding(ChannelStripView.padding * zoom)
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

/// The analog input switches (Inst, Pad, Hi Gain) the model has.
enum InputSwitch {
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

    /// Analog inputs with at least one switch, in order.
    static func inputs(on device: DeviceModel) -> [Int] {
        Array(Set(device.switches.map(\.input))).sorted()
    }
}

/// A strip's input switches on one line under its buttons: each kind's LED then its name,
/// e.g. "● INST ● PAD"; a linked pair has its right input's LED after the name. The switches belong to the
/// hardware input, so they show the same on every mix.
struct StripSwitches: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom
    /// Analog input number for each side of the strip (nil: not an analog input).
    let inputs: [Int?]

    /// At 100%; scale by the zoom.
    static let height = 14.0

    /// The kinds of switch any of `inputs` has, in a fixed order.
    static func kinds(for inputs: [Int?], on device: DeviceModel) -> [InputSwitch.Kind] {
        InputSwitch.Kind.allCases.filter { kind in
            inputs.contains { n in n.map { InputSwitch.index(of: kind, input: $0, on: device) != nil } ?? false }
        }
    }

    var body: some View {
        HStack(spacing: 7 * zoom) {
            ForEach(Self.kinds(for: inputs, on: model.device), id: \.self) { kind in
                // Mono: "● INST"; linked pair: left and right either side, "● INST ●".
                HStack(spacing: 3 * zoom) {
                    led(kind, side: 0)
                    Text(kind.title)
                        .zoomedFont(size: 8.5, weight: .semibold)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .fixedSize()
                    if inputs.count > 1 { led(kind, side: 1) }
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func led(_ kind: InputSwitch.Kind, side: Int) -> some View {
        if let n = inputs[side], let i = InputSwitch.index(of: kind, input: n, on: model.device) {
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

/// A strip's rounded card with optional semicircular notches in its side edges, where a
/// link button sitting in the gap beside it cuts in.
struct NotchedStrip: Shape {
    var cornerRadius: Double
    var notchLeading: Bool
    var notchTrailing: Bool
    var notchRadius: Double
    /// How far beyond the edge the notch's centre is (half the gap between strips).
    var notchOutset: Double
    var notchCentreFromBottom: Double
    var filletRadius: Double = 2

    func path(in rect: CGRect) -> Path {
        var path = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        let y = rect.maxY - notchCentreFromBottom
        var centres: [Double] = []
        if notchLeading { centres.append(rect.minX - notchOutset) }
        if notchTrailing { centres.append(rect.maxX + notchOutset) }
        guard !centres.isEmpty else { return path }
        for x in centres {
            let circle = Path(ellipseIn: CGRect(x: x - notchRadius, y: y - notchRadius,
                                                width: 2 * notchRadius, height: 2 * notchRadius))
            path = path.subtracting(circle)
        }
        // Round the points where a notch meets the edge: shrink the shape by the fillet radius,
        // then grow it back with round joins (which only rounds outward corners).
        let fillet = StrokeStyle(lineWidth: 2 * filletRadius, lineJoin: .round)
        let shrunk = path.subtracting(path.strokedPath(fillet))
        return shrunk.union(shrunk.strokedPath(fillet))
    }
}

/// The round link button: amber and glowing when the pair is linked.
struct LinkButton: View {
    @Binding var isOn: Bool
    /// Clear space round it, for the notched gap between strips.
    var ring = true
    @Environment(\.zoom) private var zoom

    var body: some View {
        let size = ChannelStripView.linkSize * zoom
        Button { isOn.toggle() } label: {
            Image(systemName: "link")
                .zoomedFont(size: 9, weight: .bold)
                .foregroundStyle(isOn ? Color.black.opacity(0.85) : Color.primary)
                .frame(width: size, height: size)
                .background(Circle().fill(isOn ? Color.amber : Color(white: 0.36)))
                .shadow(color: Color.amber.opacity(isOn ? 0.55 : 0), radius: 3 * zoom)
                .shadow(color: Color.amber.opacity(isOn ? 0.26 : 0), radius: 6.5 * zoom)
                // Clear space round it: the strips beside it are notched, so it sits in a gap.
                .padding((ring ? ChannelStripView.linkRing : 0) * zoom)
                .contentShape(Circle())
                .animation(.easeInOut(duration: GlowToggleStyle.fade), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Link")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct FaderAligned: ViewModifier {
    @Environment(\.zoom) private var zoom

    func body(content: Content) -> some View {
        // The fader's track runs from half a thumb below its top to half a thumb above its
        // bottom; inset the meter bars to the same span, so the fader's marks read on them.
        let half = VerticalFader.thumbHeight / 2
        content
            .padding(.top, (half - SourceMeters.barInsetTop) * zoom)
            .padding(.bottom, (half - SourceMeters.barInsetBottom) * zoom)
    }
}

extension View {
    /// Lines a `SourceMeters` group's bars up with the fader beside it.
    func faderAligned() -> some View { modifier(FaderAligned()) }
}
