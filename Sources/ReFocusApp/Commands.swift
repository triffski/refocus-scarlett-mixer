import SwiftUI

/// What the window offers the menu bar and its own buttons: page switching, presets, and the
/// two setup actions, which ask for confirmation first.
struct SceneCommands {
    var showPage: (Page) -> Void
    var openPreset: () -> Void
    var savePreset: () -> Void
    var saveToHardware: () -> Void
    var resetToDefault: () -> Void
    var showAbout: () -> Void
    var canSaveToHardware: Bool
}

private struct SceneCommandsKey: FocusedValueKey {
    typealias Value = SceneCommands
}

private struct SceneCommandsEnvironmentKey: EnvironmentKey {
    static var defaultValue: SceneCommands? { nil }
}

extension FocusedValues {
    var sceneCommands: SceneCommands? {
        get { self[SceneCommandsKey.self] }
        set { self[SceneCommandsKey.self] = newValue }
    }
}

extension EnvironmentValues {
    var sceneCommands: SceneCommands? {
        get { self[SceneCommandsEnvironmentKey.self] }
        set { self[SceneCommandsEnvironmentKey.self] = newValue }
    }
}

/// ⌘1–3 for the pages, ⌘O / ⌘S for presets, ⇧⌘S Save to Hardware, ⌘D Reset to Default Setup.
struct ReFocusCommands: Commands {
    @FocusedValue(\.sceneCommands) private var commands

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open Preset…") { commands?.openPreset() }
                .keyboardShortcut("o")
        }
        CommandGroup(replacing: .saveItem) {
            Button("Save Preset…") { commands?.savePreset() }
                .keyboardShortcut("s")
            Divider()
            Button("Save to Hardware…") { commands?.saveToHardware() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(commands?.canSaveToHardware != true)
            Button("Reset to Default Setup…") { commands?.resetToDefault() }
                .keyboardShortcut("d")
        }
        CommandGroup(before: .toolbar) {
            ForEach(Array(Page.allCases.enumerated()), id: \.element) { i, page in
                Button(page.title) { commands?.showPage(page) }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
            }
            Divider()
        }
    }
}
