import AppKit

// MARK: - RevealRouter
//
// Delivers "show this folder (and select this file)" requests that arrive from
// outside a window: the foldernavigator:// URL scheme, folders opened with FolderNavigator,
// the Services menu and intercepted Finder windows.
//
// Posting a notification straight away loses the request when FolderNavigator is in
// the background or not running yet, because no window is key at that moment.
// Instead the request is parked here: a window that appears (SwiftUI opens one
// for each external open event, and one at launch) takes it in onAppear; if no
// new window takes it shortly, the key window does.

extension Notification.Name {
    static let revealRequestPending = Notification.Name("foldernavigator.revealRequestPending")
}

final class RevealRouter {
    static let shared = RevealRouter()

    struct Request {
        let path: String
        let select: String?
        let date = Date()
    }

    private(set) var pending: Request?
    private static let lifetime: TimeInterval = 10
    private static let fallbackDelay: TimeInterval = 0.6

    func request(path: String, select: String? = nil) {
        pending = Request(path: path, select: select)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fallbackDelay) { [weak self] in
            guard self?.pending != nil else { return }
            NotificationCenter.default.post(name: .revealRequestPending, object: nil)
        }
    }

    /// Hands the pending request to the caller, at most once.
    func take() -> Request? {
        guard let request = pending else { return nil }
        pending = nil
        guard Date().timeIntervalSince(request.date) < Self.lifetime else { return nil }
        return request
    }

    /// Opens FolderNavigator through LaunchServices so it is brought to the front even
    /// when another app (e.g. Finder) is active, then reveals `path`.
    static func openInFolderNavigator(path: String, select: String?) {
        var components = URLComponents()
        components.scheme = "foldernavigator"
        components.host = "reveal"
        components.queryItems = [URLQueryItem(name: "path", value: path)]
            + (select.map { [URLQueryItem(name: "select", value: $0)] } ?? [])
        guard let url = components.url else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(url, configuration: configuration)
    }
}
