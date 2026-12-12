import SwiftUI
import UIKit

// Console-dashboard look: art or a wallpaper behind everything, neutral Liquid Glass for every
// control, monochrome text. Colors come from Theme.swift.

// MARK: - Backdrop

struct HeroBackdrop: View {
    let backdrop: Backdrop
    /// Which tab's wallpaper shows when there's no art.
    var section: AppSection = .home

    private var hasArt: Bool { backdrop.image != nil || backdrop.url != nil }
    /// Tiles without art all share the wallpaper, so moving between them doesn't re-fade it.
    private var layerID: String { hasArt ? backdrop.id : "wallpaper" }

    var body: some View {
        ZStack {
            Theme.background
            Group {
                if let image = backdrop.image {
                    art(Image(uiImage: image))
                } else if let url = backdrop.url {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            art(image)
                        case .failure:
                            WallpaperView(section: section)
                        default:
                            Theme.background
                        }
                    }
                } else {
                    WallpaperView(section: section)
                }
            }
            .id(layerID)
            .transition(.opacity)

            if hasArt {
                // Scrims keep text readable on any artwork: dark in Dark, light in Light.
                LinearGradient(colors: [Theme.scrim.opacity(0.92), Theme.scrim.opacity(0.4), Theme.scrim.opacity(0)],
                               startPoint: .bottom, endPoint: .center)
                LinearGradient(colors: [Theme.scrim.opacity(0.65), Theme.scrim.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [Theme.scrim.opacity(0.55), Theme.scrim.opacity(0)],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25))
            } else {
                // Wallpapers have their own dim slider; just a touch at the bottom for the hints.
                LinearGradient(colors: [Theme.scrim.opacity(0.35), Theme.scrim.opacity(0)],
                               startPoint: .bottom, endPoint: UnitPoint(x: 0.5, y: 0.7))
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: layerID)
    }

    /// Backdrop art, toned down so it sits behind the interface.
    private func art(_ image: Image) -> some View {
        Color.clear
            .overlay {
                image
                    .resizable()
                    .scaledToFill()
                    .saturation(Theme.artSaturation)
            }
            .clipped()
    }
}

// MARK: - Header

struct HeaderBar: View {
    let profileName: String
    let controllerName: String?
    let showMiniPlayer: Bool
    let onAdd: () -> Void
    let onGuide: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: profileName, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(profileName)
                    .font(.themed(size: 17, weight: .bold, design: .rounded))
                Text(controllerName ?? "No controller")
                    .font(.themed(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            Spacer(minLength: 8)
            if showMiniPlayer {
                MiniPlayer()
            }
            StatusCluster(controllerName: controllerName)
                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(Theme.glass, in: .capsule)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.themed(size: 17, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button(action: onGuide) {
                        Image(systemName: "line.3.horizontal")
                            .font(.themed(size: 17, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 28)
    }
}

struct SectionTabs: View {
    let selected: AppSection
    let showTriggerHints: Bool
    let onSelect: (AppSection) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if showTriggerHints { ButtonGlyph("L2").foregroundStyle(Theme.text.opacity(0.6)) }
                    ForEach(AppSection.shown) { section in
                        let active = section == selected
                        Button { onSelect(section) } label: {
                            Label(section.title, systemImage: section.symbol)
                                .font(.themed(size: 16, weight: active ? .bold : .semibold, design: .rounded))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                                .pill(active: active)
                        }
                        .buttonStyle(.plain)
                    }
                    if showTriggerHints { ButtonGlyph("R2").foregroundStyle(Theme.text.opacity(0.6)) }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 2)
            }
        }
        .scrollClipDisabled()
        .animation(.easeInOut(duration: 0.2), value: selected)
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 40

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }.map { String($0) }
        let joined = letters.joined()
        return joined.isEmpty ? "P" : joined.uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.themed(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .glassEffect(Theme.glass, in: .circle)
    }
}

struct StatusCluster: View {
    let controllerName: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 12) {
                Image(systemName: controllerName == nil ? "gamecontroller" : "gamecontroller.fill")
                    .foregroundStyle(Theme.text.opacity(controllerName == nil ? 0.4 : 1))
                BatteryLabel(tick: context.date)
                Text(context.date, style: .time)
                    .monospacedDigit()
            }
        }
    }
}

struct BatteryLabel: View {
    let tick: Date   // forces a refresh every minute

    var body: some View {
        let level = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        if level >= 0 {
            HStack(spacing: 4) {
                Image(systemName: (state == .charging || state == .full) ? "battery.100.bolt" : symbol(for: level))
                Text("\(Int((level * 100).rounded()))%")
                    .monospacedDigit()
            }
        }
    }

    private func symbol(for level: Float) -> String {
        if level > 0.75 { return "battery.100" }
        if level > 0.5 { return "battery.75" }
        if level > 0.25 { return "battery.50" }
        if level > 0.1 { return "battery.25" }
        return "battery.0"
    }
}

// MARK: - Shelves

struct ShelfPills: View {
    let shelves: [Shelf]
    let selected: Int
    let showShoulderHints: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        // Scrolls to keep the selected shelf in view when the pills don't all fit.
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if showShoulderHints { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                        ForEach(shelves.indices, id: \.self) { i in
                            let active = i == selected
                            Button { onSelect(i) } label: {
                                Text(shelves[i].title)
                                    .font(.themed(size: 15, weight: active ? .bold : .medium, design: .rounded))
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 9)
                                    .pill(active: active)
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                        if showShoulderHints { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 4)
                }
            }
            .scrollClipDisabled()
            .onAppear { proxy.scrollTo(selected, anchor: .center) }
            .onChange(of: selected) { _, index in
                withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(index, anchor: .center) }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: selected)
    }
}

// MARK: - Selected item details

struct HeroDetails: View {
    let item: LauncherItem?
    /// The game's logo (from SteamGridDB), shown instead of its name.
    let logo: UIImage?
    let compact: Bool
    let onPlay: () -> Void
    let onManage: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if let item {
                HStack(spacing: 10) {
                    Label(chipLabel(for: item), systemImage: item.category.symbol)
                        .font(.themed(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .glassEffect(Theme.glass, in: .capsule)
                    if let last = item.lastLaunched {
                        Text("Played \(last, format: .relative(presentation: .named))")
                            .font(.themed(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                }
                if let logo {
                    logoImage(logo)
                        .frame(maxWidth: 360, maxHeight: compact ? 56 : 92, alignment: .leading)
                        .accessibilityLabel(item.name)
                } else {
                    Text(item.name)
                        .font(.themed(size: compact ? 30 : 44, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if item.method == .cloudGear {
                    // How a cloud game will open: straight into it, or CloudGear and what's missing.
                    let route = CloudGear.route(for: item)
                    Label(CloudGear.routeDescription(for: item),
                          systemImage: route == .ownLink || route == .pattern ? "bolt.fill" : "arrow.up.forward.app")
                        .font(.themed(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        Button(action: onPlay) {
                            HStack(spacing: 8) {
                                ButtonGlyph("A")
                                Text(item.category.isPlayable ? "Play" : "Open")
                            }
                            .font(.themed(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.onProminent)
                            .padding(.horizontal, 6)
                        }
                        .prominentGlassButton()
                        .controlSize(.large)

                        Button(action: onManage) {
                            HStack(spacing: 8) {
                                ButtonGlyph("X")
                                Text("Manage")
                            }
                            .font(.themed(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            } else {
                Text("Nothing here yet")
                    .font(.themed(size: compact ? 28 : 40, weight: .heavy, design: .rounded))
                Text("Press Y or tap + to add a game or app")
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }

    /// The console, "GeForce NOW · Steam" for a cloud game, or the kind of tile.
    private func chipLabel(for item: LauncherItem) -> String {
        if item.category == .cloud {
            return item.cloudStore.isEmpty ? "GeForce NOW" : "GeForce NOW · \(GFNGame.storeName(item.cloudStore))"
        }
        return item.console?.title ?? item.category.singular
    }

    /// Same treatment as movie logos: grayscale in Dark, an ink silhouette in Light.
    @ViewBuilder
    private func logoImage(_ image: UIImage) -> some View {
        if colorScheme == .dark {
            Image(uiImage: image).resizable().scaledToFit().saturation(0)
        } else {
            Image(uiImage: image).renderingMode(.template).resizable().scaledToFit().foregroundStyle(Theme.text)
        }
    }
}

// MARK: - Tile

/// A library tile: its cover art, or a plain graphite tile with the icon and name.
struct TileView: View {
    let item: LauncherItem
    let art: UIImage?
    let size: CGFloat
    var selected: Bool = false
    var launching: Bool = false

    private var corner: CGFloat { size * 0.1 }

    var body: some View {
        ZStack {
            if let art {
                Color.clear.overlay {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                }
            } else {
                Theme.tile
                VStack(spacing: size * 0.07) {
                    Image(systemName: item.category.symbol)
                        .font(.themed(size: size * 0.24, weight: .regular))
                        .foregroundStyle(Theme.text.opacity(0.55))
                    Text(item.name.isEmpty ? "New" : item.name)
                        .font(.themed(size: max(12, size * 0.105), weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, size * 0.08)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Theme.text.opacity(0.08), lineWidth: 1)
        }
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: selected ? 3 : 0)
        }
        .shadow(color: Theme.shadow.opacity(selected ? 0.4 : 0.22), radius: selected ? 16 : 6, y: selected ? 6 : 3)
        .scaleEffect(launching ? Theme.zoom(1.16) : (selected ? Theme.zoom(1.08) : 1.0))
        .opacity(selected || launching ? 1 : 0.88)
        .brightness(launching ? 0.1 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: selected)
        .animation(.easeOut(duration: 0.2), value: launching)
    }
}

// MARK: - Button hints

struct HintBar: View {
    let controllerConnected: Bool

    var body: some View {
        HStack(spacing: 18) {
            if controllerConnected {
                Hint(glyph: "A", text: "Open")
                Hint(glyph: "X", text: "Manage")
                Hint(glyph: "Y", text: "Add")
                Hint(glyph: "≡", text: "Guide")
            } else {
                Text("Tap to select · tap again to open · hold to manage")
            }
        }
        .font(.themed(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.8))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .glassEffect(Theme.glass, in: .capsule)
    }
}

struct Hint: View {
    let glyph: String
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            ButtonGlyph(glyph)
            Text(text)
        }
    }
}

// MARK: - Misc

struct EmptyShelfView: View {
    var message: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.themed(size: 26, weight: .semibold))
            VStack(alignment: .leading, spacing: 2) {
                Text("Nothing on this shelf yet")
                    .font(.themed(size: 16, weight: .bold, design: .rounded))
                if let message {
                    Text(message)
                        .font(.themed(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(20)))
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.themed(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(Theme.glass, in: .capsule)
            .padding(.horizontal, 24)
    }
}
