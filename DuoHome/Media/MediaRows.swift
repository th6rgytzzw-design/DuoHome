import Foundation

/// The Watch tab's main page: which rows it shows and in what order.
///
/// Rows come in groups. The first group (Continue Watching, Downloads, Recently Added, Movies,
/// TV Shows) always leads in the same order. Inside each later group the rows are shuffled with
/// a seed for the day, so the page feels different from one day to the next but never moves while
/// you're looking at it (the browse view keeps the seed for the whole visit).
///
/// Every row keeps all of its titles; the page shows the first ten and a Show all card, and
/// Show all opens the full list in a grid.
extension MediaLibrary {
    /// Changes once a day.
    static func daySeed(for date: Date = Date()) -> UInt64 {
        UInt64(Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0)
    }

    func rows(seed: UInt64) -> [MediaRow] {
        if let cache = rowCache, cache.seed == seed { return cache.rows }
        let built = buildRows(seed: seed)
        rowCache = (seed, built)
        return built
    }

    // MARK: Building

    private func buildRows(seed: UInt64) -> [MediaRow] {
        let matched = titles.filter { $0.kind != .other }
        let movies = matched.filter { $0.kind == .movie }
        let shows = matched.filter { $0.kind == .show }
        let byRating: (MediaTitle, MediaTitle) -> Bool = {
            ($0.rating ?? 0) != ($1.rating ?? 0) ? ($0.rating ?? 0) > ($1.rating ?? 0) : $0.title < $1.title
        }
        let newestFirst: (MediaTitle, MediaTitle) -> Bool = {
            $0.addedAt != $1.addedAt ? $0.addedAt > $1.addedAt : $0.title < $1.title
        }
        /// Fun rows need a few titles to be worth a row.
        let funMinimum = 3

        func row(_ id: String, _ title: String, _ list: [MediaTitle], style: MediaRow.Style = .poster) -> MediaRow {
            MediaRow(id: id, title: title, style: style,
                     items: list.map { MediaRowItem(id: "\(id)|\($0.id)", title: $0, resume: nil) })
        }

        // 1. Always first, in this order.
        var lead: [MediaRow] = []
        let continueItems = continueWatching()
        if !continueItems.isEmpty {
            lead.append(MediaRow(id: "continue", title: "Continue Watching", style: .wide, items: continueItems))
        }
        // Downloads: what's saved on the phone (or on its way), newest download first.
        let byID = Dictionary(titles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let downloaded = Downloads.shared.titleIDs.compactMap { byID[$0] }
        if !downloaded.isEmpty { lead.append(row("downloads", "Downloads", downloaded)) }
        let recent = Array(matched.sorted(by: newestFirst).prefix(30))
        if !recent.isEmpty { lead.append(row("recent", "Recently Added", recent)) }
        if !movies.isEmpty { lead.append(row("movies", "Movies", movies.sorted(by: newestFirst))) }
        if !shows.isEmpty { lead.append(row("shows", "TV Shows", shows.sorted(by: newestFirst))) }

        // 2. Picks: ratings, length, watch history and a random handful.
        var picks: [MediaRow] = []
        let topRated = matched.filter { ($0.rating ?? 0) >= 7.5 }.sorted(by: byRating)
        if topRated.count >= funMinimum { picks.append(row("top", "Top Rated", topRated)) }

        if matched.count >= 12 {
            var generator = SeededGenerator(seed: seed ^ 0x5EED)
            let surprise = matched.sorted { $0.id < $1.id }.shuffled(using: &generator).prefix(MediaRow.visibleLimit)
            picks.append(row("surprise", "Surprise Me", Array(surprise)))
        }

        let short = movies.filter { ($0.runtime ?? 0) > 0 && ($0.runtime ?? 0) < 90 }.sorted(by: byRating)
        if short.count >= funMinimum { picks.append(row("short", "Under 90 Minutes", short)) }
        let epic = movies.filter { ($0.runtime ?? 0) >= 165 }.sorted(by: byRating)
        if epic.count >= funMinimum { picks.append(row("epic", "Epic Length", epic)) }

        let binge = shows.filter { show in
            let seasons = show.seasonCount ?? show.seasonNumbers.count
            return seasons >= 1 && seasons <= 2
        }.sorted(by: byRating)
        if binge.count >= funMinimum { picks.append(row("binge", "Binge in a Weekend", binge)) }

        let history = Dictionary(uniqueKeysWithValues: matched.map { ($0.id, watchHistory(for: $0)) })
        let never = matched.filter { history[$0.id]?.lastWatched == nil }.sorted(by: newestFirst)
        if never.count >= funMinimum { picks.append(row("never", "Never Watched", never)) }
        // In progress but untouched for two weeks: older than what Continue Watching is about.
        let stale = Date().addingTimeInterval(-14 * 24 * 3600)
        let abandoned = matched.filter {
            guard let h = history[$0.id], let last = h.lastWatched else { return false }
            return !h.finished && last < stale
        }.sorted { (history[$0.id]?.lastWatched ?? .distantPast) > (history[$1.id]?.lastWatched ?? .distantPast) }
        if abandoned.count >= funMinimum { picks.append(row("abandoned", "Started, Never Finished", abandoned)) }
        let comfort = matched.filter { history[$0.id]?.finished == true }
            .sorted { (history[$0.id]?.lastWatched ?? .distantPast) > (history[$1.id]?.lastWatched ?? .distantPast) }
        if comfort.count >= funMinimum { picks.append(row("comfort", "Comfort Rewatches", comfort)) }

        // 3. Genres, with the mixed and keyword rows among them.
        var genres: [MediaRow] = []
        func has(_ title: MediaTitle, _ genre: String) -> Bool { title.genres.contains(genre) }
        let mixes: [(id: String, title: String, test: (MediaTitle) -> Bool)] = [
            ("mix-scares", "Late-Night Scares", { has($0, "Horror") }),
            ("mix-mind", "Mind-Benders", { has($0, "Science Fiction") && (has($0, "Mystery") || has($0, "Thriller")) }),
            ("mix-feelgood", "Feel-Good", { has($0, "Comedy") && (has($0, "Romance") || has($0, "Family")) }),
            ("mix-true", "True Stories", { has($0, "Documentary") || has($0, "History") }),
            ("mix-adultanim", "Grown-Up Animation", {
                has($0, "Animation") && ["R", "NC-17", "TV-MA"].contains($0.certification ?? "")
            })
        ]
        var builtMixes = Set<String>()
        for mix in mixes {
            let list = matched.filter(mix.test).sorted(by: byRating)
            if list.count >= funMinimum {
                genres.append(row(mix.id, mix.title, list))
                builtMixes.insert(mix.id)
            }
        }

        // "Time Travel", "Heists"… from TMDB keywords.
        let keywordRows: [(id: String, title: String, words: [String])] = [
            ("kw-timetravel", "Time Travel", ["time travel", "time loop", "time machine"]),
            ("kw-heist", "Heists", ["heist", "bank robbery"]),
            ("kw-twist", "Twist Endings", ["twist ending", "plot twist"]),
            ("kw-videogame", "Based on a Video Game", ["based on video game"]),
            ("kw-postapoc", "Post-Apocalyptic", ["post-apocalyptic", "apocalypse"]),
            ("kw-cult", "Cult Classics", ["cult film", "cult classic"])
        ]
        for keyword in keywordRows {
            let list = matched.filter { title in
                (title.keywords ?? []).contains { word in keyword.words.contains { word.contains($0) } }
            }.sorted(by: byRating)
            if list.count >= funMinimum { genres.append(row(keyword.id, keyword.title, list)) }
        }

        var genreCounts: [String: Int] = [:]
        for title in matched { for genre in title.genres { genreCounts[genre, default: 0] += 1 } }
        let genreMinimum = matched.count > 30 ? 3 : 1
        for (genre, count) in genreCounts where count >= genreMinimum {
            // Late-Night Scares already is the Horror row.
            if genre == "Horror" && builtMixes.contains("mix-scares") { continue }
            let list = matched.filter { $0.genres.contains(genre) }.sorted(by: byRating)
            genres.append(row("genre-\(genre)", genre, list))
        }

        // 4. People with three or more titles here.
        var people: [MediaRow] = []
        var directed: [Int: (name: String, titles: [MediaTitle])] = [:]
        for movie in movies {
            var seen = Set<Int>()
            for person in movie.directors where seen.insert(person.id).inserted {
                directed[person.id, default: (name: person.name, titles: [])].titles.append(movie)
            }
        }
        var starring: [Int: (name: String, titles: [MediaTitle])] = [:]
        for title in matched {
            var seen = Set<Int>()
            // Top-billed only, so a cameo doesn't make a row.
            for person in title.cast.prefix(6) where seen.insert(person.id).inserted {
                starring[person.id, default: (name: person.name, titles: [])].titles.append(title)
            }
        }
        func topPeople(_ map: [Int: (name: String, titles: [MediaTitle])], limit: Int) -> [(Int, String, [MediaTitle])] {
            let qualifying = map.filter { $0.value.titles.count >= 3 }
            let ordered = qualifying.sorted { a, b in
                let countA = a.value.titles.count, countB = b.value.titles.count
                return countA != countB ? countA > countB : a.value.name < b.value.name
            }
            return ordered.prefix(limit).map { ($0.key, $0.value.name, $0.value.titles) }
        }
        let newestYear: (MediaTitle, MediaTitle) -> Bool = { ($0.year ?? 0) > ($1.year ?? 0) }
        for (id, name, list) in topPeople(directed, limit: 6) {
            people.append(row("director-\(id)", "Directed by \(name)", list.sorted(by: newestYear)))
        }
        for (id, name, list) in topPeople(starring, limit: 8) {
            people.append(row("actor-\(id)", "Starring \(name)", list.sorted(by: newestYear)))
        }

        // 5. Decades, newest first.
        var decades: [MediaRow] = []
        let byDecade = Dictionary(grouping: matched.filter { $0.year != nil }) { (($0.year ?? 0) / 10) * 10 }
        for (decade, list) in byDecade.sorted(by: { $0.key > $1.key }) where list.count >= 3 {
            let label = decade >= 2000 ? "From the \(decade)s" : "From the '\(String(decade).suffix(2))s"
            decades.append(row("decade-\(decade)", label, list.sorted(by: byRating)))
        }

        // 6. Files TMDB didn't recognize.
        var tail: [MediaRow] = []
        let others = titles.filter { $0.kind == .other }.sorted { $0.title < $1.title }
        if !others.isEmpty { tail.append(row("other", "Other Videos", others, style: .wide)) }

        return lead
            + Self.shuffled(picks, seed: seed, salt: "picks")
            + Self.shuffled(genres, seed: seed, salt: "genres")
            + Self.shuffled(people, seed: seed, salt: "people")
            + decades
            + tail
    }

    /// Same seed, same order; a new day, a new order.
    private static func shuffled(_ rows: [MediaRow], seed: UInt64, salt: String) -> [MediaRow] {
        var generator = SeededGenerator(seed: seed ^ stableHash(salt))
        return rows.sorted { $0.id < $1.id }.shuffled(using: &generator)
    }

    /// FNV-1a. Swift's own hashValue changes every launch, so it can't seed anything.
    static func stableHash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }

    // MARK: Watch history

    struct WatchHistory {
        /// When any of it was last played (nil: never).
        var lastWatched: Date?
        /// A movie played to the end, or every episode of a show.
        var finished: Bool
    }

    func watchHistory(for title: MediaTitle) -> WatchHistory {
        let files = title.kind == .show ? title.playableEpisodes.compactMap(\.file) : title.files
        let entries = files.compactMap { progress[$0.href] }.filter { $0.position > 30 || $0.isFinished }
        guard let last = entries.map(\.updatedAt).max() else { return WatchHistory(lastWatched: nil, finished: false) }
        let finished: Bool
        switch title.kind {
        case .show:
            let done = Set(files.filter { progress[$0.href]?.isFinished == true }.map(\.href))
            finished = !files.isEmpty && done.count == files.count
        case .movie, .other:
            finished = entries.contains { $0.isFinished }
        }
        return WatchHistory(lastWatched: last, finished: finished)
    }
}

/// SplitMix64: a small, fast generator that gives the same sequence for the same seed.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
