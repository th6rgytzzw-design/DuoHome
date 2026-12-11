import Foundation

/// A game in NVIDIA's public list of GeForce NOW games, with its stores merged into one entry.
struct GFNGame: Identifiable, Hashable {
    /// The GeForce NOW ID of its first available store copy.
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

    /// One entry per title: a game sold on several stores is listed once per store.
    nonisolated private static func parse(_ data: Data) -> [GFNGame] {
        guard let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        var order: [String] = []
        var merged: [String: (game: GFNGame, ids: [String])] = [:]
        for entry in entries {
            guard let title = entry.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
                  let id = entry.id?.value else { continue }
            let key = fold(title)
            let available = (entry.status ?? "AVAILABLE").uppercased() == "AVAILABLE"
            let store = entry.store?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if let existing = merged[key] {
                let old = existing.game
                var stores = old.stores
                if !store.isEmpty && !stores.contains(store) { stores.append(store) }
                // Prefer an available copy's ID.
                let newID = (!old.available && available) ? id : old.id
                merged[key] = (GFNGame(id: newID, title: old.title, publisher: old.publisher ?? entry.publisher,
                                       stores: stores, genres: old.genres.isEmpty ? (entry.genres ?? []) : old.genres,
                                       available: old.available || available, key: key),
                               existing.ids + [id])
            } else {
                order.append(key)
                merged[key] = (GFNGame(id: id, title: title, publisher: entry.publisher,
                                       stores: store.isEmpty ? [] : [store], genres: entry.genres ?? [],
                                       available: available, key: key),
                               [id])
            }
        }
        return order.compactMap { merged[$0]?.game }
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
