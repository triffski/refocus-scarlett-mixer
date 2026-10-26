// Builds the app icon from the logo SVG: the white "RE" letters on a dark tile.
//
// Usage: swift scripts/make-icon.swift <logo.svg> <AppIcon.icns>
//
// Takes the paths the SVG fills white (the letters cut out of the logo's box) and centres
// them on a macOS icon tile (824 pt rounded square on a 1024 pt canvas).
import AppKit
import SwiftUI

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("usage: make-icon.swift <logo.svg> <AppIcon.icns>\n".data(using: .utf8)!)
    exit(2)
}
let svg = try String(contentsOfFile: args[1], encoding: .utf8)

// Classes styled `fill:#ffffff`, then the path data that uses them.
let whiteClasses = svg.matches(of: #/\.(cls-\d+)\{fill:\#ffffff\}/#).map { String($0.1) }
let letterData = svg.matches(of: #/<path d="([^"]+)" class="(cls-\d+)"\/>/#)
    .filter { whiteClasses.contains(String($0.2)) }
    .map { String($0.1) }
guard !letterData.isEmpty else { fatalError("no white-filled paths in \(args[1])") }

/// Parses absolute M/L/C/Z path data, as VectorCraft exports it.
func path(_ data: [String]) -> CGPath {
    let p = CGMutablePath()
    for d in data {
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

let letters = path(letterData)
let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tile = RoundedRectangle(cornerRadius: 185.4, style: .continuous).path(in: tileRect).cgPath

func render(_ px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = Double(px) / 1024
    // SVG coordinates: y down.
    ctx.translateBy(x: 0, y: Double(px))
    ctx.scaleBy(x: s, y: -s)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 24 * s,
                  color: CGColor(gray: 0, alpha: 0.35))
    ctx.addPath(tile)
    ctx.setFillColor(CGColor(gray: 0.05, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tile)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0.17, alpha: 1),
                                                         CGColor(gray: 0.02, alpha: 1)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: tileRect.minY),
                           end: CGPoint(x: 0, y: tileRect.maxY), options: [])
    // A faint rim, as on the system's own dark icons.
    ctx.addPath(tile)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.12))
    ctx.setLineWidth(6)
    ctx.strokePath()

    let box = letters.boundingBoxOfPath
    let k = 0.725 * tileRect.width / box.width
    ctx.translateBy(x: tileRect.midX - box.midX * k, y: tileRect.midY - box.midY * k)
    ctx.scaleBy(x: k, y: k)
    ctx.addPath(letters)
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", args[2]]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
