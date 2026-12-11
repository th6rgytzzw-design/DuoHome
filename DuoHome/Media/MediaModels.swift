import Foundation

/// A video file on the WebDAV server. `href` is the canonical percent-encoded path.
struct MediaFile: Codable, Hashable, Identifiable {
    var href: String
    var name: String
    var folder: String?
    var size: Int64
    var modified: Date?

    var id: String { href }
}

enum MediaKind: String, Codable {
    case movie, show, other
}

struct Person: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var role: String
    var profilePath: String?
}

struct EpisodeInfo: Codable, Hashable, Identifiable {
    var season: Int
    var episode: Int
    var name: String?
    var overview: String?
    var stillPath: String?
    var runtime: Int?
    var airDate: String?
    var file: MediaFile?

    var id: String { "\(season)x\(episode)" }
    var code: String { "S\(season):E\(episode)" }
    var displayName: String { name ?? "Episode \(episode)" }
}

/// One movie, show or unmatched video, with everything the browse and detail screens show.
struct MediaTitle: Codable, Hashable, Identifiable {
    var id: String
    var kind: MediaKind
    var tmdbID: Int?
    var title: String
    var year: Int?
    var overview: String?
    var tagline: String?
    var posterPath: String?
    var backdropPath: String?
    var logoPath: String?
    var genres: [String] = []
    var runtime: Int?
    var rating: Double?
    var certification: String?
    var collection: String?
    /// The collection's TMDB ID. Movies matched before Phase 8 only saved the name; they get
    /// the ID in a one-time background pass.
    var collectionID: Int?
    var cast: [Person] = []
    var crew: [Person] = []
    var seasonCount: Int?
    var files: [MediaFile] = []
    var episodes: [EpisodeInfo] = []
    var addedAt: Date = Date()
    /// TMDB keywords, lowercased. nil until fetched (titles scanned before Phase 7 get them in a
    /// one-time background pass), [] when TMDB has none.
    var keywords: [String]?

    /// Seasons that actually have files, in order.
    var seasonNumbers: [Int] {
        Array(Set(episodes.filter { $0.file != nil }.map(\.season))).sorted()
    }

    func episodes(inSeason season: Int) -> [EpisodeInfo] {
        episodes.filter { $0.season == season && $0.file != nil }.sorted { $0.episode < $1.episode }
    }

    /// Every playable episode in watch order.
    var playableEpisodes: [EpisodeInfo] {
        episodes.filter { $0.file != nil }.sorted { ($0.season, $0.episode) < ($1.season, $1.episode) }
    }

    /// The biggest copy is usually the best quality.
    var bestFile: MediaFile? { files.max { $0.size < $1.size } }

    var metaLine: String {
        var parts: [String] = []
        if let year { parts.append(String(year)) }
        if let certification, !certification.isEmpty { parts.append(certification) }
        switch kind {
        case .movie:
            if let runtime, runtime > 0 { parts.append(Self.formatRuntime(runtime)) }
        case .show:
            let seasons = seasonNumbers.count
            if seasons > 0 { parts.append(seasons == 1 ? "1 Season" : "\(seasons) Seasons") }
        case .other:
            break
        }
        if let rating, rating > 0 { parts.append(String(format: "★ %.1f", rating)) }
        return parts.joined(separator: "  ·  ")
    }

    static func formatRuntime(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// Directors for movies, creators for shows.
    var directors: [Person] {
        let role = kind == .show ? "Creator" : "Director"
        return crew.filter { $0.role == role }
    }

    /// Minutes for sorting by length: a movie's runtime, or a show's episodes added up.
    var totalMinutes: Int {
        switch kind {
        case .show: return (runtime ?? 0) * max(playableEpisodes.count, 1)
        case .movie, .other: return runtime ?? 0
        }
    }
}

/// A TMDB collection ("The Lord of the Rings Collection") and every movie in it, cached so a
/// movie's page can show the whole series straight away.
struct MediaCollection: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var parts: [CollectionPart]
    var fetchedAt: Date
}

struct CollectionPart: Codable, Hashable {
    var tmdbID: Int
    var title: String
    /// "2001-12-19"; empty or nil for movies that haven't been dated yet.
    var releaseDate: String?
    var posterPath: String?

    var year: Int? {
        guard let releaseDate, releaseDate.count >= 4 else { return nil }
        return Int(releaseDate.prefix(4))
    }
}

/// One poster in a movie page's collection row: a movie in your library (it opens), or a part
/// you don't have (dimmed).
struct CollectionEntry: Identifiable, Hashable {
    var id: String
    var title: String
    var year: Int?
    var posterPath: String?
    /// The library title to open, or nil when it isn't in your library.
    var libraryTitleID: String?

    var inLibrary: Bool { libraryTitleID != nil }
}

struct WatchProgress: Codable, Hashable {
    var position: Double
    var duration: Double
    var updatedAt: Date

    var fraction: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }
    var isFinished: Bool { fraction >= 0.92 }
    var isStarted: Bool { position > 30 && !isFinished }
}

/// Where Play / Resume will start.
struct ResumeTarget: Hashable {
    var file: MediaFile
    var episode: EpisodeInfo?
    var startAt: Double
    var fraction: Double

    var buttonLabel: String {
        if let episode {
            return startAt > 0 ? "Resume \(episode.code)" : "Play \(episode.code)"
        }
        return startAt > 0 ? "Resume" : "Play"
    }
}

struct MediaRow: Identifiable {
    enum Style { case poster, wide }
    var id: String
    var title: String
    var style: Style
    /// Every title in the row. The main page shows the first `visibleLimit`, then a Show all card.
    var items: [MediaRowItem]

    static let visibleLimit = 10

    var visibleItems: ArraySlice<MediaRowItem> { items.prefix(Self.visibleLimit) }
    var hasMore: Bool { items.count > Self.visibleLimit }
    /// The last place focus can go: the Show all card when there is one.
    var lastIndex: Int { hasMore ? Self.visibleLimit : max(items.count - 1, 0) }
}

struct MediaRowItem: Identifiable, Equatable {
    var id: String
    var title: MediaTitle
    var resume: ResumeTarget?

    static func == (lhs: MediaRowItem, rhs: MediaRowItem) -> Bool { lhs.id == rhs.id }
}

enum TMDBImage {
    /// A TMDB picture, or the copy saved with a download (so it shows with no connection).
    static func url(_ path: String?, size: String) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if let local = OfflineArt.localURL(path: path, size: size) { return local }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(path)")
    }
}
