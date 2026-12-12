import SwiftUI
import UIKit

/// The Games section (the launcher): shelves (All Games, Native, Cloud, Switch, PS2, Wii,
/// GameCube; L1/R1 move between them), the selected game's details and the row of tiles.
struct LauncherSection: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var nav: NavState
    @Environment(\.scenePhase) private var scenePhase

    @State private var shelfIndex = 0
    @State private var selectedID: UUID?
    @State private var shelfMemory: [Int: UUID] = [:]
    @State private var launchingID: UUID?
    @State private var scrollTick = 0

    private let shelves = Shelf.allShelves
    private var shelf: Shelf { shelves[shelfIndex] }
    /// Game shelves show big box art and when you last played; Native shows app icons.
    private var usesBoxArt: Bool { shelf != .native }
    private var visible: [LauncherItem] { store.items(in: shelf) }

    private var selectedIndex: Int? {
        let list = visible
        guard !list.isEmpty else { return nil }
        if let id = selectedID, let i = list.firstIndex(where: { $0.id == id }) { return i }
        return 0
    }

    private var selectedItem: LauncherItem? {
        guard let i = selectedIndex else { return nil }
        return visible[i]
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let short = !portrait && size.height < 460
            let tile = portrait
                ? size.width * 0.34
                : min(size.height * (short ? 0.30 : 0.36), size.width * 0.17)

            VStack(alignment: .leading, spacing: 0) {
                ShelfPills(
                    shelves: shelves,
                    selected: shelfIndex,
                    showShoulderHints: controller.controllerName != nil,
                    onSelect: { switchShelf(to: $0) }
                )
                Spacer(minLength: 8)
                HeroDetails(
                    item: selectedItem,
                    logo: selectedItem.flatMap { store.art(for: $0, kind: .logo) },
                    compact: short || usesBoxArt,
                    onPlay: { if let item = selectedItem { launch(item) } },
                    onManage: { if let item = selectedItem { manage(item) } }
                )
                .padding(.horizontal, 28)
                Group {
                    if usesBoxArt {
                        gamesRow(height: min(tile * 1.3, size.height * 0.5))
                    } else {
                        tileRow(tile: tile)
                    }
                }
                .padding(.top, 10)
                HintBar(controllerConnected: controller.controllerName != nil)
                    .padding(.horizontal, 28)
                    .padding(.top, 6)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0) }
        .onAppear {
            takeShelfRequest()
            nav.currentGamesShelf = shelf
            updateBackdrop()
        }
        .onChange(of: nav.gamesShelfRequest) { _, _ in takeShelfRequest() }
        .onChange(of: selectedID) { _, _ in updateBackdrop() }
        .onChange(of: shelfIndex) { _, _ in
            nav.currentGamesShelf = shelf
            updateBackdrop()
        }
        // Cloud games added before they had a store copy get one (no-op otherwise).
        .task { await CloudGear.fillMissingIDs(in: store) }
        .onChange(of: store.items) { _, _ in updateBackdrop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scrollTick += 1 }
        }
    }

    /// Home's X on a game asks for its shelf.
    private func takeShelfRequest() {
        guard let request = nav.gamesShelfRequest else { return }
        nav.gamesShelfRequest = nil
        if let index = shelves.firstIndex(of: request), index != shelfIndex {
            switchShelf(to: index)
        }
    }

    private func updateBackdrop() {
        guard let item = selectedItem else {
            nav.backdrop = .empty
            return
        }
        nav.backdrop = Backdrop(
            id: "launcher-\(item.id.uuidString)-\(item.hasArt)-\(item.hasHero)",
            image: store.backdropImage(for: item),
            url: nil
        )
    }

    // MARK: Tile row

    private func tileRow(tile: CGFloat) -> some View {
        let list = visible
        let currentID = selectedItem?.id
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: tile * 0.12) {
                    ForEach(list) { item in
                        TileView(
                            item: item,
                            art: store.tileImage(for: item),
                            size: tile,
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
                .padding(.vertical, tile * 0.1)
            }
            .scrollClipDisabled()
            .frame(height: tile * 1.2)
            .overlay(alignment: .leading) {
                if list.isEmpty { EmptyShelfView(message: emptyMessage).padding(.leading, 28) }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: shelfIndex) { _, _ in scroll(proxy, animated: false) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    /// What an empty shelf says.
    private var emptyMessage: String {
        switch shelf {
        case .cloud: return "Press Y to add GeForce NOW games"
        case .console(let console): return "Press Y to add \(console.title) games"
        default: return "Press Y or tap + to add a game or app"
        }
    }

    // MARK: Games shelf

    /// Box art cards with the console and last-played date underneath.
    private func gamesRow(height: CGFloat) -> some View {
        let list = visible
        let currentID = selectedItem?.id
        let cardHeight = max(height - 40, 120)
        let cardWidth = cardHeight * 2 / 3
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: cardWidth * 0.14) {
                    ForEach(list) { item in
                        let box = store.art(for: item, kind: .box)
                        GameBoxCard(
                            item: item,
                            art: box ?? store.art(for: item, kind: .tile),
                            artIsIcon: box == nil,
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
            .overlay(alignment: .leading) {
                if list.isEmpty { EmptyShelfView(message: emptyMessage).padding(.leading, 28) }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: shelfIndex) { _, _ in scroll(proxy, animated: false) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedItem?.id else { return }
        let anchor = UnitPoint(x: 0.04, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                proxy.scrollTo(id, anchor: anchor)
            }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .up, .l1: switchShelf(by: -1)
        case .down, .r1: switchShelf(by: 1)
        case .a: if let item = selectedItem { launch(item) }
        case .x: if let item = selectedItem { manage(item) }
        case .y: startAdding()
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
        let list = visible
        guard let i = selectedIndex, !list.isEmpty else { return }
        let next = min(max(i + delta, 0), list.count - 1)
        if next != i {
            selectedID = list[next].id
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    private func switchShelf(by delta: Int) {
        switchShelf(to: (shelfIndex + delta + shelves.count) % shelves.count)
    }

    private func switchShelf(to index: Int) {
        guard index != shelfIndex, shelves.indices.contains(index) else { return }
        if let current = selectedItem?.id { shelfMemory[shelfIndex] = current }
        let list = store.items(in: shelves[index])
        let remembered = shelfMemory[index].flatMap { id in list.contains { $0.id == id } ? id : nil }
        withAnimation(.easeInOut(duration: 0.2)) {
            shelfIndex = index
            selectedID = remembered ?? list.first?.id
        }
        Haptics.tick()
    }

    /// Y: the Add screen, aimed at this shelf (Cloud opens on GeForce NOW games, a console on
    /// its emulator games, the rest on apps).
    private func startAdding() {
        nav.openAddApps(for: shelf)
    }

    private func manage(_ item: LauncherItem) {
        Haptics.select()
        nav.editing = item
    }

    // MARK: Launching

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
                nav.showToast("Couldn't open \(item.name). Press X to check how it opens.")
            }
        }
    }
}

/// A game on a Games shelf: portrait box art (or its icon, centered), with its console and when you
/// last played it.
struct GameBoxCard: View {
    let item: LauncherItem
    let art: UIImage?
    /// The art is a square icon or tile, not box art: show it whole, centered.
    var artIsIcon = false
    let width: CGFloat
    let selected: Bool
    let launching: Bool

    private var height: CGFloat { width * 1.5 }

    private var caption: String {
        var parts: [String] = []
        if let console = item.console { parts.append(console.title) }
        if let last = item.lastLaunched {
            parts.append(last.formatted(.relative(presentation: .named)))
        } else {
            parts.append("Not played yet")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                if let art, artIsIcon {
                    // An app's icon on a blurred copy of itself, so it isn't cropped to 2:3.
                    Color.clear.overlay {
                        Image(uiImage: art).resizable().scaledToFill().blur(radius: 18).opacity(0.55)
                    }
                    Theme.tile.opacity(0.35)
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width * 0.62, height: width * 0.62)
                        .clipShape(RoundedRectangle(cornerRadius: width * 0.14, style: .continuous))
                        .shadow(color: Theme.shadow.opacity(0.3), radius: 6, y: 3)
                } else if let art {
                    Color.clear.overlay {
                        Image(uiImage: art)
                            .resizable()
                            .scaledToFill()
                    }
                } else {
                    Theme.tile
                    VStack(spacing: 8) {
                        Image(systemName: item.category.symbol)
                            .font(.themed(size: width * 0.2, weight: .regular))
                            .foregroundStyle(Theme.text.opacity(0.5))
                        Text(item.name)
                            .font(.themed(size: max(12, width * 0.1), weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                            .padding(.horizontal, 8)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                    .strokeBorder(Theme.text.opacity(0.08), lineWidth: 1)
            }
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                    .strokeBorder(Theme.focus, lineWidth: selected ? 3 : 0)
            }
            .shadow(color: Theme.shadow.opacity(selected ? 0.4 : 0.22), radius: selected ? 16 : 6, y: selected ? 6 : 3)
            .scaleEffect(launching ? Theme.zoom(1.12) : (selected ? Theme.zoom(1.05) : 1), anchor: .bottom)
            .brightness(launching ? 0.1 : 0)

            Text(caption)
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(selected ? 0.9 : 0.6))
                .lineLimit(1)
                .frame(width: width, alignment: .leading)
        }
        .opacity(selected || launching ? 1 : 0.88)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: selected)
        .animation(.easeOut(duration: 0.2), value: launching)
    }
}
