import SwiftUI
import CoreServices

struct SettingsView: View {
    @AppStorage("foldernavigator.useAsDefaultFolderHandler")
    private var useAsDefaultHandler = false
    @AppStorage(FinderInterceptor.enabledKey)
    private var interceptFinderWindows = true
    @AppStorage(HiddenFiles.key)
    private var showHiddenFiles = false

    var body: some View {
        Form {
            Section {
                Toggle("Show Hidden Files", isOn: $showHiddenFiles)
                    .onChange(of: showHiddenFiles) { _, shown in
                        HiddenFiles.set(shown: shown)
                    }
            } header: {
                Text("View")
            } footer: {
                Text("Shows files and folders whose names start with a dot, and other hidden items. Shortcut: Cmd+Shift+. (View menu).")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Use FolderNavigator as default folder handler", isOn: $useAsDefaultHandler)
                    .onChange(of: useAsDefaultHandler) { _, enabled in
                        applyHandlerRegistration(enabled: enabled)
                    }
            } header: {
                Text("System Integration")
            } footer: {
                Text("When enabled, folders opened from other apps open in FolderNavigator. Turning it off sets Finder back as the handler.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open Finder windows in FolderNavigator", isOn: $interceptFinderWindows)
                    .onChange(of: interceptFinderWindows) { _, _ in
                        FinderInterceptor.shared.applySetting()
                    }
            } footer: {
                Text("Catches \"Show in Finder\" from apps such as Chrome: a new Finder window is closed and its folder opens in FolderNavigator. Hold Option to keep a window in Finder. Requires permission to control Finder (System Settings → Privacy & Security → Automation).")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func applyHandlerRegistration(enabled: Bool) {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let handlerID = enabled ? bundleID : "com.apple.finder"
        LSSetDefaultRoleHandlerForContentType(
            "public.folder" as CFString,
            .viewer,
            handlerID as CFString
        )
    }
}
