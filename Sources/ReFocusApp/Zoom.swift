import AppKit
import SwiftUI

/// UI zoom, ⌘+ / ⌘− / ⌘0. Views read the zoom from the environment and size their fonts and
/// dimensions by it, so everything is drawn at full resolution (magnifying a 100% layout
/// upscales its bitmaps and blurs). Native controls step through their control sizes.
enum Zoom {
    static let key = "zoom"
    static let range: ClosedRange<Double> = 0.75...1.5
    static let step = 0.125

    static var initial: Double {
        if let s = ProcessInfo.processInfo.environment["REFOCUS_ZOOM"], let z = Double(s) { return z }
        let z = UserDefaults.standard.double(forKey: key)
        return z == 0 ? 1 : z
    }

    static func clamp(_ z: Double) -> Double { min(max(z, range.lowerBound), range.upperBound) }

    /// The window's minimum content size at 100%.
    static let minimumSize = CGSize(width: 880, height: 520)

    /// Grows or shrinks the window's content area (below the toolbar, which doesn't zoom)
    /// by `factor`, keeping its top-left corner, so the same channels stay in view. Calls
    /// `done` once the window has its new size.
    @MainActor
    static func resizeWindow(by factor: Double, done: @escaping @MainActor () -> Void = {}) {
        guard factor != 1, let window = NSApp.keyWindow ?? NSApp.windows.first(where: \.isVisible) else {
            done()
            return
        }
        let current = window.frame
        let chrome = current.height - window.contentLayoutRect.height  // title bar and toolbar
        var width = window.contentLayoutRect.width * factor
        var height = window.contentLayoutRect.height * factor + chrome
        if let screen = window.screen?.visibleFrame {
            width = min(width, screen.width)
            height = min(height, screen.height)
        }
        var frame = NSRect(x: current.minX, y: current.maxY - height, width: width, height: height)
        if let screen = window.screen?.visibleFrame {
            frame.origin.y = max(frame.origin.y, screen.minY)
            frame.origin.x = min(frame.origin.x, screen.maxX - width)
        }
        let target = frame

        // Once SwiftUI has finished the update that changed the zoom (this is called from
        // onChange), and not animated, as a live resize like dragging the window edge.
        DispatchQueue.main.async {
            let views = [window.contentView?.superview, window.contentView].compactMap { $0 }
            views.forEach { $0.viewWillStartLiveResize() }
            window.setFrame(target, display: true, animate: false)
            views.forEach { $0.viewDidEndLiveResize() }

            // Workaround: on the macOS 27 beta, after a resize made in code the display shows
            // the strips the window grew by (the header along the top, the monitor column down
            // the right) black, though the window itself is drawn correctly (screenshots show
            // it). A second resize, 1 pt and back, clears it, as hovering the window buttons
            // does. Without the bug this is invisible; remove it once macOS is fixed.
            func nudge() {
                var nudged = window.frame
                nudged.size.width += 1
                window.setFrame(nudged, display: true, animate: false)
                window.setFrame(target, display: true, animate: false)
            }
            nudge()
            DispatchQueue.main.async {
                nudge()  // again once SwiftUI has caught up: this is the one that clears it
                done()
            }
        }
    }
}

struct ZoomContainer<Content: View>: View {
    let zoom: Double
    @ViewBuilder var content: Content

    var body: some View {
        // The default font first, so it sits inside (and reads) the zoom set after it.
        content
            .zoomedFont(.body)
            .environment(\.zoom, zoom)
            .controlSize(zoom < 0.9 ? .small : zoom < 1.2 ? .regular : zoom < 1.4 ? .large : .extraLarge)
    }
}

private struct ZoomKey: EnvironmentKey {
    static let defaultValue = 1.0
}

extension EnvironmentValues {
    var zoom: Double {
        get { self[ZoomKey.self] }
        set { self[ZoomKey.self] = newValue }
    }
}

extension Font.TextStyle {
    /// Point size at 100%, as macOS draws this style.
    var pointSize: Double {
        let style: NSFont.TextStyle = switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
        return NSFont.preferredFont(forTextStyle: style).pointSize
    }

    var defaultWeight: Font.Weight { self == .headline ? .bold : .regular }
}

/// A system font at a text style's size (or a given size) times the zoom.
private struct ZoomedFont: ViewModifier {
    @Environment(\.zoom) private var zoom
    let style: Font.TextStyle?
    let size: Double?
    let weight: Font.Weight?
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        let base = size ?? style?.pointSize ?? Font.TextStyle.body.pointSize
        let font = Font.system(size: base * zoom, weight: weight ?? style?.defaultWeight ?? .regular)
        content.font(monospacedDigit ? font.monospacedDigit() : font)
    }
}

extension View {
    func zoomedFont(_ style: Font.TextStyle, weight: Font.Weight? = nil, monospacedDigit: Bool = false) -> some View {
        modifier(ZoomedFont(style: style, size: nil, weight: weight, monospacedDigit: monospacedDigit))
    }

    func zoomedFont(size: Double, weight: Font.Weight? = nil, monospacedDigit: Bool = false) -> some View {
        modifier(ZoomedFont(style: nil, size: size, weight: weight, monospacedDigit: monospacedDigit))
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
