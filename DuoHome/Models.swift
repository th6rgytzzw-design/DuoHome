import SwiftUI
import UIKit

// MARK: - Categories ("shelves")

enum ItemCategory: String, Codable, CaseIterable, Identifiable {
    case game, emulator, media, app

    var id: String { rawValue }

    var title: String {
        switch self {
        case .game: return "Games"
        case .emulator: return "Emulators"
        case .media: return "Media"
        case .app: return "Apps"
        }
    }

    var singular: String {
        switch self {
        case .game: return "Game"
        case .emulator: return "Emulator"
        case .media: return "Media"
        case .app: return "App"
        }
    }

    var symbol: String {
        switch self {
        case .game: return "gamecontroller.fill"
        case .emulator: return "arcade.stick.console.fill"
        case .media: return "play.rectangle.fill"
        case .app: return "square.grid.2x2.fill"
        }
    }
}

enum Shelf: Hashable {
    case all
    case category(ItemCategory)

    static var allShelves: [Shelf] {
        [.all] + ItemCategory.allCases.map { .category($0) }
    }

    var title: String {
        switch self {
        case .all: return "All"
        case .category(let c): return c.title
        }
    }
}

// MARK: - How an item gets opened

enum LaunchMethod: String, Codable, CaseIterable, Identifiable {
    // Order matters: it's the order the editor lists them in, and Bundle ID is the default.
    case bundleID, shortcut, url

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bundleID: return "Bundle ID"
        case .shortcut: return "Shortcut"
        case .url: return "URL scheme"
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
    var accentHex: String = "#5B8CFF"
    var hasArt: Bool = false
    var lastLaunched: Date? = nil
    var launchCount: Int = 0

    enum CodingKeys: String, CodingKey {
        case id, name, category, method, target, shortcutInput, fallbackShortcut, accentHex, hasArt, lastLaunched, launchCount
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
        method = try c.decodeIfPresent(LaunchMethod.self, forKey: .method) ?? .shortcut
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? ""
        shortcutInput = try c.decodeIfPresent(String.self, forKey: .shortcutInput) ?? ""
        fallbackShortcut = try c.decodeIfPresent(String.self, forKey: .fallbackShortcut) ?? ""
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? "#5B8CFF"
        hasArt = try c.decodeIfPresent(Bool.self, forKey: .hasArt) ?? false
        lastLaunched = try c.decodeIfPresent(Date.self, forKey: .lastLaunched)
        launchCount = try c.decodeIfPresent(Int.self, forKey: .launchCount) ?? 0
    }

    static var samples: [LauncherItem] {
        [
            LauncherItem(name: "Infuse", category: .media, method: .url, target: "infuse://", accentHex: "#F2771A"),
            LauncherItem(name: "Kodi", category: .media, method: .shortcut, target: "Open Kodi", accentHex: "#17A9E0"),
            LauncherItem(name: "RewindBox", category: .emulator, method: .shortcut, target: "Open RewindBox", accentHex: "#8A5CFF"),
            LauncherItem(name: "CloudGear", category: .game, method: .shortcut, target: "Open CloudGear", accentHex: "#22C47A"),
            LauncherItem(name: "Discord", category: .app, method: .url, target: "discord://", accentHex: "#5865F2")
        ]
    }
}

// MARK: - Helpers

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt64(s, radix: 16) else {
            self = Color(red: 0.36, green: 0.55, blue: 1.0)
            return
        }
        self = Color(
            red: Double((v >> 16) & 0xFF) / 255.0,
            green: Double((v >> 8) & 0xFF) / 255.0,
            blue: Double(v & 0xFF) / 255.0
        )
    }

    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ x: CGFloat) -> Int { Int((min(max(x, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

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

enum Haptics {
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
    static func bump() { UIImpactFeedbackGenerator(style: .rigid).impactOccurred(intensity: 0.4) }
    static func launch() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

// MARK: - App sections

enum AppSection: Int, CaseIterable, Identifiable {
    case home, media, music

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .media: return "Movies & TV"
        case .music: return "Music"
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .media: return "film.fill"
        case .music: return "music.note"
        }
    }
}

/// What the full-screen background shows. Each section sets it for whatever is focused.
struct Backdrop: Equatable {
    var id: String
    var image: UIImage?
    var url: URL?
    var accentHex: String
    var symbol: String

    static let empty = Backdrop(id: "empty", image: nil, url: nil, accentHex: "#2A3150", symbol: "sparkles")

    static func == (lhs: Backdrop, rhs: Backdrop) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url && lhs.image === rhs.image
    }
}
