import Foundation

/// This copy of DuoHome: what kind of device it runs on, and an ID made once per install. Play
/// time sessions and change records carry them, so the iPhone's and Mac's copies can tell their
/// own changes apart when they're merged (Phase 17).
enum DeviceInfo {
    private static let idKey = "device.id"

    /// "iPhone" or "Mac".
    static var kind: String {
        #if os(macOS)
        return "Mac"
        #else
        return "iPhone"
        #endif
    }

    /// Made the first time it's asked for, and kept (it isn't part of backups).
    static var id: String {
        if let saved = UserDefaults.standard.string(forKey: idKey), !saved.isEmpty { return saved }
        let made = UUID().uuidString
        UserDefaults.standard.set(made, forKey: idKey)
        return made
    }
}

/// Last-changed times for the things the iPhone and Mac apps will share: tiles, watch progress,
/// Live TV favorites, the Wishlist, Browser bookmarks, themes and play time resets. Each is
/// recorded by kind and ID, with removals kept as "deleted" marks, so two copies can be merged item
/// by item later, newest change winning (Phase 17). Phase 16 only records them; nothing syncs.
///
/// Kept in Application Support/DuoHome/sync-ledger.json, which backups include.
final class SyncLedger {
    static let shared = SyncLedger()

    enum Kind: String, Codable, CaseIterable {
        case tile, watchProgress, liveFavorite, wishlist, bookmark, theme, playTimeReset
    }

    struct Stamp: Codable, Equatable {
        var changedAt: Date
        var deleted: Bool
        /// `DeviceInfo.kind` of the device that made the change.
        var device: String
    }

    static var fileURL: URL {
        BackupPaths.support.appendingPathComponent("sync-ledger.json")
    }

    private var stamps: [String: [String: Stamp]] = [:]
    private let lock = NSLock()
    private var saveScheduled = false
    private let queue = DispatchQueue(label: "DuoHome.SyncLedger", qos: .utility)

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? Self.decoder.decode([String: [String: Stamp]].self, from: data) {
            stamps = saved
        }
    }

    // MARK: Recording

    /// Something was added or changed.
    func touch(_ kind: Kind, _ id: String) {
        mark(kind, id, deleted: false)
    }

    /// Something was removed.
    func remove(_ kind: Kind, _ id: String) {
        mark(kind, id, deleted: true)
    }

    /// Compares a list before and after a change and records what was added, changed or removed.
    func record<T: Identifiable & Equatable>(_ kind: Kind, from old: [T], to new: [T]) where T.ID: CustomStringConvertible {
        guard old != new else { return }
        var before: [String: T] = [:]
        for item in old { before[item.id.description] = item }
        var seen = Set<String>()
        for item in new {
            let key = item.id.description
            seen.insert(key)
            if before[key] != item { touch(kind, key) }
        }
        for key in before.keys where !seen.contains(key) {
            remove(kind, key)
        }
    }

    func stamp(_ kind: Kind, _ id: String) -> Stamp? {
        lock.lock()
        defer { lock.unlock() }
        return stamps[kind.rawValue]?[id]
    }

    /// How many records there are, for Settings › Backup.
    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return stamps.values.reduce(0) { $0 + $1.count }
    }

    /// A restore replaced the file on disk: read it again.
    func reload() {
        lock.lock()
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? Self.decoder.decode([String: [String: Stamp]].self, from: data) {
            stamps = saved
        } else {
            stamps = [:]
        }
        lock.unlock()
    }

    private func mark(_ kind: Kind, _ id: String, deleted: Bool) {
        guard !id.isEmpty else { return }
        lock.lock()
        stamps[kind.rawValue, default: [:]][id] = Stamp(changedAt: Date(), deleted: deleted, device: DeviceInfo.kind)
        let shouldSchedule = !saveScheduled
        saveScheduled = true
        lock.unlock()
        if shouldSchedule {
            queue.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.save() }
        }
    }

    private func save() {
        lock.lock()
        let snapshot = stamps
        saveScheduled = false
        lock.unlock()
        guard let data = try? Self.encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: BackupPaths.support, withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }

    /// Writes any change still waiting (before a backup).
    func saveNow() {
        queue.sync { save() }
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
