import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - Keep this theme?

/// "Keep this theme? Going back in 15 seconds." Drawn in fixed black and white with the plain
/// system font, so it stays readable whatever the theme being tried looks like.
struct ThemeTrialBanner: View {
    @ObservedObject var clock: ThemeTrialClock
    let themeName: String

    var body: some View {
        if let left = clock.secondsLeft {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep \(themeName)?")
                        .font(.system(size: 16, weight: .bold))
                    Text("Going back in \(left) second\(left == 1 ? "" : "s")")
                        .font(.system(size: 13, weight: .medium))
                        .monospacedDigit()
                        .opacity(0.75)
                }
                Button {
                    ThemeStore.shared.keep()
                } label: {
                    HStack(spacing: 6) {
                        fixedGlyph("A")
                        Text("Keep").font(.system(size: 15, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.white))
                    .foregroundStyle(Color.black)
                }
                .buttonStyle(.plain)
                Button {
                    ThemeStore.shared.revert()
                } label: {
                    HStack(spacing: 6) {
                        fixedGlyph("B")
                        Text("Go back").font(.system(size: 15, weight: .semibold))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5))
                    .foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Color.white)
            .padding(.leading, 22)
            .padding(.trailing, 12)
            .padding(.vertical, 10)
            .background(Capsule().fill(Color.black.opacity(0.88)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            .shadow(color: .black.opacity(0.4), radius: 18, y: 6)
            .environment(\.colorScheme, .dark)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func fixedGlyph(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .frame(width: 22, height: 22)
            .foregroundStyle(Color.white)
            .background(Circle().fill(Color.black))
    }
}

// MARK: - The theme's wallpaper

/// A theme's own wallpaper, used instead of the ones in Settings when the theme has one.
struct ThemeWallpaperView: View {
    let spec: ThemeSpec

    var body: some View {
        ZStack {
            Theme.background
            picture
            Theme.background.opacity(min(max(spec.wallpaperDim, 0), 0.8))
        }
        .clipped()
    }

    @ViewBuilder
    private var picture: some View {
        switch spec.wallpaper {
        case .picture:
            if let image = ThemePictureCache.shared.image(for: spec.id) {
                Color.clear
                    .overlay {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                BuiltInWallpaperView(style: .graphite)
            }
        case .plain, .yours:
            Theme.background
        default:
            BuiltInWallpaperView(style: spec.wallpaper.builtIn ?? .graphite)
        }
    }
}

// MARK: - Previews (for themes that aren't on yet)

/// A theme's colors as SwiftUI colors, for one appearance.
struct ThemePalette {
    let text, inverseText, background, raised, tile, tileDeep, focus, prominent, onProminent, accent: Color

    init(_ c: ThemeColors) {
        func color(_ hex: String) -> Color { Color(uiColor: ThemeHex.uiColor(hex)) }
        text = color(c.text)
        inverseText = color(c.inverseText)
        background = color(c.background)
        raised = color(c.raised)
        tile = color(c.tile)
        tileDeep = color(c.tileDeep)
        focus = color(c.focus)
        prominent = color(c.prominent)
        onProminent = color(c.onProminent)
        accent = color(c.accent)
    }
}

/// A small mock of the launcher in a theme: tabs, a row of tiles with one focused, the main
/// button and a progress bar.
struct ThemePreview: View {
    let spec: ThemeSpec
    let dark: Bool

    private var palette: ThemePalette { ThemePalette(spec.colors(dark: dark)) }

    private func font(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        let design = spec.font.design ?? .rounded
        return .system(size: size * CGFloat(spec.textScale), weight: ThemeWeights.shifted(weight, by: spec.weight.step), design: design)
    }

    private func radius(_ r: CGFloat) -> CGFloat { r * CGFloat(spec.roundness) }

    var body: some View {
        let p = palette
        ZStack {
            backdrop(p)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text("Home")
                        .font(font(11, .semibold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(p.text))
                        .foregroundStyle(p.inverseText)
                    ForEach(["Games", "Store", "Watch"], id: \.self) { tab in
                        Text(tab)
                            .font(font(11, .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(p.tile.opacity(0.85)))
                            .foregroundStyle(p.text)
                    }
                    Spacer(minLength: 0)
                }
                Text("Continue playing")
                    .font(font(13, .bold))
                    .foregroundStyle(p.text)
                HStack(spacing: 10) {
                    ForEach(0..<4, id: \.self) { index in
                        RoundedRectangle(cornerRadius: radius(10), style: .continuous)
                            .fill(index == 0 ? p.raised : p.tile)
                            .overlay {
                                Image(systemName: ["gamecontroller.fill", "film.fill", "music.note", "globe"][index])
                                    .font(.system(size: 16))
                                    .foregroundStyle(p.text.opacity(0.7))
                                    .saturation(spec.artColor)
                            }
                            .overlay {
                                if index == 0 {
                                    RoundedRectangle(cornerRadius: radius(10) + 3, style: .continuous)
                                        .strokeBorder(p.focus, lineWidth: 2.5)
                                        .padding(-4)
                                }
                            }
                            .frame(width: 58, height: 58)
                            .scaleEffect(index == 0 ? 1 + 0.08 * CGFloat(spec.focusZoom) : 1)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 10) {
                    Text("Play")
                        .font(font(12, .bold))
                        .padding(.horizontal, 16).padding(.vertical, 7)
                        .background(Capsule().fill(p.prominent))
                        .foregroundStyle(p.onProminent)
                    Text("Details")
                        .font(font(12, .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .glassEffect(glass(p), in: .capsule)
                        .foregroundStyle(p.text)
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Downloading · 62%")
                        .font(font(10, .medium))
                        .foregroundStyle(p.text.opacity(0.7))
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(p.accent.opacity(0.25))
                            Capsule().fill(p.accent).frame(width: geo.size.width * 0.62)
                        }
                    }
                    .frame(height: 4)
                }
            }
            .padding(14)
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    private func glass(_ p: ThemePalette) -> Glass {
        switch spec.glass {
        case .regular: return .regular
        case .clear: return .clear
        case .tinted: return Glass.regular.tint(p.accent.opacity(0.28))
        }
    }

    @ViewBuilder
    private func backdrop(_ p: ThemePalette) -> some View {
        if spec.wallpaper == .picture, spec.hasPicture, let image = ThemePictureCache.shared.image(for: spec.id) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .overlay(p.background.opacity(spec.wallpaperDim))
        } else if spec.wallpaper == .plain {
            p.background
        } else {
            LinearGradient(colors: [p.raised, p.background], startPoint: .topTrailing, endPoint: .bottomLeading)
        }
    }
}

/// Four dots of a theme's main colors, for lists.
struct ThemeSwatches: View {
    let spec: ThemeSpec
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = spec.mode == .dark || (spec.mode == .both && scheme == .dark)
        let c = spec.colors(dark: isDark)
        HStack(spacing: -6) {
            ForEach(Array([c.background, c.tile, c.text, c.accent].enumerated()), id: \.offset) { _, hex in
                Circle()
                    .fill(Color(uiColor: ThemeHex.uiColor(hex)))
                    .frame(width: 20, height: 20)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
            }
        }
    }
}
