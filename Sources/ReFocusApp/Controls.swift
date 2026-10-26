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

    /// Two-line strip title, e.g. "Analogue" / "1".
    var stripTitle: (String, String) {
        switch self {
        case .off: ("Off", " ")
        case .analog(let n): ("Analogue", "\(n)")
        case .pcm(let n): ("Playback", "\(n)")
        case .spdif(let n): ("S/PDIF", n == 1 ? "L" : "R")
        case .adat(let n): ("ADAT", "\(n)")
        case .mix(let n): (ScarlettState.stereoMixName(n / 2), n % 2 == 0 ? "L" : "R")
        }
    }

    /// Title for a linked pair, e.g. ("Playback", "1–2") or ("S/PDIF", "L–R").
    static func pairTitle(_ a: Source, _ b: Source) -> (String, String) {
        let ta = a.stripTitle, tb = b.stripTitle
        return ta.0 == tb.0 ? (ta.0, "\(ta.1)–\(tb.1)") : ("\(ta.0) \(ta.1)", "\(tb.0) \(tb.1)")
    }
}

/// ROYGBIV colour of stereo mix k (Mix A red, B orange, ...).
func mixColor(_ k: Int) -> Color {
    let rainbow: [Color] = [.red, .orange, .yellow, .green, .blue, .indigo, .purple]
    return rainbow[k % rainbow.count]
}

private let offDB = ScarlettState.gainRange.lowerBound

func formatDB(_ dB: Double, floor: Double = -60) -> String {
    if dB <= offDB || dB < floor { return "−∞" }
    if abs(dB) < 0.05 { return "0.0" }
    return String(format: "%+.1f", dB).replacingOccurrences(of: "-", with: "−")
}

/// A horizontal dB slider whose bottom step means "off" (-128 dB on the device).
struct GainSlider: View {
    @Binding var dB: Double
    var floor: Double = -60
    var ceiling: Double = 6

    var body: some View {
        HStack(spacing: 10) {
            Slider(value: sliderValue, in: (floor - 1)...ceiling)
                .frame(minWidth: 160)
            Text(formatDB(dB, floor: floor) + " dB")
                .monospacedDigit()
                .foregroundStyle(dB <= offDB ? .secondary : .primary)
                .frame(width: 72, alignment: .trailing)
        }
    }

    private var sliderValue: Binding<Double> {
        Binding(
            get: { dB < floor ? floor - 1 : dB },
            set: { dB = $0 < floor ? offDB : $0.rounded() })
    }
}

/// Vertical fader with a dB scale. Bottom 4% is "off". Drag moves relative to where the
/// thumb was; double-click resets to 0 dB.
struct VerticalFader: View {
    @Binding var dB: Double
    var range: ClosedRange<Double> = -60...6
    var tint: Color = .accentColor

    private static let offZone = 0.04
    private static let marks: [Double] = [6, 0, -6, -12, -18, -24, -30, -36, -48, -60]
    static let thumbHeight = 30.0
    private static let trackX = 19.0
    private static let scaleX = 50.0

    @State private var dragStart: Double?

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let inset = Self.thumbHeight / 2
            let usable = max(1, h - Self.thumbHeight)
            let y = inset + (1 - fraction) * usable
            ZStack(alignment: .topLeading) {
                Capsule().fill(.quaternary)
                    .frame(width: 4, height: usable)
                    .position(x: Self.trackX, y: h / 2)
                Capsule().fill(tint.gradient)
                    .frame(width: 4, height: max(0, h - inset - y))
                    .position(x: Self.trackX, y: (y + h - inset) / 2)
                FaderCap()
                    .frame(width: 34, height: Self.thumbHeight)
                    .position(x: Self.trackX, y: y)
                ForEach(visibleMarks(usable: usable), id: \.self) { m in
                    Text(m > 0 ? "+\(Int(m))" : "\(Int(m))")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .position(x: Self.scaleX, y: inset + (1 - fraction(for: m)) * usable)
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
        .frame(minWidth: 64, minHeight: 90)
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
            if y - lastY >= 12 {
                shown.append(m)
                lastY = y
            }
        }
        return shown
    }

    private func fraction(for value: Double) -> Double {
        if value < range.lowerBound { return 0 }
        let t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        return Self.offZone + (1 - Self.offZone) * t
    }

    private func setFraction(_ f: Double) {
        let f = min(max(f, 0), 1)
        if f < Self.offZone {
            dB = offDB
        } else {
            let t = (f - Self.offZone) / (1 - Self.offZone)
            dB = (range.lowerBound + t * (range.upperBound - range.lowerBound)).rounded()
        }
    }
}

/// Compact pan control: -1 (L) ... 1 (R). Fills outward from the centre; drag to move,
/// double-click to centre. Snaps to centre near the middle.
struct PanSlider: View {
    @Binding var pan: Double
    @State private var dragStart: Double?

    private static let thumb = 12.0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let usable = max(1, w - Self.thumb)
            let mid = w / 2
            let x = Self.thumb / 2 + (pan + 1) / 2 * usable
            ZStack(alignment: .topLeading) {
                Capsule().fill(.quaternary)
                    .frame(width: usable, height: 3)
                    .position(x: mid, y: 7)
                Capsule().fill(Color.accentColor)
                    .frame(width: abs(x - mid), height: 3)
                    .position(x: (x + mid) / 2, y: 7)
                Rectangle().fill(.secondary)
                    .frame(width: 1, height: 9)
                    .position(x: mid, y: 7)
                Circle().fill(.background)
                    .overlay(Circle().strokeBorder(.separator))
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .position(x: x, y: 7)
            }
            .frame(width: w, height: 14)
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
        .frame(height: 14)
        .help(label)
        .accessibilityElement()
        .accessibilityLabel("Pan")
        .accessibilityValue(label)
        .accessibilityAdjustableAction { dir in
            pan = min(max(pan + (dir == .increment ? 0.1 : -0.1), -1), 1)
        }
    }

    private var label: String {
        if abs(pan) < 0.02 { return "Centre" }
        return "\(Int((abs(pan) * 100).rounded()))% \(pan < 0 ? "left" : "right")"
    }
}

struct SourcePicker: View {
    let title: String
    @Binding var source: Source
    let choices: [Source]

    var body: some View {
        Picker(title, selection: $source) {
            SourceMenuItems(choices: choices)
        }
    }
}

/// Grouped menu items for a source picker.
struct SourceMenuItems: View {
    let choices: [Source]

    var body: some View {
        ForEach(groups, id: \.0) { group in
            Section(group.0) {
                ForEach(group.1) { Text($0.displayName).tag($0) }
            }
        }
    }

    private var groups: [(String, [Source])] {
        let order: [(String, (Source) -> Bool)] = [
            ("", { $0 == .off }),
            ("Playback", { if case .pcm = $0 { true } else { false } }),
            ("Hardware Inputs", {
                switch $0 {
                case .analog, .spdif, .adat: true
                default: false
                }
            }),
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
    var help: String

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).font(.callout.weight(.semibold)).frame(maxWidth: .infinity)
        }
        .toggleStyle(GlowToggleStyle(tint: tint, offTint: offTint, glow: glow))
        .help(help)
    }
}

extension Color {
    /// Warm amber, like an old VU meter's backlight.
    static let amber = Color(red: 1, green: 0.62, blue: 0.1)
    /// Deeper than amber, so Solo stands apart from PFL beside it.
    static let solo = Color(red: 1, green: 0.4, blue: 0.05)
}

/// A button-style toggle that lights up in its colour when on, like a console's LED
/// switches. The glow stays tight: these sit in rows, and a wide one smears into its
/// neighbours.
struct GlowToggleStyle: ToggleStyle {
    var tint: Color
    var offTint: Color?
    /// Scales the glow, for buttons standing on their own.
    var glow = 1.0
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: controlSize == .large ? 6 : 5, style: .continuous)
        let lit = configuration.isOn ? tint : offTint
        let strength = (configuration.isOn ? 1.0 : 0.4) * glow
        return configuration.label
            .foregroundStyle(configuration.isOn ? Self.text(on: tint) : (offTint == nil ? .primary : .secondary))
            .padding(.horizontal, 6)
            .frame(minHeight: controlSize == .large ? 28 : 22)
            .background {
                if let lit {
                    shape.fill(lit.opacity(configuration.isOn ? 1 : 0.32))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.22), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .shadow(color: lit.opacity(min(1, 0.55 * strength)), radius: 3 * glow.squareRoot())
                        .shadow(color: lit.opacity(min(1, 0.26 * strength)), radius: 6.5 * glow.squareRoot())
                } else {
                    shape.fill(Color(white: 0.36))
                        .overlay(shape.fill(LinearGradient(colors: [.white.opacity(0.08), .clear],
                                                           startPoint: .top, endPoint: .center)))
                        .shadow(color: .black.opacity(0.3), radius: 0.5, y: 0.5)
                }
            }
            .contentShape(shape)
            .onTapGesture { configuration.isOn.toggle() }
            .opacity(isEnabled ? 1 : 0.45)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }

    /// Dark text on the bright colours, white on red.
    private static func text(on tint: Color) -> Color {
        tint == .red ? .white : .black.opacity(0.85)
    }
}

/// A chunky, dark fader cap with grip ridges and a bright centre line, like a hardware
/// console's.
struct FaderCap: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(white: 0.34), Color(white: 0.16), Color(white: 0.26)],
                                      startPoint: .top, endPoint: .bottom))
            VStack(spacing: 3) {
                ridge
                ridge
                Rectangle().fill(Color.white.opacity(0.85)).frame(height: 1.5)
                ridge
                ridge
            }
            .padding(.horizontal, 5)
            shape.strokeBorder(Color.black.opacity(0.6), lineWidth: 1)
            shape.inset(by: 1).strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.5), radius: 3, y: 2)
    }

    private var ridge: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Color.black.opacity(0.45)).frame(height: 1)
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }
}
