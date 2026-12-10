import SwiftUI
import UIKit

// Every color DuoHome draws with lives in this file. The look is monochrome: graphite and
// white in Dark, paper and ink in Light. Liquid Glass picks its own light or dark material, so
// only the things drawn on top of the glass (text, rings, plain tiles, scrims) need colors here.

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
enum AppearanceApplier {
    static func apply(_ mode: AppearanceMode) {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.overrideUserInterfaceStyle != mode.interfaceStyle {
                window.overrideUserInterfaceStyle = mode.interfaceStyle
            }
        }
    }
}

// MARK: - Palette

enum Theme {
    /// A color with one value for Light and one for Dark. SwiftUI resolves it from the
    /// environment, so `.environment(\.colorScheme, .dark)` forces the dark value.
    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        let lightColor = rgb(light)
        let darkColor = rgb(dark)
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .light ? lightColor : darkColor
        })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }

    // Text and icons. Use `.opacity` for secondary text: 0.85 body, 0.7 secondary, 0.5 hints.
    static let text = dynamic(light: 0x141517, dark: 0xF3F3F5)
    /// Text on a solid `text`-colored fill (the selected pill, the focused key).
    static let inverseText = dynamic(light: 0xF6F6F8, dark: 0x141517)

    // Surfaces
    /// The canvas behind everything when there's no art or wallpaper.
    static let background = dynamic(light: 0xE8E8EB, dark: 0x0B0C0E)
    /// A slightly lifted surface, used in the built-in wallpapers.
    static let raised = dynamic(light: 0xF6F6F8, dark: 0x1A1B1E)
    /// Plain tiles and posters without art.
    static let tile = dynamic(light: 0xD9D9DE, dark: 0x232428)
    static let tileDeep = dynamic(light: 0xC9C9CF, dark: 0x18191C)

    // Focus and actions
    /// The ring around whatever the controller has selected.
    static let focus = text
    /// Fill for the main button on a screen (Play, Open). Shown with `onProminent` text.
    static let prominent = text
    static let onProminent = inverseText

    // Progress bars
    static let progress = text
    static let progressTrack = text.opacity(0.25)

    // Readability over artwork
    /// The scrims that keep text readable over backdrop art: dark in Dark, light in Light.
    static let scrim = dynamic(light: 0xEDEDF0, dark: 0x000000)
    /// Dims the screen behind floating panels (Guide, track list).
    static let veil = dynamic(light: 0x8A8A90, dark: 0x000000)
    /// Text drawn straight on artwork over a dark gradient (Continue Watching cards). Always white.
    static let onImage = Color.white
    static let imageShade = Color.black

    static let shadow = Color.black

    /// Backdrop art is toned down so it sits behind the interface instead of competing with it.
    static let artSaturation: Double = 0.35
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
                .glassEffect(.regular.interactive(), in: .capsule)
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

/// A controller button label (A, B, L1, ≡…): a solid capsule in the current text color with the
/// letter cut out, so it reads on glass, on artwork and on the inverted main button alike.
struct ButtonGlyph: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.black)
            .padding(.horizontal, label.count > 1 ? 7 : 0)
            .frame(minWidth: 22, minHeight: 22)
            .blendMode(.destinationOut)
            .background { Capsule().fill(.foreground) }
            .compositingGroup()
    }
}
