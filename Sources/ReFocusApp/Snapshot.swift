import AppKit
import SwiftUI

/// Development aid: renders the app's own window to PNG files and quits, so layout can be
/// checked without Screen Recording permission.
///
///     REFOCUS_SNAPSHOT=/tmp/shots REFOCUS_SNAPSHOT_SIZES=820x560,1180x760 \
///       "build/ReFocus.app/Contents/MacOS/ReFocus"
///
/// Writes `<page>-<w>x<h>.png` for every page and size. With REFOCUS_SNAPSHOT_DEMO=1 the app
/// shows as connected, with made-up meter levels.
@MainActor
enum Snapshot {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["REFOCUS_SNAPSHOT"].map { URL(fileURLWithPath: $0) }
    }

    /// Where the window keeps its page, mix and panel state: a separate store while
    /// snapshotting, so stepping through the pages doesn't change what the app opens on.
    nonisolated static var preferences: UserDefaults? {
        ProcessInfo.processInfo.environment["REFOCUS_SNAPSHOT"] == nil
            ? .standard : UserDefaults(suiteName: "co.triff.refocus.snapshot")
    }

    /// Prints the smallest height each top-level view accepts at a given width.
    static func measure(model: MixerModel) {
        func minHeight<V: View>(_ name: String, _ view: V, width: Double) {
            let host = NSHostingController(rootView: view.environment(model))
            let s = host.sizeThatFits(in: CGSize(width: width, height: 1))
            print("measure: \(name) at width \(Int(width)) -> \(s)")
        }
        minHeight("MixerView", MixerView(mix: .constant(0)), width: 600)
        minHeight("RoutingView", RoutingView(), width: 600)
        minHeight("DeviceView", DeviceView(), width: 600)
        minHeight("OutputsPanel", OutputsPanel(), width: 220)
        minHeight("ContentView", ContentView(), width: 1180)
    }

    static func run(model: MixerModel, select: @escaping (Page) -> Void) {
        guard let directory else { return }
        let sizes = (ProcessInfo.processInfo.environment["REFOCUS_SNAPSHOT_SIZES"] ?? "820x560,1180x760")
            .split(separator: ",")
            .compactMap { spec -> CGSize? in
                let p = spec.split(separator: "x").compactMap { Double($0) }
                return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
            }
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if ProcessInfo.processInfo.environment["REFOCUS_SNAPSHOT_DEMO"] != nil { model.showDemo() }
            try? await Task.sleep(for: .seconds(1))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else {
                exit(1)
            }
            for size in sizes {
                window.setContentSize(size)
                try? await Task.sleep(for: .milliseconds(200))
                print("snapshot: asked \(size), window \(window.frame.size), "
                      + "contentMin \(window.contentMinSize), minSize \(window.minSize), "
                      + "fitting \(window.contentView?.fittingSize ?? .zero), "
                      + "screen \(window.screen?.visibleFrame.size ?? .zero)")
                for page in Page.allCases {
                    select(page)
                    try? await Task.sleep(for: .milliseconds(400))
                    capture(window, to: directory.appending(
                        path: "\(page.rawValue)-\(Int(size.width))x\(Int(size.height)).png"))
                }
            }
            // The windows that aren't the main one, at their own size.
            render(MenuBarPanel().environment(model), to: directory.appending(path: "menubar.png"))
            render(SettingsView(), to: directory.appending(path: "settings.png"))
            render(Image(nsImage: LogoView.menuBarIcon()).padding(6), to: directory.appending(path: "menubar-icon.png"))
            // A full-scale meter, to check its colour zones.
            render(HStack(spacing: 2) { LevelMeter(level: 1, tick: 0, clipped: false) }
                    .frame(width: 10, height: 400).padding(12),
                   to: directory.appending(path: "meter-zones.png"))
            try? await Task.sleep(for: .milliseconds(400))
            exit(0)
        }
    }

    private static func render<V: View>(_ view: V, to url: URL) {
        let host = NSHostingView(rootView: view.preferredColorScheme(.dark).background(Color(white: 0.17)))
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.orderFrontRegardless()
        window.displayIfNeeded()
        capture(window, to: url)
        window.orderOut(nil)
    }

    private static func capture(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
