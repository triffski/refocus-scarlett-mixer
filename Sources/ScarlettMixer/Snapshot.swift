import AppKit
import SwiftUI

/// Development aid: renders the app's own window to PNG files and quits, so layout can be
/// checked without Screen Recording permission.
///
///     SCARLETT_SNAPSHOT=/tmp/shots SCARLETT_SNAPSHOT_SIZES=820x560,1180x760 \
///       "build/Scarlett Mixer.app/Contents/MacOS/ScarlettMixer"
///
/// Writes `<page>-<w>x<h>.png` for every page and size.
@MainActor
enum Snapshot {
    static var directory: URL? {
        ProcessInfo.processInfo.environment["SCARLETT_SNAPSHOT"].map { URL(fileURLWithPath: $0) }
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
        minHeight("InputsView", InputsView(), width: 600)
        minHeight("DeviceView", DeviceView(), width: 600)
        minHeight("OutputsPanel", OutputsPanel(), width: 220)
        minHeight("ContentView", ContentView(), width: 1180)
    }

    static func run(select: @escaping (Page) -> Void) {
        guard let directory else { return }
        let sizes = (ProcessInfo.processInfo.environment["SCARLETT_SNAPSHOT_SIZES"] ?? "820x560,1180x760")
            .split(separator: ",")
            .compactMap { spec -> CGSize? in
                let p = spec.split(separator: "x").compactMap { Double($0) }
                return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
            }
        Task { @MainActor in
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
            exit(0)
        }
    }

    private static func capture(_ window: NSWindow, to url: URL) {
        guard let view = window.contentView?.superview ?? window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
