import Foundation

// The Store tab (Phase 13): App Store games that work with a controller, and Steam games that
// play on GeForce NOW. DuoHome doesn't sell anything; buying happens in Apple's App Store sheet
// or on Steam's site.

// MARK: - Stores

enum StoreKind: String, Codable, CaseIterable, Identifiable {
    case appStore, steam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .appStore: return "App Store"
        case .steam: return "Steam on GeForce NOW"
        }
    }

    var shortTitle: String {
        switch self {
        case .appStore: return "App Store"
        case .steam: return "Steam"
        }
    }

    var symbol: String {
        switch self {
        case .appStore: return "applelogo"
        case .steam: return "cloud.fill"
        }
    }

    /// Prefix for game IDs ("app:805603214", "steam:367520").
    var idPrefix: String { self == .appStore ? "app" : "steam" }
}

/// How well a game works with a controller. App Store games are either Controller or not
/// (`full` or `none`); Steam has full and partial support.
enum ControllerSupport: String, Codable {
    case unknown, none, partial, full

    var supported: Bool { self == .partial || self == .full }
}

// MARK: - Game

/// A game from either store, with everything the rows, grids and game pages show. Values that
/// aren't known yet are nil (or `.unknown`).
struct StoreGame: Identifiable, Hashable, Codable {
    var kind: StoreKind
    /// The App Store track ID or the Steam app ID.
    var storeID: Int
    var name: String
    var bundleID: String = ""
    /// Developer (App Store) or publisher (Steam).
    var developer: String = ""
    /// Square icon (App Store).
    var iconURL: URL? = nil
    /// Portrait art (Steam's 600×900 library capsule).
    var posterURL: URL? = nil
    /// Wide art (Steam's header).
    var headerURL: URL? = nil
    /// The backdrop: Steam's library hero, or an App Store screenshot.
    var heroURL: URL? = nil
    /// App Store categories, or GeForce NOW's genres for Steam games.
    var genres: [String] = []
    /// Steam's user tags.
    var tags: [String] = []
    /// The price now, in the store's currency: nil if not known yet, 0 if free.
    var price: Double? = nil
    /// Steam: the price before the sale.
    var originalPrice: Double? = nil
    var discountPercent: Int = 0
    var formattedPrice: String? = nil
    var formattedOriginalPrice: String? = nil
    var currency: String? = nil
    var isArcade = false
    /// App Store stars (0–5) and how many ratings.
    var rating: Double? = nil
    var ratingCount: Int? = nil
    /// Steam reviews: % positive, the label ("Very Positive") and how many.
    var reviewPercent: Int? = nil
    var reviewLabel: String? = nil
    var reviewCount: Int? = nil
    var releaseDate: Date? = nil
    var comingSoon = false
    var controller: ControllerSupport = .unknown
    /// In Apple's Great Games on iPhone Duo list.
    var madeForDuo = false
    /// The game's own description or What's New says "iPhone Duo".
    var mentionsDuo = false
    var summary: String? = nil
    var details: String? = nil
    var ageRating: String? = nil
    var sizeBytes: Int64? = nil
    var screenshots: [URL] = []
    /// Has the full set (App Store lookup, or Steam's batch data).
    var hasDetails = false

    var id: String { Self.id(kind, storeID) }

    static func id(_ kind: StoreKind, _ storeID: Int) -> String { "\(kind.idPrefix):\(storeID)" }

    init(kind: StoreKind, storeID: Int, name: String) {
        self.kind = kind
        self.storeID = storeID
        self.name = name
    }

    var isFree: Bool { price == 0 && !isArcade }
    var onSale: Bool { discountPercent > 0 }

    /// The price as the store shows it: "Free", "$9.99", "Apple Arcade", or nil if unknown.
    var priceLabel: String? {
        if isArcade { return "Apple Arcade" }
        guard let price else { return nil }
        if price == 0 { return "Free" }
        if let formattedPrice, !formattedPrice.isEmpty { return formattedPrice }
        return StoreFormat.money(price, currency: currency)
    }

    /// "★ 4.8 · 1.1M ratings" or "Very Positive · 92%".
    var ratingLabel: String? {
        switch kind {
        case .appStore:
            guard let rating, rating > 0 else { return nil }
            var text = "★ " + String(format: "%.1f", rating)
            if let count = ratingCount, count > 0 { text += " · \(StoreFormat.count(count)) ratings" }
            return text
        case .steam:
            guard let label = reviewLabel, !label.isEmpty else { return nil }
            if let percent = reviewPercent, (reviewCount ?? 0) > 0 { return "\(label) · \(percent)%" }
            return label
        }
    }

    /// Short line under a card.
    var cardCaption: String {
        var parts: [String] = []
        if let price = priceLabel { parts.append(price) }
        switch kind {
        case .appStore:
            if let rating, rating > 0 { parts.append("★ " + String(format: "%.1f", rating)) }
        case .steam:
            if let percent = reviewPercent, (reviewCount ?? 0) > 0 { parts.append("\(percent)%") }
        }
        return parts.isEmpty ? (developer.isEmpty ? " " : developer) : parts.joined(separator: " · ")
    }

    /// The art for a card: the icon (App Store) or the portrait capsule (Steam).
    var cardArtURL: URL? { kind == .appStore ? iconURL : (posterURL ?? headerURL) }

    var storePageURL: URL? {
        switch kind {
        case .appStore: return URL(string: "https://apps.apple.com/app/id\(storeID)")
        case .steam: return URL(string: "https://store.steampowered.com/app/\(storeID)")
        }
    }
}

extension StoreGame {
    private enum CodingKeys: String, CodingKey {
        case kind, storeID, name, bundleID, developer, iconURL, posterURL, headerURL, heroURL, genres, tags
        case price, originalPrice, discountPercent, formattedPrice, formattedOriginalPrice, currency, isArcade
        case rating, ratingCount, reviewPercent, reviewLabel, reviewCount, releaseDate, comingSoon, controller
        case madeForDuo, mentionsDuo, summary, details, ageRating, sizeBytes, screenshots, hasDetails
    }

    // Tolerant decoding, so the Wishlist and caches survive new fields in later versions.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(StoreKind.self, forKey: .kind)
        storeID = try c.decode(Int.self, forKey: .storeID)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Untitled"
        bundleID = (try? c.decodeIfPresent(String.self, forKey: .bundleID)) ?? ""
        developer = (try? c.decodeIfPresent(String.self, forKey: .developer)) ?? ""
        iconURL = try? c.decodeIfPresent(URL.self, forKey: .iconURL)
        posterURL = try? c.decodeIfPresent(URL.self, forKey: .posterURL)
        headerURL = try? c.decodeIfPresent(URL.self, forKey: .headerURL)
        heroURL = try? c.decodeIfPresent(URL.self, forKey: .heroURL)
        genres = (try? c.decodeIfPresent([String].self, forKey: .genres)) ?? []
        tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []
        price = try? c.decodeIfPresent(Double.self, forKey: .price)
        originalPrice = try? c.decodeIfPresent(Double.self, forKey: .originalPrice)
        discountPercent = (try? c.decodeIfPresent(Int.self, forKey: .discountPercent)) ?? 0
        formattedPrice = try? c.decodeIfPresent(String.self, forKey: .formattedPrice)
        formattedOriginalPrice = try? c.decodeIfPresent(String.self, forKey: .formattedOriginalPrice)
        currency = try? c.decodeIfPresent(String.self, forKey: .currency)
        isArcade = (try? c.decodeIfPresent(Bool.self, forKey: .isArcade)) ?? false
        rating = try? c.decodeIfPresent(Double.self, forKey: .rating)
        ratingCount = try? c.decodeIfPresent(Int.self, forKey: .ratingCount)
        reviewPercent = try? c.decodeIfPresent(Int.self, forKey: .reviewPercent)
        reviewLabel = try? c.decodeIfPresent(String.self, forKey: .reviewLabel)
        reviewCount = try? c.decodeIfPresent(Int.self, forKey: .reviewCount)
        releaseDate = try? c.decodeIfPresent(Date.self, forKey: .releaseDate)
        comingSoon = (try? c.decodeIfPresent(Bool.self, forKey: .comingSoon)) ?? false
        controller = (try? c.decodeIfPresent(ControllerSupport.self, forKey: .controller)) ?? .unknown
        madeForDuo = (try? c.decodeIfPresent(Bool.self, forKey: .madeForDuo)) ?? false
        mentionsDuo = (try? c.decodeIfPresent(Bool.self, forKey: .mentionsDuo)) ?? false
        summary = try? c.decodeIfPresent(String.self, forKey: .summary)
        details = try? c.decodeIfPresent(String.self, forKey: .details)
        ageRating = try? c.decodeIfPresent(String.self, forKey: .ageRating)
        sizeBytes = try? c.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        screenshots = (try? c.decodeIfPresent([URL].self, forKey: .screenshots)) ?? []
        hasDetails = (try? c.decodeIfPresent(Bool.self, forKey: .hasDetails)) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(storeID, forKey: .storeID)
        try c.encode(name, forKey: .name)
        try c.encode(bundleID, forKey: .bundleID)
        try c.encode(developer, forKey: .developer)
        try c.encodeIfPresent(iconURL, forKey: .iconURL)
        try c.encodeIfPresent(posterURL, forKey: .posterURL)
        try c.encodeIfPresent(headerURL, forKey: .headerURL)
        try c.encodeIfPresent(heroURL, forKey: .heroURL)
        try c.encode(genres, forKey: .genres)
        try c.encode(tags, forKey: .tags)
        try c.encodeIfPresent(price, forKey: .price)
        try c.encodeIfPresent(originalPrice, forKey: .originalPrice)
        try c.encode(discountPercent, forKey: .discountPercent)
        try c.encodeIfPresent(formattedPrice, forKey: .formattedPrice)
        try c.encodeIfPresent(formattedOriginalPrice, forKey: .formattedOriginalPrice)
        try c.encodeIfPresent(currency, forKey: .currency)
        try c.encode(isArcade, forKey: .isArcade)
        try c.encodeIfPresent(rating, forKey: .rating)
        try c.encodeIfPresent(ratingCount, forKey: .ratingCount)
        try c.encodeIfPresent(reviewPercent, forKey: .reviewPercent)
        try c.encodeIfPresent(reviewLabel, forKey: .reviewLabel)
        try c.encodeIfPresent(reviewCount, forKey: .reviewCount)
        try c.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try c.encode(comingSoon, forKey: .comingSoon)
        try c.encode(controller, forKey: .controller)
        try c.encode(madeForDuo, forKey: .madeForDuo)
        try c.encode(mentionsDuo, forKey: .mentionsDuo)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encodeIfPresent(details, forKey: .details)
        try c.encodeIfPresent(ageRating, forKey: .ageRating)
        try c.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        try c.encode(screenshots, forKey: .screenshots)
        try c.encode(hasDetails, forKey: .hasDetails)
    }
}

// MARK: - Rows

/// A row of games on a store's main page. Rows show their first ten games and a Show all card.
struct StoreRow: Identifiable, Equatable {
    let id: String
    var title: String
    var kind: StoreKind
    /// Game IDs in the row's own order (chart position, discount, …).
    var gameIDs: [String]
    /// Apple's full list for this row ("See All"), read when Show all opens.
    var roomID: String? = nil
    /// A category row: its charts load when the row comes near the screen.
    var chartGenre: Int? = nil
    var loaded = true
    /// Keep only games (the new-apps chart has every kind of app).
    var gamesOnly = false
    /// What the row's own order is, for Show all's first sort ("Chart position").
    var orderName = "Row order"
    /// The Wishlist and your Steam library show every game, controller or not.
    var showsEverything = false

    static let visibleLimit = 10
}

/// Show all, Search results or the Wishlist, full screen with sort and filters.
struct StoreGridRequest: Identifiable, Equatable {
    enum Source: Equatable {
        case row(String)
        case search(String)
        case wishlist
    }

    let id = UUID()
    let source: Source
    let title: String
    /// Nil for the Wishlist, which has both stores.
    let kind: StoreKind?
    var gameIDs: [String]
    var roomID: String? = nil
    var orderName = "Row order"

    static func == (lhs: StoreGridRequest, rhs: StoreGridRequest) -> Bool { lhs.id == rhs.id }
}

/// A game page, on top of everything.
struct StoreGameRoute: Identifiable, Equatable {
    let id = UUID()
    let game: StoreGame

    static func == (lhs: StoreGameRoute, rhs: StoreGameRoute) -> Bool { lhs.id == rhs.id }
}

// MARK: - Sort and filters

enum StoreSort: String, CaseIterable, Identifiable {
    case rowOrder, rating, discount, price, reviews, newest, name

    var id: String { rawValue }

    func title(rowOrder: String) -> String {
        switch self {
        case .rowOrder: return rowOrder
        case .rating: return "Rating"
        case .discount: return "Discount"
        case .price: return "Price"
        case .reviews: return "Reviews"
        case .newest: return "Newest"
        case .name: return "Name"
        }
    }

    var symbol: String {
        switch self {
        case .rowOrder: return "list.number"
        case .rating: return "star"
        case .discount: return "tag"
        case .price: return "dollarsign.circle"
        case .reviews: return "hand.thumbsup"
        case .newest: return "calendar"
        case .name: return "textformat"
        }
    }

    static func options(for kind: StoreKind?) -> [StoreSort] {
        switch kind {
        case .appStore: return [.rowOrder, .rating, .price, .newest, .name]
        case .steam: return [.rowOrder, .discount, .price, .reviews, .newest, .name]
        case nil: return [.rowOrder, .price, .discount, .name]
        }
    }
}

enum PriceFilter: String, CaseIterable {
    case any, free, paid, under5, under10, under20, under40, arcade, onSale

    func title(dollars: Bool) -> String {
        let symbol = dollars ? "$" : ""
        switch self {
        case .any: return "Any price"
        case .free: return "Free"
        case .paid: return "Paid"
        case .under5: return "Under \(symbol)5"
        case .under10: return "Under \(symbol)10"
        case .under20: return "Under \(symbol)20"
        case .under40: return "Under \(symbol)40"
        case .arcade: return "Apple Arcade"
        case .onSale: return "On sale"
        }
    }

    static func options(for kind: StoreKind) -> [PriceFilter] {
        kind == .appStore ? [.any, .free, .paid, .under5, .under10, .under20, .arcade]
            : [.any, .free, .under10, .under20, .under40, .onSale]
    }

    func matches(_ game: StoreGame) -> Bool {
        func under(_ limit: Double) -> Bool {
            guard !game.isArcade, let price = game.price else { return false }
            return price < limit
        }
        switch self {
        case .any: return true
        case .free: return game.isFree
        case .paid: return !game.isArcade && (game.price ?? 0) > 0
        case .under5: return under(5)
        case .under10: return under(10)
        case .under20: return under(20)
        case .under40: return under(40)
        case .arcade: return game.isArcade
        case .onSale: return game.onSale
        }
    }
}

enum ControllerFilter: String, CaseIterable {
    /// Everything, checked or not.
    case any
    /// Controller (App Store), or full or partial support (Steam).
    case supported
    /// Steam: full support only.
    case full

    func title(for kind: StoreKind?) -> String {
        switch self {
        case .any: return "Everything"
        case .supported: return kind == .steam ? "Full or partial" : "Controller games"
        case .full: return "Full support only"
        }
    }

    static func options(for kind: StoreKind) -> [ControllerFilter] {
        kind == .appStore ? [.supported, .any] : [.supported, .full, .any]
    }

    func matches(_ game: StoreGame) -> Bool {
        switch self {
        case .any: return true
        case .supported: return game.controller.supported
        case .full: return game.controller == .full
        }
    }
}

enum DuoFilter: String, CaseIterable {
    case any, madeFor, mentions

    var title: String {
        switch self {
        case .any: return "Any"
        case .madeFor: return "Made for iPhone Duo"
        case .mentions: return "Made for or mentions it"
        }
    }

    func matches(_ game: StoreGame) -> Bool {
        switch self {
        case .any: return true
        case .madeFor: return game.madeForDuo
        case .mentions: return game.madeForDuo || game.mentionsDuo
        }
    }
}

enum OwnedFilter: String, CaseIterable {
    case any, owned, notOwned

    var title: String {
        switch self {
        case .any: return "Any"
        case .owned: return "In your library"
        case .notOwned: return "Not owned"
        }
    }
}

/// The filters on a Show all grid (and search results opened as a grid).
struct StoreFilters: Equatable {
    /// An App Store category or a GeForce NOW genre.
    var category: String? = nil
    var price: PriceFilter = .any
    var minStars: Double = 0
    var minRatings: Int = 0
    var minReviewPercent: Int = 0
    var controller: ControllerFilter = .any
    var duo: DuoFilter = .any
    var owned: OwnedFilter = .any
    /// The Wishlist: one store or both.
    var store: StoreKind? = nil

    static func defaults(for kind: StoreKind?) -> StoreFilters {
        var filters = StoreFilters()
        if kind != nil, StoreSettings.controllerOnly { filters.controller = .supported }
        return filters
    }

    var activeCount: Int {
        var count = 0
        if price != .any { count += 1 }
        if minStars > 0 || minRatings > 0 || minReviewPercent > 0 { count += 1 }
        if controller != .any { count += 1 }
        if duo != .any { count += 1 }
        if owned != .any { count += 1 }
        if store != nil { count += 1 }
        return count
    }
}

// MARK: - Wishlist and prices

struct WishlistEntry: Codable, Identifiable, Equatable {
    var game: StoreGame
    var addedAt: Date
    /// The price when it was last checked.
    var lastPrice: Double?
    /// A drop since it was added: what it cost before, and when it fell.
    var dropFrom: Double?
    var droppedAt: Date?

    var id: String { game.id }
}

/// The last price DuoHome saw for an App Store game, for Price Drops.
struct PriceRecord: Codable, Equatable {
    var price: Double
    var seenAt: Date
    var previous: Double?
    var droppedAt: Date?
}

// MARK: - Settings

/// Settings › Store.
enum StoreSettings {
    private enum Keys {
        static let country = "store.country"
        static let controllerOnly = "store.controllerOnly"
        static let steamID = "store.steamID"
        static let steamKey = "store.steamAPIKey"
    }

    /// The phone's region, as a two-letter code.
    static var phoneRegion: String { (Locale.current.region?.identifier ?? "US").uppercased() }

    /// The country for prices; empty means the phone's region.
    static var countryOverride: String {
        get { UserDefaults.standard.string(forKey: Keys.country) ?? "" }
        set { UserDefaults.standard.set(newValue.uppercased(), forKey: Keys.country) }
    }

    /// Two letters, upper case ("US").
    static var country: String {
        let saved = countryOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.count == 2 ? saved.uppercased() : phoneRegion
    }

    static var controllerOnly: Bool {
        get { UserDefaults.standard.object(forKey: Keys.controllerOnly) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Keys.controllerOnly) }
    }

    static var steamID: String {
        get { UserDefaults.standard.string(forKey: Keys.steamID) ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Keys.steamID) }
    }

    static var steamAPIKey: String {
        get { Keychain.get(Keys.steamKey) ?? "" }
        set { Keychain.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), for: Keys.steamKey) }
    }

    static var hasSteamAccount: Bool { !steamID.isEmpty && !steamAPIKey.isEmpty }

    /// Prices in dollars get "$" in filter names.
    static var usesDollars: Bool { ["US", "CA", "AU", "NZ", "SG", "HK", "MX"].contains(country) }
}

// MARK: - Formatting

enum StoreFormat {
    /// "1.1M", "23K", "812".
    static func count(_ value: Int) -> String {
        switch value {
        case 1_000_000...: return String(format: value >= 10_000_000 ? "%.0fM" : "%.1fM", Double(value) / 1_000_000)
        case 10_000...: return "\(value / 1000)K"
        case 1_000...: return String(format: "%.1fK", Double(value) / 1000)
        default: return "\(value)"
        }
    }

    /// Apple's "2.9M" or "21K" counts back to a number.
    static func parseCount(_ text: String?) -> Int? {
        guard var text = text?.trimmingCharacters(in: .whitespaces).uppercased(), !text.isEmpty else { return nil }
        var multiplier = 1.0
        if text.hasSuffix("M") { multiplier = 1_000_000; text.removeLast() }
        else if text.hasSuffix("K") { multiplier = 1_000; text.removeLast() }
        guard let number = Double(text.replacingOccurrences(of: ",", with: "")) else { return nil }
        return Int(number * multiplier)
    }

    static func money(_ value: Double, currency: String?) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency ?? "USD"
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static let shortDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter
    }()
}
