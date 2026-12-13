import Combine
import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// One stretch of play: a tile DuoHome opened, from when it opened to when you came back.
struct PlaySession: Codable, Identifiable, Equatable {
    var id: UUID
    var tileID: UUID
    var start: Date
    var seconds: Double
    /// `DeviceInfo.kind` ("iPhone", later "Mac"), so hours on both add up when they sync.
    var device: String
}

/// How the Games shelves are sorted.
enum GamesSort: String, CaseIterable, Identifiable {
    case recent, mostPlayed

    var id: String { rawValue }
    static let storageKey = "games.sort"

    var title: String {
        switch self {
        case .recent: return "Recently played"
        case .mostPlayed: return "Most played"
        }
    }
}

/// Play time (Phase 16c). DuoHome notes when it opens a tile (any game or app, CloudGear
/// included) and when you come back to DuoHome; the time between is that tile's session. A
/// session over 6 hours counts as 6 (the phone was probably locked mid-game), and one under a
/// minute doesn't count.
///
/// Kept as sessions, not running totals, in Application Support/DuoHome/playtime.json (backups
/// include it), so hours played on the iPhone and the Mac can add up later. Resetting a tile's
/// play time is kept as a date: sessions before it don't count.
final class PlayTime: ObservableObject {
    static let shared = PlayTime()

    static let shortest: TimeInterval = 60
    static let longest: TimeInterval = 6 * 3600

    @Published private(set) var sessions: [PlaySession] = []
    /// Total seconds per tile, worked out once per change.
    @Published private(set) var totals: [UUID: TimeInterval] = [:]

    /// Tile → when its play time was reset.
    private var resets: [UUID: Date] = [:]

    private struct Stored: Codable {
        var sessions: [PlaySession]
        var resets: [String: Date]
    }

    /// The session that's running: set when a tile opens, closed when DuoHome comes back. Kept in
    /// UserDefaults (this device only), so it survives iOS closing DuoHome in the background.
    private struct Pending: Codable {
        var tileID: UUID
        var start: Date
    }

    private static let pendingKey = "playtime.pending"

    static var fileURL: URL {
        BackupPaths.support.appendingPathComponent("playtime.json")
    }

    /// DuoHome went to the background since the running session started (or was closed by iOS
    /// and opened again, which counts too).
    private var wentAway = false

    private init() {
        load()
        // A session was running when DuoHome was last closed: it was away.
        wentAway = pending != nil
    }

    // MARK: Sessions

    /// A tile was just opened from DuoHome.
    func began(_ tileID: UUID) {
        // Opened something else without coming back first: the earlier one ends now.
        if pending != nil && wentAway { finishPending(at: Date()) }
        let start = Date()
        pending = Pending(tileID: tileID, start: start)
        wentAway = false
        #if canImport(UIKit)
        // Links (CloudGear, RewindBox, Shortcuts) can hand over before the launch call returns,
        // so DuoHome may already be in the background here.
        if UIApplication.shared.applicationState == .background { wentAway = true }
        // If DuoHome is still in front a few seconds later, the other app never took over.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, !self.wentAway, self.pending?.start == start,
                  UIApplication.shared.applicationState == .active else { return }
            self.pending = nil
        }
        #endif
    }

    /// DuoHome went to the background.
    func appWentAway() {
        if pending != nil { wentAway = true }
    }

    /// DuoHome is in front again: the running session (if any) ends now.
    func appBecameActive() {
        guard pending != nil, wentAway else { return }
        finishPending(at: Date())
    }

    private func finishPending(at end: Date) {
        guard let running = pending else { return }
        pending = nil
        let length = min(end.timeIntervalSince(running.start), Self.longest)
        guard length >= Self.shortest else { return }
        sessions.append(PlaySession(id: UUID(), tileID: running.tileID, start: running.start,
                                    seconds: length, device: DeviceInfo.kind))
        recount()
        save()
    }

    private var pending: Pending? {
        get {
            guard let data = UserDefaults.standard.data(forKey: Self.pendingKey) else { return nil }
            return try? JSONDecoder().decode(Pending.self, from: data)
        }
        set {
            if let newValue, let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: Self.pendingKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pendingKey)
            }
        }
    }

    // MARK: Questions

    func total(for tileID: UUID) -> TimeInterval { totals[tileID] ?? 0 }

    func sessionCount(for tileID: UUID) -> Int {
        sessions.filter { $0.tileID == tileID && counts($0) }.count
    }

    /// Since Monday (the start of this week where you are).
    var weekStart: Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date().addingTimeInterval(-7 * 86_400)
    }

    func thisWeek(for tileID: UUID) -> TimeInterval {
        let start = weekStart
        return sessions.filter { $0.tileID == tileID && $0.start >= start && counts($0) }.reduce(0) { $0 + $1.seconds }
    }

    /// This week's hours, and the most played tiles this week, most first.
    func week() -> (total: TimeInterval, top: [(tileID: UUID, seconds: TimeInterval)]) {
        let start = weekStart
        var byTile: [UUID: TimeInterval] = [:]
        for session in sessions where session.start >= start && counts(session) {
            byTile[session.tileID, default: 0] += session.seconds
        }
        let total = byTile.values.reduce(0, +)
        let top = byTile.sorted { $0.value > $1.value }.map { (tileID: $0.key, seconds: $0.value) }
        return (total, top)
    }

    var hasAnySessions: Bool { !sessions.isEmpty }

    // MARK: Changes

    /// The tile's editor: Reset play time.
    func reset(_ tileID: UUID) {
        resets[tileID] = Date()
        sessions.removeAll { $0.tileID == tileID }
        SyncLedger.shared.touch(.playTimeReset, tileID.uuidString)
        recount()
        save()
    }

    private func counts(_ session: PlaySession) -> Bool {
        guard let reset = resets[session.tileID] else { return true }
        return session.start >= reset
    }

    private func recount() {
        var result: [UUID: TimeInterval] = [:]
        for session in sessions where counts(session) {
            result[session.tileID, default: 0] += session.seconds
        }
        totals = result
    }

    // MARK: Disk

    private func load() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: Self.fileURL),
           let stored = try? decoder.decode(Stored.self, from: data) {
            sessions = stored.sessions
            var map: [UUID: Date] = [:]
            for (key, value) in stored.resets {
                if let id = UUID(uuidString: key) { map[id] = value }
            }
            resets = map
        }
        recount()
    }

    private func save() {
        var stringResets: [String: Date] = [:]
        for (key, value) in resets { stringResets[key.uuidString] = value }
        let stored = Stored(sessions: sessions, resets: stringResets)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(stored) else { return }
        try? FileManager.default.createDirectory(at: BackupPaths.support, withIntermediateDirectories: true)
        try? data.write(to: Self.fileURL, options: .atomic)
    }
}

// MARK: - Formatting

enum PlayTimeFormat {
    /// "12 h", "1 h 20 min", "45 min", or "Under a minute".
    static func short(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "Under a minute" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        if hours >= 10 || rest == 0 { return "\(Int((seconds / 3600).rounded())) h" }
        return "\(hours) h \(rest) min"
    }

    /// `short`, or "None" for nothing.
    static func shortOrNone(_ seconds: TimeInterval) -> String {
        seconds > 0 ? short(seconds) : "None"
    }

    /// Steam's minutes as hours ("40 h", "1.5 h", "25 min").
    static func steam(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let hours = Double(minutes) / 60
        if hours >= 10 { return "\(Int(hours.rounded())) h" }
        let tenths = (hours * 10).rounded() / 10
        return tenths == tenths.rounded() ? "\(Int(tenths)) h" : String(format: "%.1f h", tenths)
    }
}
