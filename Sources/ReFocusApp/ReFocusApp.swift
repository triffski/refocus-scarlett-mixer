import AppKit
import ReFocusKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct ReFocus: App {
    @State private var model = MixerModel()
    @AppStorage(AppSettings.showMenuBarKey) private var showMenuBar = false

    init() {
        // A regular app with a Dock icon unless Settings hides it; this also lets the bare
        // executable (swift run) behave like a normal app.
        _ = NSApplication.shared
        AppSettings.applyDockIcon(activate: false)
        Self.carryOverPreferences()
    }

    /// Bring preferences across once from the app's earlier bundle IDs: local.refocus.app,
    /// and local.scarlett-6i6-control.mixer from when it was "Scarlett Mixer".
    private static func carryOverPreferences() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "preferencesCarriedOver") else { return }
        for domain in ["local.refocus.app", "local.scarlett-6i6-control.mixer"] {
            for (key, value) in defaults.persistentDomain(forName: domain) ?? [:]
            where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }
        defaults.set(true, forKey: "preferencesCarriedOver")
    }

    var body: some Scene {
        Window("ReFocus", id: "main") {
            ContentView()
                .environment(model)
                .preferredColorScheme(.dark)
                .onAppear {
                    if ProcessInfo.processInfo.environment["REFOCUS_MEASURE"] != nil {
                        Snapshot.measure(model: model)
                        exit(0)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 760)
        .commands {
            AboutCommand()
            ReFocusCommands()
            ZoomCommands()
        }

        Settings {
            SettingsView()
                .preferredColorScheme(.dark)
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarPanel()
                .environment(model)
                .preferredColorScheme(.dark)
        } label: {
            Image(nsImage: LogoView.menuBarIcon())
        }
        .menuBarExtraStyle(.window)
    }
}

enum Page: String, CaseIterable, Identifiable {
    case mixer, routing, device

    var id: Self { self }

    var title: String {
        switch self {
        case .mixer: "Mixer"
        case .routing: "Routing"
        case .device: "Device"
        }
    }

    var symbol: String {
        switch self {
        case .mixer: "slider.vertical.3"
        case .routing: "point.topright.arrow.triangle.backward.to.point.bottomleft.scurvepath"
        case .device: "info.circle"
        }
    }
}

struct ContentView: View {
    @Environment(MixerModel.self) private var model
    // App preferences rather than SceneStorage: scene state is restored only after the
    // window first appears, so it opened with the defaults and then changed (the monitor
    // panel sliding shut, with its button left lit).
    @AppStorage("page", store: Snapshot.preferences) private var page: Page = .mixer
    @AppStorage("mix", store: Snapshot.preferences) private var mix = 0
    @AppStorage("showOutputs", store: Snapshot.preferences) private var showOutputs = true
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmSave = false
    @State private var confirmReset = false
    @State private var showingAbout = false
    @AppStorage(Zoom.key) private var savedZoom = 1.0
    /// The zoom the window's minimum size follows. Raised only after the window has grown
    /// (see body), lowered at once.
    @State private var minimumZoom: Double?

    /// Snapshot runs use REFOCUS_ZOOM (default 1) and never read or change the saved zoom.
    private var zoom: Double {
        if Snapshot.directory != nil {
            return ProcessInfo.processInfo.environment["REFOCUS_ZOOM"].flatMap(Double.init) ?? 1
        }
        return savedZoom
    }

    static let monitorPanelWidth = 210.0

    /// Height of the window's (hidden) title bar row, where the traffic lights sit.
    private static let titleBarHeight = 52.0

    var body: some View {
        // Focusrite Control 2's layout: a full-height sidebar under the traffic lights and
        // our own header row (title, mix tabs, panel buttons) instead of a system toolbar.
        // A plain trailing column rather than .inspector: with the inspector attached,
        // SwiftUI pins the window's minimum height to ~1400 pt and mislays the first pass.
        ZoomContainer(zoom: zoom) {
            HStack(spacing: 0) {
                sidebar
                    .frame(width: Sidebar.width * zoom)
                    .background(Sidebar.background)
                Divider()
                VStack(spacing: 0) {
                    HeaderBar(page: page, mix: $mix, showOutputs: $showOutputs)
                        .frame(height: Self.titleBarHeight)
                    Divider()
                    HStack(spacing: 0) {
                        Group {
                            switch page {
                            case .mixer: MixerView(mix: $mix)
                            case .routing: RoutingView()
                            case .device: DeviceView()
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if showOutputs || Snapshot.directory != nil {
                            OutputsPanel()
                                .frame(width: Self.monitorPanelWidth * zoom)
                                .background(Sidebar.background)
                                // The dividing line is the panel's own edge, so it slides with
                                // it rather than appearing at once over the page.
                                .overlay(alignment: .leading) { Divider() }
                                .frame(maxHeight: .infinity)
                                .transition(.move(edge: .trailing))
                        }
                    }
                    .animation(.default, value: showOutputs)
                    .clipped()  // the sliding panel stays inside its column
                }
            }
        }
        .ignoresSafeArea()
        // About sits over the window, which blurs and dims behind it.
        .blur(radius: showingAbout ? 12 : 0)
        .overlay {
            if showingAbout {
                ZStack {
                    Color.black.opacity(0.3)
                        .ignoresSafeArea()
                        .onTapGesture { showingAbout = false }
                    AboutView()
                        .background(Color(white: 0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
                        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
                    Button("") { showingAbout = false }
                        .keyboardShortcut(.cancelAction)
                        .hidden()
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: showingAbout)
        // Follows minimumZoom rather than the zoom: raising the minimum in the same update as
        // the zoom makes AppKit enlarge the window mid-update, before Zoom.resizeWindow does.
        .frame(minWidth: Zoom.minimumSize.width * (minimumZoom ?? zoom),
               minHeight: Zoom.minimumSize.height * (minimumZoom ?? zoom))
        .background {
            // ⌘= as well as ⌘+ (the menu item), as in Safari.
            Button("") { savedZoom = Zoom.clamp(savedZoom + Zoom.step) }
                .keyboardShortcut("=")
                .hidden()
        }
        .onAppear {
            Snapshot.run(model: model) { page = $0 }
            minimumZoom = zoom
        }
        .task { await UpdateChecker.shared.check() }
        .onChange(of: savedZoom) { old, new in
            if new < old { minimumZoom = new }
            Zoom.resizeWindow(by: new / old) { minimumZoom = new }
        }
        .onChange(of: model.device) { mix = min(mix, model.device.stereoMixCount - 1) }
        .focusedSceneValue(\.sceneCommands, commands)
        .environment(\.sceneCommands, commands)
        .confirmationDialog("Save the current setup to the \(model.device.name)?", isPresented: $confirmSave) {
            Button("Save to Hardware") { Task { await model.saveToHardware() } }
        }
        .confirmationDialog("Reset to the default setup?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) { model.resetToDefault() }
        }
        // 1st Gen Scarletts can't report their setup, so the first connection replaces it.
        .alert("Replace the setup on the \(model.awaitingConfirmation?.name ?? "")?",
               isPresented: Binding(get: { model.awaitingConfirmation != nil }, set: { _ in })) {
            Button("Replace") { model.confirmFirstConnect() }
            Button("Quit ReFocus", role: .cancel) { NSApp.terminate(nil) }
        } message: {
            Text("ReFocus can't read the interface's current routing and mixer, so it sends its own setup. Anything set up with other software is replaced.")
        }
        .fileExporter(isPresented: $exporting, document: PresetDocument(state: model.state),
                      contentType: .json, defaultFilename: "\(model.device.id.rawValue) preset") { _ in }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            guard let url = try? result.get() else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url),
               let state = try? JSONDecoder().decode(ScarlettState.self, from: data),
               (try? state.validate()) != nil {
                model.replaceState(state)
            }
        }
    }

    private var commands: SceneCommands {
        SceneCommands(
            showPage: { page = $0 },
            openPreset: { importing = true },
            savePreset: { exporting = true },
            saveToHardware: { if model.connected { confirmSave = true } },
            resetToDefault: { confirmReset = true },
            showAbout: { showingAbout = true },
            canSaveToHardware: model.connected)
    }

    private var sidebar: some View {
        VStack(spacing: 8 * zoom) {
            // Clear of the traffic lights, which don't zoom.
            Color.clear.frame(height: 30)
            DeviceBadge()
            ForEach(Page.allCases) { p in
                ModeTile(page: p, selected: page == p) { page = p }
            }
            Spacer()
            if let update = UpdateChecker.shared.available {
                Link(destination: update.url) {
                    VStack(spacing: 4 * zoom) {
                        Image(systemName: "arrow.down.circle").zoomedFont(.title3)
                        Text("Update").zoomedFont(.callout)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .help("ReFocus \(update.version)")
            }
            Menu {
                Button("Open Preset…") { importing = true }
                Button("Save Preset…") { exporting = true }
                Divider()
                Button("Reset to Default Setup…") { confirmReset = true }
            } label: {
                VStack(spacing: 4 * zoom) {
                    Image(systemName: "square.stack").zoomedFont(.title3)
                    Text("Presets").zoomedFont(.callout)
                }
                .frame(maxWidth: .infinity)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .foregroundStyle(.secondary)
            .padding(.bottom, 4 * zoom)
        }
        .padding(Sidebar.padding * zoom)
    }
}

/// Our title row: page name, the mixer's mix tabs, and the panel buttons. Dragging it moves
/// the window, as the system title bar would.
private struct HeaderBar: View {
    @Environment(MixerModel.self) private var model
    let page: Page
    @Binding var mix: Int
    @Binding var showOutputs: Bool
    @AppStorage("showOffChannels") private var showOffChannels = false
    @Environment(\.zoom) private var zoom

    private static let titleCapHeight = Double(NSFont.preferredFont(forTextStyle: .title2).capHeight)

    var body: some View {
        let capHeight = Self.titleCapHeight * zoom
        HeaderLayout(gap: 16 * zoom) {
            HStack(alignment: .drawnCentre, spacing: 12 * zoom) {
                // Logo letters the same cap height as the title; the logo's box centred on
                // the title's capitals, not on its line box (which includes descenders).
                LogoView()
                    // Whole points, so the logo's edges land on pixels.
                    .frame(width: (capHeight * LogoView.frameSize.width / LogoView.capHeight).rounded(),
                           height: (capHeight * LogoView.frameSize.height / LogoView.capHeight).rounded())
                    .alignmentGuide(.drawnCentre) { $0.height * LogoView.frameBoxCentre / LogoView.frameSize.height }
                Text(page.title).zoomedFont(.title2, weight: .semibold)
                    .alignmentGuide(.drawnCentre) { $0[.firstTextBaseline] - capHeight / 2 }
            }
            if page == .mixer {
                HStack(spacing: 6 * zoom) {
                    ForEach(0..<model.device.stereoMixCount, id: \.self) { k in
                        MixTab(index: k, title: model.state.mixName(k), selected: mix == k) { mix = k }
                    }
                }
                .frame(maxWidth: 130 * zoom * Double(model.device.stereoMixCount))
            } else {
                Color.clear
            }
            HStack(spacing: 14 * zoom) {
                // Here rather than above the strips, so it doesn't move with the monitor panel.
                if page == .mixer {
                    HeaderMenu(title: "Copy Mix To") {
                        ForEach(0..<model.device.stereoMixCount, id: \.self) { k in
                            if k != mix {
                                Button(model.state.mixName(k)) { model.copyMix(from: mix, to: k) }
                            }
                        }
                    }
                }
                // MixControl's routing presets: every analogue output pair to one source.
                if page == .routing {
                    HeaderMenu(title: "Route Outputs") {
                        Button("DAW Tracking (Playback 1–2)") { model.routeAnalogOutputs(.dawTracking) }
                        Button("Direct Monitoring (\(model.state.mixName(0)))") {
                            model.routeAnalogOutputs(.directMonitoring)
                        }
                    }
                    .disabled(!model.connected)
                }
                if page == .mixer, model.state.mixer.inputs.contains(.off) {
                    Toggle(isOn: $showOffChannels) {
                        Image(systemName: "rectangle.split.3x1")
                            .frame(width: 28 * zoom)
                    }
                    // Lit in the monitor buttons' green, as they are.
                    .toggleStyle(GlowToggleStyle(tint: LevelDial.color(at: 1), glow: 1.3, large: true))
                    .help("Show unused channels")
                }
                Toggle(isOn: $showOutputs) {
                    Image(systemName: "sidebar.trailing")
                        .frame(width: 28 * zoom)
                }
                // Lit in the monitor buttons' green, as they are.
                .toggleStyle(GlowToggleStyle(tint: LevelDial.color(at: 1), glow: 1.3, large: true))
                .help("Monitor")
            }
        }
        .padding(.horizontal, 14 * zoom)
        .background(Color(white: 0.14))
        .modifier(WindowDrag())
    }
}

/// Title at the leading edge, buttons at the trailing edge, and the middle view centred on
/// the bar. When there isn't room to centre it, it slides towards the side with more space
/// and narrows rather than running into either side.
private struct HeaderLayout: Layout {
    var gap = 16.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (leading, middle, trailing) = (subviews[0], subviews[1], subviews[2])
        let lead = leading.sizeThatFits(.unspecified), trail = trailing.sizeThatFits(.unspecified)
        leading.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(lead))
        trailing.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: ProposedViewSize(trail))

        let left = bounds.minX + lead.width + gap, right = bounds.maxX - trail.width - gap
        let room = ProposedViewSize(width: max(0, right - left), height: bounds.height)
        let width = middle.sizeThatFits(room).width
        let x = min(max(bounds.midX, left + width / 2), right - width / 2)
        middle.place(at: CGPoint(x: x, y: bounds.midY), anchor: .center, proposal: room)
    }
}

private extension VerticalAlignment {
    /// The middle of what is drawn: capitals for text, the box for the logo.
    enum DrawnCentre: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let drawnCentre = VerticalAlignment(DrawnCentre.self)
}

private struct WindowDrag: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.gesture(WindowDragGesture())
        } else {
            content
        }
    }
}

/// Large icon-over-label mode button, as in Focusrite Control 2's sidebar.
private struct ModeTile: View {
    @Environment(\.zoom) private var zoom
    let page: Page
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6 * zoom) {
                Image(systemName: page.symbol)
                    .zoomedFont(size: 22, weight: .regular)
                    .frame(height: 26 * zoom)
                Text(page.title).zoomedFont(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10 * zoom)
            .foregroundStyle(selected ? .primary : .secondary)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous)
                        .fill(.quaternary)
                        .overlay(RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous).strokeBorder(.separator))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Sidebar header like Focusrite Control 2's: model, generation, sample rate, lock dot.
private struct DeviceBadge: View {
    @Environment(MixerModel.self) private var model
    @Environment(\.zoom) private var zoom

    var body: some View {
        VStack(alignment: .leading, spacing: 2 * zoom) {
            Text("Scarlett").zoomedFont(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5 * zoom) {
                Text(model.device.id.rawValue).zoomedFont(.title3, weight: .bold)
                Text("1st Gen").zoomedFont(.caption).foregroundStyle(.secondary)
            }
            // Blank without an interface; kept in the layout so the box doesn't change size.
            .opacity(model.connected ? 1 : 0)
            HStack(spacing: 4 * zoom) {
                if model.connected, let status = model.status {
                    Text(formatRate(status.sampleRate)).zoomedFont(.caption).foregroundStyle(.secondary)
                    Circle().fill(status.locked ? Color.green : Color.orange).frame(width: 6 * zoom, height: 6 * zoom)
                } else {
                    Text(model.connected ? "Connected" : "Not connected")
                        .zoomedFont(.caption).foregroundStyle(.secondary)
                    Circle().fill(model.connected ? Color.green : Color.secondary).frame(width: 6 * zoom, height: 6 * zoom)
                }
            }
        }
        .padding(Sidebar.padding * zoom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8 * zoom, style: .continuous))
        .padding(.bottom, 6 * zoom)
        .accessibilityElement(children: .combine)
    }
}

/// A text menu in a header, with our own label so it follows the zoomed font.
struct HeaderMenu<Items: View>: View {
    @Environment(\.zoom) private var zoom
    let title: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: 4 * zoom) {
                Text(title)
                Image(systemName: "chevron.down").zoomedFont(size: 9, weight: .bold)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct PresetDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var state: ScarlettState

    init(state: ScarlettState) { self.state = state }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        state = try JSONDecoder().decode(ScarlettState.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return FileWrapper(regularFileWithContents: try enc.encode(state))
    }
}

/// Sidebar sizing: just wide enough for its longest label, measured with the fonts it uses.
enum Sidebar {
    static let padding = 8.0
    /// Darker than the content area; the monitor panel uses it too.
    static let background = Color(white: 0.105)

    static let width: Double = {
        func w(_ s: String, _ style: NSFont.TextStyle, bold: Bool = false) -> Double {
            var font = NSFont.preferredFont(forTextStyle: style)
            if bold { font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
            return (s as NSString).size(withAttributes: [.font: font]).width
        }
        // Longest model + generation, e.g. "18i20 4th Gen"; status line with its dot;
        // mode tile labels.
        let badge = max(w("18i20", .title3, bold: true) + 5 + w("4th Gen", .caption1),
                        w("Not connected", .caption1) + 10)
        let tiles = ["Mixer", "Routing", "Device", "Presets"].map { w($0, .callout) }.max() ?? 0
        return (max(badge + 2 * padding, tiles) + 2 * padding).rounded(.up)
    }()
}

/// A sample rate as the device badges show it: "48 kHz", "44.1 kHz".
func formatRate(_ hz: Int) -> String {
    hz % 1000 == 0 ? "\(hz / 1000) kHz" : String(format: "%.1f kHz", Double(hz) / 1000)
}
