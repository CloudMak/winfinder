import AppKit

// MARK: - FinderInterceptor
//
// Opens Finder windows in FolderNavigator instead. Apps such as Chrome ("Show in
// Finder") ask Finder directly to reveal a file, bypassing the default folder
// handler, so the only way to catch them is to watch Finder itself.
//
// Finder's state (windows, front window, selection) is recorded whenever the
// user leaves Finder. When Finder becomes active again:
//   • a Finder window that did not exist before is closed and shown in FolderNavigator;
//   • if the front window changed folder or selection while Finder was in the
//     background (Finder reuses a window already showing the folder), that folder
//     is shown in FolderNavigator; the window itself is the user's, so it stays.
// Holding Option leaves everything in Finder.
//
// Uses Apple Events (Automation permission "FolderNavigator → Finder"). NSAppleScript
// must be used on the main thread only, so every script runs there.

final class FinderInterceptor {
    static let shared = FinderInterceptor()

    static let enabledKey = "foldernavigator.interceptFinderWindows"
    static let finderBundleID = "com.apple.finder"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    private var observers: [NSObjectProtocol] = []
    /// Finder as the user left it.
    private var state = FinderState.empty
    /// Finder as it was before the current activation (for reused windows).
    private var stateBeforeActivation = FinderState.empty
    private var activationDate = Date.distantPast
    private var tookOverThisActivation = false

    // MARK: Lifecycle

    func applySetting() {
        // Unit tests run inside the app: don't script Finder from there.
        let env = ProcessInfo.processInfo.environment
        let isTesting = env["XCTestConfigurationFilePath"] != nil || env["XCTestSessionIdentifier"] != nil
        (Self.isEnabled && !isTesting) ? start() : stop()
    }

    private func start() {
        guard observers.isEmpty else { return }
        Log.write("start")
        state = Self.readState() ?? .empty
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                               object: nil, queue: .main) { [weak self] note in
                guard Self.isFinder(note) else { return }
                self?.finderDidActivate()
            },
            center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification,
                               object: nil, queue: .main) { [weak self] note in
                guard Self.isFinder(note) else { return }
                self?.finderDidDeactivate()
            },
        ]
    }

    private func stop() {
        guard !observers.isEmpty else { return }
        Log.write("stop")
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
        state = .empty
    }

    private static func isFinder(_ note: Notification) -> Bool {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        return app?.bundleIdentifier == finderBundleID
    }

    // MARK: Detection

    private func finderDidDeactivate() {
        if let current = Self.readState() { state = current }
    }

    private func finderDidActivate() {
        stateBeforeActivation = state
        activationDate = Date()
        tookOverThisActivation = false
        // A revealed window may appear a moment after Finder activates.
        for delay in [0.05, 0.3, 0.8, 1.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.check()
            }
        }
    }

    private func check() {
        guard !observers.isEmpty, !tookOverThisActivation,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.finderBundleID,
              let now = Self.readState()
        else { return }
        defer { state = now }

        if NSEvent.modifierFlags.contains(.option) {
            Log.write("option held: leaving Finder alone")
            return
        }

        // 1. A new Finder window showing a folder.
        if let window = now.windows.first(where: { state.windows[$0.key] == nil && !$0.value.isEmpty }) {
            let select = window.key == now.frontID ? now.selection.first : nil
            Log.write("new window \(window.key): \(window.value) select=\(select ?? "-")")
            tookOverThisActivation = true
            Self.run("tell application \"Finder\" to close Finder window id \(window.key)")
            reveal(path: window.value, select: select)
            return
        }

        // 2. The front window was reused while Finder was in the background.
        let before = stateBeforeActivation
        guard Date().timeIntervalSince(activationDate) < 2,
              now.frontID != -1, now.frontID == before.frontID,
              let path = now.windows[now.frontID], !path.isEmpty,
              path != before.windows[before.frontID] || now.selection != before.selection
        else { return }
        Log.write("reused window \(now.frontID): \(path) select=\(now.selection.first ?? "-")")
        tookOverThisActivation = true
        reveal(path: path, select: now.selection.first)
    }

    private func reveal(path: String, select: String?) {
        RevealRouter.openInFolderNavigator(path: Self.trimSlash(path), select: select.map(Self.trimSlash))
    }

    // MARK: Finder scripting

    struct FinderState: Equatable {
        var frontID: Int
        var selection: [String]
        var windows: [Int: String]     // window id → folder path ("" = not a folder)
        static let empty = FinderState(frontID: -1, selection: [], windows: [:])
    }

    // Note: on current macOS, `repeat with w in (every Finder window)` fails
    // (-1731), and `character id` must stay outside the Finder tell block.
    private static let stateScript = """
        set us to character id 31
        tell application "Finder"
            set frontID to -1
            try
                set frontID to id of front Finder window
            end try
            set sel to ""
            try
                set picked to (selection as alias list)
                repeat with i from 1 to count of picked
                    set sel to sel & (POSIX path of (item i of picked)) & us
                end repeat
            end try
            set out to (frontID as text) & linefeed & sel & linefeed
            set ids to id of every Finder window
            repeat with i from 1 to count of ids
                set wid to item i of ids
                set p to ""
                try
                    set p to POSIX path of ((target of Finder window id wid) as alias)
                end try
                set out to out & (wid as text) & tab & p & linefeed
            end repeat
            return out
        end tell
        """

    private static func readState() -> FinderState? {
        guard let output = run(stateScript) else { return nil }
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 2 else { return nil }
        var result = FinderState(
            frontID: Int(lines[0]) ?? -1,
            selection: lines[1].split(separator: "\u{1F}").map(String.init),
            windows: [:]
        )
        for line in lines.dropFirst(2) where !line.isEmpty {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            guard let id = Int(parts[0]) else { continue }
            result.windows[id] = parts.count > 1 ? String(parts[1]) : ""
        }
        return result
    }

    @discardableResult
    private static func run(_ source: String) -> String? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            let message = error[NSAppleScript.errorMessage] as? String ?? "\(error)"
            Log.write(number == -1743
                ? "not allowed to control Finder (-1743): enable it in System Settings → Privacy & Security → Automation"
                : "script error \(number): \(message)")
            return nil
        }
        return result.stringValue
    }

    private static func trimSlash(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    // MARK: Log

    /// ~/Library/Logs/FolderNavigator/finder-interceptor.log
    private enum Log {
        static let url: URL = {
            let dir = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Logs/FolderNavigator", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir.appendingPathComponent("finder-interceptor.log")
        }()

        static func write(_ message: String) {
            let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
               size > 512_000 {
                try? FileManager.default.removeItem(at: url)
            }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}
