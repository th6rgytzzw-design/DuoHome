import Foundation

/// One store's copy of a game on GeForce NOW. Its ID is the store copy's GeForce NOW ID (the
/// `cmsId` GeForce NOW's own apps launch games with).
struct GFNVariant: Hashable, Codable {
    let id: String
    let store: String
    let available: Bool
}

/// A game in GeForce NOW's catalog, with its store copies.
struct GFNGame: Identifiable, Hashable, Codable {
    /// The preferred store copy's ID (see `preferred`).
    let id: String
    /// The game's GeForce NOW game-id (a UUID; `parentGameId` in launch links). Nil when it came
    /// from the static list, which doesn't have it.
    var appID: String? = nil
    let title: String
    let publisher: String?
    /// Steam, Epic, Xbox…
    let stores: [String]
    let genres: [String]
    /// False when every copy is under maintenance.
    let available: Bool
    /// The title folded for matching (see `GFNCatalog.fold`).
    let key: String
    /// Every store copy, in the list's order.
    let variants: [GFNVariant]

    /// Steam first, then Epic, Xbox and the rest; available copies before ones under maintenance.
    static func preferred(_ variants: [GFNVariant]) -> GFNVariant? {
        let order = ["steam", "epic", "xbox", "ubisoft", "ea", "battle", "gog"]
        func rank(_ variant: GFNVariant) -> Int {
            let store = variant.store.lowercased()
            let index = order.firstIndex { store.contains($0) } ?? order.count
            return (variant.available ? 0 : 100) + index
        }
        return variants.min { rank($0) < rank($1) }
    }

    var subtitle: String {
        if !stores.isEmpty { return stores.prefix(3).joined(separator: " · ") }
        return publisher ?? "GeForce NOW"
    }
}

/// GeForce NOW's game catalog, read from the public GraphQL catalog the GeForce NOW web app uses
/// (games.geforce.com/graphql, no sign-in), which gives each game's game-id and store copies.
/// If that fails, NVIDIA's static public list (static.nvidiagrid.net, older and without
/// game-ids) stands in. Both are unofficial, so Add › Cloud also takes any name you type.
/// Cached for 12 hours.
@MainActor
final class GFNCatalog: ObservableObject {
    static let shared = GFNCatalog()

    enum State: Equatable {
        case idle, loading, ready, failed
    }

    @Published private(set) var games: [GFNGame] = []
    @Published private(set) var state: State = .idle

    private static let listURL = URL(string: "https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")!
    private static let graphQLURL = "https://games.geforce.com/graphql"
    private static let maxAge: TimeInterval = 12 * 3600

    /// The merged catalog, as DuoHome's own JSON.
    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("gfn-catalog-v2.json")
    }

    /// Where the catalog came from, for Settings › Cloud.
    @Published private(set) var source = ""

    /// True when games carry their game-id (the live catalog), so launch links can be built.
    var hasGameIDs: Bool { games.contains { $0.appID != nil } }

    private init() {}

    /// Loads the catalog once per launch: from the cache when it's fresh, otherwise from the live
    /// catalog, then the static list, then an old cache.
    func load() async {
        guard state == .idle || state == .failed else { return }
        state = .loading
        let cacheURL = Self.cacheURL
        let decoder = JSONDecoder()

        let cached: [GFNGame]? = {
            guard let data = try? Data(contentsOf: cacheURL) else { return nil }
            return try? decoder.decode([GFNGame].self, from: data)
        }()
        let cacheAge: TimeInterval = {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
                  let modified = attributes[.modificationDate] as? Date else { return .infinity }
            return Date().timeIntervalSince(modified)
        }()

        if let cached, !cached.isEmpty, cacheAge < Self.maxAge, cached.contains(where: { $0.appID != nil }) {
            finish(cached, source: "GeForce NOW catalog (saved)")
            return
        }

        if let live = await Self.fetchCatalog(), !live.isEmpty {
            Self.save(live, to: cacheURL)
            finish(live, source: "GeForce NOW catalog")
            return
        }

        if let staticList = await Self.fetchStaticList(), !staticList.isEmpty {
            // Older saved data with game-ids beats a fresh list without them.
            if let cached, cached.contains(where: { $0.appID != nil }) {
                finish(cached, source: "GeForce NOW catalog (saved)")
            } else {
                Self.save(staticList, to: cacheURL)
                finish(staticList, source: "NVIDIA's game list (no game-ids)")
            }
            return
        }

        if let cached, !cached.isEmpty {
            finish(cached, source: "Saved catalog")
        } else {
            state = .failed
        }
    }

    private func finish(_ list: [GFNGame], source: String) {
        games = list
        self.source = source
        state = .ready
    }

    nonisolated private static func save(_ list: [GFNGame], to url: URL) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: Live catalog (GraphQL)

    private struct GraphQLResponse: Decodable {
        struct Box: Decodable { let apps: Apps? }
        struct Apps: Decodable {
            let pageInfo: PageInfo?
            let items: [Item]?
        }
        struct PageInfo: Decodable {
            let endCursor: String?
            let hasNextPage: Bool?
        }
        struct Item: Decodable {
            let id: FlexibleID?
            let title: String?
            let variants: [Variant]?
        }
        struct Variant: Decodable {
            let id: FlexibleID?
            let appStore: String?
        }
        let data: Box?
    }

    /// Every game in the live catalog, a page at a time (GET, as the web app does).
    nonisolated private static func fetchCatalog() async -> [GFNGame]? {
        var games: [GFNGame] = []
        var seen = Set<String>()
        var after: String?
        for _ in 0..<40 {
            let afterArgument = after.map { ", after:\"\($0)\"" } ?? ""
            let query = "{ apps(country:\"US\", language:\"en_US\"\(afterArgument)) { pageInfo { endCursor hasNextPage } items { id title variants { id appStore } } } }"
            var components = URLComponents(string: graphQLURL)
            components?.queryItems = [URLQueryItem(name: "requestType", value: "apps"),
                                      URLQueryItem(name: "query", value: query)]
            guard let url = components?.url else { return nil }
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let page = try? JSONDecoder().decode(GraphQLResponse.self, from: data),
                  let apps = page.data?.apps else {
                // A later page failing still leaves the pages already read.
                return games.isEmpty ? nil : games
            }
            for item in apps.items ?? [] {
                guard let title = item.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { continue }
                let variants = (item.variants ?? []).compactMap { variant -> GFNVariant? in
                    guard let id = variant.id?.value else { return nil }
                    return GFNVariant(id: id, store: storeName(variant.appStore), available: true)
                }
                guard let best = GFNGame.preferred(variants) else { continue }
                let key = fold(title)
                guard seen.insert(key + "|" + best.id).inserted else { continue }
                var stores: [String] = []
                for variant in variants where !stores.contains(variant.store) { stores.append(variant.store) }
                games.append(GFNGame(id: best.id, appID: item.id?.value.lowercased(), title: title, publisher: nil,
                                     stores: stores, genres: [], available: true, key: key, variants: variants))
            }
            guard apps.pageInfo?.hasNextPage == true, let cursor = apps.pageInfo?.endCursor, cursor != after else { break }
            after = cursor
        }
        return games.isEmpty ? nil : games
    }

    /// "STEAM" → "Steam", "EPIC" → "Epic" and so on.
    nonisolated private static func storeName(_ raw: String?) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch value.uppercased().replacingOccurrences(of: "_", with: "") {
        case "": return "GeForce NOW"
        case "STEAM": return "Steam"
        case "EPIC", "EPICGAMESSTORE": return "Epic"
        case "XBOX", "MICROSOFT", "MICROSOFTSTORE": return "Xbox"
        case "UPLAY", "UBISOFT", "UBISOFTCONNECT": return "Ubisoft Connect"
        case "ORIGIN", "EA", "EAAPP": return "EA app"
        case "BATTLENET", "BATTLE.NET": return "Battle.net"
        case "GOG": return "GOG"
        case "NONE", "NVIDIA", "GFN": return "GeForce NOW"
        default:
            return value.prefix(1).uppercased() + value.dropFirst().lowercased()
        }
    }

    // MARK: Static list (fallback)

    nonisolated private static func fetchStaticList() async -> [GFNGame]? {
        guard let (data, response) = try? await URLSession.shared.data(from: listURL),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        let parsed = parse(data)
        return parsed.isEmpty ? nil : parsed
    }

    /// Best matches first: exact title, then titles that start with it, then any word that does,
    /// then anywhere in the title.
    func search(_ query: String, limit: Int = 60) -> [GFNGame] {
        let needle = Self.fold(query)
        guard !needle.isEmpty else { return [] }
        var ranked: [(Int, GFNGame)] = []
        for game in games {
            let title = game.key
            let rank: Int
            if title == needle {
                rank = 0
            } else if title.hasPrefix(needle) {
                rank = 1
            } else if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) {
                rank = 2
            } else if title.contains(needle) {
                rank = 3
            } else {
                continue
            }
            ranked.append((rank, game))
        }
        return ranked
            .sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1.title.localizedCaseInsensitiveCompare($1.1.title) == .orderedAscending }
            .prefix(limit)
            .map { $0.1 }
    }

    // MARK: Parsing

    private struct Entry: Decodable {
        let id: FlexibleID?
        let title: String?
        let store: String?
        let publisher: String?
        let genres: [String]?
        let status: String?
    }

    /// IDs have been numbers; accept strings too.
    private struct FlexibleID: Decodable {
        let value: String

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                value = String(number)
            } else {
                value = try container.decode(String.self)
            }
        }
    }

    /// The static list: one entry per store copy, which become each game's variants.
    nonisolated private static func parse(_ data: Data) -> [GFNGame] {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        var order: [String] = []
        var grouped: [String: (title: String, publisher: String?, genres: [String], variants: [GFNVariant])] = [:]
        for entry in entries {
            guard let title = entry.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let id = entry.id?.value else { continue }
            let key = fold(title)
            let available = (entry.status ?? "AVAILABLE").uppercased() == "AVAILABLE"
            let store = entry.store?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let variant = GFNVariant(id: id, store: store.isEmpty ? "GeForce NOW" : store, available: available)
            if var group = grouped[key] {
                group.variants.append(variant)
                if group.publisher == nil { group.publisher = entry.publisher }
                if group.genres.isEmpty { group.genres = entry.genres ?? [] }
                grouped[key] = group
            } else {
                order.append(key)
                grouped[key] = (title, entry.publisher, entry.genres ?? [], [variant])
            }
        }
        return order.compactMap { key in
            guard let group = grouped[key], let best = GFNGame.preferred(group.variants) else { return nil }
            var stores: [String] = []
            for variant in group.variants where !stores.contains(variant.store) { stores.append(variant.store) }
            return GFNGame(id: best.id, appID: nil, title: group.title, publisher: group.publisher, stores: stores,
                           genres: group.genres, available: group.variants.contains { $0.available },
                           key: key, variants: group.variants)
        }
    }

    /// The list's entry for a game, by name.
    func game(named name: String) -> GFNGame? {
        let key = Self.fold(name)
        guard !key.isEmpty else { return nil }
        return games.first { $0.key == key }
    }

    /// Lowercased, without accents or punctuation, for matching ("Marvel’s Spider-Man" →
    /// "marvels spiderman").
    nonisolated static func fold(_ text: String) -> String {
        let lowered = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        let kept = lowered.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(kept))
            .split(separator: " ")
            .joined(separator: " ")
    }
}
