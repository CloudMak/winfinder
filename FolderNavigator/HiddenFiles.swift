import Foundation

// MARK: - HiddenFiles
//
// "Show Hidden Files" (View menu, Cmd+Shift+.), like Finder's Cmd+Shift+. and
// Explorer's View → Hidden items. Hidden means a name starting with "." or the
// macOS hidden flag (e.g. ~/Library). Finder's own bookkeeping files stay hidden.

extension Notification.Name {
    static let hiddenFilesSettingChanged = Notification.Name("foldernavigator.hiddenFilesSettingChanged")
}

nonisolated enum HiddenFiles {
    static let key = "foldernavigator.showHiddenFiles"

    static var areShown: Bool {
        UserDefaults.standard.bool(forKey: key)
    }

    static func set(shown: Bool) {
        UserDefaults.standard.set(shown, forKey: key)
        NotificationCenter.default.post(name: .hiddenFilesSettingChanged, object: nil)
    }

    /// Options for directory listings that follow the setting.
    static var listingOptions: FileManager.DirectoryEnumerationOptions {
        areShown ? [] : [.skipsHiddenFiles]
    }

    /// Never shown, even with hidden files on (Finder doesn't show them either).
    static func isNoise(_ name: String) -> Bool {
        name == ".DS_Store" || name == ".localized"
    }

    static func isHidden(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix(".")
            || ((try? url.resourceValues(forKeys: [.isHiddenKey]).isHidden) ?? false)
    }
}
