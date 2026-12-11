import Foundation
import UIKit

/// Opening GeForce NOW games in CloudGear (Bitwise Solutions), which unlocks GeForce NOW's top
/// quality on iPhone.
///
/// CloudGear has Quick Launch bookmarks that go straight into a game, and Home Screen widgets
/// and Spotlight that open them, but (as of Dec 2026) no documented link or Shortcuts action
/// another app can use. So a cloud tile opens, in order:
/// 1. its own Quick Launch link, if you've given it one;
/// 2. the link pattern from Settings › Cloud, filled in for the game, if you've set one;
/// 3. CloudGear itself, by bundle ID, where you pick the game's Quick Launch bookmark.
/// Settings › Cloud › "Find CloudGear's links" lists the URL schemes CloudGear registers, to
/// help find a link that works.
enum CloudGear {
    static let defaultBundleID = "com.bitwise.CloudGear"

    private enum Keys {
        static let bundleID = "cloud.bundleID"
        static let linkPattern = "cloud.linkPattern"
    }

    /// CloudGear's bundle ID (changeable in Settings in case a sideloaded copy uses another).
    static var bundleID: String {
        get {
            let saved = UserDefaults.standard.string(forKey: Keys.bundleID)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return saved.isEmpty ? defaultBundleID : saved
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.bundleID) }
    }

    /// A link with placeholders, used for every cloud tile without a link of its own:
    /// `{name}` (the game's name), `{id}` (its GeForce NOW ID) and `{gfn}` (its GeForce NOW
    /// web link). Each is URL-encoded. Empty means "just open CloudGear".
    static var linkPattern: String {
        get { UserDefaults.standard.string(forKey: Keys.linkPattern) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.linkPattern) }
    }

    /// How a tile will open, for the Cloud tab's hero.
    enum Route {
        case ownLink, pattern, app
    }

    static func route(for item: LauncherItem) -> Route {
        if link(from: item.target) != nil { return .ownLink }
        if patternURL(for: item) != nil { return .pattern }
        return .app
    }

    @MainActor
    static func open(_ item: LauncherItem) async -> Bool {
        if let url = link(from: item.target) {
            if await UIApplication.shared.open(url, options: [:]) { return true }
        }
        if let url = patternURL(for: item) {
            if await UIApplication.shared.open(url, options: [:]) { return true }
        }
        return openApp()
    }

    /// CloudGear itself, by bundle ID.
    @MainActor
    static func openApp() -> Bool {
        PrivateWorkspace.open(bundleID: bundleID)
    }

    /// A tile's own Quick Launch link, if it holds one.
    static func link(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil else { return nil }
        return url
    }

    /// The Settings link pattern, filled in for this game.
    static func patternURL(for item: LauncherItem) -> URL? {
        fill(linkPattern, name: item.name, gameID: item.cloudGameID)
    }

    static func fill(_ pattern: String, name: String, gameID: String) -> URL? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // A pattern that needs the GeForce NOW ID can't serve a game typed in by hand.
        if gameID.isEmpty && (trimmed.contains("{id}") || trimmed.contains("{gfn}")) { return nil }
        let filled = trimmed
            .replacingOccurrences(of: "{name}", with: encode(name))
            .replacingOccurrences(of: "{id}", with: encode(gameID))
            .replacingOccurrences(of: "{gfn}", with: encode(geForceNowLink(gameID: gameID)))
        guard let url = URL(string: filled), url.scheme != nil else { return nil }
        return url
    }

    /// GeForce NOW's own web link for a game. Unverified: it's the form NVIDIA's share links
    /// have used, and is offered as `{gfn}` for testing patterns against CloudGear.
    static func geForceNowLink(gameID: String) -> String {
        "https://play.geforcenow.com/mall/#/deeplink?game-id=\(gameID)"
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/:")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
