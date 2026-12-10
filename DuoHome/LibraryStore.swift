import Combine
import SwiftUI
import UIKit

/// Keeps the library on disk: Documents/library.json plus Documents/Art/<id>.jpg for cover art.
final class LibraryStore: ObservableObject {
    @Published private(set) var items: [LauncherItem] = []

    let fileURL: URL
    private let artDirectory: URL
    private var artCache: [UUID: UIImage] = [:]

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

    /// "All" is sorted by most recently played (like a console home), the other shelves A–Z.
    func items(in shelf: Shelf) -> [LauncherItem] {
        switch shelf {
        case .all:
            return items.sorted { a, b in
                switch (a.lastLaunched, b.lastLaunched) {
                case let (x?, y?): return x > y
                case (.some, .none): return true
                case (.none, .some): return false
                case (.none, .none):
                    return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                }
            }
        case .category(let category):
            return items
                .filter { $0.category == category }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }
    }

    // MARK: Edits

    func upsert(_ item: LauncherItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item
        } else {
            items.append(item)
        }
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: artURL(for: id))
        artCache[id] = nil
        save()
    }

    func markLaunched(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].lastLaunched = Date()
        items[i].launchCount += 1
        save()
    }

    func resetToSamples() {
        for item in items { try? FileManager.default.removeItem(at: artURL(for: item.id)) }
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
        for i in decoded.indices where decoded[i].hasArt {
            decoded[i].hasArt = FileManager.default.fileExists(atPath: artURL(for: decoded[i].id).path)
        }
        items = decoded
        artCache.removeAll()
        save()
        return true
    }

    // MARK: Cover art

    private func artURL(for id: UUID) -> URL {
        artDirectory.appendingPathComponent("\(id.uuidString).jpg")
    }

    func art(for item: LauncherItem) -> UIImage? {
        guard item.hasArt else { return nil }
        if let cached = artCache[item.id] { return cached }
        guard let image = UIImage(contentsOfFile: artURL(for: item.id).path) else { return nil }
        artCache[item.id] = image
        return image
    }

    /// Call before `upsert` so the tile redraws with the new art.
    func setArt(_ image: UIImage?, for id: UUID) {
        let url = artURL(for: id)
        if let image {
            let small = image.resized(maxSide: 768)
            if let data = small.jpegData(compressionQuality: 0.85) {
                try? data.write(to: url, options: .atomic)
                artCache[id] = small
            }
        } else {
            try? FileManager.default.removeItem(at: url)
            artCache[id] = nil
        }
    }
}
