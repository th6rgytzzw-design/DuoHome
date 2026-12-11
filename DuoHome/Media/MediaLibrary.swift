import Combine
import Foundation
import SwiftUI

enum ScanState: Equatable {
    case idle
    case working(String)
    case done(String)
    case failed(String)

    var isWorking: Bool {
        if case .working = self { return true }
        return false
    }
}

/// Your TorBox movies and shows: scanning, TMDB matching, caching, watch progress and the browse rows.
final class MediaLibrary: ObservableObject {
    @Published private(set) var titles: [MediaTitle] = [] {
        didSet { cachedSearchIndex = nil }
    }
    @Published private(set) var scanState: ScanState = .idle
    @Published private(set) var progress: [String: WatchProgress] = [:]
    @Published private(set) var lastScan: Date?

    // Settings. Passwords and keys live in the Keychain.
    @Published var server: String = "" { didSet { UserDefaults.standard.set(server, forKey: "media.server") } }
    @Published var username: String = "" { didSet { UserDefaults.standard.set(username, forKey: "media.username") } }
    @Published private(set) var password: String = ""
    @Published private(set) var tmdbKey: String = ""

    private var matchCache: [String: MatchRef] = [:]
    private var cachedSearchIndex: MediaSearchIndex?
    private let libraryURL: URL
    private let progressURL: URL
    private var progressSaveTask: Task<Void, Never>?

    private struct MatchRef: Codable {
        var tmdbID: Int?
    }

    private struct Snapshot: Codable {
        var titles: [MediaTitle]
        var matchCache: [String: MatchRef]
        var lastScan: Date?
    }

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        libraryURL = support.appendingPathComponent("media-library.json")
        progressURL = support.appendingPathComponent("watch-progress.json")

        server = UserDefaults.standard.string(forKey: "media.server") ?? "https://webdav.torbox.app"
        username = UserDefaults.standard.string(forKey: "media.username") ?? "torbox"
        password = Keychain.get("media.password") ?? ""
        tmdbKey = Keychain.get("media.tmdbKey") ?? ""
        load()
    }

    var isConfigured: Bool {
        !server.isEmpty && !username.isEmpty && !password.isEmpty && !tmdbKey.isEmpty
    }

    /// Rescan automatically if it's been a while.
    var needsRefresh: Bool {
        guard let lastScan else { return true }
        return Date().timeIntervalSince(lastScan) > 6 * 3600
    }

    func setPassword(_ value: String) {
        password = value
        Keychain.set(value, for: "media.password")
    }

    func setTMDBKey(_ value: String) {
        tmdbKey = value.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.set(tmdbKey, for: "media.tmdbKey")
    }

    func title(withID id: String) -> MediaTitle? {
        titles.first { $0.id == id }
    }

    /// Built once per library change, so searching as you type stays fast.
    var searchIndex: MediaSearchIndex {
        if let cachedSearchIndex { return cachedSearchIndex }
        let index = MediaSearchIndex(titles: titles)
        cachedSearchIndex = index
        return index
    }

    // MARK: Persistence

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private func load() {
        if let data = try? Data(contentsOf: libraryURL),
           let snapshot = try? Self.decoder.decode(Snapshot.self, from: data) {
            titles = snapshot.titles
            matchCache = snapshot.matchCache
            lastScan = snapshot.lastScan
        }
        if let data = try? Data(contentsOf: progressURL),
           let saved = try? Self.decoder.decode([String: WatchProgress].self, from: data) {
            progress = saved
        }
    }

    private func saveLibrary() {
        let snapshot = Snapshot(titles: titles, matchCache: matchCache, lastScan: lastScan)
        guard let data = try? Self.encoder.encode(snapshot) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }

    private func saveProgressSoon() {
        progressSaveTask?.cancel()
        let snapshot = progress
        let url = progressURL
        progressSaveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let data = try? MediaLibrary.encoder.encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    // MARK: Playback URLs

    private var webDAV: WebDAVClient? {
        WebDAVClient(server: server, username: username, password: password)
    }

    /// A URL VLC can open. If the server redirects to a CDN link, use that directly;
    /// otherwise put the login in the URL so VLC can authenticate.
    func playableURL(for file: MediaFile) async -> URL? {
        guard let dav = webDAV, let direct = dav.url(forPath: file.href) else { return nil }

        var probe = URLRequest(url: direct, timeoutInterval: 20)
        probe.httpMethod = "GET"
        probe.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        probe.setValue(dav.authorizationHeader, forHTTPHeaderField: "Authorization")
        let session = URLSession(configuration: .ephemeral, delegate: RedirectCatcher(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        if let result = try? await session.data(for: probe),
           let http = result.1 as? HTTPURLResponse,
           (300..<400).contains(http.statusCode),
           let location = http.value(forHTTPHeaderField: "Location"),
           let target = URL(string: location, relativeTo: direct)?.absoluteURL {
            return target
        }

        var comps = URLComponents(url: direct, resolvingAgainstBaseURL: false)
        comps?.user = username
        comps?.password = password
        return comps?.url ?? direct
    }

    // MARK: Watch progress

    func savedProgress(for file: MediaFile) -> WatchProgress? {
        progress[file.href]
    }

    func saveProgress(file: MediaFile, position: Double, duration: Double) {
        guard duration > 0 else { return }
        progress[file.href] = WatchProgress(position: position, duration: duration, updatedAt: Date())
        saveProgressSoon()
    }

    func clearProgress(for title: MediaTitle) {
        for file in title.files { progress[file.href] = nil }
        for episode in title.episodes { if let file = episode.file { progress[file.href] = nil } }
        saveProgressSoon()
    }

    /// What Play should do: resume a half-watched file, or for shows move on to the next episode.
    func resumeTarget(for title: MediaTitle) -> ResumeTarget? {
        switch title.kind {
        case .movie, .other:
            guard let file = title.bestFile ?? title.files.first else { return nil }
            let saved = title.files.compactMap { f in progress[f.href].map { (f, $0) } }
                .max { $0.1.updatedAt < $1.1.updatedAt }
            if let saved, saved.1.isStarted {
                return ResumeTarget(file: saved.0, episode: nil, startAt: max(0, saved.1.position - 5), fraction: saved.1.fraction)
            }
            return ResumeTarget(file: file, episode: nil, startAt: 0, fraction: 0)

        case .show:
            let episodes = title.playableEpisodes
            guard let first = episodes.first, let firstFile = first.file else { return nil }
            let watched = episodes.compactMap { ep -> (EpisodeInfo, WatchProgress)? in
                guard let file = ep.file, let p = progress[file.href] else { return nil }
                return (ep, p)
            }
            guard let latest = watched.max(by: { $0.1.updatedAt < $1.1.updatedAt }),
                  let lastFile = latest.0.file else {
                return ResumeTarget(file: firstFile, episode: first, startAt: 0, fraction: 0)
            }
            let lastEpisode = latest.0
            let p = latest.1
            if !p.isFinished {
                return ResumeTarget(file: lastFile, episode: lastEpisode, startAt: max(0, p.position - 5), fraction: p.fraction)
            }
            if let index = episodes.firstIndex(where: { $0.id == lastEpisode.id }), index + 1 < episodes.count,
               let nextFile = episodes[index + 1].file {
                return ResumeTarget(file: nextFile, episode: episodes[index + 1], startAt: 0, fraction: 0)
            }
            return ResumeTarget(file: firstFile, episode: first, startAt: 0, fraction: 0)
        }
    }

    func request(for target: ResumeTarget, in title: MediaTitle) -> PlaybackRequest {
        let sub = target.episode.map { "\($0.code) · \($0.displayName)" }
        return PlaybackRequest(file: target.file, heading: title.title, subheading: sub, startAt: target.startAt)
    }

    func request(for episode: EpisodeInfo, in title: MediaTitle) -> PlaybackRequest? {
        guard let file = episode.file else { return nil }
        let p = progress[file.href]
        let start = (p?.isStarted ?? false) ? max(0, (p?.position ?? 0) - 5) : 0
        return PlaybackRequest(file: file, heading: title.title, subheading: "\(episode.code) · \(episode.displayName)", startAt: start)
    }

    /// The next episode after this file, if the show has one.
    func nextEpisode(after file: MediaFile) -> (MediaTitle, EpisodeInfo)? {
        for title in titles where title.kind == .show {
            let episodes = title.playableEpisodes
            if let index = episodes.firstIndex(where: { $0.file?.href == file.href }) {
                return index + 1 < episodes.count ? (title, episodes[index + 1]) : nil
            }
        }
        return nil
    }

    // MARK: Browse rows

    /// Continue Watching: half-watched titles and shows with a next episode, most recent first,
    /// one entry per title.
    func continueWatching() -> [MediaRowItem] {
        var items: [(Date, MediaRowItem)] = []
        for title in titles {
            let files = title.kind == .show ? title.playableEpisodes.compactMap(\.file) : title.files
            let latest = files.compactMap { progress[$0.href] }.max { $0.updatedAt < $1.updatedAt }
            guard let latest, let target = resumeTarget(for: title) else { continue }
            let inProgress = latest.isStarted
            let nextUp = title.kind == .show && latest.isFinished && target.startAt == 0 && target.episode != nil
                && target.episode?.id != title.playableEpisodes.first?.id
            guard inProgress || nextUp else { continue }
            items.append((latest.updatedAt, MediaRowItem(id: "continue|\(title.id)", title: title, resume: target)))
        }
        return items.sorted { $0.0 > $1.0 }.map { $0.1 }
    }

    /// Home's Watch row: Continue Watching first, then the newest additions that aren't already in it.
    func recentForHome(limit: Int = 16) -> [MediaRowItem] {
        let continuing = Array(continueWatching().prefix(limit))
        let continuingIDs = Set(continuing.map(\.title.id))
        let added = titles
            .filter { $0.kind != .other && !continuingIDs.contains($0.id) }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(max(limit - continuing.count, 0))
            .map { MediaRowItem(id: "home-added|\($0.id)", title: $0, resume: nil) }
        return continuing + added
    }

    func rows() -> [MediaRow] {
        var rows: [MediaRow] = []
        let matched = titles.filter { $0.kind != .other }
        let movies = matched.filter { $0.kind == .movie }
        let shows = matched.filter { $0.kind == .show }

        func items(_ list: [MediaTitle], row: String) -> [MediaRowItem] {
            list.map { MediaRowItem(id: "\(row)|\($0.id)", title: $0, resume: nil) }
        }

        let continueItems = continueWatching()
        if !continueItems.isEmpty {
            rows.append(MediaRow(id: "continue", title: "Continue Watching", style: .wide, items: continueItems))
        }

        let recent = matched.sorted { $0.addedAt > $1.addedAt }.prefix(20)
        if !recent.isEmpty { rows.append(MediaRow(id: "recent", title: "Recently Added", style: .poster, items: items(Array(recent), row: "recent"))) }

        if !movies.isEmpty {
            rows.append(MediaRow(id: "movies", title: "Movies", style: .poster,
                                 items: items(movies.sorted { $0.addedAt > $1.addedAt }, row: "movies")))
        }
        if !shows.isEmpty {
            rows.append(MediaRow(id: "shows", title: "TV Shows", style: .poster,
                                 items: items(shows.sorted { $0.addedAt > $1.addedAt }, row: "shows")))
        }

        let topRated = matched.filter { ($0.rating ?? 0) >= 7.5 }.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }.prefix(20)
        if topRated.count >= 3 {
            rows.append(MediaRow(id: "top", title: "Top Rated", style: .poster, items: items(Array(topRated), row: "top")))
        }

        // Collections like "The Lord of the Rings Collection", oldest first.
        let collections = Dictionary(grouping: movies.filter { $0.collection != nil }) { $0.collection ?? "" }
        // Ties are broken by name so the rows never swap places between redraws.
        let collectionOrder = collections.sorted {
            $0.value.count != $1.value.count ? $0.value.count > $1.value.count : $0.key < $1.key
        }
        for (name, list) in collectionOrder where list.count >= 2 {
            let ordered = list.sorted { ($0.year ?? 0) < ($1.year ?? 0) }
            rows.append(MediaRow(id: "collection-\(name)", title: name, style: .poster, items: items(ordered, row: "collection-\(name)")))
        }

        // Genres, biggest first.
        var genreCounts: [String: Int] = [:]
        for title in matched { for genre in title.genres { genreCounts[genre, default: 0] += 1 } }
        let minimum = matched.count > 30 ? 3 : 1
        for (genre, count) in genreCounts.sorted(by: { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }) where count >= minimum {
            let list = matched.filter { $0.genres.contains(genre) }.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }
            rows.append(MediaRow(id: "genre-\(genre)", title: genre, style: .poster, items: items(list, row: "genre-\(genre)")))
        }

        // Decades.
        let decades = Dictionary(grouping: matched.filter { $0.year != nil }) { (($0.year ?? 0) / 10) * 10 }
        for (decade, list) in decades.sorted(by: { $0.key > $1.key }) where list.count >= 3 {
            let label = decade >= 2000 ? "From the \(decade)s" : "From the '\(String(decade).suffix(2))s"
            rows.append(MediaRow(id: "decade-\(decade)", title: label, style: .poster,
                                 items: items(list.sorted { ($0.rating ?? 0) > ($1.rating ?? 0) }, row: "decade-\(decade)")))
        }

        let others = titles.filter { $0.kind == .other }.sorted { $0.title < $1.title }
        if !others.isEmpty {
            rows.append(MediaRow(id: "other", title: "Other Videos", style: .wide, items: items(others, row: "other")))
        }
        return rows
    }

    // MARK: Scanning

    private struct MovieGroup {
        var parsed: ParsedRelease
        var files: [MediaFile]
    }

    private struct ShowGroup {
        var title: String
        var year: Int?
        var episodes: [(season: Int, episode: Int, file: MediaFile)]
    }

    @MainActor
    func scan() async {
        if scanState.isWorking { return }
        guard isConfigured else {
            scanState = .failed("Add your TorBox login and TMDB key in Settings first.")
            return
        }
        guard let dav = webDAV else {
            scanState = .failed("The server address doesn't look right.")
            return
        }
        let tmdb = TMDBClient(key: tmdbKey)
        scanState = .working("Listing your TorBox files…")

        do {
            let files = try await dav.listVideoFiles()

            // 1. Sort every file into a movie, a show episode, or "other".
            var movieGroups: [String: MovieGroup] = [:]
            var showGroups: [String: ShowGroup] = [:]
            var unknown: [MediaFile] = []
            for file in files {
                let parsed = ReleaseParser.parse(fileName: file.name, folderName: file.folder)
                switch parsed.kind {
                case .episode:
                    let key = parsed.groupKey
                    var group = showGroups[key] ?? ShowGroup(title: parsed.title, year: parsed.year, episodes: [])
                    if group.year == nil { group.year = parsed.year }
                    group.episodes.append((parsed.season ?? 1, parsed.episode ?? 1, file))
                    showGroups[key] = group
                case .movie:
                    let key = parsed.groupKey
                    var group = movieGroups[key] ?? MovieGroup(parsed: parsed, files: [])
                    group.files.append(file)
                    movieGroups[key] = group
                case .unknown:
                    unknown.append(file)
                }
            }

            let old = Dictionary(titles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var built: [String: MediaTitle] = [:]
            let total = movieGroups.count + showGroups.count
            var done = 0

            // 2. Movies.
            for (key, group) in movieGroups {
                done += 1
                scanState = .working("Matching \(done) of \(total) with TMDB…")
                var ref = matchCache[key]
                if ref == nil {
                    let id = try? await tmdb.searchMovie(title: group.parsed.title, year: group.parsed.year)
                    ref = MatchRef(tmdbID: id ?? nil)
                    matchCache[key] = ref
                }
                let added = group.files.compactMap(\.modified).max() ?? Date()
                if let id = ref?.tmdbID {
                    let titleID = "movie-\(id)"
                    if var existing = built[titleID] {
                        existing.files += group.files
                        built[titleID] = existing
                        continue
                    }
                    if var cached = old[titleID] {
                        cached.files = group.files
                        built[titleID] = cached
                    } else if let details = try? await tmdb.movie(id: id) {
                        built[titleID] = MediaTitle(movie: details, files: group.files, addedAt: added)
                    } else {
                        built[titleID] = unmatchedTitle(id: titleID, name: group.parsed.title, year: group.parsed.year, files: group.files, added: added)
                    }
                } else {
                    let titleID = "unmatched-\(key)"
                    built[titleID] = old[titleID].map { var t = $0; t.files = group.files; return t }
                        ?? unmatchedTitle(id: titleID, name: group.parsed.title, year: group.parsed.year, files: group.files, added: added)
                }
            }

            // 3. Shows, with episode names and stills for the seasons you have.
            for (key, group) in showGroups {
                done += 1
                scanState = .working("Matching \(done) of \(total) with TMDB…")
                var ref = matchCache[key]
                if ref == nil {
                    let id = try? await tmdb.searchShow(title: group.title, year: group.year)
                    ref = MatchRef(tmdbID: id ?? nil)
                    matchCache[key] = ref
                }
                let added = group.episodes.compactMap { $0.file.modified }.max() ?? Date()
                guard let id = ref?.tmdbID else {
                    for item in group.episodes {
                        let titleID = "unmatched-\(item.file.href)"
                        let name = "\(group.title) S\(item.season)E\(item.episode)"
                        built[titleID] = unmatchedTitle(id: titleID, name: name, year: nil, files: [item.file], added: added)
                    }
                    continue
                }
                let titleID = "tv-\(id)"
                let cached = old[titleID]
                var episodeMeta: [String: EpisodeInfo] = [:]
                for episode in cached?.episodes ?? [] { episodeMeta[episode.id] = episode }

                let neededSeasons = Set(group.episodes.map { $0.season })
                let knownSeasons = Set((cached?.episodes ?? []).filter { $0.name != nil }.map(\.season))
                for season in neededSeasons.subtracting(knownSeasons).sorted() {
                    if let data = try? await tmdb.season(showID: id, number: season) {
                        for ep in data.episodes {
                            let info = EpisodeInfo(season: season, episode: ep.episodeNumber, name: ep.name, overview: ep.overview,
                                                   stillPath: ep.stillPath, runtime: ep.runtime, airDate: ep.airDate, file: nil)
                            episodeMeta[info.id] = info
                        }
                    }
                }

                var episodes: [EpisodeInfo] = []
                var seen = Set<String>()
                for item in group.episodes.sorted(by: { $0.file.size > $1.file.size }) {
                    let key = "\(item.season)x\(item.episode)"
                    guard seen.insert(key).inserted else { continue }   // keep the biggest copy
                    var info = episodeMeta[key] ?? EpisodeInfo(season: item.season, episode: item.episode)
                    info.file = item.file
                    episodes.append(info)
                }

                if var existing = built[titleID] {
                    let have = Set(existing.episodes.map(\.id))
                    existing.episodes += episodes.filter { !have.contains($0.id) }
                    built[titleID] = existing
                } else if var title = cached {
                    title.episodes = episodes
                    built[titleID] = title
                } else if let details = try? await tmdb.show(id: id) {
                    built[titleID] = MediaTitle(show: details, episodes: episodes, addedAt: added)
                } else {
                    var title = unmatchedTitle(id: titleID, name: group.title, year: group.year, files: [], added: added)
                    title.kind = .show
                    title.episodes = episodes
                    built[titleID] = title
                }
            }

            // 4. Everything else.
            for file in unknown {
                let titleID = "unmatched-\(file.href)"
                built[titleID] = unmatchedTitle(id: titleID, name: ReleaseParser.displayName(for: file.name), year: nil,
                                                files: [file], added: file.modified ?? Date())
            }

            // Keep "Recently Added" stable across rescans.
            for (id, title) in built {
                if let previous = old[id] { built[id]?.addedAt = previous.addedAt } else { built[id]?.addedAt = title.addedAt }
            }

            titles = built.values.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            lastScan = Date()
            saveLibrary()
            let movieCount = titles.filter { $0.kind == .movie }.count
            let showCount = titles.filter { $0.kind == .show }.count
            scanState = .done("\(movieCount) movies and \(showCount) shows from \(files.count) files")
        } catch {
            scanState = .failed(error.localizedDescription)
        }
    }

    private func unmatchedTitle(id: String, name: String, year: Int?, files: [MediaFile], added: Date) -> MediaTitle {
        MediaTitle(id: id, kind: .other, tmdbID: nil, title: name, year: year, files: files, addedAt: added)
    }
}
