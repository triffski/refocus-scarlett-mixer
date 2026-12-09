import SwiftUI

/// The ReFocus wordmark, drawn from assets/refocus_v2.svg (paths copied verbatim).
/// Everything is one colour (the foreground style); "RE" is cut out of the box, so the
/// background shows through it.
struct LogoView: View {
    nonisolated static let size = CGSize(width: 823.833, height: 144.934)
    /// Baseline and cap height of the letters, in SVG units.
    nonisolated static let baseline = 114.638
    nonisolated static let capHeight = 114.638 - 27.138
    /// Room around the artwork so its outline isn't cut off when the frame's width is
    /// rounded to whole pixels.
    nonisolated static let margin = 12.0
    nonisolated static let frameSize = CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin)
    /// Baseline, measured from the top of the frame.
    nonisolated static let frameBaseline = margin + baseline
    /// Middle of the outlined box, measured from the top of the frame.
    nonisolated static let frameBoxCentre = margin + size.height / 2

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Canvas { context, size in
            let s = min(size.width / Self.frameSize.width, size.height / Self.frameSize.height)
            // The outline is a thin rounded rectangle: drawn in view coordinates with its
            // edges on whole device pixels, so all four sides come out equally sharp.
            let px = 1 / displayScale
            func snap(_ v: Double) -> Double { (v / px).rounded() * px }
            let lineWidth = max(px, snap(Self.outlineWidth * s))
            let centre = Self.outline.boundingRect
            let outer = CGRect(x: snap((Self.margin + centre.minX - Self.outlineWidth / 2) * s),
                               y: snap((Self.margin + centre.minY - Self.outlineWidth / 2) * s),
                               width: snap((centre.width + Self.outlineWidth) * s),
                               height: snap((centre.height + Self.outlineWidth) * s))
            let ring = outer.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            context.stroke(RoundedRectangle(cornerRadius: Self.outlineRadius * s, style: .circular).path(in: ring),
                           with: .foreground, lineWidth: lineWidth)

            context.scaleBy(x: s, y: s)
            context.translateBy(x: Self.margin, y: Self.margin)
            context.fill(Self.box, with: .foreground)
            context.fill(Self.focus, with: .foreground)
            context.blendMode = .destinationOut
            context.fill(Self.re, with: .color(.black))
        }
        .aspectRatio(Self.frameSize.width / Self.frameSize.height, contentMode: .fit)
        .compositingGroup()
        .accessibilityLabel("ReFocus")
    }

    nonisolated private static let box = path(["M256.336 139.934 L21.605 139.934 C12.434 139.934 5 132.466 5 123.253 L5 21.682 C5 12.469 12.434 5 21.605 5 L256.336 5"])
    /// The SVG outline's stroke width and corner radius (its path is that rounded rectangle).
    nonisolated private static let outlineWidth = 10.0
    nonisolated private static let outlineRadius = 16.68
    nonisolated private static let outline = path(["M21.682 5 L802.152 5 C811.365 5 818.833 12.469 818.833 21.682 L818.833 123.253 C818.833 132.466 811.365 139.934 802.152 139.934 L21.682 139.934 C12.469 139.934 5 132.466 5 123.253 L5 21.682 C5 12.469 12.469 5 21.682 5 Z"])
    nonisolated private static let re = path([
        "M132.137 114.638 L105.137 83.513 C119.637 80.138 129.512 70.888 129.512 56.013 C129.512 37.013 113.387 27.138 92.012 27.138 L31.637 27.138 L31.637 114.638 L51.512 114.638 L51.512 84.888 L83.137 84.888 L108.262 114.638 Z M51.387 68.388 L51.387 43.888 L90.887 43.888 C101.387 43.888 109.137 46.388 109.137 56.138 C109.137 65.888 101.387 68.388 90.887 68.388 Z",
        "M161.762 97.888 L161.762 78.638 L219.387 78.638 L219.387 61.888 L161.762 61.888 L161.762 43.888 L230.762 43.888 L230.762 27.138 L141.887 27.138 L141.887 114.638 L232.012 114.638 L232.012 97.888 Z",
    ])
    nonisolated private static let focus = path([
        "M363.986 44.388 L363.986 27.138 L275.486 27.138 L275.486 114.638 L295.486 114.638 L295.486 81.888 L353.236 81.888 L353.236 64.638 L295.486 64.638 L295.486 44.388 Z",
        "M420.611 117.388 C454.736 117.388 476.236 100.138 476.236 70.888 C476.236 41.638 454.736 24.388 420.611 24.388 C386.486 24.388 364.986 41.638 364.986 70.888 C364.986 100.138 386.486 117.388 420.611 117.388 Z M420.611 100.138 C398.861 100.138 385.361 89.638 385.361 70.888 C385.361 52.138 398.986 41.638 420.611 41.638 C442.236 41.638 455.861 52.138 455.861 70.888 C455.861 89.638 442.236 100.138 420.611 100.138 Z",
        "M537.236 100.138 C516.486 100.138 502.736 90.138 502.736 70.888 C502.736 51.638 516.486 41.638 537.236 41.638 C550.236 41.638 559.736 46.013 565.986 55.763 L584.361 46.638 C576.361 34.513 559.486 24.388 537.486 24.388 C503.736 24.388 482.361 41.763 482.361 70.888 C482.361 100.013 503.736 117.388 536.611 117.388 C559.486 117.388 576.361 107.388 584.611 95.013 L566.361 85.888 C559.861 95.888 550.236 100.138 537.236 100.138 Z",
        "M670.111 27.138 L670.111 71.888 C670.111 89.388 659.861 99.888 640.986 99.888 C622.111 99.888 611.861 89.388 611.861 71.888 L611.861 27.138 L591.861 27.138 L591.861 73.388 C591.861 99.638 609.236 117.388 640.986 117.388 C672.736 117.388 690.111 99.638 690.111 73.388 L690.111 27.138 Z",
        "M751.111 60.763 C733.736 59.388 721.236 58.638 721.236 51.138 C721.236 43.138 735.736 41.013 747.611 41.138 C761.861 41.263 773.736 44.263 783.361 51.638 L794.361 37.763 C783.236 29.138 766.736 24.388 747.611 24.388 C720.611 24.388 701.111 34.388 701.111 52.638 C701.111 71.388 724.361 76.888 749.361 79.013 C769.486 80.763 778.486 82.763 778.486 90.013 C778.486 97.263 769.486 100.638 751.736 100.638 C733.861 100.638 719.986 96.013 709.236 86.138 L697.736 99.763 C711.111 111.138 729.111 117.388 751.236 117.388 C782.236 117.388 798.611 105.388 798.611 88.138 C798.611 68.888 778.986 63.013 751.111 60.763 Z",
    ])

    /// Parses the absolute M/L/C/Z path data VectorCraft exports.
    nonisolated private static func path(_ data: [String]) -> Path {
        var p = Path()
        for d in data {
            // Commands are written against their first number ("M256.336 139.934").
            let spaced = d.map { $0.isLetter ? " \($0) " : String($0) }.joined()
            var tokens = spaced.split(separator: " ")[...]
            var cmd: Character = "M"
            func num() -> Double { Double(tokens.removeFirst())! }
            func pt() -> CGPoint { CGPoint(x: num(), y: num()) }
            while let t = tokens.first {
                if let c = t.first, c.isLetter {
                    cmd = c
                    tokens.removeFirst()
                    if c == "Z" { p.closeSubpath(); continue }
                }
                switch cmd {
                case "M": p.move(to: pt()); cmd = "L"
                case "L": p.addLine(to: pt())
                case "C":
                    let c1 = pt(), c2 = pt()
                    p.addCurve(to: pt(), control1: c1, control2: c2)
                default: tokens.removeFirst()
                }
            }
        }
        return p
    }
}

extension LogoView {
    /// The menu bar icon: the app icon's "RE" letters on their own. A template image, so the
    /// menu bar draws them white on a dark menu bar and black on a light one.
    static func menuBarIcon(height: Double = 11) -> NSImage {
        let letters = re.boundingRect
        let k = height / letters.height
        let image = NSImage(size: CGSize(width: (letters.width * k).rounded(.up), height: height),
                            flipped: true) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.scaleBy(x: k, y: k)
            cg.translateBy(x: -letters.minX, y: -letters.minY)
            cg.addPath(re.cgPath)
            cg.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ReFocus"
        return image
    }
}
