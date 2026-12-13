import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Every color DuoHome draws with lives in this file, taken from the theme in use. Liquid Glass
// picks its own light or dark material, so only the things drawn on top of the glass (text,
// rings, plain tiles, scrims) need colors here.

// MARK: - Light / Dark / Match System

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Match System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }

    init(stored: String) {
        self = AppearanceMode(rawValue: stored) ?? .dark
    }
}

/// Applies the theme to the app's windows. Done through UIKit rather than `preferredColorScheme`
/// because going back to "Match System" from a forced mode only works reliably this way. Sheets
/// and full-screen covers inherit it from the window.
/// A theme made for only Dark (or only Light) wins over the setting while it's on.
enum AppearanceApplier {
    static func apply(_ mode: AppearanceMode) {
        let style = ActiveTheme.current.spec.mode.forcedStyle ?? mode.interfaceStyle
        #if os(iOS)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
        #else
        // The Mac app sets the appearance for the whole app (every window and sheet).
        switch style {
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .unspecified: NSApp.appearance = nil
        }
        #endif
    }

    /// Applies the saved Light / Dark / Match System setting (with the theme's say).
    static func applyStored() {
        apply(AppearanceMode(stored: UserDefaults.standard.string(forKey: AppearanceMode.storageKey) ?? ""))
    }
}

// MARK: - Palette

/// Every color, font, corner and glass DuoHome draws with comes from here, and here from the theme
/// in use (Settings › Appearance › Themes). The Default theme is the original monochrome look:
/// graphite and white in Dark, paper and ink in Light.
enum Theme {
    private static var now: ResolvedTheme { ActiveTheme.current }

    // Text and icons. Use `.opacity` for secondary text: 0.85 body, 0.7 secondary, 0.5 hints.
    static var text: Color { now.text }
    /// Text on a solid `text`-colored fill (the selected pill, the focused key).
    static var inverseText: Color { now.inverseText }

    // Surfaces
    /// The canvas behind everything when there's no art or wallpaper.
    static var background: Color { now.background }
    /// A slightly lifted surface, used in the built-in wallpapers.
    static var raised: Color { now.raised }
    /// Plain tiles and posters without art.
    static var tile: Color { now.tile }
    static var tileDeep: Color { now.tileDeep }

    // Focus and actions
    /// The ring around whatever the controller has selected.
    static var focus: Color { now.focus }
    /// Fill for the main button on a screen (Play, Open). Shown with `onProminent` text.
    static var prominent: Color { now.prominent }
    static var onProminent: Color { now.onProminent }

    // Progress bars
    static var progress: Color { now.accent }
    static var progressTrack: Color { now.accent.opacity(0.25) }

    // Readability over artwork
    /// The scrims that keep text readable over backdrop art: dark in Dark, light in Light.
    static var scrim: Color { now.scrim }
    /// Dims the screen behind floating panels (Guide, track list).
    static var veil: Color { now.veil }
    /// Text drawn straight on artwork over a dark gradient (Continue Watching cards). Always white.
    static let onImage = Color.white
    static let imageShade = Color.black

    static let shadow = Color.black

    /// Backdrop art is toned down so it sits behind the interface instead of competing with it.
    static var artSaturation: Double { now.spec.artColor }

    // Shape and motion

    /// A corner radius, as designed times the theme's roundness.
    static func radius(_ designed: CGFloat) -> CGFloat {
        designed * CGFloat(now.spec.roundness)
    }

    /// The Liquid Glass variant panels and buttons use.
    static var glass: Glass { now.glass }

    /// How big the focused card grows: the designed zoom, scaled by the theme.
    static func zoom(_ designed: CGFloat) -> CGFloat {
        1 + (designed - 1) * CGFloat(now.spec.focusZoom)
    }
}

extension Font {
    /// `Font.system(size:weight:design:)` with the theme's font, weight and text size.
    static func themed(size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil) -> Font {
        let spec = ActiveTheme.current.spec
        if spec.font == .asDesigned && spec.weight == .asDesigned && spec.textScale == 1 {
            return .system(size: size, weight: weight, design: design)
        }
        let themedDesign = spec.font.design ?? design
        return .system(size: size * CGFloat(spec.textScale),
                       weight: ThemeWeights.shifted(weight, by: spec.weight.step),
                       design: themedDesign)
    }
}

enum ThemeWeights {
    private static let order: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]

    static func shifted(_ weight: Font.Weight?, by step: Int) -> Font.Weight? {
        guard step != 0 else { return weight }
        let index = order.firstIndex(of: weight ?? .regular) ?? 3
        let moved = min(max(index + step, 1), order.count - 2)
        return order[moved]
    }
}

// MARK: - Shared styles

/// A capsule button or tab that can be the selected one. Selected is a solid capsule with
/// inverted text; the rest are neutral glass.
struct PillStyle: ViewModifier {
    let active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content
                .foregroundStyle(Theme.inverseText)
                .background(Capsule().fill(Theme.text))
        } else {
            content
                .foregroundStyle(Theme.text.opacity(0.75))
                .glassEffect(Theme.glass.interactive(), in: .capsule)
        }
    }
}

extension View {
    /// Selected = solid capsule with inverted text; otherwise neutral glass.
    func pill(active: Bool) -> some View {
        modifier(PillStyle(active: active))
    }

    /// The main action on a screen: a solid glass capsule in the text color. Give the label
    /// `.foregroundStyle(Theme.onProminent)` too, since the button style sets its own label color.
    func prominentGlassButton() -> some View {
        self
            .buttonStyle(.glassProminent)
            .tint(Theme.prominent)
            .foregroundStyle(Theme.onProminent)
    }
}

// MARK: - Button glyph

/// A controller button label (A, B, L1, ≡…): the letter in an outlined capsule, in the current
/// text color, so it reads on glass, on artwork and on the inverted main button alike.
struct ButtonGlyph: View {
    let label: String
    init(_ label: String) { self.label = label }

    // Phase 15: an outlined glyph, like a console's button hints.
    var body: some View {
        Text(label)
            .font(.themed(size: 11, weight: .bold, design: .rounded))
            .padding(.horizontal, label.count > 1 ? 6 : 0)
            .frame(minWidth: 21, minHeight: 21)
            .overlay { Capsule().strokeBorder(.foreground, lineWidth: 1.4) }
    }
}
