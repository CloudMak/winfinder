import SwiftUI
import Sparkle
import CoreServices

extension Notification.Name {
    static let openExtensionsManager = Notification.Name("foldernavigator.openExtensionsManager")
    static let navigateToPath = Notification.Name("foldernavigator.navigateToPath")
    static let selectFile = Notification.Name("foldernavigator.selectFile")
    static let viewReady = Notification.Name("foldernavigator.viewReady")
    static let navigateBack = Notification.Name("foldernavigator.navigateBack")
    static let navigateForward = Notification.Name("foldernavigator.navigateForward")
    static let newFolder      = Notification.Name("foldernavigator.newFolder")
    static let newFile        = Notification.Name("foldernavigator.newFile")
    static let renameSelected = Notification.Name("foldernavigator.renameSelected")
}

// MARK: - AppDelegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Owned here (reference type, app-lifetime) so the Sparkle scheduler is never torn down.
    // Nil until Info.plist has SUFeedURL and SUPublicEDKey of FolderNavigator's own
    // feed: the Win Finder feed would replace this app with the original one.
    let updaterController: SPUStandardUpdaterController? =
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil
        : SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )

    /// Unit tests run inside the app: they must not change the user's settings
    /// or make a test build the default folder handler.
    static let isRunningTests =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !Self.isRunningTests else { return }
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        FinderInterceptor.shared.applySetting()

        if UserDefaults.standard.bool(forKey: "foldernavigator.useAsDefaultFolderHandler"),
           let bundleID = Bundle.main.bundleIdentifier {
            LSSetDefaultRoleHandlerForContentType(
                "public.folder" as CFString,
                .viewer,
                bundleID as CFString
            )
        }
    }

    // MARK: - Services

    @objc func openFolder(_ pboard: NSPasteboard,
                          userData: String,
                          error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let urls = pboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL],
              let url = urls.first
        else { return }
        let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        let targetDir = isDirectory ? url : url.deletingLastPathComponent()
        guard let encodedPath = targetDir.path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              var schemeURL = URL(string: "foldernavigator://reveal?path=\(encodedPath)")
        else { return }
        if !isDirectory,
           var components = URLComponents(url: schemeURL, resolvingAgainstBaseURL: false) {
            components.queryItems?.append(URLQueryItem(name: "select", value: url.path))
            schemeURL = components.url ?? schemeURL
        }
        NSWorkspace.shared.open(schemeURL)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.scheme == "foldernavigator" {
                handleSchemeURL(url)
            } else if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                RevealRouter.shared.request(path: url.path)
                break
            }
        }
    }

    // MARK: - URL scheme

    private func handleSchemeURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = components.host,
              host == "reveal" || host == "open",
              let path = components.queryItems?.first(where: { $0.name == "path" })?.value,
              !path.isEmpty
        else { return }
        let selectPath = components.queryItems?.first(where: { $0.name == "select" })?.value
        RevealRouter.shared.request(
            path: path,
            select: (selectPath?.isEmpty ?? true) ? nil : selectPath
        )
    }
}

// MARK: - App

@main
struct FolderNavigatorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage(HiddenFiles.key) private var showHiddenFiles = false

    init() {
        if !AppDelegate.isRunningTests { LegacySettings.migrateIfNeeded() }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .defaultSize(width: 900, height: 600)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(after: .appInfo) {
                if let updater = appDelegate.updaterController {
                    Button("Check for Updates…") {
                        updater.checkForUpdates(nil)
                    }
                }
            }
            CommandGroup(after: .help) {
                Button(String(localized: "Keyboard Shortcuts")) {
                    KeyboardShortcutsWindowController.openOrFocus()
                }
                .keyboardShortcut("/", modifiers: .command)
                Divider()
                Button("things were better when times were harder") {
                    MinesweeperWindowController.openOrFocus()
                }
            }
            CommandGroup(after: .toolbar) {
                Button("Back") {
                    NotificationCenter.default.post(name: .navigateBack, object: nil)
                }
                .keyboardShortcut(.leftArrow, modifiers: .option)
                Button("Forward") {
                    NotificationCenter.default.post(name: .navigateForward, object: nil)
                }
                .keyboardShortcut(.rightArrow, modifiers: .option)
                Divider()
                Toggle("Show Hidden Files", isOn: Binding(
                    get: { showHiddenFiles },
                    set: { showHiddenFiles = $0; HiddenFiles.set(shown: $0) }
                ))
                .keyboardShortcut(".", modifiers: [.command, .shift])
            }
            CommandGroup(after: .newItem) {
                Button("New Folder") {
                    NotificationCenter.default.post(name: .newFolder, object: nil)
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("New File") {
                    NotificationCenter.default.post(name: .newFile, object: nil)
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    DispatchQueue.main.async {
                        print("[Settings DEBUG] window count: \(NSApp.windows.count)")
                        for (i, w) in NSApp.windows.enumerated() {
                            print("""
                                [Settings DEBUG] [\(i)] \
                                class=\(type(of: w)) \
                                title="\(w.title)" \
                                isKey=\(w.isKeyWindow) \
                                isMain=\(w.isMainWindow) \
                                canBecomeKey=\(w.canBecomeKey) \
                                isVisible=\(w.isVisible) \
                                isPanel=\(w is NSPanel)
                                """)
                        }
                        NSApp.activate(ignoringOtherApps: true)
                        NSApp.windows
                            .first { !($0 is NSPanel) && $0 !== NSApp.mainWindow && $0.canBecomeKey }?
                            .makeKeyAndOrderFront(nil)
                    }
                }
                .keyboardShortcut(",", modifiers: .command)
                Divider()
                Button {
                    NotificationCenter.default.post(name: .openExtensionsManager, object: nil)
                } label: {
                    Label("Manage Extensions…", systemImage: "bolt.fill")
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            }
        }

        Settings {
            SettingsView()
        }
    }
}
