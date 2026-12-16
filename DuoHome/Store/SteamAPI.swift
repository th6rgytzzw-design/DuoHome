import Foundation

/// Steam's public store endpoints for the Store tab (quick checks, Dec 11, 2026). None needs a
/// key except the owned-games list:
/// - `IStoreBrowseService/GetItems`: price and discount, review score, controller support
///   (category 28 is full, 18 partial), tags, release date and art for up to 150 games at once
///   (200 works; 400 is too long an address);
/// - `appdetails`: one game in full (description, screenshots), for its page;
/// - `IStoreService/GetTagList`: tag names;
/// - the search page's Top Sellers, and `featuredcategories` (New Releases).
enum SteamAPI {
    /// Steam's art lives here; GetItems gives each game's path and file names.
    static let assetBase = "https://shared.akamai.steamstatic.com/store_item_assets/"
    static let batchSize = 150

    // MARK: GetItems

    private struct ItemsResponse: Decodable {
        struct Inner: Decodable { let storeItems: [Item]? }
        let response: Inner?
    }

    private struct Item: Decodable {
        let appid: Int?
        let id: Int?
        let success: Int?
        let name: String?
        let isFree: Bool?
        let bestPurchaseOption: Purchase?
        let reviews: Reviews?
        let categories: Categories?
        let tagids: [Int]?
        let basicInfo: Basic?
        let release: Release?
        let assets: Assets?
    }

    private struct Purchase: Decodable {
        let finalPriceInCents: FlexibleInt?
        let originalPriceInCents: FlexibleInt?
        let formattedFinalPrice: String?
        let formattedOriginalPrice: String?
        let discountPct: Int?
    }

    private struct Reviews: Decodable {
        struct Summary: Decodable {
            let reviewCount: Int?
            let percentPositive: Int?
            let reviewScoreLabel: String?
        }
        let summaryFiltered: Summary?
    }

    private struct Categories: Decodable {
        let controllerCategoryids: [Int]?
    }

    private struct Basic: Decodable {
        struct Name: Decodable { let name: String? }
        let shortDescription: String?
        let developers: [Name]?
        let publishers: [Name]?
    }

    private struct Release: Decodable {
        let steamReleaseDate: Int?
        let originalSteamReleaseDate: Int?
        let isComingSoon: Bool?
    }

    private struct Assets: Decodable {
        let assetUrlFormat: String?
        let header: String?
        let mainCapsule: String?
        let libraryCapsule: String?
        let libraryCapsule2x: String?
        let libraryHero: String?
    }

    /// Prices arrive as strings ("2499"); accept numbers too.
    private struct FlexibleInt: Decodable {
        let value: Int

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Int.self) {
                value = number
            } else {
                value = Int(try container.decode(String.self)) ?? 0
            }
        }
    }

    /// Up to `batchSize` games in one request, with tag names from `tags`. Nil if the request
    /// failed.
    static func items(appIDs: [Int], country: String, tags: [Int: String]) async -> [StoreGame]? {
        guard !appIDs.isEmpty else { return [] }
        let input: [String: Any] = [
            "ids": appIDs.map { ["appid": $0] },
            "context": ["language": "english", "country_code": country.uppercased()],
            "data_request": [
                "include_basic_info": true, "include_reviews": true, "include_release": true,
                "include_assets": true, "include_tag_count": 8
            ] as [String: Any]
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: input),
              let text = String(data: json, encoding: .utf8),
              let url = URL(string: "https://api.steampowered.com/IStoreBrowseService/GetItems/v1/?input_json=" + encode(text)),
              let data = await get(url) else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? decoder.decode(ItemsResponse.self, from: data) else { return nil }
        return (decoded.response?.storeItems ?? []).compactMap { game(from: $0, tags: tags) }
    }

    private static func game(from item: Item, tags: [Int: String]) -> StoreGame? {
        guard let appID = item.appid ?? item.id, item.success == nil || item.success == 1,
              let name = item.name, !name.isEmpty else { return nil }
        var game = StoreGame(kind: .steam, storeID: appID, name: name)
        game.developer = item.basicInfo?.publishers?.first?.name ?? item.basicInfo?.developers?.first?.name ?? ""
        game.summary = item.basicInfo?.shortDescription.map(plainText)
        if item.isFree == true {
            game.price = 0
        } else if let option = item.bestPurchaseOption, let final = option.finalPriceInCents?.value {
            game.price = Double(final) / 100
            game.formattedPrice = option.formattedFinalPrice
            game.discountPercent = option.discountPct ?? 0
            if let original = option.originalPriceInCents?.value, original > final {
                game.originalPrice = Double(original) / 100
                game.formattedOriginalPrice = option.formattedOriginalPrice
            }
        }
        if let summary = item.reviews?.summaryFiltered {
            game.reviewCount = summary.reviewCount
            game.reviewPercent = summary.percentPositive
            game.reviewLabel = summary.reviewScoreLabel
        }
        let controller = item.categories?.controllerCategoryids ?? []
        game.controller = controller.contains(28) ? .full : (controller.contains(18) ? .partial : .none)
        game.tags = (item.tagids ?? []).compactMap { tags[$0] }
        if let seconds = item.release?.steamReleaseDate ?? item.release?.originalSteamReleaseDate, seconds > 0 {
            game.releaseDate = Date(timeIntervalSince1970: TimeInterval(seconds))
        }
        game.comingSoon = item.release?.isComingSoon ?? false
        if let assets = item.assets, let format = assets.assetUrlFormat {
            func asset(_ file: String?) -> URL? {
                guard let file, !file.isEmpty else { return nil }
                return URL(string: assetBase + format.replacingOccurrences(of: "${FILENAME}", with: file))
            }
            game.headerURL = asset(assets.header) ?? asset(assets.mainCapsule)
            game.posterURL = asset(assets.libraryCapsule2x) ?? asset(assets.libraryCapsule)
            game.heroURL = asset(assets.libraryHero) ?? game.headerURL
        }
        if game.headerURL == nil {
            game.headerURL = URL(string: "\(assetBase)steam/apps/\(appID)/header.jpg")
        }
        game.hasDetails = true
        return game
    }

    // MARK: One game in full

    struct Details {
        var description: String?
        var screenshots: [URL]
        var genres: [String]
        var developers: [String]
        var metacritic: Int?
    }

    /// A game's description and screenshots, for its page.
    static func details(appID: Int, country: String) async -> Details? {
        guard let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&cc=\(country.lowercased())&l=english"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = root[String(appID)] as? [String: Any],
              let info = entry["data"] as? [String: Any] else { return nil }
        let about = (info["about_the_game"] as? String) ?? (info["detailed_description"] as? String)
        let shots = (info["screenshots"] as? [[String: Any]] ?? []).compactMap { shot -> URL? in
            (shot["path_full"] as? String).flatMap { URL(string: $0) }
        }
        let genres = (info["genres"] as? [[String: Any]] ?? []).compactMap { $0["description"] as? String }
        let developers = info["developers"] as? [String] ?? []
        let metacritic = (info["metacritic"] as? [String: Any])?["score"] as? Int
        return Details(description: about.map(plainText), screenshots: shots, genres: genres,
                       developers: developers, metacritic: metacritic)
    }

    // MARK: Lists

    /// Tag IDs to names.
    static func tagNames() async -> [Int: String]? {
        guard let url = URL(string: "https://api.steampowered.com/IStoreService/GetTagList/v1/?language=english"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tags = (root["response"] as? [String: Any])?["tags"] as? [[String: Any]] else { return nil }
        var names: [Int: String] = [:]
        for tag in tags {
            if let id = tag["tagid"] as? Int, let name = tag["name"] as? String { names[id] = name }
        }
        return names
    }

    /// Steam's Top Sellers (games only), in order: the first `pages` × 100 (checked Dec 11, 2026:
    /// about 1 in 5 of them is on GeForce NOW).
    static func topSellers(country: String, pages: Int = 3) async -> [Int]? {
        var ids: [Int] = []
        var anyPage = false
        for page in 0..<pages {
            let address = "https://store.steampowered.com/search/results/?query&start=\(page * 100)&count=100"
                + "&filter=topsellers&infinite=1&category1=998&cc=\(country.lowercased())&l=english"
            guard let url = URL(string: address), let data = await get(url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let html = root["results_html"] as? String else { break }
            anyPage = true
            ids += appIDs(inSearchHTML: html)
        }
        return anyPage ? ids : nil
    }

    /// Steam's front-page New Releases.
    static func newReleases(country: String) async -> [Int]? {
        guard let url = URL(string: "https://store.steampowered.com/api/featuredcategories?cc=\(country.lowercased())&l=english"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let items = (root["new_releases"] as? [String: Any])?["items"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? Int }
    }

    private static func appIDs(inSearchHTML html: String) -> [Int] {
        var ids: [Int] = []
        var rest = html[...]
        let marker = "data-ds-appid=\""
        while let range = rest.range(of: marker) {
            let digits = rest[range.upperBound...].prefix { $0.isNumber }
            // Bundles list several IDs ("123,456"); keep single games.
            let after = rest[range.upperBound...].dropFirst(digits.count).first
            if let id = Int(digits), after == "\"" { ids.append(id) }
            rest = rest[range.upperBound...]
        }
        return ids
    }

    // MARK: Your library (needs a Steam Web API key)

    /// The app IDs of games on a Steam account. Nil if Steam said no (wrong key or ID, or a
    /// private profile).
    static func ownedGames(steamID: String, key: String) async -> Set<Int>? {
        guard !key.isEmpty, let resolved = await resolveSteamID(steamID, key: key),
              let url = URL(string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/?key=\(encode(key))&steamid=\(resolved)&include_played_free_games=1&format=json"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any] else { return nil }
        let games = response["games"] as? [[String: Any]] ?? []
        return Set(games.compactMap { $0["appid"] as? Int })
    }

    /// One game on your Steam account, with its name and your hours (Phase 16b).
    struct OwnedGame: Codable, Hashable {
        var appID: Int
        var name: String
        /// `playtime_forever`: minutes played on Steam anywhere (PC included).
        var minutes: Int
        var lastPlayed: Date?
    }

    /// Every game on a Steam account, with names and play time. Nil if Steam said no (wrong key
    /// or ID, or game details set to private).
    static func ownedGamesDetailed(steamID: String, key: String) async -> [OwnedGame]? {
        guard !key.isEmpty, let resolved = await resolveSteamID(steamID, key: key),
              let url = URL(string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/?key=\(encode(key))&steamid=\(resolved)&include_appinfo=1&include_played_free_games=1&format=json"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any] else { return nil }
        let games = response["games"] as? [[String: Any]] ?? []
        return games.compactMap { game in
            guard let appID = game["appid"] as? Int else { return nil }
            let name = (game["name"] as? String) ?? "App \(appID)"
            let minutes = game["playtime_forever"] as? Int ?? 0
            let last = (game["rtime_last_played"] as? Int).flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
            return OwnedGame(appID: appID, name: name, minutes: minutes, lastPlayed: last)
        }
    }

    /// A 17-digit SteamID as is; a custom profile name is looked up.
    static func resolveSteamID(_ text: String, key: String) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = trimmed
        // A pasted profile address: steamcommunity.com/id/<name> or /profiles/<id>.
        for marker in ["/profiles/", "/id/"] {
            if let range = trimmed.range(of: marker) {
                name = String(trimmed[range.upperBound...].prefix { $0 != "/" && $0 != "?" })
            }
        }
        if name.count >= 16, name.allSatisfy(\.isNumber) { return name }
        guard !name.isEmpty,
              let url = URL(string: "https://api.steampowered.com/ISteamUser/ResolveVanityURL/v1/?key=\(encode(key))&vanityurl=\(encode(name))"),
              let data = await get(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let response = root["response"] as? [String: Any],
              let id = response["steamid"] as? String else { return nil }
        return id
    }

    // MARK: Helpers

    static func get(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return data
    }

    /// Unreserved characters only, so JSON or a key can sit in a query.
    static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// Steam's descriptions are HTML: tags out, breaks kept, entities decoded.
    static func plainText(_ html: String) -> String {
        var text = html
        for tag in ["<br>", "<br/>", "<br />", "</p>", "</li>", "</h1>", "</h2>", "</h3>"] {
            text = text.replacingOccurrences(of: tag, with: "\n", options: .caseInsensitive)
        }
        text = text.replacingOccurrences(of: "<li>", with: "• ", options: .caseInsensitive)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = ["&amp;": "&", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">",
                        "&nbsp;": " ", "&reg;": "®", "&trade;": "™", "&copy;": "©", "&ndash;": "–", "&mdash;": "—"]
        for (entity, value) in entities {
            text = text.replacingOccurrences(of: entity, with: value)
        }
        text = text.replacingOccurrences(of: "\n[ \t]+", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
