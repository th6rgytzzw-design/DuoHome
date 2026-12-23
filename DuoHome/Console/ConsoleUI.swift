import GameController
import SwiftUI
import UIKit

// Phase 15: the console look's shared parts. One header row, cards with art in them, side
// panels, tiles with their names on the art, shortcut tiles and a plain hint line. Colors,
// corners, glass and fonts all come from the theme (Theme.swift), so AI themes and Classic
// restyle these too.

// MARK: - Header

/// DuoHome's mark: two rounded screens side by side.
struct DuoMark: View {
    var size: CGFloat = 30

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .fill(Theme.text)
                .frame(width: size * 0.5, height: size * 0.66)
            RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
                .strokeBorder(Theme.text, lineWidth: max(1.6, size * 0.07))
                .frame(width: size * 0.5, height: size * 0.66)
                .offset(x: size * 0.32)
        }
        .frame(width: size * 0.82, height: size, alignment: .leading)
        .accessibilityLabel("DuoHome")
    }
}

/// The header: the mark, the tabs in one glass pill, then status and your profile chip. Tab
/// names never shrink: when the row is too tight it first drops the battery and controller icons
/// and the profile's name, then puts the tabs on a line of their own (scrolling if they must).
struct ConsoleHeader: View {
    let selected: AppSection
    let profileName: String
    let controllerName: String?
    /// Kept for callers; the header now measures for itself.
    let wide: Bool
    let onSelect: (AppSection) -> Void
    let onProfile: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // Everything on one line.
            HStack(spacing: 16) {
                DuoMark()
                tabs
                Spacer(minLength: 12)
                ConsoleStatus(controllerConnected: controllerName != nil, compact: false)
                ProfileChip(name: profileName, controllerName: controllerName, compact: false, action: onProfile)
            }
            // One line, with less around the tabs.
            HStack(spacing: 12) {
                DuoMark()
                tabs
                Spacer(minLength: 8)
                ConsoleStatus(controllerConnected: controllerName != nil, compact: true)
                ProfileChip(name: profileName, controllerName: controllerName, compact: true, action: onProfile)
            }
            // The tabs on their own line.
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    DuoMark()
                    Spacer(minLength: 8)
                    ConsoleStatus(controllerConnected: controllerName != nil, compact: false)
                    ProfileChip(name: profileName, controllerName: controllerName, compact: false, action: onProfile)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    tabs.padding(.vertical, 2)
                }
                .scrollClipDisabled()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 28)
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(AppSection.shown) { section in
                let active = section == selected
                Button { onSelect(section) } label: {
                    // Same font and padding selected or not, so the row never changes width.
                    Text(section.title)
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(active ? Theme.text : Theme.text.opacity(0.68))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 15)
                        .padding(.vertical, 8)
                        .background {
                            if active {
                                Capsule()
                                    .fill(Theme.text.opacity(0.18))
                                    .overlay(Capsule().strokeBorder(Theme.text.opacity(0.14), lineWidth: 1))
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .glassEffect(Theme.glass, in: .capsule)
        .fixedSize()
        .animation(.easeInOut(duration: 0.2), value: selected)
    }
}

/// Controller, phone battery and the time. On a TV it also says what DuoHome is on, and the
/// battery is labeled as the iPhone's (Phase 17b).
struct ConsoleStatus: View {
    let controllerConnected: Bool
    /// Just the time.
    var compact = false
    var size: CGFloat = 16
    @Environment(\.displayKind) private var display
    @ObservedObject private var external = ExternalDisplay.shared

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: display == .outer ? 10 : 14) {
                if display == .tv, !compact, let info = external.info {
                    HStack(spacing: 6) {
                        Image(systemName: info.symbol)
                        Text("\(info.displayName) · \(info.shortResolution)")
                    }
                    .font(.themed(size: size - 3, weight: .semibold))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .glassEffect(Theme.glass, in: .capsule)
                }
                if !compact {
                    Image(systemName: controllerConnected ? "gamecontroller.fill" : "gamecontroller")
                        .foregroundStyle(Theme.text.opacity(controllerConnected ? 1 : 0.4))
                        .accessibilityLabel(controllerConnected ? "Controller connected" : "No controller")
                    if display == .tv {
                        HStack(spacing: 5) {
                            Text("iPhone")
                            BatteryLabel(tick: context.date)
                        }
                        .font(.themed(size: size - 3, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.72))
                    } else {
                        BatteryLabel(tick: context.date)
                    }
                }
                Text(context.date, style: .time)
                    .monospacedDigit()
            }
            .font(.themed(size: size, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
        }
    }
}

// MARK: - Outer display (Phase 17a)

/// The tabs on the outer display: a glass rail on the leading side, icons with short names, and
/// your avatar at the bottom (it opens the Guide), as iOS puts tab bars on the side there.
struct ConsoleRail: View {
    let selected: AppSection
    let profileName: String
    let controllerConnected: Bool
    let onSelect: (AppSection) -> Void
    let onProfile: () -> Void

    var body: some View {
        // Names under the icons when there's room; icons alone when the rail is short.
        ViewThatFits(in: .vertical) {
            rail(labels: true)
            rail(labels: false)
        }
        .frame(width: 64)
        .frame(maxHeight: .infinity, alignment: .top)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
        .animation(.easeInOut(duration: 0.2), value: selected)
    }

    private func rail(labels: Bool) -> some View {
        VStack(spacing: 2) {
            ForEach(AppSection.shown) { section in
                let active = section == selected
                Button { onSelect(section) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(height: 22)
                        if labels {
                            Text(section.title)
                                .font(.themed(size: 10, weight: active ? .bold : .medium))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                    }
                    .foregroundStyle(active ? Theme.text : Theme.text.opacity(0.62))
                    .frame(width: 54)
                    .padding(.vertical, labels ? 7 : 9)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                                .fill(Theme.text.opacity(0.18))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                                        .strokeBorder(Theme.text.opacity(0.14), lineWidth: 1)
                                }
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 8)
            Button(action: onProfile) {
                AvatarView(name: profileName, size: 38)
                    .overlay(alignment: .bottomTrailing) {
                        if controllerConnected {
                            Circle()
                                .fill(Color(red: 0.2, green: 0.78, blue: 0.35))
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 2))
                                .offset(x: 1, y: 1)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(profileName)
            .accessibilityHint("Opens the Guide")
        }
        .padding(.top, 5)
        .padding(.bottom, 10)
    }
}

/// Along the top of the outer display: the tab's name on the left, controller, battery and the
/// time on the right.
struct CompactTopBar: View {
    let title: String
    let controllerConnected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.themed(size: 13, weight: .semibold))
                .foregroundStyle(Theme.text.opacity(0.66))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            ConsoleStatus(controllerConnected: controllerConnected, size: 14)
        }
        .foregroundStyle(Theme.text)
        .frame(height: 24)
    }
}

/// Your avatar, name and controller. Tapping it opens the Guide.
struct ProfileChip: View {
    let name: String
    let controllerName: String?
    /// Just the avatar.
    var compact = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AvatarView(name: name, size: 38)
                if !compact {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(name)
                            .font(.themed(size: 15, weight: .semibold))
                            .lineLimit(1)
                        Text(controllerLine)
                            .font(.themed(size: 12, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.66))
                            .lineLimit(1)
                    }
                    .fixedSize()
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, compact ? 4 : 16)
            .padding(.vertical, 4)
            .foregroundStyle(Theme.text)
            .glassEffect(Theme.glass.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the Guide")
    }

    private var controllerLine: String {
        guard let controllerName else { return "No controller" }
        let short = controllerName
            .replacingOccurrences(of: "DualSense Wireless Controller", with: "DualSense")
            .replacingOccurrences(of: "Wireless Controller", with: "Controller")
        if let level = GCController.current?.battery?.batteryLevel, level > 0 {
            return "\(short) · \(Int((level * 100).rounded()))%"
        }
        return short
    }
}

// MARK: - Cards and panels

/// A hero card: art filling a rounded card, a shade on its left so text reads, and content laid
/// over it (bottom-leading). The card is exactly the size it's given: its content never makes it
/// grow (content that's too tall is cut off, so callers offer shorter versions with ViewThatFits).
struct HeroCard<Art: View, Content: View>: View {
    var radius: CGFloat = 26
    @ViewBuilder let art: () -> Art
    @ViewBuilder let content: () -> Content

    var body: some View {
        Theme.tile
            .overlay { art() }
            .overlay {
                LinearGradient(stops: [.init(color: Theme.scrim.opacity(0.92), location: 0),
                                       .init(color: Theme.scrim.opacity(0.6), location: 0.38),
                                       .init(color: Theme.scrim.opacity(0), location: 0.66)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay {
                LinearGradient(colors: [Theme.scrim.opacity(0.55), Theme.scrim.opacity(0)],
                               startPoint: .bottom, endPoint: .center)
            }
            .overlay(alignment: .bottomLeading) { content() }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(radius), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(radius), style: .continuous)
                    .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: Theme.shadow.opacity(0.35), radius: 24, y: 12)
            .foregroundStyle(Theme.text)
    }
}

/// A frosted side panel with a title. Like the hero card, it's exactly the size it's given.
struct SidePanel<Content: View>: View {
    let title: String
    var radius: CGFloat = 26
    @ViewBuilder let content: () -> Content

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .font(.themed(size: 19, weight: .bold))
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                    content()
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .foregroundStyle(Theme.text)
            .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(radius)))
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(radius), style: .continuous))
    }

    /// How many list rows (about 62 points each, with 10 between) fit in a panel this tall,
    /// with its title and a footer line: one to three.
    static func rows(forHeight height: CGFloat, rowHeight: CGFloat = 62, footer: Bool = true) -> Int {
        let room = height - 32 - 31 - (footer ? 40 : 0)
        return min(max(Int((room + 10) / (rowHeight + 10)), 1), 3)
    }
}

/// A small chip over art or glass ("CONTINUE PLAYING · CLOUD", "4K · HDR").
struct ConsoleChip: View {
    let text: String
    var symbol: String? = nil
    var caps = false

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol) }
            Text(caps ? text.uppercased() : text)
        }
        .font(.themed(size: caps ? 12 : 14, weight: caps ? .bold : .semibold))
        .tracking(caps ? 0.6 : 0)
        .lineLimit(1)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Capsule().fill(Theme.scrim.opacity(0.55)))
        .overlay(Capsule().strokeBorder(Theme.text.opacity(0.16), lineWidth: 1))
    }
}

/// A card row inside a side panel (a friend, a song, a channel).
struct PanelRow<Leading: View, Trailing: View>: View {
    let title: String
    let subtitle: String
    var focused = false
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            leading()
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.themed(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.themed(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.66))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            trailing()
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                .fill(Theme.text.opacity(0.06))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                .strokeBorder(Theme.text.opacity(0.1), lineWidth: 1)
        }
        .consoleFocus(focused, radius: 16)
    }
}

extension PanelRow where Trailing == EmptyView {
    init(title: String, subtitle: String, focused: Bool = false, @ViewBuilder leading: @escaping () -> Leading) {
        self.init(title: title, subtitle: subtitle, focused: focused, leading: leading, trailing: { EmptyView() })
    }
}

// MARK: - Focus

extension View {
    /// The console focus: a ring in the focus color with a soft halo, and a small zoom.
    func consoleFocus(_ focused: Bool, radius: CGFloat, zoom: CGFloat = 1.04) -> some View {
        self
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(radius), style: .continuous)
                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(radius) + 4, style: .continuous)
                    .strokeBorder(Theme.focus.opacity(focused ? 0.18 : 0), lineWidth: 4)
                    .padding(-4)
            }
            .scaleEffect(focused ? Theme.zoom(zoom) : 1)
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: focused)
    }
}

// MARK: - Tiles

/// A console tile: art filling it, a shade at the bottom, and the name and a short line on the
/// art. Optional progress bar (movies and shows) and a corner badge (a price).
struct ConsoleTile<Art: View>: View {
    let title: String
    let subtitle: String
    var progress: Double? = nil
    var badge: String? = nil
    var focused = false
    var launching = false
    var width: CGFloat
    var height: CGFloat
    @ViewBuilder let art: () -> Art

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.tile
            art()
            LinearGradient(stops: [.init(color: Theme.imageShade.opacity(0), location: 0.38),
                                   .init(color: Theme.imageShade.opacity(0.85), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(.themed(size: 14, weight: .bold))
                    .lineLimit(1)
                Text(subtitle)
                    .font(.themed(size: 12, weight: .medium))
                    .opacity(0.75)
                    .lineLimit(1)
                if let progress, progress > 0 {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.onImage.opacity(0.3))
                            Capsule().fill(Theme.onImage).frame(width: g.size.width * min(progress, 1))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 5)
                }
            }
            .foregroundStyle(Theme.onImage)
            .padding(.horizontal, 12)
            .padding(.bottom, 11)
            if let badge {
                Text(badge)
                    .font(.themed(size: 12, weight: .bold))
                    .foregroundStyle(Theme.onImage)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.imageShade.opacity(0.6)))
                    .overlay(Capsule().strokeBorder(Theme.onImage.opacity(0.2), lineWidth: 1))
                    .padding(9)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous)
                .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.25), radius: focused ? 18 : 10, y: 8)
        .consoleFocus(focused, radius: 18)
        .scaleEffect(launching ? Theme.zoom(1.08) : 1)
        .brightness(launching ? 0.08 : 0)
        .animation(.easeOut(duration: 0.2), value: launching)
    }
}

/// Art for a tile from a picture or a URL, filling its frame. If the URL fails, the fallback is
/// tried (a smaller copy, or another picture of the same thing).
struct TileArt: View {
    var image: UIImage? = nil
    var url: URL? = nil
    var fallback: URL? = nil
    var symbol: String = "square.dashed"

    var body: some View {
        if let image {
            Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
        } else if let url {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    Color.clear.overlay { image.resizable().scaledToFill() }
                } else if case .failure = phase, let fallback, fallback != url {
                    TileArt(url: fallback, symbol: symbol)
                } else {
                    placeholder
                }
            }
        } else if let fallback {
            TileArt(url: fallback, symbol: symbol)
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        Image(systemName: symbol)
            .font(.themed(size: 30, weight: .regular))
            .foregroundStyle(Theme.text.opacity(0.35))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A shortcut tile: a colored icon square and a label on frosted glass.
struct ShortcutTile: View {
    let title: String
    let symbol: String
    let tint: Color
    var focused = false
    var width: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.themed(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.85), tint], startPoint: .top, endPoint: .bottom))
                }
            Text(title)
                .font(.themed(size: 15, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: 54)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(16)))
        .consoleFocus(focused, radius: 16)
    }
}

// MARK: - Hint line

/// The plain hint line at the bottom of a tab: outlined glyphs and words, no box.
struct HintLine: View {
    let hints: [(glyph: String, text: String)]
    var touchText: String? = nil
    let controllerConnected: Bool
    @Environment(\.displayKind) private var display

    /// The outer display (Phase 17a) gets fewer hints: the rail already shows the tabs, so
    /// L2/R2 goes, and at most five stay.
    private var shown: [(glyph: String, text: String)] {
        guard display == .outer else { return hints }
        let list = hints.filter { $0.glyph != "L2 R2" }
        guard list.count > 5 else { return list }
        // The first four and the last (usually the Guide).
        return Array(list.prefix(4)) + [list[list.count - 1]]
    }

    /// The first part of the touch line ("Tap to select · tap again to play" → "Tap to select")
    /// on the outer display; nothing on a TV, which can't be touched.
    private var touchLine: String? {
        if display == .tv { return "Connect a controller to use DuoHome on the display" }
        guard let touchText else { return nil }
        guard display == .outer else { return touchText }
        return touchText.components(separatedBy: " · ").prefix(2).joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: display == .outer ? 16 : 24) {
            if controllerConnected {
                ForEach(shown.indices, id: \.self) { i in
                    Hint(glyph: shown[i].glyph, text: shown[i].text)
                }
            } else if let touchLine {
                Text(touchLine)
            }
        }
        .font(.themed(size: display == .outer ? 12 : 14, weight: .medium))
        .foregroundStyle(Theme.text.opacity(0.72))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Shared sizes

/// Sizes for a tab laid out like the mockups: a hero card and a side panel, then rows. On the
/// outer display (Phase 17a) everything is a size smaller and there's no side panel; a TV uses
/// the inner display's sizes on its scaled 16:9 screen.
struct ConsoleLayout {
    let size: CGSize
    var display: DisplayKind = .inner

    var portrait: Bool { size.height > size.width }
    /// The outer display's compact layout.
    var compact: Bool { display == .outer }
    /// A side panel beside the hero: not in portrait (it goes under the hero there), and not on
    /// the outer display (friends become a chip on the hero).
    var hasSidePanel: Bool { !portrait && !compact }
    var margin: CGFloat { compact ? 18 : 28 }
    var gap: CGFloat { compact ? 12 : 16 }
    var hintHeight: CGFloat { compact ? 28 : 34 }
    /// Space inside the hero card, around its words and buttons.
    var heroPadding: CGFloat { compact ? 20 : 28 }
    var panelWidth: CGFloat { hasSidePanel ? min(300, max(240, size.width * 0.24)) : 0 }
    var heroWidth: CGFloat { size.width - margin * 2 - (hasSidePanel ? panelWidth + gap : 0) }
    var heroHeight: CGFloat {
        if compact {
            return portrait ? min(max(size.height * 0.35, 200), 320) : min(max(size.height * 0.46, 170), 290)
        }
        return portrait ? min(size.width * 0.62, size.height * 0.34) : min(max(size.height * 0.48, 220), 420)
    }
    var tileHeight: CGFloat {
        if compact { return portrait ? 136 : min(max(size.height * 0.21, 100), 132) }
        return portrait ? 132 : min(max(size.height * 0.2, 112), 168)
    }
    var tileWidth: CGFloat {
        // Two across in the outer display's portrait, with the next one peeking in.
        if compact && portrait { return max((size.width - margin * 2 - gap) / 2 - 20, 150) }
        return tileHeight * (compact ? 1.42 : 1.37)
    }
}
