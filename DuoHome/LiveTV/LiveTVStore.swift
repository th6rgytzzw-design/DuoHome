import Combine
import Foundation
import SwiftUI

/// How streams are asked for: `/live/…/<id>.ts` or `.m3u8`.
enum LiveStreamFormat: String, CaseIterable, Identifiable {
    case automatic, ts, hls

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return "Automatic"
        case .ts: return "MPEG-TS (.ts)"
        case .hls: return "HLS (.m3u8)"
        }
    }
}

enum LiveLoadState: Equatable {
    case idle
    case loading(String)
    case loaded(String)
    case failed(String)

    var isLoading: Bool {
        if case .loading = self { return true }
        return false
    }

    var message: String? {
        switch self {
        case .idle: return nil
        case .loading(let text), .loaded(let text), .failed(let text): return text
        }
    }
}

/// A group of channels on the Live TV page: your favorites, recently watched, everything, or one
/// of the provider's categories.
enum LiveGroup: Hashable, Identifiable {
    case favorites, recents, all
    case category(LiveCategory)

    var id: String {
        switch self {
        case .favorites: return "favorites"
        case .recents: return "recents"
        case .all: return "all"
        case .category(let category): return "category-\(category.id)"
        }
    }

    var title: String {
        switch self {
        case .favorites: return "Favorites"
        case .recents: return "Recently Watched"
        case .all: return "All Channels"
        case .category(let category): return category.name
        }
    }

    var symbol: String {
        switch self {
        case .favorites: return "star.fill"
        case .recents: return "clock.arrow.circlepath"
        case .all: return "square.grid.3x3.fill"
        case .category: return "tv"
        }
    }
}

/// Live TV: the provider login, the channel list (cached on disk), favorites, recently watched
/// and now/next from the provider's short guide. Owns the live player.
final class LiveTVStore: ObservableObject {
    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let server = "live.server"
        static let username = "live.username"
        static let password = "live.password"
        /// The Phase 9 switch ("More than one stream at once"), read once to set the limit.
        static let twoStreams = "live.twoStreams"
        static let streamLimit = "live.streamLimit"
        static let format = "live.format"
        static let offset = "live.guideOffsetHours"
        static let favorites = "live.favorites"
        static let recents = "live.recents"
        static let guideSource = "live.guideSource"
    }

    // MARK: Settings (the password lives in the Keychain)

    @Published var server: String { didSet { Self.defaults.set(server, forKey: Keys.server) } }
    @Published var username: String { didSet { Self.defaults.set(username, forKey: Keys.username) } }
    @Published private(set) var password: String
    /// How many streams DuoHome may open at once (1 to 4). With 2 or more, a channel can start
    /// behind the one on screen and the full-screen channel list can preview the highlighted
    /// channel; the quad box gets as many boxes as this allows.
    @Published var streamLimit: Int {
        didSet {
            // (Setting the property inside its own didSet doesn't call didSet again.)
            if !(1...Self.maxStreams).contains(streamLimit) {
                streamLimit = min(max(streamLimit, 1), Self.maxStreams)
            }
            Self.defaults.set(streamLimit, forKey: Keys.streamLimit)
        }
    }
    static let maxStreams = 4
    /// More than one stream at once.
    var allowsTwoStreams: Bool { streamLimit >= 2 }
    @Published var format: LiveStreamFormat { didSet { Self.defaults.set(format.rawValue, forKey: Keys.format) } }
    /// Moves every guide time by whole hours, for providers whose guide is in the wrong time zone.
    @Published var guideOffsetHours: Int {
        didSet {
            Self.defaults.set(guideOffsetHours, forKey: Keys.offset)
            shortEPG = [:]
            epgExpiry = [:]
            // Read the downloaded guide again with the new times.
            if !guide.isEmpty { Task { @MainActor [weak self] in await self?.loadGuide(reparse: true) } }
        }
    }

    // MARK: Channels

    @Published private(set) var categories: [LiveCategory] = []
    @Published private(set) var channels: [LiveChannel] = [] {
        didSet { rebuildIndex() }
    }
    @Published private(set) var account: XtreamAccount?
    @Published private(set) var state: LiveLoadState = .idle
    @Published private(set) var lastFetch: Date?
    @Published private(set) var favorites: [Int]
    @Published private(set) var recents: [Int]
    /// Now and next from `get_short_epg`, by stream ID.
    @Published private(set) var shortEPG: [Int: [LiveProgram]] = [:]
    /// The provider's full XMLTV guide, by guide channel ID (lowercased), from two hours ago to
    /// a day and a half ahead.
    @Published private(set) var guide: [String: [LiveProgram]] = [:]
    @Published private(set) var guideState: LiveLoadState = .idle
    /// When the guide file was downloaded.
    @Published private(set) var guideUpdated: Date?

    private(set) var channelByID: [Int: LiveChannel] = [:]
    private var byCategory: [String: [LiveChannel]] = [:]
    /// The login the cached channels came from.
    private var cacheSource: String?

    private var epgExpiry: [Int: Date] = [:]
    private var epgQueue: [Int] = []
    private var epgInFlight: Set<Int> = []
    private var epgRunning = 0

    private let cacheURL: URL

    let player = LivePlayer()

    private struct Cache: Codable {
        var source: String
        var categories: [LiveCategory]
        var channels: [LiveChannel]
        var account: XtreamAccount?
        var fetchedAt: Date
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        cacheURL = support.appendingPathComponent("livetv-channels.json")

        let defaults = Self.defaults
        server = defaults.string(forKey: Keys.server) ?? ""
        username = defaults.string(forKey: Keys.username) ?? ""
        password = Keychain.get(Keys.password) ?? ""
        // Streams at once replaced the two-stream switch: on (the default) becomes 2, off 1.
        if let saved = defaults.object(forKey: Keys.streamLimit) as? Int {
            streamLimit = min(max(saved, 1), Self.maxStreams)
        } else {
            streamLimit = (defaults.object(forKey: Keys.twoStreams) as? Bool ?? true) ? 2 : 1
        }
        format = LiveStreamFormat(rawValue: defaults.string(forKey: Keys.format) ?? "") ?? .automatic
        guideOffsetHours = defaults.integer(forKey: Keys.offset)
        favorites = (defaults.array(forKey: Keys.favorites) as? [Int]) ?? []
        recents = (defaults.array(forKey: Keys.recents) as? [Int]) ?? []

        loadCache()
        player.store = self
    }

    func setPassword(_ value: String) {
        password = value
        Keychain.set(value, for: Keys.password)
    }

    /// A pasted M3U or API link fills in the address, username and password. Returns whether it
    /// was one.
    @discardableResult
    func applyPastedLink(_ text: String) -> Bool {
        guard let found = XtreamClient.credentials(fromLink: text) else { return false }
        server = found.server
        username = found.username
        setPassword(found.password)
        return true
    }

    var client: XtreamClient? {
        guard var client = XtreamClient(server: server, username: username, password: password) else { return nil }
        client.serverTimeZone = account?.timeZone.flatMap { TimeZone(identifier: $0) }
        return client
    }

    var isConfigured: Bool { client != nil }

    private var sourceKey: String? {
        guard let client else { return nil }
        return "\(client.base)|\(client.username)"
    }

    /// The channels shown belong to the login in Settings.
    var channelsMatchLogin: Bool { cacheSource != nil && cacheSource == sourceKey }

    /// Reload the channel list: first time, after a login change, or twice a day.
    var needsRefresh: Bool {
        guard isConfigured else { return false }
        guard channelsMatchLogin, let lastFetch else { return true }
        return Date().timeIntervalSince(lastFetch) > 12 * 3600
    }

    // MARK: Loading

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let cache = try? decoder.decode(Cache.self, from: data) else { return }
        categories = cache.categories
        channels = cache.channels
        account = cache.account
        lastFetch = cache.fetchedAt
        cacheSource = cache.source
    }

    private func saveCache() {
        guard let source = cacheSource, let lastFetch else { return }
        let cache = Cache(source: source, categories: categories, channels: channels, account: account, fetchedAt: lastFetch)
        let url = cacheURL
        Task.detached(priority: .utility) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(cache) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    /// Signs in, then loads the categories and channels.
    @MainActor
    func refresh() async {
        guard let client else {
            state = .failed(XtreamError.notConfigured.errorDescription ?? "")
            return
        }
        guard !state.isLoading else { return }
        let source = "\(client.base)|\(client.username)"
        state = .loading(channels.isEmpty || !channelsMatchLogin ? "Signing in…" : "Refreshing channels…")
        do {
            let account = try await client.account()
            let status = account.status.lowercased()
            if ["expired", "banned", "disabled"].contains(status) {
                throw XtreamError.accountInactive(account.status)
            }
            self.account = account
            state = .loading("Loading channels…")
            async let loadedCategories = client.categories()
            async let loadedChannels = client.channels()
            let (newCategories, newChannels) = try await (loadedCategories, loadedChannels)
            if cacheSource != source {
                shortEPG = [:]
                epgExpiry = [:]
            }
            categories = newCategories
            channels = newChannels
            cacheSource = source
            lastFetch = Date()
            saveCache()
            let groupCount = groups.count - 3
            state = .loaded("\(newChannels.count) channels in \(groupCount) \(groupCount == 1 ? "category" : "categories")")
        } catch {
            state = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            return
        }
        // The guide is read for the channels in the list, so read it again for the new one.
        await loadGuide(reparse: true)
    }

    // MARK: TV guide (XMLTV)

    /// Downloads the provider's XMLTV guide when it's missing or more than 8 hours old (or
    /// `force`), and reads it in the background. `reparse` reads the file already on disk again
    /// (new channels, a new time offset).
    @MainActor
    func loadGuide(force: Bool = false, reparse: Bool = false) async {
        guard let client, let url = client.xmltvURL, channelsMatchLogin, !channels.isEmpty else { return }
        guard !guideState.isLoading else { return }
        let source = "\(client.base)|\(client.username)"
        let file = Self.guideFileURL
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let modified = attributes?[.modificationDate] as? Date
        let fileMatches = modified != nil && Self.defaults.string(forKey: Keys.guideSource) == source
        let stale = !fileMatches || Date().timeIntervalSince(modified ?? .distantPast) > 8 * 3600

        if force || stale {
            guideState = .loading("Downloading the TV guide…")
            do {
                try await Self.downloadGuide(from: url)
                Self.defaults.set(source, forKey: Keys.guideSource)
            } catch {
                if !fileMatches {
                    guide = [:]
                    guideUpdated = nil
                    let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                    guideState = .failed("Couldn't download the TV guide. \(reason) Now and next still come from the provider channel by channel.")
                    return
                }
                // Keep using the guide already on disk.
            }
        } else if !guide.isEmpty && !reparse {
            return
        }

        guideState = .loading("Reading the TV guide…")
        let wanted = Set(channels.compactMap(\.guideKey))
        let offset = TimeInterval(guideOffsetHours * 3600)
        let parsed = await Task.detached(priority: .userInitiated) {
            XMLTVParser.parse(file: file, wanted: wanted, offset: offset)
        }.value
        guide = parsed
        guideUpdated = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if parsed.isEmpty {
            guideState = .failed(wanted.isEmpty
                ? "Your provider's channels don't name their guide entries, so now and next come from the provider channel by channel."
                : "The TV guide has no shows for your channels right now.")
        } else {
            guideState = .loaded("Guide for \(parsed.count) channels")
        }
    }

    // MARK: Groups

    private func rebuildIndex() {
        var byID: [Int: LiveChannel] = [:]
        var grouped: [String: [LiveChannel]] = [:]
        for channel in channels {
            byID[channel.id] = channel
            for id in channel.categoryIDs { grouped[id, default: []].append(channel) }
        }
        channelByID = byID
        byCategory = grouped
    }

    /// Favorites, Recently Watched, All Channels, then the provider's categories that have
    /// channels, in the provider's order.
    var groups: [LiveGroup] {
        [.favorites, .recents, .all] + categories
            .filter { !(byCategory[$0.id]?.isEmpty ?? true) }
            .map { LiveGroup.category($0) }
    }

    func channels(in group: LiveGroup) -> [LiveChannel] {
        switch group {
        case .favorites: return favorites.compactMap { channelByID[$0] }
        case .recents: return recents.compactMap { channelByID[$0] }
        case .all: return channels
        case .category(let category): return byCategory[category.id] ?? []
        }
    }

    func channel(withID id: Int) -> LiveChannel? { channelByID[id] }

    // MARK: Favorites and recently watched

    func isFavorite(_ channel: LiveChannel) -> Bool { favorites.contains(channel.id) }

    func toggleFavorite(_ channel: LiveChannel) {
        if let index = favorites.firstIndex(of: channel.id) {
            favorites.remove(at: index)
            SyncLedger.shared.remove(.liveFavorite, String(channel.id))
        } else {
            favorites.append(channel.id)
            SyncLedger.shared.touch(.liveFavorite, String(channel.id))
        }
        Self.defaults.set(favorites, forKey: Keys.favorites)
    }

    func addRecent(_ channel: LiveChannel) {
        recents.removeAll { $0 == channel.id }
        recents.insert(channel.id, at: 0)
        if recents.count > 30 { recents.removeLast(recents.count - 30) }
        Self.defaults.set(recents, forKey: Keys.recents)
    }

    func clearFavorites() {
        for id in favorites { SyncLedger.shared.remove(.liveFavorite, String(id)) }
        favorites = []
        Self.defaults.set(favorites, forKey: Keys.favorites)
    }

    func clearRecents() {
        recents = []
        Self.defaults.set(recents, forKey: Keys.recents)
    }

    // MARK: Streams

    /// "ts" unless the account only allows HLS (or the setting says otherwise).
    var streamExtension: String {
        switch format {
        case .ts: return "ts"
        case .hls: return "m3u8"
        case .automatic:
            let formats = account?.formats ?? []
            if formats.isEmpty || formats.contains("ts") { return "ts" }
            return formats.contains("m3u8") ? "m3u8" : "ts"
        }
    }

    func streamURL(for channel: LiveChannel) -> URL? {
        client?.streamURL(channelID: channel.id, ext: streamExtension)
    }

    // MARK: Now and next

    /// What's known about a channel's shows, earliest first: the XMLTV guide, or the provider's
    /// short guide for channels the XMLTV guide misses.
    func programs(for channel: LiveChannel) -> [LiveProgram] {
        let fromGuide = channel.guideKey.flatMap { guide[$0] } ?? []
        if let last = fromGuide.last, last.end > Date() { return fromGuide }
        return shortEPG[channel.id] ?? fromGuide
    }

    /// The XMLTV guide has the show on now for this channel.
    private func guideCoversNow(_ channel: LiveChannel) -> Bool {
        guard let key = channel.guideKey, let list = guide[key] else { return false }
        let now = Date()
        return list.contains { $0.isOn(at: now) }
    }

    func nowAndNext(for channel: LiveChannel, at date: Date) -> (now: LiveProgram?, next: LiveProgram?) {
        let list = programs(for: channel)
        if let index = list.firstIndex(where: { $0.isOn(at: date) }) {
            return (list[index], index + 1 < list.count ? list[index + 1] : nil)
        }
        return (nil, list.first { $0.start > date })
    }

    /// Asks the provider for a channel's now and next, unless it's already known. Requests queue
    /// up (newest first, three at a time), so scrolling a long list doesn't flood the server.
    func requestEPG(for channel: LiveChannel) {
        if guideCoversNow(channel) { return }
        let id = channel.id
        if let expiry = epgExpiry[id], expiry > Date() { return }
        if epgInFlight.contains(id) { return }
        epgQueue.removeAll { $0 == id }
        epgQueue.append(id)
        // Rows scrolled past long ago drop off the queue.
        if epgQueue.count > 40 { epgQueue.removeFirst(epgQueue.count - 40) }
        pumpEPG()
    }

    private func pumpEPG() {
        while epgRunning < 3, let id = epgQueue.popLast() {
            epgRunning += 1
            epgInFlight.insert(id)
            Task { @MainActor [weak self] in
                await self?.fetchEPG(id)
            }
        }
    }

    @MainActor
    private func fetchEPG(_ id: Int) async {
        defer {
            epgRunning -= 1
            epgInFlight.remove(id)
            pumpEPG()
        }
        guard let client else { return }
        let offset = TimeInterval(guideOffsetHours * 3600)
        do {
            let list = try await client.shortEPG(streamID: id, limit: 6).map { $0.shifted(by: offset) }
            let now = Date()
            shortEPG[id] = list
            // Ask again when the current show ends (or in half an hour if there's nothing on now).
            let current = list.first { $0.isOn(at: now) }
            epgExpiry[id] = current?.end ?? now.addingTimeInterval(30 * 60)
        } catch {
            epgExpiry[id] = Date().addingTimeInterval(10 * 60)
        }
    }
}
