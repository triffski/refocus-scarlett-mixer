import AppKit
import ServiceManagement
import SwiftUI

/// ReFocus ▸ Settings: the menu bar panel, the Dock icon, opening at login and update checks.
enum AppSettings {
    static let showMenuBarKey = "showMenuBar"
    static let hideDockIconKey = "hideDockIcon"
    static let checkForUpdatesKey = "checkForUpdates"

    /// The Dock icon goes only while the menu bar panel is there to reach the app from.
    static func applyDockIcon(activate: Bool = true) {
        let defaults = UserDefaults.standard
        let hidden = defaults.bool(forKey: showMenuBarKey) && defaults.bool(forKey: hideDockIconKey)
        let policy: NSApplication.ActivationPolicy = hidden ? .accessory : .regular
        guard NSApp.activationPolicy() != policy else { return }
        NSApp.setActivationPolicy(policy)
        // Changing the policy deactivates the app; keep the window in front.
        if activate { NSApp.activate() }
    }
}

struct SettingsView: View {
    @AppStorage(AppSettings.showMenuBarKey) private var showMenuBar = false
    @AppStorage(AppSettings.hideDockIconKey) private var hideDockIcon = false
    @AppStorage(AppSettings.checkForUpdatesKey) private var checkForUpdates = true
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle("Show in menu bar", isOn: $showMenuBar)
                Toggle("Hide Dock icon", isOn: $hideDockIcon)
                    .disabled(!showMenuBar)
            }
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { on in
                        try? on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    }))
                Toggle("Check for updates", isOn: $checkForUpdates)
            }
        }
        .formStyle(.grouped)
        .frame(width: 360)
        .fixedSize()
        .onChange(of: showMenuBar) { AppSettings.applyDockIcon() }
        .onChange(of: hideDockIcon) { AppSettings.applyDockIcon() }
        .onChange(of: checkForUpdates) { if checkForUpdates { Task { await UpdateChecker.shared.check(force: true) } } }
        .onAppear { openAtLogin = SMAppService.mainApp.status == .enabled }
    }
}
