import Combine
import SwiftUI
import UIKit

/// Keeps the library on disk: Documents/library.json plus Documents/Art for each tile's art
/// (<id>.jpg tile art, <id>-box.jpg, <id>-hero.jpg and <id>-logo.png).
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [LauncherItem] = []

    let fileURL: URL
    private let artDirectory: URL
    private var artCache: [String: UIImage] = [:]

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = docs.appendingPathComponent("library.json")
        artDirectory = docs.appendingPathComponent("Art", isDirectory: true)
        try? FileManager.default.createDirectory(at: artDirectory, withIntermediateDirectories: true)
        load()
    }

    // MARK: Loading and saving

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? Self.decoder.decode([LauncherItem].self, from: data) {
            items = decoded
        } else {
            items = LauncherItem.samples
            save()
        }
    }

    private func save() {
        guard let data = try? Self.encoder.encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: Queries

    func contains(_ id: UUID) -> Bool {
        items.contains { $0.id == id }
    }

    /// The tiles on a shelf (see `Shelf.contains`). The Games tab's shelves are sorted by most
    /// recently played, like a console home (or by play time, with Most played); the app, media
    /// and emulator kinds A–Z.
    func items(in shelf: Shelf, sort: GamesSort = .recent) -> [LauncherItem] {
        let matching = items.filter { shelf.contains($0) }
        switch shelf {
        case .category(let category) where category != .game && category != .cloud:
            // Apps, media and emulators: A–Z.
            return matching.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        default:
            switch sort {
            case .recent:
                // The Games shelves (and games and cloud games anywhere): most recently played
                // first, like a console.
                return matching.sorted(by: Self.recentFirst)
            case .mostPlayed:
                // Most played (Phase 16c): DuoHome's play time, then how often it was opened,
                // then most recent.
                let totals = PlayTime.shared.totals
                return matching.sorted { a, b in
                    let ta = totals[a.id] ?? 0
                    let tb = totals[b.id] ?? 0
                    if ta != tb { return ta > tb }
                    if a.launchCount != b.launchCount { return a.launchCount > b.launchCount }
                    return Self.recentFirst(a, b)
                }
            }
        }
    }

    /// Played ones first, most recent first; never-played ones after them, A–Z.
    private static func recentFirst(_ a: LauncherItem, _ b: LauncherItem) -> Bool {
        switch (a.lastLaunched, b.lastLaunched) {
        case let (x?, y?): return x > y
        case (.some, .none): return true
        case (.none, .some): return false
        case (.none, .none):
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: Edits

    func upsert(_ item: LauncherItem) {
        var changed = item
        changed.modifiedAt = Date()
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = changed
        } else {
            items.append(changed)
        }
        SyncLedger.shared.touch(.tile, item.id.uuidString)
        save()
    }

    /// Adds several new tiles with one save (your Steam library, Phase 16b). Tiles already in the
    /// library are left alone.
    func addMany(_ newItems: [LauncherItem]) {
        let now = Date()
        var added = 0
        for var item in newItems where !items.contains(where: { $0.id == item.id }) {
            item.modifiedAt = now
            items.append(item)
            SyncLedger.shared.touch(.tile, item.id.uuidString)
            added += 1
        }
        if added > 0 { save() }
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        removeAllArt(for: id)
        SyncLedger.shared.remove(.tile, id.uuidString)
        save()
    }

    /// A tile was opened from DuoHome: last played, times played, and the start of a play time
    /// session (it ends when you come back to DuoHome).
    func markLaunched(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].lastLaunched = Date()
        items[i].launchCount += 1
        items[i].modifiedAt = Date()
        SyncLedger.shared.touch(.tile, id.uuidString)
        save()
        PlayTime.shared.began(id)
    }

    func resetToSamples() {
        for item in items { removeAllArt(for: item.id) }
        artCache.removeAll()
        items = LauncherItem.samples
        save()
    }

    /// Replaces the library with a backup exported from Settings. Cover art isn't part of the backup.
    @discardableResult
    func importLibrary(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url),
              var decoded = try? Self.decoder.decode([LauncherItem].self, from: data) else { return false }
        for i in decoded.indices {
            for kind in ArtKind.allCases where decoded[i].has(kind) {
                let exists = FileManager.default.fileExists(atPath: artURL(for: decoded[i].id, kind: kind).path)
                decoded[i].setHas(kind, exists)
            }
        }
        items = decoded
        artCache.removeAll()
        for item in decoded { SyncLedger.shared.touch(.tile, item.id.uuidString) }
        save()
        return true
    }

    // MARK: Art

    private func artURL(for id: UUID, kind: ArtKind) -> URL {
        switch kind {
        case .tile: return artDirectory.appendingPathComponent("\(id.uuidString).jpg")
        case .box: return artDirectory.appendingPathComponent("\(id.uuidString)-box.jpg")
        case .hero: return artDirectory.appendingPathComponent("\(id.uuidString)-hero.jpg")
        case .logo: return artDirectory.appendingPathComponent("\(id.uuidString)-logo.png")
        }
    }

    private func cacheKey(_ id: UUID, _ kind: ArtKind) -> String { "\(id.uuidString)-\(kind.rawValue)" }

    private func removeAllArt(for id: UUID) {
        for kind in ArtKind.allCases {
            try? FileManager.default.removeItem(at: artURL(for: id, kind: kind))
            artCache[cacheKey(id, kind)] = nil
        }
    }

    /// One kind of art, if the tile has it.
    func art(for item: LauncherItem, kind: ArtKind) -> UIImage? {
        guard item.has(kind) else { return nil }
        let key = cacheKey(item.id, kind)
        if let cached = artCache[key] { return cached }
        guard let image = UIImage(contentsOfFile: artURL(for: item.id, kind: kind).path) else { return nil }
        artCache[key] = image
        return image
    }

    /// The tile's square art.
    func art(for item: LauncherItem) -> UIImage? {
        art(for: item, kind: .tile)
    }

    /// What a tile shows: its tile art, or its box art cropped to fit.
    func tileImage(for item: LauncherItem) -> UIImage? {
        art(for: item, kind: .tile) ?? art(for: item, kind: .box)
    }

    /// What fills the screen behind a selected tile: its banner, then its tile art.
    func backdropImage(for item: LauncherItem) -> UIImage? {
        art(for: item, kind: .hero) ?? art(for: item, kind: .tile)
    }

    /// Writes (or with nil, removes) one kind of art. Call before `upsert` so the tile redraws.
    func setArt(_ image: UIImage?, for id: UUID, kind: ArtKind = .tile) {
        let url = artURL(for: id, kind: kind)
        let key = cacheKey(id, kind)
        guard let image else {
            try? FileManager.default.removeItem(at: url)
            artCache[key] = nil
            return
        }
        let scaled = image.resized(maxSide: kind.maxSide)
        let data = kind.usesPNG ? scaled.pngData() : scaled.jpegData(compressionQuality: 0.86)
        guard let data else { return }
        try? data.write(to: url, options: .atomic)
        artCache[key] = scaled
    }

    /// Sets art on a tile that's already in the library and saves it.
    func updateArt(_ image: UIImage?, kind: ArtKind, itemID: UUID) {
        guard let i = items.firstIndex(where: { $0.id == itemID }) else { return }
        setArt(image, for: itemID, kind: kind)
        items[i].setHas(kind, image != nil)
        items[i].modifiedAt = Date()
        SyncLedger.shared.touch(.tile, itemID.uuidString)
        save()
    }

    /// Updates a saved tile in place (for example its SteamGridDB match).
    func modify(_ id: UUID, _ change: (inout LauncherItem) -> Void) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items[i]
        change(&updated)
        guard updated != items[i] else { return }
        updated.modifiedAt = Date()
        items[i] = updated
        SyncLedger.shared.touch(.tile, id.uuidString)
        save()
    }
}
