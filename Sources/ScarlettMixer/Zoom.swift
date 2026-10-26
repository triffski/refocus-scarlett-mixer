import SwiftUI

/// UI zoom, ⌘+ / ⌘− / ⌘0. Content is laid out at (size ÷ zoom) and scaled up, so every
/// control, font and fader grows together.
enum Zoom {
    static let key = "zoom"
    static let range: ClosedRange<Double> = 0.75...1.5
    static let step = 0.125

    static var initial: Double {
        if let s = ProcessInfo.processInfo.environment["SCARLETT_ZOOM"], let z = Double(s) { return z }
        let z = UserDefaults.standard.double(forKey: key)
        return z == 0 ? 1 : z
    }

    static func clamp(_ z: Double) -> Double { min(max(z, range.lowerBound), range.upperBound) }
}

struct ZoomContainer<Content: View>: View {
    let zoom: Double
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { geo in
            content
                .frame(width: geo.size.width / zoom, height: geo.size.height / zoom)
                .scaleEffect(zoom, anchor: .topLeading)
        }
    }
}

struct ZoomCommands: Commands {
    @AppStorage(Zoom.key) private var zoom = 1.0

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Actual Size") { zoom = 1 }
                .keyboardShortcut("0")
            Button("Zoom In") { zoom = Zoom.clamp(zoom + Zoom.step) }
                .keyboardShortcut("+")
                .disabled(zoom >= Zoom.range.upperBound)
            Button("Zoom Out") { zoom = Zoom.clamp(zoom - Zoom.step) }
                .keyboardShortcut("-")
                .disabled(zoom <= Zoom.range.lowerBound)
            Divider()
        }
    }
}
