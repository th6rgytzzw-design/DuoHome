import Foundation

enum TMDBError: LocalizedError {
    case badKey
    case status(Int)

    var errorDescription: String? {
        switch self {
        case .badKey: return "TMDB rejected the API key. Check it in Settings."
        case .status(let code): return "TMDB answered with error \(code)."
        }
    }
}

/// Minimal TMDB v3 client. Accepts either a v3 API key or a v4 read access token.
struct TMDBClient {
    let key: String

    private var usesBearer: Bool { key.hasPrefix("eyJ") }

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:], attempt: Int = 0) async throws -> T {
        var params = query
        params["language"] = params["language"] ?? "en-US"
        if !usesBearer { params["api_key"] = key }
        let queryString = params.map { "\(Self.encode($0.key))=\(Self.encode($0.value))" }.joined(separator: "&")
        guard let url = URL(string: "https://api.themoviedb.org/3\(path)?\(queryString)") else { throw TMDBError.status(0) }

        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if usesBearer { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 { throw TMDBError.badKey }
            if http.statusCode == 429, attempt < 4 {
                try await Task.sleep(nanoseconds: UInt64(1_000_000_000 * (attempt + 1)))
                return try await get(path, query: query, attempt: attempt + 1)
            }
            guard (200..<300).contains(http.statusCode) else { throw TMDBError.status(http.statusCode) }
        }
        return try Self.decoder.decode(T.self, from: data)
    }

    func searchMovie(title: String, year: Int?) async throws -> Int? {
        var query = ["query": title, "include_adult": "false"]
        if let year { query["year"] = String(year) }
        let result: TMDBSearchResults = try await get("/search/movie", query: query)
        if let first = result.results.first { return first.id }
        guard year != nil else { return nil }
        let retry: TMDBSearchResults = try await get("/search/movie", query: ["query": title, "include_adult": "false"])
        return retry.results.first?.id
    }

    func searchShow(title: String, year: Int?) async throws -> Int? {
        var query = ["query": title, "include_adult": "false"]
        if let year { query["first_air_date_year"] = String(year) }
        let result: TMDBSearchResults = try await get("/search/tv", query: query)
        if let first = result.results.first { return first.id }
        guard year != nil else { return nil }
        let retry: TMDBSearchResults = try await get("/search/tv", query: ["query": title, "include_adult": "false"])
        return retry.results.first?.id
    }

    func movie(id: Int) async throws -> TMDBMovie {
        try await get("/movie/\(id)", query: [
            "append_to_response": "credits,release_dates,images,keywords",
            "include_image_language": "en,null"
        ])
    }

    func show(id: Int) async throws -> TMDBShow {
        try await get("/tv/\(id)", query: [
            "append_to_response": "credits,content_ratings,images,keywords",
            "include_image_language": "en,null"
        ])
    }

    func season(showID: Int, number: Int) async throws -> TMDBSeason {
        try await get("/tv/\(showID)/season/\(number)")
    }

    /// A title's TMDB keywords ("time travel", "heist"…), for titles scanned before keywords
    /// came with the details request.
    func keywords(movieID: Int) async throws -> [String] {
        let result: TMDBKeywords = try await get("/movie/\(movieID)/keywords")
        return result.names
    }

    func keywords(showID: Int) async throws -> [String] {
        let result: TMDBKeywords = try await get("/tv/\(showID)/keywords")
        return result.names
    }

    /// The collection a movie belongs to (nil when it isn't in one), for movies matched before
    /// the collection's ID was saved.
    func collectionID(movieID: Int) async throws -> Int? {
        let result: TMDBMovieCollectionRef = try await get("/movie/\(movieID)")
        return result.belongsToCollection?.id
    }

    /// Every movie in a collection, with release dates and posters.
    func collection(id: Int) async throws -> TMDBCollectionDetails {
        try await get("/collection/\(id)")
    }
}

// MARK: - TMDB response models (snake_case converted automatically)

struct TMDBSearchResults: Decodable {
    let results: [TMDBSearchItem]
}

struct TMDBSearchItem: Decodable {
    let id: Int
}

struct TMDBGenre: Decodable {
    let name: String
}

struct TMDBCredits: Decodable {
    let cast: [TMDBCast]?
    let crew: [TMDBCrew]?
}

struct TMDBCast: Decodable {
    let id: Int
    let name: String
    let character: String?
    let profilePath: String?
    let order: Int?
}

struct TMDBCrew: Decodable {
    let id: Int
    let name: String
    let job: String?
    let profilePath: String?
}

struct TMDBImages: Decodable {
    let logos: [TMDBImageFile]?
}

struct TMDBImageFile: Decodable {
    let filePath: String
    let iso6391: String?
}

/// Movies list keywords under `keywords`, shows under `results`.
struct TMDBKeywords: Decodable {
    let keywords: [TMDBKeyword]?
    let results: [TMDBKeyword]?

    var names: [String] { (keywords ?? results ?? []).map { $0.name.lowercased() } }
}

struct TMDBKeyword: Decodable {
    let id: Int
    let name: String
}

struct TMDBCollection: Decodable {
    let id: Int?
    let name: String
}

/// Just the collection from a movie's details.
struct TMDBMovieCollectionRef: Decodable {
    let belongsToCollection: TMDBCollection?
}

struct TMDBCollectionDetails: Decodable {
    let id: Int
    let name: String
    let parts: [TMDBCollectionPart]?
}

struct TMDBCollectionPart: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let releaseDate: String?
    let posterPath: String?
}

struct TMDBReleaseDates: Decodable {
    let results: [TMDBReleaseCountry]
}

struct TMDBReleaseCountry: Decodable {
    let iso31661: String
    let releaseDates: [TMDBReleaseDate]
}

struct TMDBReleaseDate: Decodable {
    let certification: String?
}

struct TMDBMovie: Decodable {
    let id: Int
    let title: String
    let overview: String?
    let tagline: String?
    let releaseDate: String?
    let runtime: Int?
    let voteAverage: Double?
    let posterPath: String?
    let backdropPath: String?
    let genres: [TMDBGenre]?
    let belongsToCollection: TMDBCollection?
    let credits: TMDBCredits?
    let releaseDates: TMDBReleaseDates?
    let images: TMDBImages?
    let keywords: TMDBKeywords?
}

struct TMDBCreator: Decodable {
    let id: Int
    let name: String
    let profilePath: String?
}

struct TMDBContentRatings: Decodable {
    let results: [TMDBContentRating]
}

struct TMDBContentRating: Decodable {
    let iso31661: String
    let rating: String?
}

struct TMDBShow: Decodable {
    let id: Int
    let name: String
    let overview: String?
    let tagline: String?
    let firstAirDate: String?
    let episodeRunTime: [Int]?
    let numberOfSeasons: Int?
    let voteAverage: Double?
    let posterPath: String?
    let backdropPath: String?
    let genres: [TMDBGenre]?
    let createdBy: [TMDBCreator]?
    let credits: TMDBCredits?
    let contentRatings: TMDBContentRatings?
    let images: TMDBImages?
    let keywords: TMDBKeywords?
}

struct TMDBSeason: Decodable {
    let episodes: [TMDBEpisode]
}

struct TMDBEpisode: Decodable {
    let episodeNumber: Int
    let name: String?
    let overview: String?
    let stillPath: String?
    let runtime: Int?
    let airDate: String?
}

// MARK: - Converting to the app's model

extension MediaCollection {
    init(details: TMDBCollectionDetails) {
        self.init(
            id: details.id,
            name: details.name,
            parts: (details.parts ?? []).map { part in
                CollectionPart(tmdbID: part.id, title: part.title ?? part.name ?? "Untitled",
                               releaseDate: part.releaseDate, posterPath: part.posterPath)
            },
            fetchedAt: Date()
        )
    }
}

extension MediaTitle {
    private static let genreSplits: [String: [String]] = [
        "Action & Adventure": ["Action", "Adventure"],
        "Sci-Fi & Fantasy": ["Science Fiction", "Fantasy"],
        "War & Politics": ["War", "Politics"]
    ]

    static func normalizedGenres(_ genres: [TMDBGenre]?) -> [String] {
        var result: [String] = []
        for genre in genres ?? [] {
            for name in genreSplits[genre.name] ?? [genre.name] where !result.contains(name) {
                result.append(name)
            }
        }
        return result
    }

    private static func year(from date: String?) -> Int? {
        guard let date, date.count >= 4 else { return nil }
        return Int(date.prefix(4))
    }

    private static func logo(from images: TMDBImages?) -> String? {
        let logos = images?.logos ?? []
        return (logos.first { $0.iso6391 == "en" } ?? logos.first)?.filePath
    }

    private static func cast(from credits: TMDBCredits?) -> [Person] {
        (credits?.cast ?? [])
            .sorted { ($0.order ?? 999) < ($1.order ?? 999) }
            .prefix(20)
            .map { Person(id: $0.id, name: $0.name, role: $0.character ?? "", profilePath: $0.profilePath) }
    }

    init(movie m: TMDBMovie, files: [MediaFile], addedAt: Date) {
        let wantedJobs = ["Director", "Screenplay", "Writer", "Story", "Novel", "Original Music Composer"]
        var crew: [Person] = []
        for member in m.credits?.crew ?? [] {
            guard let job = member.job, wantedJobs.contains(job) else { continue }
            if !crew.contains(where: { $0.id == member.id && $0.role == job }) {
                crew.append(Person(id: member.id, name: member.name, role: job, profilePath: member.profilePath))
            }
        }
        let usRelease = m.releaseDates?.results.first { $0.iso31661 == "US" }
        let certification = usRelease?.releaseDates.compactMap(\.certification).first { !$0.isEmpty }

        self.init(
            id: "movie-\(m.id)",
            kind: .movie,
            tmdbID: m.id,
            title: m.title,
            year: Self.year(from: m.releaseDate),
            overview: m.overview,
            tagline: m.tagline,
            posterPath: m.posterPath,
            backdropPath: m.backdropPath,
            logoPath: Self.logo(from: m.images),
            genres: Self.normalizedGenres(m.genres),
            runtime: m.runtime,
            rating: m.voteAverage,
            certification: certification,
            collection: m.belongsToCollection?.name,
            collectionID: m.belongsToCollection?.id,
            cast: Self.cast(from: m.credits),
            crew: crew,
            seasonCount: nil,
            files: files,
            episodes: [],
            addedAt: addedAt,
            keywords: m.keywords?.names ?? []
        )
    }

    init(show s: TMDBShow, episodes: [EpisodeInfo], addedAt: Date) {
        var crew = (s.createdBy ?? []).map { Person(id: $0.id, name: $0.name, role: "Creator", profilePath: $0.profilePath) }
        for member in s.credits?.crew ?? [] where member.job == "Executive Producer" && crew.count < 6 {
            if !crew.contains(where: { $0.id == member.id }) {
                crew.append(Person(id: member.id, name: member.name, role: "Executive Producer", profilePath: member.profilePath))
            }
        }
        let rating = s.contentRatings?.results.first { $0.iso31661 == "US" }?.rating

        self.init(
            id: "tv-\(s.id)",
            kind: .show,
            tmdbID: s.id,
            title: s.name,
            year: Self.year(from: s.firstAirDate),
            overview: s.overview,
            tagline: s.tagline,
            posterPath: s.posterPath,
            backdropPath: s.backdropPath,
            logoPath: Self.logo(from: s.images),
            genres: Self.normalizedGenres(s.genres),
            runtime: s.episodeRunTime?.first,
            rating: s.voteAverage,
            certification: rating,
            collection: nil,
            cast: Self.cast(from: s.credits),
            crew: crew,
            seasonCount: s.numberOfSeasons,
            files: [],
            episodes: episodes,
            addedAt: addedAt,
            keywords: s.keywords?.names ?? []
        )
    }
}
