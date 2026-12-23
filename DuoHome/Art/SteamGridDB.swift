import Combine
import Foundation
import UIKit

/// SteamGridDB (steamgriddb.com): box art, square tiles, banners and logos for games, found by
/// name. Needs a free API key from steamgriddb.com › Preferences › API, kept in the Keychain.
enum SteamGridDB {
    private static let keychainKey = "steamgriddb.apiKey"
    private static let base = "https://www.steamgriddb.com/api/v2"

    static var apiKey: String { Keychain.get(keychainKey) ?? "" }
    static var isConfigured: Bool { !apiKey.isEmpty }

    static func setAPIKey(_ value: String) {
        Keychain.set(value.trimmingCharacters(in: .whitespacesAndNewlines), for: keychainKey)
    }

    struct Game: Decodable, Identifiable, Hashable {
        let id: Int
        let name: String
        let verified: Bool?
    }

    struct Picture: Decodable, Identifiable, Hashable {
        let id: Int
        let url: String
        let thumb: String
        let width: Int?
        let height: Int?
    }

    enum Failure: LocalizedError {
        case noKey, badKey, unreachable

        var errorDescription: String? {
            switch self {
            case .noKey: return "Add a SteamGridDB API key in Settings › Artwork first."
            case .badKey: return "SteamGridDB didn't accept the API key. Check it in Settings › Artwork."
            case .unreachable: return "Couldn't reach SteamGridDB."
            }
        }
    }

    private struct Envelope<T: Decodable>: Decodable {
        let success: Bool
        let data: T?
    }

    // MARK: Requests

    /// Games whose name matches, best match first.
    static func search(_ term: String) async throws -> [Game] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~ ")
        let encoded = (trimmed.addingPercentEncoding(withAllowedCharacters: allowed) ?? trimmed)
            .replacingOccurrences(of: " ", with: "%20")
        return try await get("/search/autocomplete/\(encoded)", as: [Game].self)
    }

    /// SteamGridDB's game for a Steam app ID (exact, unlike a name search). Nil if it has none.
    static func gameID(steamAppID: Int) async -> Int? {
        (try? await get("/games/steam/\(steamAppID)", as: Game.self))?.id
    }

    /// Images of one kind for a game, best scored first. Static images only, no NSFW or joke art.
    static func images(_ kind: ArtKind, gameID: Int) async throws -> [Picture] {
        var query = "types=static&nsfw=false&humor=false"
        let path: String
        switch kind {
        case .tile:
            path = "/grids/game/\(gameID)"
            query += "&dimensions=512x512,1024x1024"
        case .box:
            path = "/grids/game/\(gameID)"
            query += "&dimensions=600x900,342x482,660x930"
        case .hero:
            path = "/heroes/game/\(gameID)"
        case .logo:
            path = "/logos/game/\(gameID)"
        }
        return try await get("\(path)?\(query)", as: [Picture].self)
    }

    static func download(_ urlString: String) async -> UIImage? {
        guard let url = URL(string: urlString),
              let result = try? await URLSession.shared.data(from: url) else { return nil }
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        return UIImage(data: result.0)
    }

    private static func get<T: Decodable>(_ path: String, as type: T.Type) async throws -> T {
        let key = apiKey
        guard !key.isEmpty else { throw Failure.noKey }
        guard let url = URL(string: base + path) else { throw Failure.unreachable }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure.unreachable
        }
        let data = result.0
        let status = (result.1 as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw Failure.badKey }
        // 404 means "no such game or no images", which is just an empty result.
        if status == 404 { return try JSONDecoder().decode(T.self, from: Data("[]".utf8)) }
        guard let envelope = try? JSONDecoder().decode(Envelope<T>.self, from: data), let value = envelope.data else {
            if let empty = try? JSONDecoder().decode(T.self, from: Data("[]".utf8)) { return empty }
            throw Failure.unreachable
        }
        return value
    }
}

/// Fills in a tile's missing art from SteamGridDB in the background: square tile, box art,
/// banner and logo.
final class ArtFetcher: ObservableObject {
    static let shared = ArtFetcher()

    /// Tiles being looked up right now.
    @Published private(set) var working: Set<UUID> = []
    @Published private(set) var lastMessage: String?

    private init() {}

    /// Looks up the game by name (or its saved SteamGridDB match) and saves any art the tile
    /// doesn't have yet. Returns how many images it added.
    @MainActor
    @discardableResult
    func fillIn(_ itemID: UUID, store: LibraryStore, replacing: Bool = false) async -> Int {
        guard SteamGridDB.isConfigured,
              let item = store.items.first(where: { $0.id == itemID }),
              !working.contains(itemID) else { return 0 }
        working.insert(itemID)
        defer { working.remove(itemID) }

        var gameID = item.steamGridID
        // Games from your Steam library: SteamGridDB knows them by Steam app ID.
        if gameID == nil, let steamAppID = item.steamAppID, let match = await SteamGridDB.gameID(steamAppID: steamAppID) {
            gameID = match
            store.modify(itemID) { $0.steamGridID = match }
        }
        if gameID == nil {
            let query = item.name
            guard let match = try? await SteamGridDB.search(query).first else {
                lastMessage = "SteamGridDB has no match for \(item.name)."
                return 0
            }
            gameID = match.id
            store.modify(itemID) { $0.steamGridID = match.id }
        }
        guard let gameID else { return 0 }

        var added = 0
        for kind in ArtKind.allCases {
            guard let current = store.items.first(where: { $0.id == itemID }) else { break }
            if current.has(kind) && !replacing { continue }
            guard let best = try? await SteamGridDB.images(kind, gameID: gameID).first,
                  let image = await SteamGridDB.download(best.url) else { continue }
            store.updateArt(image, kind: kind, itemID: itemID)
            added += 1
        }
        lastMessage = added > 0 ? "Added \(added) images for \(item.name)." : "No new art for \(item.name)."
        return added
    }

    /// Every game, emulator and cloud game tile that's missing art.
    @MainActor
    func fillInAllGames(store: LibraryStore) async -> Int {
        var total = 0
        let ids = store.items
            .filter { $0.category.isPlayable }
            .filter { !$0.hasBoxArt || !$0.hasHero || !$0.hasLogo || !$0.hasArt }
            .map(\.id)
        for id in ids {
            total += await fillIn(id, store: store)
        }
        lastMessage = total > 0 ? "Added \(total) images." : "Nothing new to add."
        return total
    }
}
