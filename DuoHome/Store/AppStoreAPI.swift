import Foundation

/// The App Store side of the Store tab. Apple has no official API for any of this, so it reads
/// what Apple's own web pages and old feeds answer (quick checks, Dec 11, 2026):
/// - the old chart feed (`itunes.apple.com/<cc>/rss/<chart>/limit=200/genre=<id>/json`): 100
///   games per chart and category;
/// - the iTunes lookup and search APIs (price, rating, categories, screenshots…), 100 games per
///   lookup;
/// - the Games and Arcade pages (`apps.apple.com/<cc>/iphone/games`), whose shelves sit as JSON in
///   the page, with each shelf's full list ("See All") at `apps.apple.com/<cc>/iphone/room/<id>`;
/// - each game's product page, whose info row has a Controller item when the game supports one.
///   The page is about 1 MB, but that row is in the first ~55 KB, so the check stops reading there.
enum AppStoreAPI {
    static let safariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 "
        + "(KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1"

    /// The Games category.
    static let gamesGenre = 6014
    /// Apple's Great With Controllers and Great Games on iPhone Duo rooms (Dec 11, 2026). The
    /// Games page's own links win; these are only used if it can't be read.
    static let controllerRoomID = "6756757320"
    static let duoRoomID = "6826108546"

    /// Game categories, with the genre IDs the charts and lookups use.
    static let categories: [(name: String, genre: Int)] = [
        ("Action", 7001), ("Adventure", 7002), ("Board", 7004), ("Card", 7005), ("Casino", 7006),
        ("Casual", 7003), ("Educational", 7008), ("Family", 7009), ("Music", 7011), ("Puzzle", 7012),
        ("Racing", 7013), ("Role Playing", 7014), ("Simulation", 7015), ("Sports", 7016),
        ("Strategy", 7017), ("Trivia", 7018), ("Word", 7019)
    ]

    private static let categoryNames: [Int: String] = Dictionary(uniqueKeysWithValues: categories.map { ($0.genre, $0.name) })

    enum Chart: String {
        case topFree = "topfreeapplications"
        case topPaid = "toppaidapplications"
        case topGrossing = "topgrossingapplications"
        /// Ignores the category: every kind of new app.
        case newApps = "newapplications"
    }

    /// A shelf on Apple's Games or Arcade page.
    struct EditorialShelf {
        let title: String
        /// Its full list ("See All"), if it has one.
        let roomID: String?
        let games: [StoreGame]
    }

    // MARK: Charts

    /// A chart, in order (up to 100 games). Nil if it couldn't be read.
    static func chart(_ chart: Chart, genre: Int, country: String) async -> [StoreGame]? {
        let cc = country.lowercased()
        guard let url = URL(string: "https://itunes.apple.com/\(cc)/rss/\(chart.rawValue)/limit=200/genre=\(genre)/json"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feed = root["feed"] as? [String: Any] else { return nil }
        let entries: [[String: Any]]
        if let list = feed["entry"] as? [[String: Any]] {
            entries = list
        } else if let one = feed["entry"] as? [String: Any] {
            entries = [one]
        } else {
            return []
        }
        var seen = Set<Int>()
        return entries.compactMap { entry -> StoreGame? in
            guard let idInfo = (entry["id"] as? [String: Any])?["attributes"] as? [String: Any],
                  let idText = idInfo["im:id"] as? String, let id = Int(idText), seen.insert(id).inserted else { return nil }
            var game = StoreGame(kind: .appStore, storeID: id, name: clean(label(entry["im:name"]) ?? "Untitled"))
            game.bundleID = idInfo["im:bundleId"] as? String ?? ""
            game.developer = label(entry["im:artist"]) ?? ""
            if let images = entry["im:image"] as? [[String: Any]], let last = images.last?["label"] as? String {
                game.iconURL = URL(string: bigIcon(last))
            }
            if let price = (entry["im:price"] as? [String: Any])?["attributes"] as? [String: Any] {
                game.price = Double(price["amount"] as? String ?? "")
                game.currency = price["currency"] as? String
                if let label = label(entry["im:price"]), label != "Get" { game.formattedPrice = label }
            }
            if let date = label(entry["im:releaseDate"]) { game.releaseDate = parseDate(date) }
            if let summary = label(entry["summary"]) { game.summary = summary }
            return game
        }
    }

    // MARK: Lookup and search

    private struct LookupResponse: Decodable {
        struct Result: Decodable {
            let trackId: Int?
            let trackName: String?
            let bundleId: String?
            let artistName: String?
            let sellerName: String?
            let artworkUrl512: String?
            let artworkUrl100: String?
            let price: Double?
            let formattedPrice: String?
            let currency: String?
            let averageUserRating: Double?
            let userRatingCount: Int?
            let genreIds: [String]?
            let primaryGenreId: Int?
            let releaseDate: String?
            let description: String?
            let releaseNotes: String?
            let screenshotUrls: [String]?
            let ipadScreenshotUrls: [String]?
            let fileSizeBytes: String?
            let contentAdvisoryRating: String?
            let kind: String?
        }
        let results: [Result]
    }

    /// Full details for up to 100 games at once. Games Apple doesn't have in this country are left
    /// out. Nil if the request failed.
    static func lookup(ids: [Int], country: String) async -> [StoreGame]? {
        guard !ids.isEmpty else { return [] }
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "id", value: ids.map(String.init).joined(separator: ",")),
            URLQueryItem(name: "country", value: country.lowercased()),
            URLQueryItem(name: "entity", value: "software")
        ]
        guard let url = components?.url, let data = await get(url),
              let decoded = try? JSONDecoder().decode(LookupResponse.self, from: data) else { return nil }
        return decoded.results.compactMap(game(from:))
    }

    /// Apple's search, games only (up to 200 results).
    static func search(_ term: String, country: String) async -> [StoreGame]? {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "country", value: country.lowercased()),
            URLQueryItem(name: "genreId", value: String(gamesGenre)),
            URLQueryItem(name: "limit", value: "200")
        ]
        guard let url = components?.url, let data = await get(url),
              let decoded = try? JSONDecoder().decode(LookupResponse.self, from: data) else { return nil }
        // The genre only nudges Apple's search; keep the games.
        return decoded.results
            .filter { ($0.genreIds ?? []).contains(String(gamesGenre)) || $0.primaryGenreId == gamesGenre }
            .compactMap(game(from:))
    }

    private static func game(from r: LookupResponse.Result) -> StoreGame? {
        guard let id = r.trackId, let name = r.trackName, r.kind == nil || r.kind == "software" else { return nil }
        var game = StoreGame(kind: .appStore, storeID: id, name: clean(name))
        game.bundleID = r.bundleId ?? ""
        game.developer = r.artistName ?? r.sellerName ?? ""
        game.iconURL = (r.artworkUrl512 ?? r.artworkUrl100).flatMap { URL(string: $0) }
        // Apple Arcade games come back with no price at all.
        game.isArcade = r.price == nil && r.formattedPrice == nil
        game.price = r.price
        game.formattedPrice = r.formattedPrice
        game.currency = r.currency
        game.rating = r.averageUserRating
        game.ratingCount = r.userRatingCount
        let genreIDs = (r.genreIds ?? []).compactMap { Int($0) }
        game.genres = genreIDs.compactMap { categoryNames[$0] }
        if game.genres.isEmpty && (genreIDs.contains(gamesGenre) || r.primaryGenreId == gamesGenre) {
            game.genres = ["Games"]
        }
        game.releaseDate = r.releaseDate.flatMap(parseDate)
        game.details = r.description
        if let description = r.description {
            game.summary = String(description.prefix(400))
        }
        let duoText = (r.description ?? "") + " " + (r.releaseNotes ?? "")
        game.mentionsDuo = duoText.range(of: "iPhone Duo", options: .caseInsensitive) != nil
        let phone = (r.screenshotUrls ?? []).compactMap { URL(string: $0) }
        let pad = (r.ipadScreenshotUrls ?? []).compactMap { URL(string: $0) }
        game.screenshots = phone.isEmpty ? pad : phone
        // iPad screenshots are landscape more often, which suits the backdrop.
        game.heroURL = pad.first ?? phone.first
        game.sizeBytes = r.fileSizeBytes.flatMap { Int64($0) }
        game.ageRating = r.contentAdvisoryRating
        game.hasDetails = true
        return game
    }

    // MARK: Games and Arcade pages

    /// The shelves of lockups (game rows) on `apps.apple.com/<cc>/<path>`: "iphone/games" or
    /// "iphone/arcade". Nil if the page couldn't be read.
    static func shelves(path: String, country: String) async -> [EditorialShelf]? {
        guard let url = URL(string: "https://apps.apple.com/\(country.lowercased())/\(path)"),
              let page = await serverData(url),
              let shelves = page["shelves"] as? [[String: Any]] else { return nil }
        return shelves.compactMap { shelf -> EditorialShelf? in
            let header = shelf["header"] as? [String: Any]
            guard let title = (header?["title"] as? String).map(clean), !title.isEmpty,
                  let items = shelf["items"] as? [[String: Any]] else { return nil }
            let games = lockups(items)
            guard !games.isEmpty else { return nil }
            let roomID = findRoomID(header?["accessoryAction"]) ?? findRoomID(shelf["footerAction"])
            return EditorialShelf(title: title, roomID: roomID, games: games)
        }
    }

    /// A shelf's full list ("See All"), usually 50 games. Nil if it couldn't be read.
    static func room(_ id: String, country: String) async -> [StoreGame]? {
        guard let url = URL(string: "https://apps.apple.com/\(country.lowercased())/iphone/room/\(id)"),
              let page = await serverData(url),
              let shelves = page["shelves"] as? [[String: Any]] else { return nil }
        var seen = Set<Int>()
        var games: [StoreGame] = []
        for shelf in shelves {
            for game in lockups(shelf["items"] as? [[String: Any]] ?? []) where seen.insert(game.storeID).inserted {
                games.append(game)
            }
        }
        return games
    }

    private static func lockups(_ items: [[String: Any]]) -> [StoreGame] {
        var seen = Set<Int>()
        return items.compactMap { item -> StoreGame? in
            guard let idText = item["adamId"] as? String, let id = Int(idText), seen.insert(id).inserted,
                  let title = item["title"] as? String else { return nil }
            var game = StoreGame(kind: .appStore, storeID: id, name: clean(title))
            game.bundleID = item["bundleId"] as? String ?? ""
            game.developer = item["developerName"] as? String ?? ""
            game.rating = item["rating"] as? Double
            game.ratingCount = StoreFormat.parseCount(item["ratingCount"] as? String)
            if let template = (item["icon"] as? [String: Any])?["template"] as? String {
                game.iconURL = URL(string: fill(template, width: 512, height: 512))
            }
            let subtitle = (item["subtitle"] as? String).map(clean)
            if let subtitle, !subtitle.isEmpty { game.summary = subtitle }
            return game
        }
    }

    /// "…/rooms/6756757320?l=en-US" anywhere in a See All action.
    private static func findRoomID(_ value: Any?) -> String? {
        switch value {
        case let text as String:
            guard let range = text.range(of: "/rooms/") ?? text.range(of: "/room/") else { return nil }
            let digits = text[range.upperBound...].prefix { $0.isNumber }
            return digits.isEmpty ? nil : String(digits)
        case let dict as [String: Any]:
            for (_, inner) in dict {
                if let found = findRoomID(inner) { return found }
            }
            return nil
        case let list as [Any]:
            for inner in list {
                if let found = findRoomID(inner) { return found }
            }
            return nil
        default:
            return nil
        }
    }

    /// The page's own data: the JSON in `<script id="serialized-server-data">`, at data[0].data.
    private static func serverData(_ url: URL) async -> [String: Any]? {
        guard let data = await get(url, html: true),
              let html = String(data: data, encoding: .utf8),
              let marker = html.range(of: "id=\"serialized-server-data\""),
              let open = html.range(of: ">", range: marker.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex) else { return nil }
        let json = Data(html[open.upperBound..<close.lowerBound].utf8)
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let list = root["data"] as? [[String: Any]],
              let page = list.first?["data"] as? [String: Any] else { return nil }
        return page
    }

    // MARK: Controller check

    /// Does the game's product page list Controller in the row under its title? Reads the page
    /// only as far as that row (about 55 KB), unless the page isn't in English, when it reads on
    /// to the page's data. Nil if the page couldn't be read.
    static func hasController(trackID: Int, country: String) async -> Bool? {
        guard let url = URL(string: "https://apps.apple.com/\(country.lowercased())/app/id\(trackID)") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 25)
        request.setValue(safariUA, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                bytes.task.cancel()
                return nil
            }
            var buffer = Data()
            buffer.reserveCapacity(96 * 1024)
            var searchedTo = 0
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count - searchedTo >= 8 * 1024 {
                    let from = max(0, searchedTo - 64)
                    searchedTo = buffer.count
                    if let verdict = controllerVerdict(in: buffer, from: from) {
                        bytes.task.cancel()
                        return verdict
                    }
                }
            }
            if let verdict = controllerVerdict(in: buffer, from: max(0, searchedTo - 64)) { return verdict }
            return false
        } catch {
            return nil
        }
    }

    private static let controllerHeading = Data(">Controller<".utf8)
    private static let languageHeading = Data(">Language<".utf8)
    private static let sizeHeading = Data(">Size<".utf8)
    private static let controllerKey = Data("\"key\":\"controller\"".utf8)
    private static let controllersType = Data("\"type\":\"controllers\"".utf8)

    /// True as soon as a Controller mark shows up; false once the info row has ended without one.
    private static func controllerVerdict(in buffer: Data, from: Int) -> Bool? {
        let range = from..<buffer.count
        // The info row: Controller comes before Language and Size, so it's always found first.
        if buffer.range(of: controllerHeading, in: range) != nil { return true }
        if buffer.range(of: controllerKey, in: range) != nil || buffer.range(of: controllersType, in: range) != nil {
            return true
        }
        if buffer.range(of: languageHeading, in: range) != nil || buffer.range(of: sizeHeading, in: range) != nil {
            return false
        }
        return nil
    }

    // MARK: Helpers

    private static func get(_ url: URL, html: Bool = false) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 30)
        if html {
            request.setValue(safariUA, forHTTPHeaderField: "User-Agent")
            request.setValue("text/html", forHTTPHeaderField: "Accept")
        }
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }

    private static func label(_ value: Any?) -> String? {
        (value as? [String: Any])?["label"] as? String
    }

    /// Apple's names use non-breaking spaces.
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The feed's 100-pixel icon, asked for at 512.
    private static func bigIcon(_ url: String) -> String {
        guard let slash = url.range(of: "/", options: .backwards) else { return url }
        let last = url[slash.upperBound...]
        guard last.hasSuffix("bb.png") || last.hasSuffix("bb.jpg") else { return url }
        return String(url[..<slash.upperBound]) + "512x512bb.png"
    }

    /// Apple's artwork template: ".../{w}x{h}{c}.{f}".
    static func fill(_ template: String, width: Int, height: Int) -> String {
        template
            .replacingOccurrences(of: "{w}", with: String(width))
            .replacingOccurrences(of: "{h}", with: String(height))
            .replacingOccurrences(of: "{c}", with: "bb")
            .replacingOccurrences(of: "{f}", with: "jpg")
    }

    private static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withFullDate]
        return formatter.date(from: String(text.prefix(10)))
    }
}
