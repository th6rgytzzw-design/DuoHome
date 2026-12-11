import Foundation

/// One store's copy of a game on GeForce NOW. Its ID is the store copy's GeForce NOW ID (the
/// `cmsId` GeForce NOW's own apps launch games with).
struct GFNVariant: Hashable {
    let id: String
    let store: String
    let available: Bool
}

/// A game in NVIDIA's public list of GeForce NOW games, with its stores merged into one entry.
struct GFNGame: Identifiable, Hashable {
    /// The preferred store copy's ID (see `preferredVariant`).
    let id: String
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

/// NVIDIA's public GeForce NOW game list (the JSON behind nvidia.com's game search). It's an
/// unofficial source, so Add › Cloud also takes any name you type. The list (about 400 KB) is
/// cached for a day.
@MainActor
final class GFNCatalog: ObservableObject {
    static let shared = GFNCatalog()

    enum State: Equatable {
        case idle, loading, ready, failed
    }

    @Published private(set) var games: [GFNGame] = []
    @Published private(set) var state: State = .idle

    private static let listURL = URL(string: "https://static.nvidiagrid.net/supported-public-game-list/locales/gfnpc-en-US.json")!
    private static let maxAge: TimeInterval = 24 * 3600

    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("gfn-games.json")
    }

    private init() {}

    /// Loads the list once per launch: from the cache when it's fresh, otherwise from NVIDIA
    /// (falling back to an old cache if NVIDIA can't be reached).
    func load() async {
        guard state == .idle || state == .failed else { return }
        state = .loading
        let cacheURL = Self.cacheURL
        let fresh: Bool = {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: cacheURL.path),
                  let modified = attributes[.modificationDate] as? Date else { return false }
            return Date().timeIntervalSince(modified) < Self.maxAge
        }()

        var data: Data?
        if fresh { data = try? Data(contentsOf: cacheURL) }
        if data == nil, let downloaded = try? await URLSession.shared.data(from: Self.listURL),
           let http = downloaded.1 as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
            data = downloaded.0
            try? downloaded.0.write(to: cacheURL, options: .atomic)
        }
        if data == nil { data = try? Data(contentsOf: cacheURL) }

        guard let data else {
            state = .failed
            return
        }
        let parsed = await Task.detached(priority: .userInitiated) { Self.parse(data) }.value
        games = parsed
        state = parsed.isEmpty ? .failed : .ready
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

    /// One entry per title: the list has one entry per store copy, which become its variants.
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
            return GFNGame(id: best.id, title: group.title, publisher: group.publisher, stores: stores,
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
