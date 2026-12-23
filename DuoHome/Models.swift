import SwiftUI
import UIKit

// MARK: - Categories ("shelves")

enum ItemCategory: String, Codable, CaseIterable, Identifiable {
    case game, emulator, media, app
    /// GeForce NOW games played through CloudGear (the Cloud shelf in Games).
    case cloud

    var id: String { rawValue }

    var title: String {
        switch self {
        case .game: return "Games"
        case .emulator: return "Emulators"
        case .media: return "Media"
        case .app: return "Apps"
        case .cloud: return "Cloud"
        }
    }

    var singular: String {
        switch self {
        case .game: return "Game"
        case .emulator: return "Emulator"
        case .media: return "Media"
        case .app: return "App"
        case .cloud: return "Cloud game"
        }
    }

    var symbol: String {
        switch self {
        case .game: return "gamecontroller.fill"
        case .emulator: return "arcade.stick.console.fill"
        case .media: return "play.rectangle.fill"
        case .app: return "square.grid.2x2.fill"
        case .cloud: return "cloud.fill"
        }
    }

    /// Games-like tiles: they say Play, get art from SteamGridDB and count as played.
    var isPlayable: Bool { self == .game || self == .emulator || self == .cloud }
}

/// The Games tab's shelves, which L1/R1 move between (Phase 9a): All Games, Native, Cloud and
/// one per console. A tile's shelf comes from what it is: a cloud game, a game set to a console,
/// or anything else (native iOS games and apps).
enum Shelf: Hashable {
    /// Everything, most recently played first.
    case all
    /// Native iOS games and apps: anything that isn't a cloud game or set to a console.
    case native
    /// GeForce NOW games played in CloudGear.
    case cloud
    /// Games for one console: RewindBox games set to it (and nx2apple games on Switch).
    case console(GameConsole)
    /// One kind of tile, for Home and Settings (not a Games shelf).
    case category(ItemCategory)

    static let allShelves: [Shelf] = [
        .all, .native, .cloud,
        .console(.nintendoSwitch), .console(.ps2), .console(.wii), .console(.gc)
    ]

    /// The Games tab's shelves: the ones above, then a shelf for each other console you've
    /// added a game for (Xbox 360, Switch 2, PS3…), in the console list's order (Phase 18).
    static func gameShelves(in items: [LauncherItem]) -> [Shelf] {
        let used = Set(items.compactMap { $0.category == .cloud ? nil : $0.console })
        let extra = GameConsole.allCases
            .filter { console in used.contains(console) && !allShelves.contains(.console(console)) }
            .map { Shelf.console($0) }
        return allShelves + extra
    }

    var title: String {
        switch self {
        case .all: return "All Games"
        case .native: return "Native"
        case .cloud: return "Cloud"
        case .console(let console): return console.title
        case .category(let category): return category.title
        }
    }

    func contains(_ item: LauncherItem) -> Bool {
        switch self {
        case .all: return true
        case .native: return item.category != .cloud && item.console == nil
        case .cloud: return item.category == .cloud
        case .console(let console): return item.category != .cloud && item.console == console
        case .category(let category): return item.category == category
        }
    }
}

// MARK: - How an item gets opened

enum LaunchMethod: String, Codable, CaseIterable, Identifiable {
    // Order matters: it's the order the editor lists them in, and Bundle ID is the default.
    case bundleID, shortcut, url, rewindBox, cloudGear

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bundleID: return "Bundle ID"
        case .shortcut: return "Shortcut"
        case .url: return "URL scheme"
        case .rewindBox: return "RewindBox game"
        case .cloudGear: return "CloudGear game"
        }
    }

    var help: String {
        switch self {
        case .bundleID:
            return "Opens the app instantly, with no Shortcuts flash. Your sideloading app (Sideloadly, SideStore, AltStore) shows each app's bundle ID; sideloading can change it, so copy it from there. If it ever fails to open, DuoHome runs the fallback shortcut instead."
        case .shortcut:
            return "Works for any app, sideloaded ones included, but Shortcuts flashes on screen for a moment. In Shortcuts, make a shortcut with a single Open App action (for example “Open Kodi”) and type its exact name here."
        case .url:
            return "Opens the app directly with no Shortcuts hop. Only works for apps that register a URL scheme, like infuse://. For apps you build yourself, you can add one to their Info.plist."
        case .rewindBox:
            return "Opens this game straight in RewindBox. Type its name as RewindBox's library shows it and pick its console. This needs the DuoHome play-link patch in your RewindBox build (see the README); without it, RewindBox opens to its library instead."
        case .cloudGear:
            return "A GeForce NOW game played in CloudGear. It starts straight away once it has the store you play it on (filled in from NVIDIA's list; pick another here if you own it elsewhere) and its GeForce NOW game-id (paste the game's GeForce NOW link, from its page in CloudGear or on play.geforcenow.com). A Quick Launch link (a cloudgear:// link or any web address) wins over both. With nothing to go on, it just opens CloudGear."
        }
    }
}

// MARK: - Library item

struct LauncherItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var category: ItemCategory
    var method: LaunchMethod
    var target: String
    var shortcutInput: String = ""
    /// Bundle ID tiles run this shortcut if opening by bundle ID fails.
    var fallbackShortcut: String = ""
    /// Tiles used to have their own color. They're plain now; this is kept so older libraries
    /// and backups load unchanged.
    var accentHex: String = "#5B8CFF"
    /// Square tile art (cover art, or an App Store icon).
    var hasArt: Bool = false
    /// Portrait box art, used on the Games shelf.
    var hasBoxArt: Bool = false
    /// A wide banner, used as the backdrop when the tile is selected.
    var hasHero: Bool = false
    /// The game's logo, shown instead of its name above the Play button.
    var hasLogo: Bool = false
    /// The SteamGridDB game this tile's art came from, so "pick another image" starts there.
    var steamGridID: Int? = nil
    /// A `GameConsole` raw value, or empty.
    var platform: String = ""
    /// Cloud games: the game's GeForce NOW game-id (a UUID, from the game's link), if known.
    var cloudGameID: String = ""
    /// Cloud games: the GeForce NOW ID of the store copy you play (its `cmsId`, from NVIDIA's
    /// list), and that store's name.
    var cloudCmsID: String = ""
    var cloudStore: String = ""
    var lastLaunched: Date? = nil
    var launchCount: Int = 0
    /// Cloud games: the game's Steam app ID, when it's played on its Steam copy (added from your
    /// Steam library, or matched through NVIDIA's list). Used for Steam's hours and art.
    var steamAppID: Int? = nil
    /// When anything about the tile last changed (Phase 16), so the iPhone's and Mac's copies can
    /// be merged tile by tile later, newest change winning. Nil for tiles from before Phase 16.
    var modifiedAt: Date? = nil
    /// Ways to start this tile on other devices (Phase 19: the Mac app). The fields above are
    /// this iPhone's way; these ride along in backups untouched.
    var otherStarts: [TileStart] = []

    enum CodingKeys: String, CodingKey {
        case id, name, category, method, target, shortcutInput, fallbackShortcut, accentHex, hasArt
        case hasBoxArt, hasHero, hasLogo, steamGridID, platform, cloudGameID, cloudCmsID, cloudStore
        case lastLaunched, launchCount, steamAppID, modifiedAt, otherStarts
    }

    var console: GameConsole? { GameConsole(rawValue: platform) }

    func has(_ kind: ArtKind) -> Bool {
        switch kind {
        case .tile: return hasArt
        case .box: return hasBoxArt
        case .hero: return hasHero
        case .logo: return hasLogo
        }
    }

    mutating func setHas(_ kind: ArtKind, _ value: Bool) {
        switch kind {
        case .tile: hasArt = value
        case .box: hasBoxArt = value
        case .hero: hasHero = value
        case .logo: hasLogo = value
        }
    }

    /// A blank tile for the editor. New tiles open by bundle ID, with a shortcut as the fallback.
    static func blank(category: ItemCategory = .game) -> LauncherItem {
        LauncherItem(name: "", category: category, method: .bundleID, target: "")
    }
}

extension LauncherItem {
    // Tolerant decoding so adding new fields later never wipes an existing library.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Untitled"
        category = try c.decodeIfPresent(ItemCategory.self, forKey: .category) ?? .app
        // An unknown method (from a newer version) falls back to Shortcut instead of failing.
        method = (try? c.decodeIfPresent(LaunchMethod.self, forKey: .method)) ?? .shortcut
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? ""
        shortcutInput = try c.decodeIfPresent(String.self, forKey: .shortcutInput) ?? ""
        fallbackShortcut = try c.decodeIfPresent(String.self, forKey: .fallbackShortcut) ?? ""
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? "#5B8CFF"
        hasArt = try c.decodeIfPresent(Bool.self, forKey: .hasArt) ?? false
        hasBoxArt = (try? c.decodeIfPresent(Bool.self, forKey: .hasBoxArt)) ?? false
        hasHero = (try? c.decodeIfPresent(Bool.self, forKey: .hasHero)) ?? false
        hasLogo = (try? c.decodeIfPresent(Bool.self, forKey: .hasLogo)) ?? false
        steamGridID = (try? c.decodeIfPresent(Int.self, forKey: .steamGridID)) ?? nil
        platform = (try? c.decodeIfPresent(String.self, forKey: .platform)) ?? ""
        cloudGameID = (try? c.decodeIfPresent(String.self, forKey: .cloudGameID)) ?? ""
        cloudCmsID = (try? c.decodeIfPresent(String.self, forKey: .cloudCmsID)) ?? ""
        cloudStore = (try? c.decodeIfPresent(String.self, forKey: .cloudStore)) ?? ""
        // The first Phase 8 builds kept the list's store-copy ID in cloudGameID.
        if cloudCmsID.isEmpty, !cloudGameID.isEmpty, cloudGameID.allSatisfy(\.isNumber) {
            cloudCmsID = cloudGameID
            cloudGameID = ""
        }
        lastLaunched = try c.decodeIfPresent(Date.self, forKey: .lastLaunched)
        launchCount = try c.decodeIfPresent(Int.self, forKey: .launchCount) ?? 0
        steamAppID = (try? c.decodeIfPresent(Int.self, forKey: .steamAppID)) ?? nil
        modifiedAt = (try? c.decodeIfPresent(Date.self, forKey: .modifiedAt)) ?? nil
        otherStarts = (try? c.decodeIfPresent([TileStart].self, forKey: .otherStarts)) ?? []
    }

    /// A new library's starter tiles. Kodi and Infuse aren't here any more because Watch plays
    /// everything itself, and Discord lives in the Guide (Menu) instead of a tile.
    static var samples: [LauncherItem] {
        [
            LauncherItem(name: "RewindBox", category: .emulator, method: .shortcut, target: "Open RewindBox"),
            LauncherItem(name: "CloudGear", category: .game, method: .shortcut, target: "Open CloudGear")
        ]
    }
}

/// One way to start a tile on a device other than this iPhone (Phase 16 makes room for it; the Mac
/// app fills it in later). Plain strings, so a device can keep kinds of start the other doesn't
/// know (a Mac app's path, a game file for Dolphin).
struct TileStart: Codable, Equatable, Hashable {
    /// "mac", "iphone"…
    var device: String
    /// How it opens there ("app", "dolphin", "gfnApp"…).
    var method: String
    var target: String
    var details: [String: String] = [:]

    init(device: String, method: String, target: String, details: [String: String] = [:]) {
        self.device = device
        self.method = method
        self.target = target
        self.details = details
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        device = (try? c.decodeIfPresent(String.self, forKey: .device)) ?? ""
        method = (try? c.decodeIfPresent(String.self, forKey: .method)) ?? ""
        target = (try? c.decodeIfPresent(String.self, forKey: .target)) ?? ""
        details = (try? c.decodeIfPresent([String: String].self, forKey: .details)) ?? [:]
    }

    private enum CodingKeys: String, CodingKey {
        case device, method, target, details
    }
}

// MARK: - Consoles and art

/// The console a game is for. These ids match RewindBox's, so they go straight into play links.
enum GameConsole: String, CaseIterable, Identifiable {
    case nintendoSwitch = "switch"
    case switch2
    case wii, gc, ps2, ds
    case n3ds = "3ds"
    case ps3, xbox360, psp, ps1

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nintendoSwitch: return "Switch"
        case .wii: return "Wii"
        case .gc: return "GameCube"
        case .ps2: return "PS2"
        case .ds: return "DS"
        case .n3ds: return "3DS"
        case .ps3: return "PS3"
        case .psp: return "PSP"
        case .switch2: return "Switch 2"
        case .xbox360: return "Xbox 360"
        case .ps1: return "PS1"
        }
    }

    /// The consoles RewindBox runs (Xbox 360, Switch 2 and its own PS1 engine came in 0.0.12).
    static let rewindBox: [GameConsole] = [.gc, .wii, .ps2, .ds, .n3ds, .nintendoSwitch, .switch2, .ps3, .xbox360, .psp, .ps1]
}

/// The kinds of art a tile can have.
enum ArtKind: String, CaseIterable, Identifiable {
    case tile, box, hero, logo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tile: return "Tile"
        case .box: return "Box art"
        case .hero: return "Banner"
        case .logo: return "Logo"
        }
    }

    /// Logos keep their transparency.
    var usesPNG: Bool { self == .logo }

    var maxSide: CGFloat {
        switch self {
        case .tile: return 768
        case .box: return 1000
        case .hero: return 1920
        case .logo: return 1000
        }
    }

    /// Width / height, for placeholders and pickers.
    var aspect: CGFloat {
        switch self {
        case .tile: return 1
        case .box: return 2.0 / 3.0
        case .hero: return 1920.0 / 620.0
        case .logo: return 2.5
        }
    }
}

// MARK: - Helpers

extension UIImage {
    func resized(maxSide: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxSide, longest > 0 else { return self }
        let scale = maxSide / longest
        let newSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

/// Haptics and UI sounds together, so every move, select and launch feels and sounds the same.
enum Haptics {
    /// Moving between tiles, rows, keys and menu items.
    static func tick() {
        UISelectionFeedbackGenerator().selectionChanged()
        UISounds.shared.play(.move)
    }

    /// Hitting the end of a row or list.
    static func bump() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.4)
        UISounds.shared.play(.bump)
    }

    /// Opening something: a page, a menu, a track list.
    static func select() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        UISounds.shared.play(.select)
    }

    /// Closing something and going back.
    static func back() {
        UISelectionFeedbackGenerator().selectionChanged()
        UISounds.shared.play(.back)
    }

    /// Switching between tabs (Home, Games, Watch, Music, Browser).
    static func tab() {
        UISelectionFeedbackGenerator().selectionChanged()
        UISounds.shared.play(.tab)
    }

    /// Launching a game or app, or starting a video.
    static func launch() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UISounds.shared.play(.launch)
    }
}

// MARK: - App sections

/// The tabs along the top, in L2/R2 order.
enum AppSection: Int, CaseIterable, Identifiable {
    // Raw values are kept as they were (saved settings use them); Smart Home (Phase 11) and
    // Store (Phase 13) are new at the end, and `allCases` puts them in their places.
    case home, games, watch, music, browser, smartHome, store

    /// Tab order, for L2/R2, the tab pills and the Guide.
    static var allCases: [AppSection] { [.home, .games, .store, .watch, .music, .smartHome, .browser] }

    /// The tabs that show. Smart Home is left out when this copy of DuoHome plainly has no
    /// HomeKit (sideloading dropped the entitlement, as the first Phase 11 test found);
    /// Settings › Smart Home still has the HomeKit check.
    static var shown: [AppSection] {
        allCases.filter { $0 != .smartHome || HomeKitCheck.inThisCopy != false }
    }

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .games: return "Games"
        case .watch: return "Watch"
        case .music: return "Music"
        case .smartHome: return "Smart Home"
        case .browser: return "Browser"
        case .store: return "Store"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .games: return "gamecontroller.fill"
        case .watch: return "film.fill"
        case .music: return "music.note"
        case .smartHome: return "homekit"
        case .browser: return "safari.fill"
        case .store: return "bag.fill"
        }
    }
}

/// What the full-screen background shows. Each section sets it for whatever is focused; with no
/// image or URL, the tab's wallpaper shows instead.
struct Backdrop: Equatable {
    var id: String
    var image: UIImage?
    var url: URL?

    static let empty = Backdrop(id: "empty", image: nil, url: nil)

    static func == (lhs: Backdrop, rhs: Backdrop) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url && lhs.image === rhs.image
    }
}
