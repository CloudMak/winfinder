import Foundation

// Carries settings and custom actions over from Win Finder, the app
// FolderNavigator is based on. Runs once; the old data is only read.
enum LegacySettings {
    static let migratedKey = "foldernavigator.migratedFromWinFinder"
    private static let oldPrefix = "winfinder."
    private static let newPrefix = "foldernavigator."

    static func migrateIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: migratedKey) else { return }
        copySettings(
            from: defaults.persistentDomain(forName: "com.skimmenthal.winfinder") ?? [:],
            to: defaults
        )
        let config = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config", isDirectory: true)
        copyActions(
            from: config.appendingPathComponent("winfinder/actions", isDirectory: true),
            to: config.appendingPathComponent("foldernavigator/actions", isDirectory: true)
        )
        defaults.set(true, forKey: migratedKey)
    }

    /// Values already set in FolderNavigator win over the old ones.
    static func copySettings(from old: [String: Any], to defaults: UserDefaults) {
        for (key, value) in old where key.hasPrefix(oldPrefix) {
            let newKey = newPrefix + key.dropFirst(oldPrefix.count)
            if defaults.object(forKey: newKey) == nil {
                defaults.set(value, forKey: newKey)
            }
        }
    }

    static func copyActions(from old: URL, to new: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) else { return }
        try? fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: old, to: new)
    }
}
