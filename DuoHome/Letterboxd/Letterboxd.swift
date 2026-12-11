import Combine
import Foundation

/// What DuoHome knows about one film from Letterboxd: your rating, when you last logged it and
/// whether you liked it. Each part keeps when it was set, so the newer of the feed and the
/// export wins.
struct LetterboxdRecord: Codable, Hashable {
    var name: String
    var year: Int?
    /// 0.5…5 in half stars; nil when it was logged without a rating.
    var rating: Double?
    var ratedAt: Date?
    /// The day you last logged it ("2026-03-03"), as Letterboxd gives it.
    var watched: String?
    var rewatch: Bool?
    var liked: Bool?
    var likedAt: Date?

    /// Takes whatever `other` knows that's newer (ties go to `other`).
    mutating func merge(_ other: LetterboxdRecord) {
        if let rating = other.rating, self.rating == nil || (other.ratedAt ?? .distantPast) >= (ratedAt ?? .distantPast) {
            self.rating = rating
            ratedAt = other.ratedAt
        }
        if let watched = other.watched, watched >= (self.watched ?? "") {
            self.watched = watched
            if let rewatch = other.rewatch { self.rewatch = rewatch }
        }
        if let liked = other.liked, self.liked == nil || (other.likedAt ?? .distantPast) >= (likedAt ?? .distantPast) {
            self.liked = liked
            likedAt = other.likedAt
        }
    }

    /// "★★★½"
    var stars: String? {
        guard let rating, rating > 0 else { return nil }
        let halves = Int((rating * 2).rounded())
        return String(repeating: "★", count: halves / 2) + (halves % 2 == 1 ? "½" : "")
    }

    /// "Mar 3, 2026"
    var watchedText: String? {
        guard let watched, let date = LetterboxdFormat.dayFormatter.date(from: watched) else { return nil }
        return LetterboxdFormat.displayDayFormatter.string(from: date)
    }
}

/// Your Letterboxd ratings on movie pages (Phase 12).
///
/// Two sources, merged by TMDB ID:
/// - **Your RSS feed** (`letterboxd.com/<username>/rss/`): your last ~50 diary entries, each with
///   your rating, watched date, rewatch and like flags and the film's TMDB ID. Read on launch and
///   every few hours; everything seen is kept, so ratings build up over time.
/// - **A one-time import of your Letterboxd export** (the ZIP, its unzipped folder, or its CSV
///   files): `ratings.csv`, `diary.csv` and `likes/films.csv`. Those have no TMDB IDs, so films
///   are matched by title and year, first to your library, then with a TMDB search.
///
/// Newer wins: an export rating set after a feed entry beats it, and the other way round.
@MainActor
final class Letterboxd: ObservableObject {
    static let shared = Letterboxd()

    /// Every film with Letterboxd data, by TMDB ID.
    @Published private(set) var films: [Int: LetterboxdRecord] = [:]
    @Published private(set) var feedReadAt: Date?
    @Published private(set) var feedMessage: String?
    @Published private(set) var isReadingFeed = false
    @Published private(set) var importedAt: Date?
    @Published private(set) var importMessage: String?
    /// "Matching 120 of 812…" while the export is matched to TMDB.
    @Published private(set) var matchMessage: String?
    @Published private(set) var isMatching = false
    /// Export films TMDB couldn't find, as "Name (Year)".
    @Published private(set) var unmatched: [String] = []
    @Published private(set) var exportCount = 0

    /// Typing here changes nothing else; the saved feed entries are only replaced once a
    /// different member's feed is actually read.
    @Published var username: String {
        didSet {
            UserDefaults.standard.set(username.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.username)
        }
    }

    /// Reads the library and the TMDB key for matching the export. Set when the app starts.
    weak var media: MediaLibrary?

    /// How often the feed is read again.
    static let feedInterval: TimeInterval = 3 * 3600

    private enum Keys {
        static let username = "letterboxd.username"
    }

    private struct Stored: Codable {
        var feed: [Int: LetterboxdRecord] = [:]
        /// Whose feed `feed` came from (lowercased).
        var feedOwner: String?
        /// The export, by "name|year" until it's matched.
        var export: [String: LetterboxdRecord] = [:]
        /// Export films matched to TMDB: "name|year" → TMDB ID.
        var matches: [String: Int] = [:]
        /// Export films TMDB had nothing for.
        var misses: [String] = []
        var feedReadAt: Date?
        var importedAt: Date?
        var importSummary: String?
    }

    private var data = Stored()
    private let url: URL
    private var matchTask: Task<Void, Never>?

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        url = support.appendingPathComponent("letterboxd.json")
        // The username the user gave when this was built; it can be changed in Settings.
        username = UserDefaults.standard.string(forKey: Keys.username) ?? "AChawluk"
        load()
    }

    // MARK: Looking things up

    func record(for title: MediaTitle) -> LetterboxdRecord? {
        guard title.kind == .movie, let id = title.tmdbID else { return nil }
        return films[id]
    }

    /// Opens on Letterboxd: it sends `/tmdb/<id>/` on to the film's page.
    static func filmURL(tmdbID: Int) -> URL? {
        URL(string: "https://letterboxd.com/tmdb/\(tmdbID)/")
    }

    var ratedCount: Int { films.values.filter { $0.rating != nil }.count }

    /// Library movies that have a Letterboxd rating.
    func ratedInLibrary(_ titles: [MediaTitle]) -> Int {
        titles.filter { $0.kind == .movie && $0.tmdbID.flatMap { films[$0]?.rating } != nil }.count
    }

    // MARK: The feed

    /// Reads the feed now and then every few hours while the app is open.
    func keepFeedFresh() async {
        while !Task.isCancelled {
            if feedReadAt.map({ Date().timeIntervalSince($0) > Self.feedInterval }) ?? true {
                await readFeed()
            }
            try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
        }
    }

    func readFeed() async {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !isReadingFeed else { return }
        guard let encoded = name.lowercased().addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let feedURL = URL(string: "https://letterboxd.com/\(encoded)/rss/") else {
            feedMessage = "That username doesn't look right."
            return
        }
        isReadingFeed = true
        defer { isReadingFeed = false }
        var request = URLRequest(url: feedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("application/rss+xml, application/xml;q=0.9, */*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (body, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                feedMessage = http.statusCode == 404
                    ? "Letterboxd has no member called \(name)."
                    : "Letterboxd answered with error \(http.statusCode)."
                return
            }
            let entries = LetterboxdFeedParser.parse(body)
            // Someone else's feed: start again from their entries.
            if data.feedOwner != name.lowercased() {
                data.feed = [:]
                data.feedOwner = name.lowercased()
            }
            var withIDs = 0
            for entry in entries {
                guard let id = entry.tmdbID else { continue }
                withIDs += 1
                var record = data.feed[id] ?? LetterboxdRecord(name: entry.record.name, year: entry.record.year)
                record.merge(entry.record)
                data.feed[id] = record
            }
            data.feedReadAt = Date()
            feedReadAt = data.feedReadAt
            feedMessage = entries.isEmpty
                ? "The feed had no diary entries."
                : "Read \(withIDs) diary \(withIDs == 1 ? "entry" : "entries")."
            rebuild()
            save()
        } catch {
            feedMessage = "Couldn't read the feed: \(error.localizedDescription)"
        }
    }

    // MARK: The export

    /// Imports the export from what was picked: the ZIP, its unzipped folder, or its CSV files.
    func importExport(from urls: [URL]) {
        var files: [String: Data] = [:]   // path → contents, CSVs only
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue {
                files.merge(Self.csvFiles(inFolder: url)) { first, _ in first }
            } else if url.pathExtension.lowercased() == "zip" {
                guard let zip = try? Data(contentsOf: url) else { continue }
                files.merge(ZipReader.files(in: zip) { $0.lowercased().hasSuffix(".csv") }) { first, _ in first }
            } else if let contents = try? Data(contentsOf: url) {
                // Picked files keep their folder's name, so likes/films.csv is still recognisable.
                files[url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent] = contents
            }
        }
        guard !files.isEmpty else {
            importMessage = "There were no CSV files in what you picked. Pick the export's ZIP, its folder, or ratings.csv."
            return
        }

        var ratings: [String: LetterboxdRecord] = [:]
        var diary: [String: LetterboxdRecord] = [:]
        var likes: [String: LetterboxdRecord] = [:]
        for (path, contents) in files {
            guard let kind = ExportFile.kind(path: path) else { continue }
            let rows = CSV.rows(contents)
            guard let header = rows.first else { continue }
            let table = CSV.Table(header: header)
            for row in rows.dropFirst() {
                guard let name = table.value("Name", in: row), !name.isEmpty else { continue }
                let year = table.value("Year", in: row).flatMap { Int($0) }
                let key = LetterboxdFormat.key(name: name, year: year)
                let date = table.value("Date", in: row).flatMap { LetterboxdFormat.dayFormatter.date(from: $0) }
                var record = LetterboxdRecord(name: name, year: year)
                switch kind {
                case .ratings:
                    record.rating = table.value("Rating", in: row).flatMap { Double($0) }
                    record.ratedAt = date
                    ratings[key, default: LetterboxdRecord(name: name, year: year)].merge(record)
                case .diary:
                    record.rating = table.value("Rating", in: row).flatMap { Double($0) }
                    record.ratedAt = date
                    record.watched = table.value("Watched Date", in: row).flatMap { $0.isEmpty ? nil : $0 }
                        ?? table.value("Date", in: row)
                    record.rewatch = table.value("Rewatch", in: row).map { $0.lowercased() == "yes" }
                    diary[key, default: LetterboxdRecord(name: name, year: year)].merge(record)
                case .likes:
                    record.liked = true
                    record.likedAt = date
                    likes[key, default: LetterboxdRecord(name: name, year: year)].merge(record)
                }
            }
        }
        guard !ratings.isEmpty || !diary.isEmpty || !likes.isEmpty else {
            importMessage = "Those files didn't look like a Letterboxd export (ratings.csv, diary.csv, likes/films.csv)."
            return
        }

        // ratings.csv has your current rating; the diary adds watch dates (and a rating for a film
        // that's logged but missing from ratings.csv); likes add hearts.
        var export: [String: LetterboxdRecord] = [:]
        for (key, record) in diary {
            var diaryOnly = record
            if ratings[key] != nil { diaryOnly.rating = nil; diaryOnly.ratedAt = nil }
            export[key, default: LetterboxdRecord(name: record.name, year: record.year)].merge(diaryOnly)
        }
        for (key, record) in ratings { export[key, default: LetterboxdRecord(name: record.name, year: record.year)].merge(record) }
        for (key, record) in likes { export[key, default: LetterboxdRecord(name: record.name, year: record.year)].merge(record) }

        data.export = export
        // Keep earlier matches for films still in the export; try the misses again.
        data.matches = data.matches.filter { export[$0.key] != nil }
        data.misses = []
        data.importedAt = Date()
        importedAt = data.importedAt
        let parts = [
            ratings.isEmpty ? nil : "\(ratings.count) ratings",
            diary.isEmpty ? nil : "\(diary.count) films from your diary",
            likes.isEmpty ? nil : "\(likes.count) likes"
        ].compactMap { $0 }
        data.importSummary = "\(export.count) films: " + parts.joined(separator: ", ") + "."
        importMessage = "Imported " + data.importSummary!
        if ratings.isEmpty && !diary.isEmpty {
            importMessage! += " (No ratings.csv was picked, so ratings come from the diary.)"
        }
        rebuild()
        save()
        matchExport()
    }

    /// Matches export films to TMDB IDs: your library by title and year first (instant), then a
    /// TMDB search for the rest, one at a time.
    func matchExport() {
        matchTask?.cancel()
        matchTask = Task { [weak self] in await self?.runMatching() }
    }

    private func runMatching() async {
        let pending = data.export.keys.filter { data.matches[$0] == nil && !data.misses.contains($0) }.sorted()
        guard !pending.isEmpty else {
            updateMatchMessage()
            return
        }
        isMatching = true
        let note = await match(pending)
        isMatching = false
        rebuild()
        save()
        updateMatchMessage(note: note)
    }

    /// Returns a note when it had to stop early.
    private func match(_ pending: [String]) async -> String? {
        // 1. Your library, by title and year (a year either side, since release years can differ).
        var library: [String: Int] = [:]
        for title in media?.titles ?? [] where title.kind == .movie {
            guard let id = title.tmdbID else { continue }
            library[LetterboxdFormat.key(name: title.title, year: title.year)] = id
        }
        var remaining: [String] = []
        for key in pending {
            guard let record = data.export[key] else { continue }
            let candidates = [record.year, record.year.map { $0 - 1 }, record.year.map { $0 + 1 }]
                .map { LetterboxdFormat.key(name: record.name, year: $0) }
            if let id = candidates.lazy.compactMap({ library[$0] }).first {
                data.matches[key] = id
            } else {
                remaining.append(key)
            }
        }
        rebuild()
        save()
        guard !remaining.isEmpty else { return nil }

        // 2. TMDB search for the rest.
        guard let key = media?.tmdbKey, !key.isEmpty else {
            return "Add a TMDB key in Settings › Watch to match films that aren't in your library."
        }
        let tmdb = TMDBClient(key: key)
        for (index, exportKey) in remaining.enumerated() {
            if Task.isCancelled { return nil }
            guard let record = data.export[exportKey] else { continue }
            matchMessage = "Matching with TMDB: \(index + 1) of \(remaining.count)…"
            do {
                if let id = try await tmdb.searchMovie(title: record.name, year: record.year) {
                    data.matches[exportKey] = id
                } else {
                    data.misses.append(exportKey)
                }
            } catch TMDBError.badKey {
                return "TMDB rejected the key, so the rest weren't matched."
            } catch {
                // A dropped connection: left for Match again.
            }
            if index % 25 == 24 {
                rebuild()
                save()
            }
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        return nil
    }

    private func updateMatchMessage(note: String? = nil) {
        let total = data.export.count
        guard total > 0 else { matchMessage = nil; return }
        let matched = data.matches.count
        let pending = total - matched - data.misses.count
        var message: String
        if pending > 0 {
            message = "\(matched) of \(total) matched · \(pending) still to match."
        } else {
            message = data.misses.isEmpty
                ? "All \(total) films matched."
                : "\(matched) of \(total) matched · \(data.misses.count) not found on TMDB."
        }
        if let note { message += " " + note }
        matchMessage = message
    }

    /// Export films still waiting for a match (a dropped connection, or no TMDB key then).
    var pendingMatches: Int {
        data.export.count - data.matches.count - data.misses.count
    }

    func clearAll() {
        matchTask?.cancel()
        data = Stored()
        feedReadAt = nil
        importedAt = nil
        feedMessage = nil
        importMessage = nil
        matchMessage = nil
        rebuild()
        save()
    }

    func clearExport() {
        matchTask?.cancel()
        data.export = [:]
        data.matches = [:]
        data.misses = []
        data.importedAt = nil
        data.importSummary = nil
        importedAt = nil
        importMessage = nil
        matchMessage = nil
        rebuild()
        save()
    }

    var importSummary: String? { data.importSummary }

    // MARK: Building the index

    private func rebuild() {
        var merged: [Int: LetterboxdRecord] = [:]
        for (key, id) in data.matches {
            guard let record = data.export[key] else { continue }
            merged[id, default: record].merge(record)
        }
        // The feed goes on top; merge() keeps whichever part is newer.
        for (id, record) in data.feed {
            if var existing = merged[id] {
                existing.merge(record)
                merged[id] = existing
            } else {
                merged[id] = record
            }
        }
        films = merged
        exportCount = data.export.count
        unmatched = data.misses.compactMap { key in
            data.export[key].map { record in record.year.map { "\(record.name) (\($0))" } ?? record.name }
        }.sorted()
    }

    private func load() {
        guard let contents = try? Data(contentsOf: url) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let stored = try? decoder.decode(Stored.self, from: contents) else { return }
        data = stored
        feedReadAt = stored.feedReadAt
        importedAt = stored.importedAt
        rebuild()
        updateMatchMessage()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let contents = try? encoder.encode(data) else { return }
        try? contents.write(to: url, options: .atomic)
    }

    // MARK: Helpers

    /// The export's CSVs in a folder (the unzipped export, or a folder holding it).
    private static func csvFiles(inFolder folder: URL) -> [String: Data] {
        var result: [String: Data] = [:]
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles]) else { return result }
        for case let file as URL in enumerator where file.pathExtension.lowercased() == "csv" {
            // Keep the path inside the folder, so likes/films.csv stays apart from films.csv elsewhere.
            let relative = file.path.replacingOccurrences(of: folder.path + "/", with: "")
            if let contents = try? Data(contentsOf: file) { result[relative] = contents }
        }
        return result
    }
}

/// Letterboxd's keys and dates, usable anywhere (not tied to the main actor).
enum LetterboxdFormat {
    /// "the lord of the rings the fellowship of the ring|2001": lowercased, accents and
    /// punctuation dropped, & as "and".
    static func key(name: String, year: Int?) -> String {
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "&", with: " and ")
        let words = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        let collapsed = String(words).split(separator: " ").joined(separator: " ")
        return collapsed + "|" + (year.map(String.init) ?? "")
    }

    /// Letterboxd's days ("2026-03-03"), read and shown as the same calendar day everywhere.
    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static let displayDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}

/// Which export file a CSV is.
enum ExportFile {
    case ratings, diary, likes

    static func kind(path: String) -> ExportFile? {
        let lower = path.lowercased()
        let name = (lower as NSString).lastPathComponent
        // Only the top-level files and likes/films.csv; lists, reviews, watched and deleted/ are skipped.
        if lower.contains("deleted/") || lower.contains("orphaned/") || lower.contains("lists/") { return nil }
        if name == "ratings.csv" { return .ratings }
        if name == "diary.csv" { return .diary }
        // likes/films.csv (a lone films.csv picked on its own is the same file).
        if name == "films.csv" { return .likes }
        return nil
    }
}

// MARK: - The RSS feed

/// One diary entry from the feed.
struct LetterboxdFeedEntry {
    var tmdbID: Int?
    var record: LetterboxdRecord
}

/// Reads `letterboxd.com/<username>/rss/`. Diary entries carry `letterboxd:watchedDate`,
/// `letterboxd:rewatch`, `letterboxd:filmTitle`, `letterboxd:filmYear`,
/// `letterboxd:memberRating`, `letterboxd:memberLike` and `tmdb:movieId`. Lists don't have a
/// TMDB ID and are skipped.
final class LetterboxdFeedParser: NSObject, XMLParserDelegate {
    private var entries: [LetterboxdFeedEntry] = []
    private var fields: [String: String]?
    private var text = ""

    static func parse(_ data: Data) -> [LetterboxdFeedEntry] {
        let delegate = LetterboxdFeedParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.parse()
        return delegate.entries
    }

    private static let pubDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, d MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if elementName == "item" { fields = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if elementName == "item" {
            if let fields, let entry = Self.entry(from: fields) { entries.append(entry) }
            fields = nil
        } else if fields != nil {
            fields?[elementName] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        text = ""
    }

    private static func entry(from fields: [String: String]) -> LetterboxdFeedEntry? {
        // Diary entries have a watched date; lists don't.
        guard let name = fields["letterboxd:filmTitle"], !name.isEmpty else { return nil }
        let published = fields["pubDate"].flatMap { pubDateFormatter.date(from: $0) } ?? Date()
        var record = LetterboxdRecord(name: name, year: fields["letterboxd:filmYear"].flatMap { Int($0) })
        if let rating = fields["letterboxd:memberRating"].flatMap({ Double($0) }), rating > 0 {
            record.rating = rating
            record.ratedAt = published
        }
        record.watched = fields["letterboxd:watchedDate"].flatMap { $0.isEmpty ? nil : $0 }
        record.rewatch = fields["letterboxd:rewatch"].map { $0.lowercased() == "yes" }
        if let like = fields["letterboxd:memberLike"] {
            record.liked = like.lowercased() == "yes"
            record.likedAt = published
        }
        return LetterboxdFeedEntry(tmdbID: fields["tmdb:movieId"].flatMap { Int($0) }, record: record)
    }
}

// MARK: - CSV

/// A small RFC 4180 reader: quoted fields with commas, quotes ("") and line breaks inside.
enum CSV {
    static func rows(_ data: Data) -> [[String]] {
        var text = String(decoding: data, as: UTF8.self)
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var iterator = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar? = nil
        func next() -> Unicode.Scalar? {
            if let p = pending { pending = nil; return p }
            return iterator.next()
        }
        while let c = next() {
            if quoted {
                if c == "\"" {
                    if let following = next() {
                        if following == "\"" { field.unicodeScalars.append("\"") } else { quoted = false; pending = following }
                    } else {
                        quoted = false
                    }
                } else {
                    field.unicodeScalars.append(c)
                }
                continue
            }
            switch c {
            case "\"" where field.isEmpty:
                quoted = true
            case ",":
                row.append(field)
                field = ""
            case "\r":
                break
            case "\n":
                row.append(field)
                field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            default:
                field.unicodeScalars.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    struct Table {
        private let columns: [String: Int]

        init(header: [String]) {
            var columns: [String: Int] = [:]
            for (index, name) in header.enumerated() {
                columns[name.trimmingCharacters(in: .whitespaces).lowercased()] = index
            }
            self.columns = columns
        }

        func value(_ column: String, in row: [String]) -> String? {
            guard let index = columns[column.lowercased()], row.indices.contains(index) else { return nil }
            return row[index].trimmingCharacters(in: .whitespaces)
        }
    }
}
