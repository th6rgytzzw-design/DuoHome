import SwiftUI
import UIKit

/// The Cloud tab: GeForce NOW games played through CloudGear, as box art like the Games shelf,
/// most recently played first. A plays, X edits the tile, Y adds games (Add › Cloud).
struct CloudSection: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var nav: NavState
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedID: UUID?
    @State private var launchingID: UUID?
    @State private var scrollTick = 0

    private var games: [LauncherItem] { store.items(in: .category(.cloud)) }

    private var selectedIndex: Int? {
        let list = games
        guard !list.isEmpty else { return nil }
        if let id = selectedID, let index = list.firstIndex(where: { $0.id == id }) { return index }
        return 0
    }

    private var selectedItem: LauncherItem? {
        selectedIndex.map { games[$0] }
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let short = !portrait && size.height < 460
            let tile = portrait
                ? size.width * 0.34
                : min(size.height * (short ? 0.30 : 0.36), size.width * 0.17)
            let rowHeight = min(tile * 1.3, size.height * 0.5)

            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 8)
                CloudHero(
                    item: selectedItem,
                    logo: selectedItem.flatMap { store.art(for: $0, kind: .logo) },
                    compact: true,
                    route: selectedItem.map { CloudGear.route(for: $0) },
                    onPlay: { if let item = selectedItem { launch(item) } },
                    onManage: { if let item = selectedItem { manage(item) } },
                    onAdd: { startAdding() }
                )
                .padding(.horizontal, 28)
                if !games.isEmpty {
                    gameRow(height: rowHeight)
                        .padding(.top, 10)
                }
                CloudHints(controllerConnected: controller.controllerName != nil, hasGames: !games.isEmpty)
                    .padding(.horizontal, 28)
                    .padding(.top, 6)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0) }
        .onAppear { updateBackdrop() }
        .task { await CloudGear.fillMissingIDs(in: store) }
        .onChange(of: selectedID) { _, _ in updateBackdrop() }
        .onChange(of: store.items) { _, _ in updateBackdrop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scrollTick += 1 }
        }
    }

    private func updateBackdrop() {
        guard let item = selectedItem else {
            nav.backdrop = .empty
            return
        }
        nav.backdrop = Backdrop(
            id: "cloud-\(item.id.uuidString)-\(item.hasArt)-\(item.hasHero)",
            image: store.backdropImage(for: item),
            url: nil
        )
    }

    // MARK: Row

    private func gameRow(height: CGFloat) -> some View {
        let list = games
        let currentID = selectedItem?.id
        let cardHeight = max(height - 40, 120)
        let cardWidth = cardHeight * 2 / 3
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: cardWidth * 0.14) {
                    ForEach(list) { item in
                        GameBoxCard(
                            item: item,
                            art: store.art(for: item, kind: .box) ?? store.art(for: item, kind: .tile),
                            width: cardWidth,
                            selected: item.id == currentID,
                            launching: item.id == launchingID
                        )
                        .id(item.id)
                        .onTapGesture { tap(item) }
                        .contextMenu {
                            Button { manage(item) } label: { Label("Manage", systemImage: "slider.horizontal.3") }
                            Button(role: .destructive) { store.delete(item.id) } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, cardHeight * 0.06)
            }
            .scrollClipDisabled()
            .frame(height: height)
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedItem?.id else { return }
        let anchor = UnitPoint(x: 0.04, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { proxy.scrollTo(id, anchor: anchor) }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .l1: move(by: -5)
        case .r1: move(by: 5)
        case .a:
            if let item = selectedItem { launch(item) } else { startAdding() }
        case .x: if let item = selectedItem { manage(item) }
        case .y: startAdding()
        case .up, .down: Haptics.bump()
        default: break
        }
    }

    private func tap(_ item: LauncherItem) {
        if item.id == selectedItem?.id {
            launch(item)
        } else {
            selectedID = item.id
            Haptics.tick()
        }
    }

    private func move(by delta: Int) {
        let list = games
        guard let index = selectedIndex, !list.isEmpty else {
            Haptics.bump()
            return
        }
        let next = min(max(index + delta, 0), list.count - 1)
        if next != index {
            selectedID = list[next].id
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    /// Y: Add, opened on its Cloud tab.
    private func startAdding() {
        nav.openAddApps(category: .cloud)
    }

    private func manage(_ item: LauncherItem) {
        Haptics.select()
        nav.editing = item
    }

    private func launch(_ item: LauncherItem) {
        guard launchingID == nil else { return }
        launchingID = item.id
        Haptics.launch()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)   // let the launch animation play
            let opened = await AppLauncher.launch(item)
            launchingID = nil
            if opened {
                store.markLaunched(item.id)
                selectedID = item.id
                scrollTick += 1
            } else {
                nav.showToast("Couldn't open CloudGear. Check its bundle ID in Settings › Cloud.")
            }
        }
    }
}

/// The selected cloud game: its logo (or name), when you last played it, how it will open, and
/// Play / Manage. With no games yet, how to add some.
private struct CloudHero: View {
    let item: LauncherItem?
    let logo: UIImage?
    let compact: Bool
    let route: CloudGear.Route?
    let onPlay: () -> Void
    let onManage: () -> Void
    let onAdd: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if let item {
                HStack(spacing: 10) {
                    Label(item.cloudStore.isEmpty ? "GeForce NOW" : "GeForce NOW · \(GFNGame.storeName(item.cloudStore))",
                          systemImage: "cloud.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .glassEffect(.regular, in: .capsule)
                    if let last = item.lastLaunched {
                        Text("Played \(last, format: .relative(presentation: .named))")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                }
                if let logo {
                    logoImage(logo)
                        .frame(maxWidth: 360, maxHeight: compact ? 56 : 92, alignment: .leading)
                        .accessibilityLabel(item.name)
                } else {
                    Text(item.name)
                        .font(.system(size: compact ? 30 : 44, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                if let route {
                    Label(routeText(route, item: item), systemImage: route == .ownLink || route == .pattern ? "bolt.fill" : "arrow.up.forward.app")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        Button(action: onPlay) {
                            HStack(spacing: 8) {
                                ButtonGlyph("A")
                                Text("Play")
                            }
                            .font(.system(size: 17, weight: .bold, design: .rounded))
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
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            } else {
                Image(systemName: "cloud.fill")
                    .font(.system(size: 36, weight: .semibold))
                Text("No cloud games yet")
                    .font(.system(size: compact ? 28 : 40, weight: .heavy, design: .rounded))
                Text("Add GeForce NOW games and play them in CloudGear at its full quality. Each game gets box art, a banner and a logo from SteamGridDB.")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.75))
                    .frame(maxWidth: 560, alignment: .leading)
                Button(action: onAdd) {
                    HStack(spacing: 8) {
                        ButtonGlyph("Y")
                        Text("Add games")
                    }
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onProminent)
                    .padding(.horizontal, 6)
                }
                .prominentGlassButton()
                .controlSize(.large)
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }

    private func routeText(_ route: CloudGear.Route, item: LauncherItem) -> String {
        switch route {
        case .ownLink: return "Opens with its own link"
        case .pattern: return "Starts straight away in CloudGear"
        case .needsGameInfo:
            let missing = CloudGear.missingInfo(for: item) ?? "its GeForce NOW link"
            return "Opens CloudGear; add \(missing) (X) to start it straight away"
        case .app: return "Opens CloudGear; pick it from Quick Launch"
        }
    }

    /// Same treatment as the Games tab: grayscale in Dark, an ink silhouette in Light.
    @ViewBuilder
    private func logoImage(_ image: UIImage) -> some View {
        if colorScheme == .dark {
            Image(uiImage: image).resizable().scaledToFit().saturation(0)
        } else {
            Image(uiImage: image).renderingMode(.template).resizable().scaledToFit().foregroundStyle(Theme.text)
        }
    }
}

private struct CloudHints: View {
    let controllerConnected: Bool
    let hasGames: Bool

    var body: some View {
        HStack(spacing: 18) {
            if controllerConnected {
                if hasGames {
                    Hint(glyph: "A", text: "Play")
                    Hint(glyph: "X", text: "Manage")
                }
                Hint(glyph: "Y", text: "Add")
                Hint(glyph: "L2 R2", text: "Tabs")
                Hint(glyph: "≡", text: "Guide")
            } else {
                Text(hasGames ? "Tap to select · tap again to play · hold to manage" : "Tap + to add games")
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.8))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
    }
}
