import Combine
import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A movie or episode file saved on the phone, or on its way.
struct DownloadItem: Codable, Identifiable, Hashable {
    enum State: String, Codable {
        /// Waiting to start (or to try again after a dropped connection).
        case queued
        case downloading
        case paused
        case failed
        case done
    }

    /// The file's WebDAV path, like `MediaFile.href`.
    var id: String { file.href }
    var file: MediaFile
    var titleID: String
    /// "1x2" for an episode.
    var episodeID: String?
    var state: State
    var bytesWritten: Int64 = 0
    var totalBytes: Int64
    /// The saved file's name in the Downloads folder.
    var localName: String?
    var addedAt: Date
    var completedAt: Date?
    var error: String?
    /// Tries since the last success, for retrying after dropped connections.
    var attempts = 0

    var isActive: Bool { state == .queued || state == .downloading }

    /// The season, for an episode ("2x4" → 2).
    var season: Int? {
        guard let episodeID, let part = episodeID.split(separator: "x").first else { return nil }
        return Int(part)
    }

    /// The episode number, for an episode ("2x4" → 4).
    var episodeNumber: Int? {
        guard let episodeID, let part = episodeID.split(separator: "x").last else { return nil }
        return Int(part)
    }
}

/// Downloads shown together in the Guide: a movie, or the episodes of one season.
struct DownloadGroup: Identifiable {
    let id: String
    let titleID: String
    let season: Int?
    let items: [DownloadItem]
    let startedAt: Date

    static func key(for item: DownloadItem) -> String {
        item.season.map { "\(item.titleID)#s\($0)" } ?? item.id
    }

    /// Downloading first, then waiting, then saved; episodes in order within each.
    static func order(_ a: DownloadItem, _ b: DownloadItem) -> Bool {
        func rank(_ item: DownloadItem) -> Int {
            switch item.state {
            case .downloading: return 0
            case .queued: return 1
            default: return 2
            }
        }
        if rank(a) != rank(b) { return rank(a) < rank(b) }
        return (a.episodeNumber ?? 0, a.addedAt) < (b.episodeNumber ?? 0, b.addedAt)
    }
}

enum DownloadTimeLeft: Equatable {
    /// Not enough to go on yet.
    case estimating
    /// No new bytes for a while (no connection, or waiting for Wi-Fi).
    case waiting
    case seconds(Double)

    var text: String {
        switch self {
        case .estimating: return "Working out time left…"
        case .waiting: return "Waiting for a connection…"
        case .seconds(let seconds):
            if seconds < 60 { return "Less than a minute left" }
            let minutes = Int((seconds / 60).rounded(.up))
            if minutes < 60 { return "About \(minutes) min left" }
            // Over an hour, to the nearest 5 minutes.
            let rounded = Int((Double(minutes) / 5).rounded()) * 5
            let h = rounded / 60, m = rounded % 60
            return m == 0 ? "About \(h) hr left" : "About \(h) hr \(m) min left"
        }
    }
}

/// Which copy of a movie Download saves when there's more than one.
enum DownloadVersion: String, CaseIterable, Identifiable {
    case best, smallest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .best: return "Best quality (biggest file)"
        case .smallest: return "Smallest file"
        }
    }
}

/// Offline movies and shows: saves the original files from TorBox with a background download,
/// which keeps going when you switch apps or lock the phone and picks up again after a dropped
/// connection. Downloaded files play in the same VLC player with no connection.
///
/// One background `URLSession` for the whole app; each task carries its file's WebDAV path in
/// `taskDescription`, so tasks still running from an earlier launch find their download again.
final class Downloads: NSObject, ObservableObject {
    static let shared = Downloads()
    static let sessionID = "com.duohome.app.downloads"

    /// Every download, by the file's WebDAV path. Changes when a download is added, finishes,
    /// pauses, fails or is removed (progress is in `written`).
    @Published private(set) var items: [String: DownloadItem] = [:]
    /// Bytes saved so far for downloads in progress, updated about twice a second.
    @Published private(set) var written: [String: Int64] = [:]

    @Published var wifiOnly: Bool {
        didSet { UserDefaults.standard.set(wifiOnly, forKey: Keys.wifiOnly) }
    }
    @Published var version: DownloadVersion {
        didSet { UserDefaults.standard.set(version.rawValue, forKey: Keys.version) }
    }

    /// Builds the links to TorBox (it has the login). Set when the app starts.
    weak var media: MediaLibrary?
    /// iOS hands this over when it wakes DuoHome for finished background downloads.
    var backgroundCompletion: (() -> Void)?

    private enum Keys {
        static let wifiOnly = "downloads.wifiOnly"
        static let version = "downloads.version"
    }

    let folder: URL
    private let resumeFolder: URL
    private let stateURL: URL
    private let delegateQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.name = "DuoHome downloads"
        return queue
    }()

    // Only touched on `delegateQueue`.
    private var lastProgress: [String: Date] = [:]
    private var finished: [String: Result<(name: String, size: Int64), DownloadFailure>] = [:]

    private var retryTasks: [String: Task<Void, Never>] = [:]
    private var reconciled = false

    // Download speed, for the time left (main thread only).
    /// Recent (time, bytes saved) readings for each download in progress, newest last.
    private var speedSamples: [String: [(time: Date, bytes: Int64)]] = [:]
    /// When each download last got new bytes.
    private var lastBytesAt: [String: Date] = [:]
    /// When each download was (re)started, to tell "just started" from "stuck".
    private var startedAt: [String: Date] = [:]
    /// How far back the speed is worked out from.
    static let speedWindow: TimeInterval = 30

    struct DownloadFailure: Error {
        let message: String
        /// The saved link no longer works (an expired CDN link): start again with a new one.
        let restart: Bool
    }

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.sessionID)
        config.isDiscretionary = false
        #if os(iOS)
        config.sessionSendsLaunchEvents = true
        #endif
        // Big files: two at a time is plenty, and keeps a season from fighting itself.
        config.httpMaximumConnectionsPerHost = 2
        config.timeoutIntervalForRequest = 120
        return URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
    }()

    private override init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        folder = support.appendingPathComponent("Downloads", isDirectory: true)
        resumeFolder = folder.appendingPathComponent(".resume", isDirectory: true)
        stateURL = support.appendingPathComponent("downloads.json")
        wifiOnly = UserDefaults.standard.object(forKey: Keys.wifiOnly) as? Bool ?? true
        version = DownloadVersion(rawValue: UserDefaults.standard.string(forKey: Keys.version) ?? "") ?? .best
        super.init()
        for url in [folder, resumeFolder, OfflineArt.folder] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        // Gigabytes of video don't belong in the iCloud backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = folder
        try? excluded.setResourceValues(values)
        load()
    }

    // MARK: Looking things up

    func item(for file: MediaFile) -> DownloadItem? { items[file.href] }

    func isDownloaded(_ file: MediaFile) -> Bool { items[file.href]?.state == .done }

    /// The saved copy, if it's finished and still there.
    func localURL(for file: MediaFile) -> URL? {
        guard let item = items[file.href], item.state == .done, let name = item.localName else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 0…1 for a download that has started.
    func fraction(for item: DownloadItem) -> Double {
        if item.state == .done { return 1 }
        let done = written[item.id] ?? item.bytesWritten
        let total = item.totalBytes > 0 ? item.totalBytes : item.file.size
        return total > 0 ? min(Double(done) / Double(total), 1) : 0
    }

    func items(forTitle id: String) -> [DownloadItem] {
        items.values.filter { $0.titleID == id }
    }

    /// Titles with downloads, most recently added first.
    var titleIDs: [String] {
        let latest = Dictionary(grouping: items.values, by: \.titleID)
            .mapValues { $0.map(\.addedAt).max() ?? .distantPast }
        return latest.sorted { $0.value > $1.value }.map(\.key)
    }

    /// The bytes downloads take up on the phone, finished and partial.
    var bytesUsed: Int64 {
        items.values.reduce(0) { total, item in
            total + (item.state == .done ? item.totalBytes : (written[item.id] ?? item.bytesWritten))
        }
    }

    static var freeSpace: Int64? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    /// The copy of a movie Download saves: one already saved or on its way, otherwise the
    /// biggest or smallest (Settings › Downloads).
    func preferredFile(for title: MediaTitle) -> MediaFile? {
        if let existing = title.files.first(where: { items[$0.href] != nil }) { return existing }
        switch version {
        case .best: return title.bestFile ?? title.files.first
        case .smallest: return title.files.min { $0.size < $1.size } ?? title.files.first
        }
    }

    // MARK: Starting, pausing and removing

    /// Downloads a file (or resumes it). Returns a message for the user when it can't start.
    @MainActor
    @discardableResult
    func download(_ file: MediaFile, title: MediaTitle, episode: EpisodeInfo? = nil) async -> String? {
        if let existing = items[file.href] {
            switch existing.state {
            case .done, .queued, .downloading: return nil
            case .paused, .failed:
                items[file.href]?.attempts = 0
                await start(file.href)
                return nil
            }
        }
        if let message = spaceProblem(for: [file]) { return message }
        items[file.href] = DownloadItem(file: file, titleID: title.id, episodeID: episode?.id, state: .queued,
                                        totalBytes: file.size, addedAt: Date())
        save()
        await start(file.href)
        Task.detached(priority: .utility) { await OfflineArt.save(for: title, episodes: episode.map { [$0] } ?? []) }
        return nil
    }

    /// Every episode of a season that isn't saved yet (paused ones carry on).
    @MainActor
    @discardableResult
    func download(season: Int, of title: MediaTitle) async -> String? {
        let episodes = title.episodes(inSeason: season).filter { episode in
            guard let file = episode.file else { return false }
            return items[file.href]?.state != .done && items[file.href]?.isActive != true
        }
        guard !episodes.isEmpty else { return nil }
        let newFiles = episodes.compactMap(\.file).filter { items[$0.href] == nil }
        if let message = spaceProblem(for: newFiles) { return message }
        for episode in episodes {
            guard let file = episode.file else { continue }
            if items[file.href] == nil {
                items[file.href] = DownloadItem(file: file, titleID: title.id, episodeID: episode.id, state: .queued,
                                                totalBytes: file.size, addedAt: Date())
            } else {
                items[file.href]?.attempts = 0
            }
        }
        save()
        for episode in episodes {
            if let file = episode.file { await start(file.href) }
        }
        Task.detached(priority: .utility) { await OfflineArt.save(for: title, episodes: episodes) }
        return nil
    }

    private func spaceProblem(for files: [MediaFile]) -> String? {
        let needed = files.reduce(Int64(0)) { $0 + max($1.size, 0) }
        // Keep a gigabyte free for everything else.
        guard needed > 0, let free = Self.freeSpace, needed + 1_000_000_000 > free else { return nil }
        let format = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        return "Not enough space: this needs \(format(needed)) and \(format(max(free, 0))) is free."
    }

    @MainActor
    private func start(_ href: String) async {
        guard var item = items[href] else { return }
        retryTasks[href]?.cancel()
        retryTasks[href] = nil
        // Not twice.
        let running = await session.allTasks.contains { $0.taskDescription == href && $0.state == .running }
        if running {
            items[href]?.state = .downloading
            return
        }
        resetSpeed(for: href)
        if let data = resumeData(for: href) {
            removeResumeData(for: href)
            let task = session.downloadTask(withResumeData: data)
            task.taskDescription = href
            task.resume()
            item.state = .downloading
            item.error = nil
            items[href] = item
            save()
            return
        }
        // The app was woken in the background before the library was loaded: try again when it
        // opens (reconnect()).
        guard let media else { return }
        guard var request = await media.downloadRequest(for: item.file) else {
            items[href]?.state = .failed
            items[href]?.error = "Couldn't make a link to this file. Check your TorBox login in Settings."
            save()
            return
        }
        guard items[href] != nil else { return }   // removed while the link was made
        request.allowsCellularAccess = !wifiOnly
        request.allowsExpensiveNetworkAccess = !wifiOnly
        let task = session.downloadTask(with: request)
        task.taskDescription = href
        if item.totalBytes > 0 { task.countOfBytesClientExpectsToReceive = item.totalBytes }
        task.resume()
        item.state = .downloading
        item.error = nil
        written[href] = 0
        items[href] = item
        save()
    }

    /// Stops a download, keeping what's saved so far to carry on later.
    @MainActor
    func pause(_ href: String) async {
        guard items[href]?.isActive == true else { return }
        retryTasks[href]?.cancel()
        retryTasks[href] = nil
        items[href]?.state = .paused
        save()
        clearSpeed(for: href)
        for task in await session.allTasks where task.taskDescription == href {
            if let download = task as? URLSessionDownloadTask {
                let data = await download.cancelByProducingResumeData()
                if let data { saveResumeData(data, for: href) }
            } else {
                task.cancel()
            }
        }
    }

    @MainActor
    func resume(_ href: String) async {
        guard let item = items[href], item.state == .paused || item.state == .failed else { return }
        items[href]?.attempts = 0
        await start(item.id)
    }

    /// Removes a download, finished or not, and its file.
    @MainActor
    func remove(_ href: String) async {
        guard let item = items[href] else { return }
        retryTasks[href]?.cancel()
        retryTasks[href] = nil
        items[href] = nil
        written[href] = nil
        clearSpeed(for: href)
        save()
        for task in await session.allTasks where task.taskDescription == href { task.cancel() }
        removeResumeData(for: href)
        if let name = item.localName {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
        // The title's art goes with its last download.
        if items.values.allSatisfy({ $0.titleID != item.titleID }), let title = media?.title(withID: item.titleID) {
            OfflineArt.remove(for: title)
        }
    }

    @MainActor
    func removeAll() async {
        for href in Array(items.keys) { await remove(href) }
    }

    // MARK: Speed and time left

    private func resetSpeed(for href: String) {
        speedSamples[href] = nil
        lastBytesAt[href] = nil
        startedAt[href] = Date()
    }

    private func clearSpeed(for href: String) {
        speedSamples[href] = nil
        lastBytesAt[href] = nil
        startedAt[href] = nil
    }

    private func recordSpeed(_ href: String, bytes: Int64, at time: Date) {
        var list = speedSamples[href] ?? []
        // Started over (a new link): the old readings don't count.
        if let last = list.last, bytes < last.bytes { list.removeAll() }
        if list.last?.bytes != bytes { lastBytesAt[href] = time }
        list.append((time: time, bytes: bytes))
        // Keep one reading from just before the window, so the window is always full.
        while list.count > 2, time.timeIntervalSince(list[1].time) > Self.speedWindow { list.removeFirst() }
        speedSamples[href] = list
        if startedAt[href] == nil { startedAt[href] = time }
    }

    /// Bytes a second over the last ~30 seconds, once there are at least 5 seconds to go on.
    /// Quiet time since the last reading counts, so a stall slows the estimate down.
    func speed(for href: String, now: Date = Date()) -> Double? {
        guard let list = speedSamples[href], let first = list.first, let last = list.last,
              last.time.timeIntervalSince(first.time) >= 5 else { return nil }
        let from = max(first.time, now.addingTimeInterval(-Self.speedWindow * 1.5))
        let elapsed = now.timeIntervalSince(from)
        guard elapsed > 0 else { return nil }
        // Bytes since `from` (readings are steps, so take the last one at or before it).
        let base = list.last { $0.time <= from }?.bytes ?? first.bytes
        return max(Double(last.bytes - base), 0) / elapsed
    }

    /// Downloads in progress, gathered for the Guide's card: one group per movie, and one per
    /// season of a show (with any of that season's episodes already saved in the same batch).
    /// Only while something is actually downloading (waiting or paused ones don't count).
    var activeGroups: [DownloadGroup] {
        let downloading = items.values.filter { $0.state == .downloading }
        guard !downloading.isEmpty else { return [] }
        let active = items.values.filter { $0.isActive }
        var groups: [String: [DownloadItem]] = [:]
        for item in active { groups[DownloadGroup.key(for: item), default: []].append(item) }
        // Only groups with something downloading right now.
        let keys = Set(downloading.map(DownloadGroup.key(for:)))
        return keys.compactMap { key -> DownloadGroup? in
            guard let running = groups[key], let first = running.first else { return nil }
            let batchStart = running.map(\.addedAt).min() ?? Date()
            // Episodes from the same season saved since this batch started count toward "4 of 10".
            let saved = first.episodeID == nil ? [] : items.values.filter {
                $0.state == .done && DownloadGroup.key(for: $0) == key && ($0.completedAt ?? .distantPast) >= batchStart
            }
            let all = (running + saved).sorted { DownloadGroup.order($0, $1) }
            return DownloadGroup(id: key, titleID: first.titleID, season: first.season, items: all, startedAt: batchStart)
        }
        .sorted { $0.startedAt < $1.startedAt }
    }

    /// Saved and total bytes over a group, for its progress bar.
    func progress(of group: DownloadGroup) -> (done: Int64, total: Int64) {
        group.items.reduce((done: Int64(0), total: Int64(0))) { sum, item in
            let total = item.totalBytes > 0 ? item.totalBytes : max(item.file.size, 0)
            let done = item.state == .done ? total : min(written[item.id] ?? item.bytesWritten, total)
            return (sum.done + done, sum.total + total)
        }
    }

    /// What the Guide's card says about time: an estimate, or why there isn't one yet.
    func timeLeft(for group: DownloadGroup, now: Date = Date()) -> DownloadTimeLeft {
        let running = group.items.filter(\.isActive)
        let speeds = running.compactMap { speed(for: $0.id, now: now) }
        let lastBytes = running.compactMap { lastBytesAt[$0.id] }.max()
        let started = running.compactMap { startedAt[$0.id] }.min()
        // Nothing new for 20 seconds (or nothing at all 20 seconds after starting): it's waiting.
        if let since = lastBytes ?? started, now.timeIntervalSince(since) > 20 { return .waiting }
        let bytesPerSecond = speeds.reduce(0, +)
        guard !speeds.isEmpty, bytesPerSecond > 1 else { return .estimating }
        let remaining = running.reduce(Int64(0)) { sum, item in
            let total = item.totalBytes > 0 ? item.totalBytes : max(item.file.size, 0)
            return sum + max(total - (written[item.id] ?? item.bytesWritten), 0)
        }
        return .seconds(Double(remaining) / bytesPerSecond)
    }

    // MARK: Launch

    /// iOS woke DuoHome for finished background downloads: reconnect the session so their
    /// events arrive.
    func wake() {
        _ = session
    }

    /// Reconnects to downloads still running from before, and restarts any that were cut off
    /// (the app was closed, or iOS stopped it). Called when the app starts.
    @MainActor
    func reconnect() async {
        guard !reconciled else { return }
        reconciled = true
        _ = session
        // Downloads stopped while the app was closed report in (with what they'd saved) just
        // after the session reconnects; give them a moment so they carry on rather than start over.
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        let running = Set(await session.allTasks.compactMap(\.taskDescription))
        for (href, item) in items where item.isActive && !running.contains(href) && retryTasks[href] == nil {
            await start(href)
        }
    }

    // MARK: Finishing (main thread)

    @MainActor
    private func complete(_ href: String, outcome: Result<(name: String, size: Int64), DownloadFailure>?,
                          error: Error?, resumeData: Data?) {
        guard var item = items[href] else {
            // Removed while it finished: don't keep the file.
            if case .success(let saved)? = outcome {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(saved.name))
            }
            return
        }
        // Keep how far it got, for "Paused 34%" and the space it takes.
        if let soFar = written.removeValue(forKey: href) { item.bytesWritten = soFar }
        clearSpeed(for: href)
        if case .success(let saved)? = outcome {
            item.state = .done
            item.localName = saved.name
            item.totalBytes = saved.size
            item.bytesWritten = saved.size
            item.completedAt = Date()
            item.error = nil
            item.attempts = 0
            items[href] = item
            save()
            return
        }
        // Paused on purpose: pause() keeps the resume data.
        if item.state == .paused {
            items[href] = item
            save()
            return
        }

        if let resumeData { saveResumeData(resumeData, for: href) }
        if case .failure(let failure)? = outcome, failure.restart {
            // An expired link: start over with a new one, if it was resuming an old one.
            removeResumeData(for: href)
        }
        item.attempts += 1
        let message: String
        if case .failure(let failure)? = outcome {
            message = failure.message
        } else if let error {
            message = error.localizedDescription
        } else {
            message = "The download stopped."
        }
        if item.attempts <= 5 {
            // A dropped connection: try again in a little while, picking up where it stopped.
            item.state = .queued
            item.error = message
            items[href] = item
            save()
            let delay = UInt64(min(item.attempts * 15, 60)) * 1_000_000_000
            retryTasks[href] = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let self, self.items[href]?.state == .queued else { return }
                await self.start(href)
            }
        } else {
            item.state = .failed
            item.error = message
            items[href] = item
            save()
        }
    }

    // MARK: Saving

    private func load() {
        guard let data = try? Data(contentsOf: stateURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let list = try? decoder.decode([DownloadItem].self, from: data) else { return }
        items = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A finished file that's gone (deleted by iOS or by hand) counts as not downloaded.
        for (href, item) in items where item.state == .done {
            let exists = item.localName.map { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) } ?? false
            if !exists { items[href] = nil }
        }
    }

    private func save() {
        let list = Array(items.values)
        let url = stateURL
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(list) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func resumeURL(for href: String) -> URL {
        resumeFolder.appendingPathComponent(Self.stableName(href) + ".resume")
    }

    private func resumeData(for href: String) -> Data? { try? Data(contentsOf: resumeURL(for: href)) }

    private func saveResumeData(_ data: Data, for href: String) {
        try? data.write(to: resumeURL(for: href), options: .atomic)
    }

    private func removeResumeData(for href: String) {
        try? FileManager.default.removeItem(at: resumeURL(for: href))
    }

    /// A short name that's always the same for the same path (FNV-1a).
    static func stableName(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    /// The saved file's name: a hash of its path, keeping the extension VLC goes by.
    static func localName(for href: String) -> String {
        let decoded = href.removingPercentEncoding ?? href
        let ext = (decoded as NSString).pathExtension.lowercased()
        return "dl-" + stableName(href) + (ext.isEmpty ? "" : "." + ext)
    }
}

// MARK: - Background session

extension Downloads: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let href = downloadTask.taskDescription else { return }
        let now = Date()
        if let last = lastProgress[href], now.timeIntervalSince(last) < 0.5 { return }
        lastProgress[href] = now
        DispatchQueue.main.async { [weak self] in
            guard let self, self.items[href] != nil else { return }
            self.recordSpeed(href, bytes: totalBytesWritten, at: now)
            self.written[href] = totalBytesWritten
            if self.items[href]?.state == .queued { self.items[href]?.state = .downloading }
            if totalBytesExpectedToWrite > 0, self.items[href]?.totalBytes != totalBytesExpectedToWrite {
                self.items[href]?.totalBytes = totalBytesExpectedToWrite
            }
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let href = downloadTask.taskDescription else { return }
        // The file has to be moved before this returns.
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let expired = [401, 403, 404, 410].contains(http.statusCode)
            finished[href] = .failure(DownloadFailure(message: "The server answered with error \(http.statusCode).",
                                                      restart: expired))
            return
        }
        let name = Self.localName(for: href)
        let destination = folder.appendingPathComponent(name)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            let size = (try? FileManager.default.attributesOfItem(atPath: destination.path)[.size] as? Int64) ?? 0
            finished[href] = .success((name: name, size: size))
        } catch {
            finished[href] = .failure(DownloadFailure(message: "Couldn't save the file: \(error.localizedDescription)",
                                                      restart: false))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let href = task.taskDescription else { return }
        lastProgress[href] = nil
        let outcome = finished.removeValue(forKey: href)
        let resumeData = (error as NSError?)?.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        Task { @MainActor [weak self] in
            self?.complete(href, outcome: outcome, error: error, resumeData: resumeData)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async { [weak self] in
            self?.backgroundCompletion?()
            self?.backgroundCompletion = nil
        }
    }
}

// MARK: - Offline art

/// Posters, backdrops, logos and episode stills saved for downloaded titles, so their pages look
/// right with no connection. `TMDBImage.url` hands out the saved copy whenever there is one.
enum OfflineArt {
    static let folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DuoHome/Downloads/Art", isDirectory: true)

    private static let lock = NSLock()
    /// Saved file names, by TMDB path ("/abc.jpg" → ["w342-abc.jpg", …]).
    private static var saved: [String: Set<String>] = loadSaved()

    /// The sizes the app shows each kind of picture at.
    private static let posterSizes = ["w342"]
    private static let backdropSizes = ["w1280", "w780"]
    private static let logoSizes = ["w500"]
    private static let stillSizes = ["w300"]

    private static func fileName(path: String, size: String) -> String {
        size + "-" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).replacingOccurrences(of: "/", with: "_")
    }

    private static func loadSaved() -> [String: Set<String>] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        var result: [String: Set<String>] = [:]
        for name in names {
            guard let dash = name.firstIndex(of: "-") else { continue }
            let path = "/" + name[name.index(after: dash)...]
            result[path, default: []].insert(name)
        }
        return result
    }

    /// The saved copy of a picture: the size asked for, or any other size of it.
    static func localURL(path: String, size: String) -> URL? {
        lock.lock()
        defer { lock.unlock() }
        guard let names = saved[path], !names.isEmpty else { return nil }
        let exact = fileName(path: path, size: size)
        let name = names.contains(exact) ? exact : names.sorted().first!
        return folder.appendingPathComponent(name)
    }

    private static func isSaved(_ name: String, path: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return saved[path]?.contains(name) ?? false
    }

    private static func markSaved(_ name: String, path: String) {
        lock.lock()
        saved[path, default: []].insert(name)
        lock.unlock()
    }

    private static func wanted(for title: MediaTitle, episodes: [EpisodeInfo]) -> [(path: String, size: String)] {
        var list: [(path: String, size: String)] = []
        func add(_ path: String?, _ sizes: [String]) {
            guard let path, !path.isEmpty else { return }
            for size in sizes { list.append((path: path, size: size)) }
        }
        add(title.posterPath, posterSizes)
        add(title.backdropPath, backdropSizes)
        add(title.logoPath, logoSizes)
        for episode in episodes { add(episode.stillPath, stillSizes) }
        return list
    }

    /// Saves the pictures a downloaded title's page and rows use.
    static func save(for title: MediaTitle, episodes: [EpisodeInfo]) async {
        for (path, size) in wanted(for: title, episodes: episodes) {
            let name = fileName(path: path, size: size)
            if isSaved(name, path: path) { continue }
            guard let remote = URL(string: "https://image.tmdb.org/t/p/\(size)\(path)"),
                  let (data, response) = try? await URLSession.shared.data(from: remote),
                  (response as? HTTPURLResponse)?.statusCode ?? 200 < 300, !data.isEmpty else { continue }
            let url = folder.appendingPathComponent(name)
            if (try? data.write(to: url, options: .atomic)) != nil {
                markSaved(name, path: path)
            }
        }
    }

    /// Deletes a title's saved pictures (after its last download is removed).
    static func remove(for title: MediaTitle) {
        let paths = [title.posterPath, title.backdropPath, title.logoPath].compactMap { $0 }
            + title.episodes.compactMap(\.stillPath)
        lock.lock()
        var names: [String] = []
        for path in paths {
            names += saved[path].map(Array.init) ?? []
            saved[path] = nil
        }
        lock.unlock()
        for name in names {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }
}
