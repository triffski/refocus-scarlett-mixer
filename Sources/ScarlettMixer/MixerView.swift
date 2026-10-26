import ScarlettKit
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
                            ChannelStripView(mix: mix, slot: slot)
                        }
                    }
                    .padding(12)
                }
                .scrollIndicators(.visible)
                Divider()
                MixStripView(mix: mix)
                    .padding(12)
            }
        }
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
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(minWidth: 96, maxWidth: 160)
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

    @Environment(MixerModel.self) private var model
    let mix: Int
    let slot: Int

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

            PanSlider(pan: model.binding(strip.appending(path: \.pan)))
                .padding(.horizontal, 4)
                .help(linked ? "Balance" : "Pan")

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
                            tint: .orange, help: "Mute")
                StripToggle(title: "S", isOn: model.binding(strip.appending(path: \.solo)),
                            tint: .yellow, help: "Solo")
            }
            HStack(spacing: 4) {
                StripToggle(title: "PFL", isOn: Binding(
                    get: { model.listenSlot == slot },
                    set: { _ in model.toggleListen(slot: slot) }),
                            tint: .green, help: "Pre-fade listen")
                    .disabled(model.listenPair == nil)
                Toggle(isOn: Binding(get: { linked }, set: { model.setLinked(slot / 2, $0) })) {
                    Image(systemName: "link").frame(maxWidth: .infinity)
                }
                .toggleStyle(.button)
                .tint(.accentColor)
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

    var body: some View {
        VStack(spacing: 10) {
            StripHeader(tint: mixColor(mix)) {
                Text(ScarlettState.stereoMixName(mix)).font(.headline)
            }
            Color.clear.frame(height: 14)  // aligns the fader with the channel faders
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
                        tint: .orange, help: "Mute mix")
            // An invisible copy of the channels' second button row keeps the faders level.
            HStack(spacing: 4) {
                StripToggle(title: "PFL", isOn: .constant(false), tint: .clear, help: "")
                Toggle(isOn: .constant(false)) { Image(systemName: "link").frame(maxWidth: .infinity) }
                    .toggleStyle(.button)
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
            }
    }
}
