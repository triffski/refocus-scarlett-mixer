import SwiftUI

/// ReFocus ▸ About ReFocus shows our own About card over the window, rather than the
/// standard panel.
struct AboutCommand: Commands {
    @FocusedValue(\.sceneCommands) private var commands

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About ReFocus") { commands?.showAbout() }
                .disabled(commands == nil)
        }
    }
}

/// The About card: logo, version, where the project lives, and that it isn't Focusrite's.
struct AboutView: View {
    static let repositoryPath = "triffski/refocus-scarlett-mixer"
    static let repository = "github.com/\(repositoryPath)"

    /// "0.1.0", from the app bundle; nil when run without one.
    static var shortVersion: String? {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
    }

    var body: some View {
        VStack(spacing: 14) {
            LogoView()
                .frame(height: 40)
                .padding(.top, 8)
            Text("Version \(Self.version)")
                .foregroundStyle(.secondary)
            if let update = UpdateChecker.shared.available {
                Link("Version \(update.version) is available", destination: update.url)
            }
            Text("A mixer for Focusrite Scarlett 1st Gen interfaces on current macOS.")
                .multilineTextAlignment(.center)
            Text(Self.repository)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Divider()
            Text("""
                Unofficial software. ReFocus is an independent project, not made, endorsed or \
                supported by Focusrite Audio Engineering Ltd. Focusrite and Scarlett are \
                trademarks of Focusrite Audio Engineering Ltd, used here only to say which \
                hardware ReFocus works with. Provided as is, without warranty; use at your own risk.
                """)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 380)
    }

    /// "0.1 (1)", from the app bundle; "development" when run without one.
    static var version: String {
        let info = Bundle.main.infoDictionary
        guard let short = info?["CFBundleShortVersionString"] as? String else { return "development" }
        let build = info?["CFBundleVersion"] as? String
        return build.map { "\(short) (\($0))" } ?? short
    }
}
