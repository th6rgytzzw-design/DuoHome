import Foundation
import FoundationModels

// The theme maker: a description goes to Apple's on-device model (Apple Intelligence), which
// fills in a fixed form. The answer can only be settings from that form, never code or layout,
// and it's checked (ranges, readability) before anything uses it.

@Generable
struct ThemeDraft {
    @Guide(description: "A short, catchy name for the theme, two or three words")
    var name: String

    @Guide(description: "One short sentence describing the look")
    var summary: String

    @Guide(description: "True for a dark theme (dark background, light text), false for a light one")
    var isDark: Bool

    @Guide(description: "The main background color, as a hex code like #1B2A41")
    var background: String

    @Guide(description: "The color of cards and tiles that sit on the background, a little lighter or darker than it, as a hex code like #24344F")
    var surface: String

    @Guide(description: "The text color, easy to read on the background and on the cards, as a hex code like #F2F4F8")
    var text: String

    @Guide(description: "The accent color for the selection ring, main buttons and progress bars, standing out from the background, as a hex code like #FF7A59")
    var accent: String

    @Guide(description: "How colorful movie posters and game art look: 0 is black and white, 4 is muted, 10 is full color", .range(0...10))
    var artColor: Int

    @Guide(description: "The font style", .anyOf(["rounded", "plain", "serif", "typewriter"]))
    var font: String

    @Guide(description: "How heavy the text is", .anyOf(["normal", "lighter", "bolder"]))
    var weight: String

    @Guide(description: "How round the corners are: 0 is almost square, 5 is normal, 10 is very round", .range(0...10))
    var roundness: Int

    @Guide(description: "The glass panels: frosted, clear, or tinted with the accent color", .anyOf(["frosted", "clear", "tinted"]))
    var glass: String

    @Guide(description: "How much the selected card grows: 0 is not at all, 5 is normal, 10 is a lot", .range(0...10))
    var focusZoom: Int

    @Guide(description: "The background pattern", .anyOf(["graphite", "silk", "contours", "dunes", "dots", "rays", "plain"]))
    var pattern: String

    @Guide(description: "A short description of a picture that would suit this theme as a wallpaper, like 'a misty pine forest at dawn'. Scenery or objects, no people, no text")
    var pictureIdea: String
}

/// The same form with no limits at all, only descriptions, for when the model won't take the
/// limits above. DuoHome checks every answer itself either way.
@Generable
struct ThemeDraftPlain {
    @Guide(description: "A short, catchy name for the theme, two or three words")
    var name: String

    @Guide(description: "One short sentence describing the look")
    var summary: String

    @Guide(description: "True for a dark theme (dark background, light text), false for a light one")
    var isDark: Bool

    @Guide(description: "The main background color, as a hex code like #1B2A41")
    var background: String

    @Guide(description: "The color of cards and tiles that sit on the background, a little lighter or darker than it, as a hex code like #24344F")
    var surface: String

    @Guide(description: "The text color, easy to read on the background and on the cards, as a hex code like #F2F4F8")
    var text: String

    @Guide(description: "The accent color for the selection ring, main buttons and progress bars, standing out from the background, as a hex code like #FF7A59")
    var accent: String

    @Guide(description: "A whole number from 0 to 10: how colorful movie posters and game art look, 0 black and white, 4 muted, 10 full color")
    var artColor: Int

    @Guide(description: "One word: rounded, plain, serif or typewriter")
    var font: String

    @Guide(description: "One word: normal, lighter or bolder")
    var weight: String

    @Guide(description: "A whole number from 0 to 10: how round the corners are, 0 almost square, 5 normal, 10 very round")
    var roundness: Int

    @Guide(description: "One word: frosted, clear or tinted")
    var glass: String

    @Guide(description: "A whole number from 0 to 10: how much the selected card grows, 0 not at all, 5 normal, 10 a lot")
    var focusZoom: Int

    @Guide(description: "One word: graphite, silk, contours, dunes, dots, rays or plain")
    var pattern: String

    @Guide(description: "A short description of a picture that would suit this theme as a wallpaper, like 'a misty pine forest at dawn'. Scenery or objects, no people, no text")
    var pictureIdea: String
}

/// The model's answer from either form, before DuoHome checks it.
struct ThemeDraftValues {
    var name, summary: String
    var isDark: Bool
    var background, surface, text, accent: String
    var artColor: Int
    var font, weight: String
    var roundness: Int
    var glass: String
    var focusZoom: Int
    var pattern, pictureIdea: String

    init(_ d: ThemeDraft) {
        name = d.name; summary = d.summary; isDark = d.isDark
        background = d.background; surface = d.surface; text = d.text; accent = d.accent
        artColor = d.artColor; font = d.font; weight = d.weight; roundness = d.roundness
        glass = d.glass; focusZoom = d.focusZoom; pattern = d.pattern; pictureIdea = d.pictureIdea
    }

    init(_ d: ThemeDraftPlain) {
        name = d.name; summary = d.summary; isDark = d.isDark
        background = d.background; surface = d.surface; text = d.text; accent = d.accent
        artColor = d.artColor; font = d.font; weight = d.weight; roundness = d.roundness
        glass = d.glass; focusZoom = d.focusZoom; pattern = d.pattern; pictureIdea = d.pictureIdea
    }
}

enum ThemeMakerError: LocalizedError {
    case unavailable(String)
    case refused
    case tooLong
    case busy
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let why): return why
        case .refused: return "Apple Intelligence wouldn't make a theme from that description. Try describing it another way, with colors, a mood or a place."
        case .tooLong: return "That description is too long. Try a shorter one."
        case .busy: return "Apple Intelligence is busy. Wait a moment and try again."
        case .failed(let why): return "The theme couldn't be made (\(why)). Try again."
        }
    }
}

@MainActor
enum ThemeMaker {
    /// Why the theme maker can't run on this iPhone right now, or nil when it can.
    static var unavailableReason: String? {
        switch SystemLanguageModel.default.availability {
        case .available:
            return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return "This iPhone doesn't support Apple Intelligence, so themes can't be made from a description here. You can still make one by hand."
            case .appleIntelligenceNotEnabled:
                return "Turn on Apple Intelligence in the iPhone's Settings › Apple Intelligence & Siri to make themes from a description."
            case .modelNotReady:
                return "Apple Intelligence is still getting ready (it may be downloading). Try again in a little while."
            @unknown default:
                return "Apple Intelligence isn't available right now."
            }
        }
    }

    private static let instructions = """
    You design color themes for DuoHome, a game and movie launcher used with a controller on a \
    TV-style screen. Given a description, choose the colors and settings that capture it. Rules: \
    text must be easy to read on the background and on the cards; the accent must stand out; \
    dark themes have dark backgrounds and light text, light themes the opposite; keep it tasteful \
    and calm enough to look at for hours. Colors are hex codes like #1B2A41.
    """

    /// Ideas for Surprise me.
    static let surprises = [
        "a rainy neon city at night", "an old paperback library with brass lamps", "a quiet snowy cabin",
        "a sunset over a desert highway", "a retro 1980s arcade", "a deep sea with glowing jellyfish",
        "a Japanese garden in spring", "a cozy autumn coffee shop", "a spaceship cockpit", "a tropical beach at noon",
        "a vintage film noir movie", "a lavender field in Provence", "a moonlit forest", "a candy shop",
        "a 1970s living room with wood paneling", "an arctic research station", "a jazz club at midnight",
        "a mossy rainforest after the rain", "a minimalist art gallery", "a volcanic island at dusk",
    ]

    /// Makes a theme from a description. `adjusting` is a theme to change rather than start over.
    static func make(from description: String, adjusting base: ThemeSpec? = nil, variety: Bool = false) async throws -> ThemeSpec {
        if let reason = unavailableReason { throw ThemeMakerError.unavailable(reason) }
        let wish = description.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt: String
        if let base {
            prompt = """
            Here is a theme: \(summary(of: base)).
            Change it like this, keeping everything else the same: \(wish)
            """
        } else {
            prompt = "Make a theme for: \(wish)"
        }
        let fullPrompt: String
        if let earlier = base?.prompt, !earlier.isEmpty {
            fullPrompt = "\(earlier); \(wish)"
        } else {
            fullPrompt = wish
        }
        let options = GenerationOptions(temperature: variety ? 1.0 : 0.6)
        do {
            let values: ThemeDraftValues
            do {
                let response = try await newSession().respond(to: prompt, generating: ThemeDraft.self, options: options)
                values = ThemeDraftValues(response.content)
            } catch LanguageModelSession.GenerationError.unsupportedGuide {
                // This iPhone's model won't take one of the form's limits: ask again with the
                // plain form, and let DuoHome's own checks do the limiting.
                let response = try await newSession().respond(to: prompt, generating: ThemeDraftPlain.self, options: options)
                values = ThemeDraftValues(response.content)
            }
            return spec(from: values, prompt: fullPrompt, replacing: base)
        } catch let error as LanguageModelSession.GenerationError {
            switch error {
            case .guardrailViolation, .refusal:
                throw ThemeMakerError.refused
            case .exceededContextWindowSize:
                throw ThemeMakerError.tooLong
            case .rateLimited, .concurrentRequests:
                throw ThemeMakerError.busy
            case .assetsUnavailable:
                throw ThemeMakerError.unavailable("Apple Intelligence is still getting ready (it may be downloading). Try again in a little while.")
            default:
                throw ThemeMakerError.failed(error.localizedDescription)
            }
        } catch let error as ThemeMakerError {
            throw error
        } catch {
            throw ThemeMakerError.failed(error.localizedDescription)
        }
    }

    private static func newSession() -> LanguageModelSession {
        let instructionsText = instructions
        return LanguageModelSession {
            instructionsText
        }
    }

    /// A theme, written out for the model to adjust.
    private static func summary(of spec: ThemeSpec) -> String {
        let isDark = spec.mode != .light
        let c = spec.colors(dark: isDark)
        return [
            "name \(spec.name)",
            isDark ? "dark" : "light",
            "background \(c.background)", "surface \(c.tile)", "text \(c.text)", "accent \(c.accent)",
            "art color \(Int((spec.artColor * 10).rounded())) of 10",
            "font \(fontWord(spec.font))", "roundness \(roundnessStep(spec.roundness)) of 10",
            "glass \(spec.glass == .regular ? "frosted" : spec.glass.rawValue)",
            "pattern \(spec.wallpaper.builtIn?.rawValue ?? "plain")",
        ].joined(separator: ", ")
    }

    private static func fontWord(_ font: ThemeFont) -> String {
        switch font {
        case .asDesigned, .rounded: return "rounded"
        case .plain: return "plain"
        case .serif: return "serif"
        case .monospaced: return "typewriter"
        }
    }

    private static func roundnessStep(_ value: Double) -> Int {
        value <= 1 ? Int(((value - 0.15) / 0.85 * 5).rounded()) : Int((5 + (value - 1) / 1.2 * 5).rounded())
    }

    /// The model's answer, turned into a full theme. Words are matched loosely, since the plain
    /// form can come back with anything.
    static func spec(from draft: ThemeDraftValues, prompt: String, replacing base: ThemeSpec?) -> ThemeSpec {
        let main = ThemeColors.derived(background: draft.background, surface: draft.surface, text: draft.text,
                                       accent: draft.accent, dark: draft.isDark)
        let other = main.flipped(toDark: !draft.isDark)
        let round = min(max(draft.roundness, 0), 10)
        let roundness: Double = round <= 5
            ? 0.15 + Double(round) / 5 * 0.85
            : 1 + Double(round - 5) / 5 * 1.2
        let fontWord = draft.font.lowercased()
        let font: ThemeFont
        if fontWord.contains("type") || fontWord.contains("mono") {
            font = .monospaced
        } else if fontWord.contains("plain") || fontWord.contains("sans") {
            font = .plain
        } else if fontWord.contains("serif") {
            font = .serif
        } else {
            font = .rounded
        }
        let weightWord = draft.weight.lowercased()
        let weight: ThemeWeight = weightWord.contains("light") || weightWord.contains("thin")
            ? .lighter
            : (weightWord.contains("bold") || weightWord.contains("heavy") ? .bolder : .asDesigned)
        let glassWord = draft.glass.lowercased()
        let glass: ThemeGlass = glassWord.contains("clear") ? .clear : (glassWord.contains("tint") ? .tinted : .regular)
        let patternWord = draft.pattern.lowercased()
        let wallpaper = ThemeWallpaper.allCases.first { $0 != .yours && $0 != .picture && patternWord.contains($0.rawValue) } ?? .graphite
        let keepPicture = base?.hasPicture == true && base?.wallpaper == .picture

        let spec = ThemeSpec(
            id: base?.id ?? UUID(),
            name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
            summary: draft.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            prompt: prompt,
            createdAt: base?.createdAt ?? Date(),
            mode: draft.isDark ? .dark : .light,
            light: draft.isDark ? other : main,
            dark: draft.isDark ? main : other,
            artColor: Double(min(max(draft.artColor, 0), 10)) / 10,
            font: font,
            weight: weight,
            textScale: base?.textScale ?? 1,
            roundness: roundness,
            glass: glass,
            focusZoom: Double(min(max(draft.focusZoom, 0), 10)) / 5,
            wallpaper: keepPicture ? .picture : wallpaper,
            wallpaperDim: base?.wallpaperDim ?? 0,
            pictureIdea: draft.pictureIdea.trimmingCharacters(in: .whitespacesAndNewlines),
            hasPicture: base?.hasPicture ?? false)
        return spec.checked()
    }
}

// MARK: - Filling in a palette from four colors

extension ThemeColors {
    /// A whole palette from a background, a card color, text and an accent.
    static func derived(background: String, surface: String, text: String, accent: String, dark: Bool) -> ThemeColors {
        let fallback = dark ? ThemeColors.defaultDark : ThemeColors.defaultLight
        let bg = ThemeHex.lenient(background) ?? ThemeHex.parse(fallback.background)!
        let tile = ThemeHex.lenient(surface) ?? ThemeHex.parse(fallback.tile)!
        let ink = ThemeHex.lenient(text) ?? ThemeHex.parse(fallback.text)!
        let pop = ThemeHex.lenient(accent) ?? ink
        let white = RGB(r: 1, g: 1, b: 1), black = RGB(r: 0, g: 0, b: 0)

        let raised = dark ? bg.mixed(with: tile, amount: 0.6) : bg.mixed(with: white, amount: 0.6)
        let tileDeep = dark ? bg.mixed(with: tile, amount: 0.4) : tile.mixed(with: black, amount: 0.07)
        let scrim = dark ? bg.mixed(with: black, amount: 0.6) : bg.mixed(with: white, amount: 0.3)
        let veil = dark ? black : ink.mixed(with: bg, amount: 0.55)
        // On the accent, whichever of the background and the text reads better.
        let onAccent = ThemeContrast.contrast(bg, pop) >= ThemeContrast.contrast(ink, pop) ? bg : ink

        return ThemeColors(
            text: ThemeHex.format(ink), inverseText: ThemeHex.format(bg),
            background: ThemeHex.format(bg), raised: ThemeHex.format(raised),
            tile: ThemeHex.format(tile), tileDeep: ThemeHex.format(tileDeep),
            focus: ThemeHex.format(pop), prominent: ThemeHex.format(pop), onProminent: ThemeHex.format(onAccent),
            accent: ThemeHex.format(pop), scrim: ThemeHex.format(scrim), veil: ThemeHex.format(veil))
    }

    /// The same colors for the other appearance: lightness turned around, hues kept. Used for
    /// the half of a theme its maker didn't design, and for screens that always show Dark (video).
    func flipped(toDark: Bool) -> ThemeColors {
        func flip(_ hex: String, minLightness: Double = 0, accent: Bool = false) -> String {
            guard let rgb = ThemeHex.parse(hex) else { return hex }
            var (h, s, l) = HSL.from(rgb)
            if accent {
                // Accents keep their color and only shift enough to show up on the other side.
                l = toDark ? max(l, 0.6) : min(l, 0.42)
            } else {
                l = 1 - l
                if toDark { l = min(l, 0.96) } else { l = max(l, minLightness) }
            }
            s = min(s, accent ? 1 : 0.6)
            return ThemeHex.format(HSL.rgb(h: h, s: s, l: l))
        }
        let bg = flip(background, minLightness: 0.86)
        let card = flip(tile, minLightness: 0.8)
        let ink = flip(text)
        let pop = flip(accent, accent: true)
        return ThemeColors.derived(background: bg, surface: card, text: ink, accent: pop, dark: toDark)
    }
}

enum HSL {
    static func from(_ c: RGB) -> (Double, Double, Double) {
        let maxV = max(c.r, c.g, c.b), minV = min(c.r, c.g, c.b)
        let l = (maxV + minV) / 2
        guard maxV != minV else { return (0, 0, l) }
        let d = maxV - minV
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        if maxV == c.r {
            h = (c.g - c.b) / d + (c.g < c.b ? 6 : 0)
        } else if maxV == c.g {
            h = (c.b - c.r) / d + 2
        } else {
            h = (c.r - c.g) / d + 4
        }
        h /= 6
        return (h, s, l)
    }

    static func rgb(h: Double, s: Double, l: Double) -> RGB {
        guard s > 0 else { return RGB(r: l, g: l, b: l) }
        func hue(_ p: Double, _ q: Double, _ t: Double) -> Double {
            var t = t
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        return RGB(r: hue(p, q, h + 1.0 / 3), g: hue(p, q, h), b: hue(p, q, h - 1.0 / 3))
    }
}
