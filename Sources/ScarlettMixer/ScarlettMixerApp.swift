import AppKit
import ScarlettKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct ScarlettMixerApp: App {
    @State private var model = MixerModel()

    init() {
        // Lets the bare executable (swift run) behave like a normal app.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        Window("Scarlett Mixer", id: "main") {
            ContentView()
                .environment(model)
                .preferredColorScheme(.dark)
                .onAppear {
                    if ProcessInfo.processInfo.environment["SCARLETT_MEASURE"] != nil {
                        Snapshot.measure(model: model)
                        exit(0)
                    }
                }
        }
        .defaultSize(width: 1180, height: 760)
        .commands { ZoomCommands() }
    }
}

enum Page: String, CaseIterable, Identifiable {
    case inputs, mixer, routing, device

    var id: Self { self }

    var title: String {
        switch self {
        case .inputs: "Inputs"
        case .mixer: "Mixer"
        case .routing: "Routing"
        case .device: "Device"
        }
    }

    var symbol: String {
        switch self {
        case .inputs: "circle.circle"
        case .mixer: "slider.vertical.3"
        case .routing: "point.topright.arrow.triangle.backward.to.point.bottomleft.scurvepath"
        case .device: "info.circle"
        }
    }
}

struct ContentView: View {
    @Environment(MixerModel.self) private var model
    @SceneStorage("page") private var page: Page = .mixer
    @SceneStorage("showOutputs") private var showOutputs = true
    @State private var exporting = false
    @State private var importing = false
    @AppStorage(Zoom.key) private var savedZoom = 1.0

    /// Snapshot runs pass SCARLETT_ZOOM so they never change the saved zoom.
    private var zoom: Double {
        ProcessInfo.processInfo.environment["SCARLETT_ZOOM"].flatMap(Double.init) ?? savedZoom
    }

    var body: some View {
        NavigationSplitView {
            ZoomContainer(zoom: zoom) {
            VStack(spacing: 8) {
                DeviceBadge()
                ForEach(Page.allCases) { p in
                    ModeTile(page: p, selected: page == p) { page = p }
                }
                Spacer()
                Menu {
                    Button("Open Preset…") { importing = true }
                    Button("Save Preset…") { exporting = true }
                    Divider()
                    Button("Reset to Default Setup") { model.resetToDefault() }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "square.stack").font(.title3)
                        Text("Presets").font(.callout)
                    }
                    .frame(maxWidth: .infinity)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)
            }
            .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 120 * zoom, ideal: 130 * zoom, max: 160 * zoom)
        } detail: {
            // A plain trailing column rather than .inspector: with the inspector attached,
            // SwiftUI pins the window's minimum height to ~1400 pt and mislays the first pass.
            ZoomContainer(zoom: zoom) {
            HStack(spacing: 0) {
                Group {
                    switch page {
                    case .inputs: InputsView()
                    case .mixer: MixerView()
                    case .routing: RoutingView()
                    case .device: DeviceView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showOutputs {
                    Divider()
                    OutputsPanel()
                        .frame(width: 210)
                        .frame(maxHeight: .infinity)
                        .transition(.move(edge: .trailing))
                }
            }
            .animation(.default, value: showOutputs)
            }
        }
        .frame(minWidth: 880 * zoom, minHeight: 520 * zoom)
        .background {
            // ⌘= as well as ⌘+ (the menu item), as in Safari.
            Button("") { savedZoom = Zoom.clamp(savedZoom + Zoom.step) }
                .keyboardShortcut("=")
                .hidden()
        }
        .onAppear { Snapshot.run { page = $0 } }
        .toolbar {
            ToolbarItem {
                Toggle(isOn: $showOutputs) {
                    Label("Monitor", systemImage: "sidebar.trailing")
                }
                .help("Monitor")
            }
        }
        .fileExporter(isPresented: $exporting, document: PresetDocument(state: model.state),
                      contentType: .json, defaultFilename: "6i6 preset") { _ in }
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
}

/// Large icon-over-label mode button, as in Focusrite Control 2's sidebar.
private struct ModeTile: View {
    let page: Page
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: page.symbol)
                    .font(.system(size: 22, weight: .regular))
                    .frame(height: 26)
                Text(page.title).font(.callout)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(selected ? .primary : .secondary)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(.quaternary)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator))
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

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Scarlett").font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(model.device.id.rawValue).font(.title3.weight(.bold))
                Text("1st Gen").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                if model.connected, let status = model.status {
                    Text(rate(status.sampleRate)).font(.caption).foregroundStyle(.secondary)
                    Circle().fill(status.locked ? Color.green : Color.orange).frame(width: 6, height: 6)
                } else {
                    Text(model.connected ? "Connected" : "Not connected")
                        .font(.caption).foregroundStyle(.secondary)
                    Circle().fill(model.connected ? Color.green : Color.secondary).frame(width: 6, height: 6)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.bottom, 6)
        .accessibilityElement(children: .combine)
    }

    private func rate(_ hz: Int) -> String {
        hz % 1000 == 0 ? "\(hz / 1000) kHz" : String(format: "%.1f kHz", Double(hz) / 1000)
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
