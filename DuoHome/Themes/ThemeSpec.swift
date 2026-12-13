import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Themes (Phase 14): a theme is a fixed list of settings, never code. The Default theme is
// today's look, value for value, and every other theme is checked (ranges, readability) before
// it's used.

// MARK: - Colors

/// One palette, for Light or for Dark. Colors are "#RRGGBB".
struct ThemeColors: Codable, Hashable {
    var text: String
    /// Text on a solid text-colored fill (the selected pill, the focused key).
    var inverseText: String
    var background: String
    var raised: String
    var tile: String
    var tileDeep: String
    /// The ring around what the controller has selected.
    var focus: String
    /// Fill of the main button on a screen (Play, Open), and its text.
    var prominent: String
    var onProminent: String
    /// Progress bars and tinted glass.
    var accent: String
    /// Keeps text readable over artwork.
    var scrim: String
    /// Dims the screen behind floating panels.
    var veil: String

    /// The console look (Phase 15): deep navy, white focus, frosted glass.
    static let defaultDark = ThemeColors(
        text: "#F2F4F7", inverseText: "#10141C", background: "#0D131D", raised: "#172131",
        tile: "#1E2838", tileDeep: "#151C28", focus: "#FFFFFF", prominent: "#F2F4F7",
        onProminent: "#10141C", accent: "#F2F4F7", scrim: "#0A0E16", veil: "#05070C")

    static let defaultLight = ThemeColors(
        text: "#121826", inverseText: "#F6F8FB", background: "#E8EDF3", raised: "#F7F9FC",
        tile: "#D9E0E9", tileDeep: "#C8D1DD", focus: "#121826", prominent: "#121826",
        onProminent: "#F6F8FB", accent: "#121826", scrim: "#EEF2F6", veil: "#8A94A3")

    /// DuoHome's look before Phase 15: graphite and white, paper and ink. The Classic theme.
    static let classicDark = ThemeColors(
        text: "#F3F3F5", inverseText: "#141517", background: "#0B0C0E", raised: "#1A1B1E",
        tile: "#232428", tileDeep: "#18191C", focus: "#F3F3F5", prominent: "#F3F3F5",
        onProminent: "#141517", accent: "#F3F3F5", scrim: "#000000", veil: "#000000")

    static let classicLight = ThemeColors(
        text: "#141517", inverseText: "#F6F6F8", background: "#E8E8EB", raised: "#F6F6F8",
        tile: "#D9D9DE", tileDeep: "#C9C9CF", focus: "#141517", prominent: "#141517",
        onProminent: "#F6F6F8", accent: "#141517", scrim: "#EDEDF0", veil: "#8A8A90")

    init(text: String, inverseText: String, background: String, raised: String, tile: String, tileDeep: String,
         focus: String, prominent: String, onProminent: String, accent: String, scrim: String, veil: String) {
        self.text = text
        self.inverseText = inverseText
        self.background = background
        self.raised = raised
        self.tile = tile
        self.tileDeep = tileDeep
        self.focus = focus
        self.prominent = prominent
        self.onProminent = onProminent
        self.accent = accent
        self.scrim = scrim
        self.veil = veil
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ThemeColors.defaultDark
        text = c.value(.text, or: d.text)
        inverseText = c.value(.inverseText, or: d.inverseText)
        background = c.value(.background, or: d.background)
        raised = c.value(.raised, or: d.raised)
        tile = c.value(.tile, or: d.tile)
        tileDeep = c.value(.tileDeep, or: d.tileDeep)
        focus = c.value(.focus, or: text)
        prominent = c.value(.prominent, or: text)
        onProminent = c.value(.onProminent, or: inverseText)
        accent = c.value(.accent, or: text)
        scrim = c.value(.scrim, or: d.scrim)
        veil = c.value(.veil, or: d.veil)
    }
}

// MARK: - Settings

enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    /// Follows Settings › Appearance (Light, Dark or Match System).
    case both
    /// Made for Dark: DuoHome stays dark while it's on.
    case dark
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: return "Light and Dark"
        case .dark: return "Dark only"
        case .light: return "Light only"
        }
    }

    /// The window's style this theme needs, if it needs one.
    var forcedStyle: UIUserInterfaceStyle? {
        switch self {
        case .both: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum ThemeFont: String, Codable, CaseIterable, Identifiable {
    /// Each place keeps its own (mostly rounded).
    case asDesigned, rounded, plain, serif, monospaced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .asDesigned: return "As designed (rounded)"
        case .rounded: return "Rounded"
        case .plain: return "Plain"
        case .serif: return "Serif"
        case .monospaced: return "Typewriter"
        }
    }

    var design: Font.Design? {
        switch self {
        case .asDesigned: return nil
        case .rounded: return .rounded
        case .plain: return .default
        case .serif: return .serif
        case .monospaced: return .monospaced
        }
    }
}

enum ThemeWeight: String, Codable, CaseIterable, Identifiable {
    case asDesigned, lighter, bolder

    var id: String { rawValue }

    var title: String {
        switch self {
        case .asDesigned: return "As designed"
        case .lighter: return "Lighter"
        case .bolder: return "Bolder"
        }
    }

    var step: Int {
        switch self {
        case .asDesigned: return 0
        case .lighter: return -1
        case .bolder: return 1
        }
    }
}

enum ThemeGlass: String, Codable, CaseIterable, Identifiable {
    case regular, clear, tinted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .regular: return "Frosted"
        case .clear: return "Clear"
        case .tinted: return "Tinted with the accent"
        }
    }
}

/// What's behind everything when there's no artwork.
enum ThemeWallpaper: String, Codable, CaseIterable, Identifiable {
    /// The wallpapers set in Settings › Appearance.
    case yours
    /// A built-in pattern, drawn in the theme's colors.
    case graphite, silk, contours, dunes, dots, rays
    /// The theme's own colors, no pattern.
    case plain
    /// The theme's picture (made with Image Playground).
    case picture

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yours: return "Your wallpapers"
        case .plain: return "Plain"
        case .picture: return "The theme's picture"
        default: return builtIn?.title ?? rawValue.capitalized
        }
    }

    var builtIn: BuiltInWallpaper? { BuiltInWallpaper(rawValue: rawValue) }
}

// MARK: - Theme

struct ThemeSpec: Codable, Identifiable, Hashable {
    var id: UUID
    var name: String
    /// A line about the look.
    var summary: String
    /// What it was made from, if it was made with the theme maker.
    var prompt: String
    var createdAt: Date
    var mode: ThemeMode
    var light: ThemeColors
    var dark: ThemeColors
    /// How colorful posters, box art and backdrops are: 0 (grayscale) to 1 (full color).
    var artColor: Double
    var font: ThemeFont
    var weight: ThemeWeight
    /// 0.9 to 1.1.
    var textScale: Double
    /// Corner roundness: 1 is as designed, 0.15 nearly sharp, 2.2 very round.
    var roundness: Double
    var glass: ThemeGlass
    /// How much the focused card grows: 1 is as designed, 0 not at all, 2 twice as much.
    var focusZoom: Double
    var wallpaper: ThemeWallpaper
    /// 0 to 0.8: how much the wallpaper fades into the background color.
    var wallpaperDim: Double
    /// What to ask Image Playground for, if the theme gets a picture.
    var pictureIdea: String
    /// Has a picture saved next to it (Themes/<id>.jpg).
    var hasPicture: Bool

    static let defaultID = UUID(uuidString: "00000000-0000-0000-0000-00000000D0E0")!
    static let classicID = UUID(uuidString: "00000000-0000-0000-0000-0000000C1A55")!

    /// DuoHome's own look: the console style (Phase 15).
    static let standard = ThemeSpec(
        id: defaultID, name: "Default", summary: "DuoHome's console look: deep navy, frosted glass, full-color art.",
        prompt: "", createdAt: Date(timeIntervalSince1970: 0), mode: .both,
        light: .defaultLight, dark: .defaultDark, artColor: 1, font: .asDesigned, weight: .asDesigned,
        textScale: 1, roundness: 1, glass: .regular, focusZoom: 1, wallpaper: .yours, wallpaperDim: 0,
        pictureIdea: "", hasPicture: false)

    /// The look before Phase 15: monochrome, with muted art.
    static let classic = ThemeSpec(
        id: classicID, name: "Classic", summary: "DuoHome's first look: graphite and white, paper and ink, muted art.",
        prompt: "", createdAt: Date(timeIntervalSince1970: 1), mode: .both,
        light: .classicLight, dark: .classicDark, artColor: 0.35, font: .asDesigned, weight: .asDesigned,
        textScale: 1, roundness: 1, glass: .regular, focusZoom: 1, wallpaper: .yours, wallpaperDim: 0,
        pictureIdea: "", hasPicture: false)

    /// Themes that come with DuoHome, first in the list.
    static let builtIn: [ThemeSpec] = [standard, classic]

    var isDefault: Bool { id == Self.defaultID }
    /// Default or Classic: always there, can't be changed or deleted (copies can).
    var isBuiltIn: Bool { id == Self.defaultID || id == Self.classicID }

    init(id: UUID, name: String, summary: String, prompt: String, createdAt: Date, mode: ThemeMode,
         light: ThemeColors, dark: ThemeColors, artColor: Double, font: ThemeFont, weight: ThemeWeight,
         textScale: Double, roundness: Double, glass: ThemeGlass, focusZoom: Double, wallpaper: ThemeWallpaper,
         wallpaperDim: Double, pictureIdea: String, hasPicture: Bool) {
        self.id = id
        self.name = name
        self.summary = summary
        self.prompt = prompt
        self.createdAt = createdAt
        self.mode = mode
        self.light = light
        self.dark = dark
        self.artColor = artColor
        self.font = font
        self.weight = weight
        self.textScale = textScale
        self.roundness = roundness
        self.glass = glass
        self.focusZoom = focusZoom
        self.wallpaper = wallpaper
        self.wallpaperDim = wallpaperDim
        self.pictureIdea = pictureIdea
        self.hasPicture = hasPicture
    }

    // Tolerant decoding: a theme from a later version, or a hand-edited file, still loads, and
    // anything missing or unknown takes the Default theme's value.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let s = ThemeSpec.standard
        id = c.value(.id, or: UUID())
        name = c.value(.name, or: "Theme")
        summary = c.value(.summary, or: "")
        prompt = c.value(.prompt, or: "")
        createdAt = c.value(.createdAt, or: Date())
        mode = c.value(.mode, or: s.mode)
        light = c.value(.light, or: s.light)
        dark = c.value(.dark, or: s.dark)
        artColor = c.value(.artColor, or: s.artColor)
        font = c.value(.font, or: s.font)
        weight = c.value(.weight, or: s.weight)
        textScale = c.value(.textScale, or: s.textScale)
        roundness = c.value(.roundness, or: s.roundness)
        glass = c.value(.glass, or: s.glass)
        focusZoom = c.value(.focusZoom, or: s.focusZoom)
        wallpaper = c.value(.wallpaper, or: s.wallpaper)
        wallpaperDim = c.value(.wallpaperDim, or: s.wallpaperDim)
        pictureIdea = c.value(.pictureIdea, or: "")
        hasPicture = c.value(.hasPicture, or: false)
    }

    /// The palette for the window's current style.
    func colors(dark isDark: Bool) -> ThemeColors { isDark ? dark : light }

    /// Every value inside its range, and every color readable. Run on anything that didn't come
    /// from DuoHome itself (the theme maker, a file, the editor).
    func checked() -> ThemeSpec {
        var spec = self
        if spec.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { spec.name = "Theme" }
        spec.name = String(spec.name.prefix(40))
        spec.summary = String(spec.summary.prefix(160))
        spec.artColor = spec.artColor.clamped(0, 1)
        spec.textScale = spec.textScale.clamped(0.9, 1.1)
        spec.roundness = spec.roundness.clamped(0.15, 2.2)
        spec.focusZoom = spec.focusZoom.clamped(0, 2)
        spec.wallpaperDim = spec.wallpaperDim.clamped(0, 0.8)
        if spec.wallpaper == .picture && !spec.hasPicture { spec.wallpaper = .yours }
        spec.light = ThemeContrast.fixed(spec.light, dark: false)
        spec.dark = ThemeContrast.fixed(spec.dark, dark: true)
        return spec
    }
}

// MARK: - Readability

/// Moves colors until text reads on what it sits on: 4.5:1 for text and 3:1 for the focus ring
/// (the WCAG AA levels).
enum ThemeContrast {
    static func fixed(_ colors: ThemeColors, dark: Bool) -> ThemeColors {
        let fallback = dark ? ThemeColors.defaultDark : ThemeColors.defaultLight
        var c = colors
        // Unreadable hex codes take the Default theme's color.
        func valid(_ hex: String, _ fallback: String) -> String {
            ThemeHex.parse(hex) != nil ? ThemeHex.normalize(hex) : fallback
        }
        c.text = valid(c.text, fallback.text)
        c.inverseText = valid(c.inverseText, fallback.inverseText)
        c.background = valid(c.background, fallback.background)
        c.raised = valid(c.raised, fallback.raised)
        c.tile = valid(c.tile, fallback.tile)
        c.tileDeep = valid(c.tileDeep, fallback.tileDeep)
        c.focus = valid(c.focus, c.text)
        c.prominent = valid(c.prominent, c.text)
        c.onProminent = valid(c.onProminent, c.inverseText)
        c.accent = valid(c.accent, c.text)
        c.scrim = valid(c.scrim, fallback.scrim)
        c.veil = valid(c.veil, fallback.veil)

        // Text against every surface it sits on: the darkest-to-lightest of them all.
        c.text = readable(c.text, on: [c.background, c.raised, c.tile, c.scrim], ratio: 4.5)
        c.inverseText = readable(c.inverseText, on: [c.text], ratio: 4.5)
        c.onProminent = readable(c.onProminent, on: [c.prominent], ratio: 4.5)
        c.focus = readable(c.focus, on: [c.background, c.tile], ratio: 3)
        c.accent = readable(c.accent, on: [c.background], ratio: 3)
        return c
    }

    /// The color, made lighter or darker until it reaches the ratio against every surface.
    static func readable(_ hex: String, on surfaces: [String], ratio: Double) -> String {
        guard let color = ThemeHex.parse(hex) else { return hex }
        let backs = surfaces.compactMap(ThemeHex.parse)
        guard !backs.isEmpty else { return hex }
        func worst(_ c: RGB) -> Double { backs.map { contrast(c, $0) }.min() ?? 21 }
        if worst(color) >= ratio { return hex }
        // Go toward white or black, whichever the surfaces leave more room for.
        let averageLum = backs.map(luminance).reduce(0, +) / Double(backs.count)
        let target = averageLum < 0.4 ? RGB(r: 1, g: 1, b: 1) : RGB(r: 0, g: 0, b: 0)
        var step = 0.0
        while step <= 1 {
            let mixed = color.mixed(with: target, amount: step)
            if worst(mixed) >= ratio { return ThemeHex.format(mixed) }
            step += 0.05
        }
        // Still not enough (surfaces on both sides): the end that does best.
        let white = RGB(r: 1, g: 1, b: 1), black = RGB(r: 0, g: 0, b: 0)
        return ThemeHex.format(worst(white) >= worst(black) ? white : black)
    }

    static func luminance(_ c: RGB) -> Double {
        func channel(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b)
    }

    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

struct RGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    func mixed(with other: RGB, amount: Double) -> RGB {
        RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
    }
}

enum ThemeHex {
    /// "#0B1A3A", "0b1a3a" or "#0BA" → color.
    static func parse(_ text: String) -> RGB? {
        var hex = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if hex.hasPrefix("#") { hex.removeFirst() }
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return RGB(r: Double((value >> 16) & 0xFF) / 255, g: Double((value >> 8) & 0xFF) / 255, b: Double(value & 0xFF) / 255)
    }

    /// Reads a color however the model wrote it: "#1B2A41", "1b2a41", "Navy (#001F3F)", "#0BA",
    /// or a common color name.
    static func lenient(_ text: String) -> RGB? {
        if let exact = parse(text) { return exact }
        let chars = Array(text.uppercased())
        func isHex(_ c: Character) -> Bool { c.isHexDigit && c.isASCII }
        // The first run of exactly six hex digits.
        var index = 0
        while index < chars.count {
            if isHex(chars[index]) {
                var end = index
                while end < chars.count && isHex(chars[end]) { end += 1 }
                if end - index == 6, let rgb = parse(String(chars[index..<end])) { return rgb }
                index = end
            } else {
                index += 1
            }
        }
        // "#ABC" written inside other words.
        if let hash = chars.firstIndex(of: "#") {
            let run = chars[(hash + 1)...].prefix { isHex($0) }
            if run.count == 3, let rgb = parse(String(run)) { return rgb }
        }
        let lower = text.lowercased()
        let names: [(String, String)] = [
            ("navy", "#1B2A4A"), ("midnight", "#141B2D"), ("black", "#0E0E10"), ("charcoal", "#26282C"),
            ("white", "#F5F5F7"), ("cream", "#F3ECDC"), ("ivory", "#F6F1E6"), ("beige", "#E6DCC8"),
            ("gray", "#8E9096"), ("grey", "#8E9096"), ("silver", "#C4C6CC"), ("red", "#D9433B"),
            ("crimson", "#B3202E"), ("orange", "#F07F2E"), ("amber", "#F2A93B"), ("gold", "#D4A72C"),
            ("yellow", "#F2D13B"), ("lime", "#9BD13B"), ("green", "#3FA45B"), ("forest", "#2F5D3A"),
            ("olive", "#6F7A3A"), ("teal", "#2A9D8F"), ("cyan", "#36C2D9"), ("blue", "#3B6FD9"),
            ("indigo", "#4B3FB3"), ("purple", "#7D4BC2"), ("violet", "#8E5BD9"), ("lavender", "#B9A8E6"),
            ("magenta", "#C83E9E"), ("pink", "#E77AA8"), ("brown", "#7A5236"), ("tan", "#C9A57A"),
        ]
        for (name, hex) in names where lower.contains(name) {
            return parse(hex)
        }
        return nil
    }

    static func normalize(_ text: String) -> String {
        parse(text).map(format) ?? text
    }

    static func format(_ c: RGB) -> String {
        func byte(_ v: Double) -> Int { Int((v.clamped(0, 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(c.r), byte(c.g), byte(c.b))
    }

    static func uiColor(_ text: String, fallback: String = "#808080") -> UIColor {
        let c = parse(text) ?? parse(fallback) ?? RGB(r: 0.5, g: 0.5, b: 0.5)
        return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
    }

    static func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        #if os(macOS)
        // The Mac only reads components from an RGB color.
        let color = color.usingColorSpace(.sRGB) ?? color
        #endif
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return format(RGB(r: Double(r), g: Double(g), b: Double(b)))
    }
}

// MARK: - Helpers

extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}

extension KeyedDecodingContainer {
    /// The value if it's there and decodes, otherwise the fallback.
    func value<T: Decodable>(_ key: Key, or fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}
