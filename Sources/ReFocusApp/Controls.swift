import ReFocusKit
import SwiftUI

extension Source: Identifiable {
    public var id: String { name }

    /// Category colour, as Focusrite Control 2 marks channel strips.
    var tint: Color {
        switch self {
        case .off: .gray
        case .analog: .red
        case .pcm: .blue
        case .spdif: .green
        case .adat: .teal
        case .mix(let n): mixColor(n / 2)
        }
    }

    /// Strip title in two parts, e.g. "Analogue" / "1", with the setup's mix names.
    func stripTitle(in state: ScarlettState) -> (String, String) {
        switch self {
        case .off: ("Off", " ")
        case .analog(let n): ("Analogue", "\(n)")
        case .pcm(let n): ("Playback", "\(n)")
        case .spdif(let n): ("S/PDIF", n == 1 ? "L" : "R")
        case .adat(let n): ("ADAT", "\(n)")
        case .mix(let n): (state.mixName(n / 2), n % 2 == 0 ? "L" : "R")
        }
    }

    /// Title for a linked pair, e.g. ("Playback", "1–2") or ("S/PDIF", "L–R").
    static func pairTitle(_ a: Source, _ b: Source, in state: ScarlettState) -> (String, String) {
        let ta = a.stripTitle(in: state), tb = b.stripTitle(in: state)
        return ta.0 == tb.0 ? (ta.0, "\(ta.1)–\(tb.1)") : ("\(ta.0) \(ta.1)", "\(tb.0) \(tb.1)")
    }
}

/// ROYGBIV colour of stereo mix k (Mix A red, B orange, ...).
func mixColor(_ k: Int) -> Color {
    let rainbow: [Color] = [.red, .orange, .yellow, .green, .blue, .indigo, .purple]
    return rainbow[k % rainbow.count]
}

private let offDB = ScarlettState.gainRange.lowerBound

/// Level controls move in quarter-dB steps: the 6i6 applies each new gain at once, so
/// smaller steps make quieter clicks while a control moves.
func snapDB(_ dB: Double) -> Double { (dB * 4).rounded() / 4 }

func formatDB(_ dB: Double, floor: Double = -60) -> String {
    if dB <= offDB || dB < floor { return "−∞" }
    if abs(dB) < 0.05 { return "0.0" }
    return String(format: "%+.1f", dB).replacingOccurrences(of: "-", with: "−")
}

/// A horizontal dB slider whose bottom step means "off" (-128 dB on the device).
struct GainSlider: View {
    @Environment(\.zoom) private var zoom
    @Binding var dB: Double
    var floor: Double = -60
    var ceiling: Double = 6

    var body: some View {
        HStack(spacing: 10 * zoom) {
            Slider(value: sliderValue, in: (floor - 1)...ceiling)
                .frame(minWidth: 160 * zoom)
            Text(formatDB(dB, floor: floor) + " dB")
                .monospacedDigit()
                .foregroundStyle(dB <= offDB ? .secondary : .primary)
                .frame(width: 72 * zoom, alignment: .trailing)
        }
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { dB < floor ? floor - 1 : dB },
            set: { dB = $0 < floor ? offDB : snapDB($0) })
    }
}

/// The strips' dB scale, shared by the fader, its marks and the meters beside it: linear in
/// dB from −60 to +6, with the bottom 4% for "off" (below −60).
enum LevelScale {
    static let range: ClosedRange<Double> = -60...6
    static let offZone = 0.04

    /// Height on the scale, 0 (bottom) to 1 (top).
    static func position(_ dB: Double) -> Double {
        guard dB.isFinite, dB >= range.lowerBound else { return 0 }
        let t = (min(dB, range.upperBound) - range.lowerBound) / (range.upperBound - range.lowerBound)
        return offZone + (1 - offZone) * t
    }
}

/// Vertical fader with a dB scale. Bottom 4% is "off". Drag moves relative to where the
/// thumb was; double-click resets to 0 dB.
struct VerticalFader: View {
    @Binding var dB: Double
    var tint: Color = .accentColor

    private var range: ClosedRange<Double> { LevelScale.range }
    private static let offZone = LevelScale.offZone
    private static let marks: [Double] = [6, 0, -6, -12, -18, -24, -30, -36, -48, -60]
    /// At 100%; scale by the zoom.
    static let thumbHeight = 30.0
    private static let trackX = 19.0
    private static let scaleX = 50.0

    @Environment(\.zoom) private var zoom
    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let thumb = Self.thumbHeight * zoom
            let inset = thumb / 2
            let usable = max(1, h - thumb)
            let trackX = Self.trackX * zoom
            let y = inset + (1 - fraction) * usable
            ZStack(alignment: .topLeading) {
                Capsule().fill(.quaternary)
                    .frame(width: 4 * zoom, height: usable)
                    .position(x: trackX, y: h / 2)
                Capsule().fill(tint.gradient)
                    .frame(width: 4 * zoom, height: max(0, h - inset - y))
                    .position(x: trackX, y: (y + h - inset) / 2)
                FaderCap()
                    .frame(width: 34 * zoom, height: thumb)
                    .position(x: trackX, y: y)
                ForEach(visibleMarks(usable: usable), id: \.self) { m in
                    Text(m > 0 ? "+\(Int(m))" : "\(Int(m))")
                        .zoomedFont(size: 9, monospacedDigit: true)
                        .foregroundStyle(.tertiary)
                        .position(x: Self.scaleX * zoom, y: inset + (1 - fraction(for: m)) * usable)
                }
            }
            .frame(width: geo.size.width, height: h)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { v in
                    let start = dragStart ?? fraction
                    dragStart = start
                    setFraction(start - v.translation.height / usable)
                }
                .onEnded { _ in dragStart = nil })
            .onTapGesture(count: 2) { dB = 0 }
        }
        .frame(minWidth: 64 * zoom, minHeight: 90 * zoom)
        .accessibilityElement()
        .accessibilityLabel("Level")
        .accessibilityValue(formatDB(dB) + " dB")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 1.0 : -1.0
            dB = dB <= offDB ? range.lowerBound : min(max(dB + step, range.lowerBound - 1), range.upperBound)
            if dB < range.lowerBound { dB = offDB }
        }
    }

    private var fraction: Double { fraction(for: dB) }

    /// Scale marks that fit without overlapping (at least 12 pt apart).
    private func visibleMarks(usable: Double) -> [Double] {
        var shown: [Double] = []
        var lastY = -Double.infinity
        for m in Self.marks {
            let y = (1 - fraction(for: m)) * usable
            if y - lastY >= 12 * zoom {
                shown.append(m)
                lastY = y
            }
        }
        return shown
    }

    private func fraction(for value: Double) -> Double { LevelScale.position(value) }

    private func setFraction(_ f: Double) {
        let f = min(max(f, 0), 1)
        if f < Self.offZone {
            dB = offDB
        } else {
            let t = (f - Self.offZone) / (1 - Self.offZone)
            dB = snapDB(range.lowerBound + t * (range.upperBound - range.lowerBound))
        }
    }
}

/// Compact pan control: -1 (L) ... 1 (R), with L and R at the ends and the value between
/// them ("C", "L 30"). Fills outward from the centre; drag to move, double-click to centre.
/// Snaps to centre near the middle.
struct PanSlider: View {
    @Binding var pan: Double
    @Environment(\.zoom) private var zoom
    @State private var dragStart: Double?

    /// At 100%, track and labels; scale by the zoom.
    static let height = trackHeight + 1 + labelHeight
    private static let trackHeight = 14.0
    private static let labelHeight = 10.0
    private static let thumb = 13.0

    var body: some View {
        VStack(spacing: zoom) {
            track
            HStack(spacing: 0) {
                Text("L")
                Spacer(minLength: 0)
                Text(shortLabel).foregroundStyle(abs(pan) < 0.02 ? .tertiary : .secondary)
                Spacer(minLength: 0)
                Text("R")
            }
            .zoomedFont(size: 8.5, weight: .semibold, monospacedDigit: true)
            .foregroundStyle(.tertiary)
            .frame(height: Self.labelHeight * zoom)
        }
        .frame(height: Self.height * zoom)
        .help(label)
        .accessibilityElement()
        .accessibilityLabel("Pan")
        .accessibilityValue(label)
        .accessibilityAdjustableAction { dir in
            pan = min(max(pan + (dir == .increment ? 0.1 : -0.1), -1), 1)
        }
    }

    private var track: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let thumb = Self.thumb * zoom
            let usable = max(1, w - thumb)
            let mid = w / 2
            let cy = Self.trackHeight * zoom / 2
            let x = thumb / 2 + (pan + 1) / 2 * usable
            ZStack(alignment: .topLeading) {
                Capsule().fill(.quaternary)
                    .frame(width: w, height: 3 * zoom)
                    .position(x: mid, y: cy)
                Capsule().fill(Color.accentColor)
                    .frame(width: abs(x - mid), height: 3 * zoom)
                    .position(x: (x + mid) / 2, y: cy)
                    .shadow(color: Color.accentColor.opacity(0.6), radius: 2 * zoom)
                Rectangle().fill(.secondary)
                    .frame(width: zoom, height: 9 * zoom)
                    .position(x: mid, y: cy)
                // A light knob, so the position reads at a glance on the dark strip.
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.95), Color(white: 0.72)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(Color.black.opacity(0.45), lineWidth: 0.5 * zoom))
                    .shadow(color: .black.opacity(0.4), radius: 1.5 * zoom, y: zoom)
                    .frame(width: thumb, height: thumb)
                    .position(x: x, y: cy)
            }
            .frame(width: w, height: Self.trackHeight * zoom)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { v in
                    let start = dragStart ?? pan
                    dragStart = start
                    let p = min(max(start + v.translation.width / usable * 2, -1), 1)
                    pan = abs(p) < 0.04 ? 0 : p
                }
                .onEnded { _ in dragStart = nil })
            .onTapGesture(count: 2) { pan = 0 }
        }
        .frame(height: Self.trackHeight * zoom)
    }

    /// "C", or the side and percentage ("L 30").
    private var shortLabel: String {
        abs(pan) < 0.02 ? "C" : "\(pan < 0 ? "L" : "R") \(Int((abs(pan) * 100).rounded()))"
    }

    private var label: String {
        if abs(pan) < 0.02 { return "Centre" }
        return "\(Int((abs(pan) * 100).rounded()))% \(pan < 0 ? "left" : "right")"
    }
}

struct SourcePicker: View {
    @Environment(MixerModel.self) private var model
    let title: String
    @Binding var source: Source
    let choices: [Source]

    var body: some View {
        MenuPicker(title: title, selection: $source, label: source.displayName(in: model.state)) {
            SourceMenuItems(choices: choices)
        }
    }
}

/// A pop-up button built from a Menu, so its label follows the zoomed font (a native pop-up
/// draws its label at a fixed size). The menu itself is the system's.
struct MenuPicker<Value: Hashable, Items: View>: View {
    let title: String
    @Binding var selection: Value
    let label: String
    @ViewBuilder var items: Items
    @Environment(\.zoom) private var zoom
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { items }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 6 * zoom) {
                Text(label).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .zoomedFont(size: 9, weight: .bold)
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 8 * zoom)
            .padding(.trailing, 6 * zoom)
            .padding(.vertical, 3 * zoom)
            .background(Color(white: 0.36), in: RoundedRectangle(cornerRadius: 5 * zoom, style: .continuous))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityValue(label)
    }
}

/// Grouped menu items for a source picker.
struct SourceMenuItems: View {
    @Environment(MixerModel.self) private var model
    let choices: [Source]

    var body: some View {
        ForEach(groups, id: \.0) { group in
            Section(group.0) {
                ForEach(group.1) { Text($0.displayName(in: model.state)).tag($0) }
            }
        }
    }

    private var groups: [(String, [Source])] {
        let order: [(String, (Source) -> Bool)] = [
            ("", { $0 == .off }),
            ("Hardware Inputs", {
                switch $0 {
                case .analog, .spdif, .adat: true
                default: false
                }
            }),
            ("Playback", { if case .pcm = $0 { true } else { false } }),
            ("Mixes", { if case .mix = $0 { true } else { false } }),
        ]
        return order.map { ($0.0, choices.filter($0.1)) }.filter { !$0.1.isEmpty }
    }
}

/// Small toggle button for M / S on strips.
struct StripToggle: View {
    let title: String
    @Binding var isOn: Bool
    var tint: Color
    /// Lit, dimly, when off; otherwise the plain grey button.
    var offTint: Color?
    var glow = 1.0
    var large = false
    /// Full colour and glow, like the link button, instead of the toned-down lit look.
    var bright = false
    /// What a ⌘-click does instead of toggling, if anything.
    var commandClick: (() -> Void)? = nil
    var help: String

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .zoomedFont(size: large ? 11.5 : 11, weight: .semibold)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
        .toggleStyle(GlowToggleStyle(tint: tint, offTint: offTint, glow: glow, large: large,
                                     bright: bright, commandClick: commandClick))
        .help(help)
    }
}

extension Color {
    /// Warm amber, like an old VU meter's backlight.
    static let amber = Color(red: 1, green: 0.62, blue: 0.1)
    /// Deeper than amber.
    static let solo = Color(red: 1, green: 0.4, blue: 0.05)
    /// Pre-fade listen and Mono: the Playback channels' blue.
    static let pfl = Color.blue
}

/// A button-style toggle that lights up in its colour when on, like a console's LED
/// switches. The glow stays tight: these sit in rows, and a wide one smears into its
/// neighbours.
struct GlowToggleStyle: ToggleStyle {
    var tint: Color
    var offTint: Color?
    /// Scales the glow, for buttons standing on their own.
    var glow = 1.0
    /// Taller: the menu bar panel's monitor buttons.
    var large = false
    var bright = false
    var commandClick: (() -> Void)? = nil
    @Environment(\.zoom) private var zoom
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: (large ? 6 : 5) * zoom, style: .continuous)
        let lit = configuration.isOn ? tint : offTint
        let strength = (configuration.isOn ? 1.0 : 0.4) * glow
            * (bright ? 1 : (lit.map(Self.balance) ?? 1) * Self.glowLevel)
        return configuration.label
            .foregroundStyle(configuration.isOn ? Self.text(on: tint) : (offTint == nil ? .primary : .secondary))
            .padding(.horizontal, (large ? 4 : 2) * zoom)
            .frame(minHeight: (large ? 24 : 19) * zoom)
            .background {
                if let lit {
                    shape.fill(lit.opacity(configuration.isOn ? 1 : 0.32))
                        // Toned down when lit, more like an old desk's lamps than a screen.
                        .overlay(shape.fill(.black.opacity(configuration.isOn && !bright ? 1 - Self.fillLevel : 0)))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .shadow(color: lit.opacity(min(1, 0.55 * strength)), radius: 3 * glow.squareRoot() * zoom)
                        .shadow(color: lit.opacity(min(1, 0.26 * strength)), radius: 6.5 * glow.squareRoot() * zoom)
                } else {
                    shape.fill(Color(white: 0.36))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.08), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .shadow(color: .black.opacity(0.3), radius: 0.5 * zoom, y: 0.5 * zoom)
                }
            }
            .contentShape(shape)
            .onTapGesture {
                if let commandClick, NSEvent.modifierFlags.contains(.command) {
                    commandClick()
                } else {
                    configuration.isOn.toggle()
                }
            }
            .opacity(isEnabled ? 1 : 0.45)
            // Fade the colour and glow in and out, like a lamp warming up.
            .animation(.easeInOut(duration: Self.fade), value: configuration.isOn)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }

    /// How long a button takes to light up or go out.
    static let fade = 0.3

    /// How bright a lit button is, against its full colour.
    private static let fillLevel = 0.8

    /// Overall glow, for every lit button.
    private static let glowLevel = 0.65

    /// Evens out the glow between colours: darker-looking ones (red, blue) glow more and
    /// brighter ones less, relative to the monitor's green at full level.
    private static func balance(_ color: Color) -> Double {
        let reference = luminance(LevelDial.color(at: 1))
        return min(max(pow(reference / max(luminance(color), 0.01), 0.25), 0.9), 1.3)
    }

    /// Relative luminance: how bright the colour looks.
    private static func luminance(_ color: Color) -> Double {
        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return 1 }
        func linear(_ v: CGFloat) -> Double {
            let v = Double(v)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent)
            + 0.0722 * linear(c.blueComponent)
    }

    /// White text on lit buttons, dark only on the brightest colours (the monitor's green).
    private static func text(on tint: Color) -> Color {
        luminance(tint) > 0.5 ? .black.opacity(0.85) : .white
    }
}

/// A chunky, dark fader cap with grip ridges and a bright centre line, like a hardware
/// console's.
struct FaderCap: View {
    @Environment(\.zoom) private var zoom

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4 * zoom, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.26)],
                                      startPoint: .top, endPoint: .bottom))
            VStack(spacing: 3 * zoom) {
                ridge
                ridge
                Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1.5 * zoom)
                ridge
                ridge
            }
            .padding(.horizontal, 5 * zoom)
            shape.strokeBorder(Color.black.opacity(0.6), lineWidth: zoom)
            shape.inset(by: zoom).strokeBorder(Color.white.opacity(0.12), lineWidth: zoom)
        }
        .shadow(color: .black.opacity(0.5), radius: 3 * zoom, y: 2 * zoom)
    }

    private var ridge: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.45)).frame(height: zoom)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: zoom)
        }
    }
}
