import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Opening GeForce NOW games in CloudGear (Bitwise Solutions), which unlocks GeForce NOW's top
/// quality on iPhone.
///
/// Tested on the Duo (Dec 10, 2026): `cloudgear://open?url=<web address>` opens that address in
/// CloudGear, and GeForce NOW's own direct-launch address
/// (`play.geforcenow.com/mall/#?cmsId=<store copy>&launchSource=External&shortName=&parentGameId=<game-id>`)
/// starts the game. The store copy ID comes from NVIDIA's public list (see `GFNCatalog`); the
/// game-id from the game's GeForce NOW link, pasted in once. A cloud tile opens:
/// 1. its own Quick Launch link (a `cloudgear://` link, or a web address, opened in CloudGear);
/// 2. the link pattern (by default that direct launch), filled in for the game;
/// 3. with "store-only" on, the direct launch without a game-id, for games that lack one;
/// 4. CloudGear itself, by bundle ID.
enum CloudGear {
    static let defaultBundleID = "com.bitwise.CloudGear"
    static let scheme = "cloudgear"

    private enum Keys {
        static let bundleID = "cloud.bundleID"
        static let linkPattern = "cloud.linkPattern"
        static let storeOnly = "cloud.storeOnlyFallback"
        static let firstStore = "cloud.firstStore"
    }

    /// The store whose copy is picked when adding a game listed on several (read by
    /// `GFNGame.preferred`). A game's own store can still be changed in Cloud › X.
    static var firstStore: String {
        get { UserDefaults.standard.string(forKey: Keys.firstStore) ?? "Steam" }
        set { UserDefaults.standard.set(newValue, forKey: Keys.firstStore) }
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

    /// The link that starts a game: GeForce NOW's direct launch, opened in CloudGear.
    static let directLaunchPattern =
        "\(CloudGear.scheme)://open?url={enc:https://play.geforcenow.com/mall/#?cmsId={cms}&launchSource=External&shortName=&parentGameId={id}}"

    /// The direct launch with just the store copy (no game-id). Tested on the Duo (Dec 11, 2026):
    /// starts a game owned on Steam with its Steam copy. A copy you don't own doesn't start.
    static let storeOnlyPattern =
        "\(CloudGear.scheme)://open?url={enc:https://play.geforcenow.com/mall/#?cmsId={cms}&launchSource=External}"

    /// Games without a game-id use `storeOnlyPattern`. On unless turned off in Settings › Cloud.
    static var storeOnlyFallback: Bool {
        get { UserDefaults.standard.object(forKey: Keys.storeOnly) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.storeOnly) }
    }

    /// Patterns from testing that only show the game's page; a saved one is upgraded.
    private static let pageOnlyPatterns: Set<String> = [
        "\(CloudGear.scheme)://open?url={gfn}", "\(CloudGear.scheme)://open?url={gfn-old}"
    ]

    /// A link with placeholders, used for every cloud tile without a link of its own (see
    /// `fill`). Starts as the direct launch; cleared, it means "just open CloudGear".
    static var linkPattern: String {
        get {
            guard let saved = UserDefaults.standard.string(forKey: Keys.linkPattern) else { return directLaunchPattern }
            return pageOnlyPatterns.contains(saved) ? directLaunchPattern : saved
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.linkPattern) }
    }

    /// How a tile will open, for the Cloud tab's hero.
    enum Route {
        /// Its own Quick Launch link.
        case ownLink
        /// The Settings link pattern.
        case pattern
        /// The pattern needs something this game doesn't have yet (its link or its store).
        case needsGameInfo
        /// CloudGear itself.
        case app
    }

    static func route(for item: LauncherItem) -> Route {
        if link(from: item.target) != nil { return .ownLink }
        if patternURL(for: item) != nil || storeOnlyURL(for: item) != nil { return .pattern }
        if !linkPattern.isEmpty { return .needsGameInfo }
        return .app
    }

    /// One line for the hero: how this cloud game will open.
    static func routeDescription(for item: LauncherItem) -> String {
        switch route(for: item) {
        case .ownLink: return "Opens with its own link"
        case .pattern: return "Starts straight away in CloudGear"
        case .needsGameInfo:
            let missing = missingInfo(for: item) ?? "its GeForce NOW link"
            return "Opens CloudGear; add \(missing) (X) to start it straight away"
        case .app: return "Opens CloudGear; pick it from Quick Launch"
        }
    }

    /// What a game is missing for the link pattern ("its GeForce NOW link", "its store"…), or nil.
    static func missingInfo(for item: LauncherItem) -> String? {
        let pattern = linkPattern
        guard !pattern.isEmpty else { return nil }
        var missing: [String] = []
        if needsGameID(pattern) && !isGameLinkID(item.cloudGameID) { missing.append("its GeForce NOW link") }
        if needsStoreID(pattern) && item.cloudCmsID.isEmpty { missing.append("its store") }
        return missing.isEmpty ? nil : missing.joined(separator: " and ")
    }

    @MainActor
    static func open(_ item: LauncherItem) async -> Bool {
        if let url = link(from: item.target) {
            if await UIApplication.shared.open(url, options: [:]) { return true }
        }
        if let url = patternURL(for: item) ?? storeOnlyURL(for: item) {
            if await UIApplication.shared.open(url, options: [:]) { return true }
        }
        return openApp()
    }

    /// The store-only direct launch, for a game the pattern can't fill in because it has no
    /// game-id, when that's turned on.
    static func storeOnlyURL(for item: LauncherItem) -> URL? {
        guard storeOnlyFallback, linkPattern == directLaunchPattern,
              !isGameLinkID(item.cloudGameID) else { return nil }
        return fill(storeOnlyPattern, name: item.name, gameID: "", storeID: item.cloudCmsID)
    }

    /// CloudGear itself, by bundle ID.
    @MainActor
    static func openApp() -> Bool {
        PrivateWorkspace.open(bundleID: bundleID)
    }

    /// A tile's own Quick Launch link, if it holds one. A web address (say, one copied from a
    /// CloudGear bookmark) opens in CloudGear through `cloudgear://open?url=`.
    static func link(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let urlScheme = url.scheme?.lowercased() else { return nil }
        if urlScheme == "http" || urlScheme == "https" {
            return URL(string: "\(scheme)://open?url=\(encode(trimmed))")
        }
        return url
    }

    /// The Settings link pattern, filled in for this game.
    static func patternURL(for item: LauncherItem) -> URL? {
        fill(linkPattern, name: item.name, gameID: item.cloudGameID, storeID: item.cloudCmsID)
    }

    // MARK: Patterns

    /// Fills in a link pattern. Placeholders:
    /// - `{name}`: the game's name.
    /// - `{id}`: its GeForce NOW game-id (a UUID, from the game's link).
    /// - `{cms}`: the GeForce NOW ID of the store copy you play (from NVIDIA's list).
    /// - `{gfn}`: its GeForce NOW link, URL-encoded; `{gfn-raw}` as is, `{gfn-path}` without
    ///   `https://`, `{gfn-old}` the older `/mall/#/deeplink` form, URL-encoded.
    /// - `{enc:…}`: everything inside is filled in, then URL-encoded as a whole, to go after
    ///   `?url=` (e.g. `cloudgear://open?url={enc:https://…?cmsId={cms}}`).
    /// Nil if the game lacks something the pattern needs.
    static func fill(_ pattern: String, name: String, gameID: String, storeID: String) -> URL? {
        let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if needsGameID(trimmed) && !isGameLinkID(gameID) { return nil }
        if needsStoreID(trimmed) && storeID.isEmpty { return nil }
        let values = Values(name: name, gameID: gameID.lowercased(), storeID: storeID)
        let filled = expand(trimmed, values: values, encodeValues: true)
        guard let url = URL(string: filled), url.scheme != nil else { return nil }
        return url
    }

    static func needsGameID(_ pattern: String) -> Bool {
        pattern.contains("{id}") || pattern.contains("{gfn")
    }

    static func needsStoreID(_ pattern: String) -> Bool {
        pattern.contains("{cms}")
    }

    private struct Values {
        let name: String
        let gameID: String
        let storeID: String
    }

    private static func expand(_ text: String, values: Values, encodeValues: Bool) -> String {
        // First the {enc:…} parts, each filled in with plain values and then encoded whole.
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            if text[index...].hasPrefix("{enc:") {
                var depth = 0
                var cursor = index
                var close: String.Index?
                while cursor < text.endIndex {
                    if text[cursor] == "{" {
                        depth += 1
                    } else if text[cursor] == "}" {
                        depth -= 1
                        if depth == 0 {
                            close = cursor
                            break
                        }
                    }
                    cursor = text.index(after: cursor)
                }
                guard let close else {
                    result += text[index...]
                    break
                }
                let inner = String(text[text.index(index, offsetBy: 5)..<close])
                result += encode(expand(inner, values: values, encodeValues: false))
                index = text.index(after: close)
            } else {
                result.append(text[index])
                index = text.index(after: index)
            }
        }

        let link = geForceNowLink(gameID: values.gameID)
        let old = oldGeForceNowLink(gameID: values.gameID)
        return result
            .replacingOccurrences(of: "{gfn-raw}", with: link)
            .replacingOccurrences(of: "{gfn-path}", with: String(link.dropFirst("https://".count)))
            .replacingOccurrences(of: "{gfn-old}", with: encodeValues ? encode(old) : old)
            .replacingOccurrences(of: "{gfn}", with: encodeValues ? encode(link) : link)
            .replacingOccurrences(of: "{name}", with: encodeValues ? encode(values.name) : values.name)
            .replacingOccurrences(of: "{id}", with: values.gameID)
            .replacingOccurrences(of: "{cms}", with: values.storeID)
    }

    // MARK: GeForce NOW links

    /// GeForce NOW's own link for a game, in the form NVIDIA documents for deep links
    /// (github.com/NVIDIAGameWorks/GeForceNOW-SDK, GfnSdk-Deep-Linking.md). In CloudGear it
    /// shows the game's page.
    static func geForceNowLink(gameID: String) -> String {
        "https://play.geforcenow.com/games?game-id=\(gameID)"
    }

    /// The older form, still seen in links people share.
    static func oldGeForceNowLink(gameID: String) -> String {
        "https://play.geforcenow.com/mall/#/deeplink?game-id=\(gameID)"
    }

    /// A GeForce NOW game-id looks like a UUID (59013b48-11cb-4307-8ac1-a3480a89ecb7). The
    /// numbers in NVIDIA's public list are store-copy IDs, a different thing.
    static func isGameLinkID(_ value: String) -> Bool {
        UUID(uuidString: value.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }

    /// The game-id in a GeForce NOW link (`…game-id=<UUID>…` or `…parentGameId=<UUID>…`, in the
    /// query or after `#`), or a bare game-id. Nil if there isn't one.
    static func gameID(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if isGameLinkID(trimmed) { return trimmed.lowercased() }
        let decoded = trimmed.removingPercentEncoding ?? trimmed
        for key in ["game-id=", "parentGameId=", "gameId="] {
            guard let range = decoded.range(of: key, options: .caseInsensitive) else { continue }
            let candidate = String(decoded[range.upperBound...].prefix { $0.isHexDigit || $0 == "-" })
            if isGameLinkID(candidate) { return candidate.lowercased() }
        }
        return nil
    }

    /// The store-copy ID in a GeForce NOW link (`…cmsId=<number>…`), if it has one.
    static func storeID(from text: String) -> String? {
        let decoded = text.removingPercentEncoding ?? text
        guard let range = decoded.range(of: "cmsId=", options: .caseInsensitive) else { return nil }
        let digits = String(decoded[range.upperBound...].prefix { $0.isNumber })
        return digits.isEmpty ? nil : digits
    }

    // MARK: Filling in IDs

    /// Gives cloud games a store copy from NVIDIA's list, matched by name (the list has no
    /// game-ids; those come from a pasted link). Only fills in what's missing; a store you picked
    /// stays. Loads the list only if some game needs it.
    @MainActor
    static func fillMissingIDs(in store: LibraryStore) async {
        func needsIDs(_ item: LauncherItem) -> Bool {
            item.category == .cloud && item.method == .cloudGear && item.cloudCmsID.isEmpty
        }
        guard store.items.contains(where: needsIDs) else { return }
        let catalog = GFNCatalog.shared
        await catalog.load()
        for item in store.items where needsIDs(item) {
            guard let game = catalog.game(named: item.name) else { continue }
            let appID = game.appID
            let best = GFNGame.preferred(game.variants)
            let fillsAppID = !isGameLinkID(item.cloudGameID) && appID != nil
            let fillsStore = item.cloudCmsID.isEmpty && best != nil
            guard fillsAppID || fillsStore else { continue }
            store.modify(item.id) { tile in
                if fillsAppID, let appID { tile.cloudGameID = appID }
                if fillsStore, let best {
                    tile.cloudCmsID = best.id
                    tile.cloudStore = best.store
                }
            }
        }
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

    /// Forms to try. CloudGear takes `cloudgear://open?url=`; these are GeForce NOW addresses.
    /// The first (the default pattern) is tested and starts the game; the second shows its page.
    static let candidates: [Candidate] = {
        let open = "\(CloudGear.scheme)://open?url="
        let mall = "https://play.geforcenow.com/mall/"
        return [
            Candidate(pattern: directLaunchPattern,
                      note: "GeForce NOW's own direct launch (tested: starts the game)"),
            Candidate(pattern: "\(open){gfn}",
                      note: "The game's page (tested: shows the page, not the game)"),
            Candidate(pattern: storeOnlyPattern,
                      note: "Direct launch with just the store copy (tested: starts a Steam game you own)"),
            Candidate(pattern: "\(open){enc:\(mall)#?cmsId=&launchSource=External&shortName=&parentGameId={id}}",
                      note: "Direct launch with just the game-id, so GeForce NOW picks your copy (for Xbox and Game Pass)"),
            Candidate(pattern: "\(open){enc:\(mall)#?launchSource=External&parentGameId={id}}",
                      note: "The same, without an empty store copy"),
            Candidate(pattern: "\(open){enc:\(mall)#?cmsId={cms}&launchSource=GeForceNOW}",
                      note: "Direct launch, as if from GeForce NOW itself"),
            Candidate(pattern: "\(open){enc:\(mall)#/streamer?cmsId={cms}&launchSource=External&shortName=&parentGameId={id}}",
                      note: "The streaming page: store copy and game-id"),
            Candidate(pattern: "\(open){enc:\(mall)#/streamer?cmsId={cms}&launchSource=GeForceNOW}",
                      note: "The streaming page with just the store copy"),
            Candidate(pattern: "\(open){enc:https://play.geforcenow.com/#?cmsId={cms}&launchSource=External&shortName=&parentGameId={id}}",
                      note: "Direct launch without /mall/"),
            Candidate(pattern: "\(open){enc:https://play.geforcenow.com/games?game-id={id}&cmsId={cms}&launchSource=External}",
                      note: "The game's link plus its store copy"),
            Candidate(pattern: "\(open){enc:https://play.geforcenow.com/games?game-id={id}&action=play}",
                      note: "The game's link with action=play"),
            Candidate(pattern: "\(open){enc:\(mall)#/deeplink?game-id={id}&action=launch}",
                      note: "The older link with action=launch")
        ]
    }()

    /// Unreserved characters only, so a whole address can sit inside `?url=`.
    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
