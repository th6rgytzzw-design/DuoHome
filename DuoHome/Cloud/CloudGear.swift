import Foundation
import UIKit

/// Opening GeForce NOW games in CloudGear (Bitwise Solutions), which unlocks GeForce NOW's top
/// quality on iPhone.
///
/// CloudGear has Quick Launch bookmarks that go straight into a game, and Home Screen widgets
/// and Spotlight that open them. `cloudgear://` opens the app (tested on the Duo, Dec 10, 2026),
/// but how it takes a game or a page isn't documented. So a cloud tile opens, in order:
/// 1. its own Quick Launch link, if you've given it one;
/// 2. the link pattern from Settings › Cloud, filled in for the game, if you've set one;
/// 3. CloudGear itself, by bundle ID, where you pick the game's Quick Launch bookmark.
/// Settings › Cloud's link tester builds the likely `cloudgear://` forms from one GeForce NOW
/// game link, to try them one tap at a time.
enum CloudGear {
    static let defaultBundleID = "com.bitwise.CloudGear"
    static let scheme = "cloudgear"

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

    /// A link with placeholders, used for every cloud tile without a link of its own. See
    /// `Placeholder` for what each one becomes. Empty means "just open CloudGear".
    static var linkPattern: String {
        get { UserDefaults.standard.string(forKey: Keys.linkPattern) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.linkPattern) }
    }

    /// The placeholders a link pattern can use.
    enum Placeholder {
        /// The game's name, URL-encoded.
        static let name = "{name}"
        /// The game's GeForce NOW ID as saved on the tile (a game-id from its link, or the number
        /// from NVIDIA's list), URL-encoded.
        static let id = "{id}"
        /// The game's GeForce NOW link, URL-encoded (to go inside a `?url=` parameter).
        static let gfn = "{gfn}"
        /// The same link as is.
        static let gfnRaw = "{gfn-raw}"
        /// The same link without `https://` (Chrome-style: `scheme://host/path`).
        static let gfnPath = "{gfn-path}"
        /// The older form of the link (`/mall/#/deeplink?game-id=`), URL-encoded.
        static let gfnOld = "{gfn-old}"

        /// The ones that need a real game-id (a UUID from the game's page link).
        static let needGameLink = [gfn, gfnRaw, gfnPath, gfnOld]
    }

    /// How a tile will open, for the Cloud tab's hero.
    enum Route {
        /// Its own Quick Launch link.
        case ownLink
        /// The Settings link pattern.
        case pattern
        /// The pattern needs this game's GeForce NOW link, which it doesn't have yet.
        case needsGameLink
        /// CloudGear itself.
        case app
    }

    static func route(for item: LauncherItem) -> Route {
        if link(from: item.target) != nil { return .ownLink }
        if patternURL(for: item) != nil { return .pattern }
        let pattern = linkPattern
        if !pattern.isEmpty && Placeholder.needGameLink.contains(where: { pattern.contains($0) }) { return .needsGameLink }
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
        // The link placeholders need a real game-id; a bare {id} takes whatever the tile has.
        let usesGameLink = Placeholder.needGameLink.contains(where: { trimmed.contains($0) })
        if usesGameLink && !isGameLinkID(gameID) { return nil }
        if trimmed.contains(Placeholder.id) && gameID.isEmpty { return nil }
        let link = geForceNowLink(gameID: gameID)
        var filled = trimmed
            .replacingOccurrences(of: Placeholder.gfnRaw, with: link)
            .replacingOccurrences(of: Placeholder.gfnPath, with: String(link.dropFirst("https://".count)))
            .replacingOccurrences(of: Placeholder.gfnOld, with: encode(oldGeForceNowLink(gameID: gameID)))
            .replacingOccurrences(of: Placeholder.gfn, with: encode(link))
        filled = filled
            .replacingOccurrences(of: Placeholder.name, with: encode(name))
            .replacingOccurrences(of: Placeholder.id, with: encode(gameID))
        guard let url = URL(string: filled), url.scheme != nil else { return nil }
        return url
    }

    // MARK: GeForce NOW links

    /// GeForce NOW's own link for a game, in the form NVIDIA documents for deep links
    /// (github.com/NVIDIAGameWorks/GeForceNOW-SDK, GfnSdk-Deep-Linking.md).
    static func geForceNowLink(gameID: String) -> String {
        "https://play.geforcenow.com/games?game-id=\(gameID)"
    }

    /// The older form, still seen in links people share.
    static func oldGeForceNowLink(gameID: String) -> String {
        "https://play.geforcenow.com/mall/#/deeplink?game-id=\(gameID)"
    }

    /// A GeForce NOW game-id looks like a UUID (59013b48-11cb-4307-8ac1-a3480a89ecb7). The
    /// numbers in NVIDIA's public list are a different kind of ID.
    static func isGameLinkID(_ value: String) -> Bool {
        UUID(uuidString: value.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// The game-id in a GeForce NOW link (`…game-id=<UUID>…`, in the query or after `#`), or a
    /// bare game-id. Nil if there isn't one.
    static func gameID(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isGameLinkID(trimmed) { return trimmed.lowercased() }
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        guard let range = decoded.range(of: "game-id=", options: .caseInsensitive) else { return nil }
        let rest = decoded[range.upperBound...]
        let candidate = String(rest.prefix { $0.isHexDigit || $0 == "-" })
        return isGameLinkID(candidate) ? candidate.lowercased() : nil
    }

    // MARK: Link tester

    /// One form of link to try.
    struct Candidate: Identifiable, Hashable {
        /// The pattern, with placeholders.
        let pattern: String
        /// What it's guessing.
        let note: String
        var id: String { pattern }
    }

    /// The forms browsers and launcher apps commonly take, built for CloudGear's scheme and any
    /// other schemes the finder turned up. All guesses until one is tried on the phone.
    static func candidates(extraSchemes: [String]) -> [Candidate] {
        let s = scheme
        var list: [Candidate] = [
            Candidate(pattern: "\(s)://\(Placeholder.gfnPath)", note: "Chrome-style: the page's address with cloudgear:// in front"),
            Candidate(pattern: "\(s)://\(Placeholder.gfnRaw)", note: "The whole page link after cloudgear://"),
            Candidate(pattern: "\(s)://open?url=\(Placeholder.gfn)", note: "Firefox-style: open?url="),
            Candidate(pattern: "\(s)://open-url?url=\(Placeholder.gfn)", note: "Brave and Edge style: open-url?url="),
            Candidate(pattern: "\(s)://?url=\(Placeholder.gfn)", note: "Just ?url="),
            Candidate(pattern: "\(s)://url?url=\(Placeholder.gfn)", note: "url?url="),
            Candidate(pattern: "\(s)://x-callback-url/open?url=\(Placeholder.gfn)", note: "x-callback-url"),
            Candidate(pattern: "\(s)://open?url=\(Placeholder.gfnOld)", note: "open?url= with the older GeForce NOW link"),
            Candidate(pattern: "\(s)://launch?game-id=\(Placeholder.id)", note: "A launch command with the game-id"),
            Candidate(pattern: "\(s)://geforcenow?game-id=\(Placeholder.id)", note: "A GeForce NOW command with the game-id"),
            Candidate(pattern: "\(s)://quicklaunch?name=\(Placeholder.name)", note: "A Quick Launch bookmark by name"),
            Candidate(pattern: "\(s)://bookmark?name=\(Placeholder.name)", note: "A bookmark by name")
        ]
        // Browsers that register a second scheme for https pages (microsoft-edge-https://,
        // googlechromes://) take the address straight after it.
        for extra in extraSchemes where extra.lowercased() != s {
            list.insert(Candidate(pattern: "\(extra)://\(Placeholder.gfnPath)", note: "The address after \(extra)://"), at: 0)
        }
        return list
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/:")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
