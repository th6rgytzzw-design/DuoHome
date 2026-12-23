import SwiftUI
import UIKit

/// The Games section (Phase 15): the shelves in one pill bar (All Games, Native, Cloud, Switch,
/// PS2, Wii, GameCube; L1/R1 move between them), a grid of box art, and the selected game's panel.
/// A plays, X opens the game's page (Manage is there), Y adds, R3 sorts (Recently played or
/// Most played, Phase 16c).
struct LauncherSection: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var nav: NavState
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(GamesSort.storageKey) private var sortRaw = GamesSort.recent.rawValue
    @ObservedObject private var playTime = PlayTime.shared
    @ObservedObject private var steam = SteamLibrary.shared
    @Environment(\.displayKind) private var display

    @State private var shelfIndex = 0
    @State private var selectedID: UUID?
    @State private var shelfMemory: [Int: UUID] = [:]
    @State private var launchingID: UUID?
    @State private var scrollTick = 0
    /// How many cards a grid row has (for ↑/↓).
    @State private var gridColumns = 4

    /// The fixed shelves, plus one for each other console that has games (Phase 18).
    private var shelves: [Shelf] { Shelf.gameShelves(in: store.items) }
    private var shelf: Shelf {
        let list = shelves
        return list[min(shelfIndex, list.count - 1)]
    }
    /// Game shelves show big box art and when you last played; Native shows app icons.
    private var usesBoxArt: Bool { shelf != .native }
    private var sort: GamesSort { GamesSort(rawValue: sortRaw) ?? .recent }
    private var visible: [LauncherItem] { store.items(in: shelf, sort: sort) }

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
            let layout = ConsoleLayout(size: geo.size, display: display)
            let columns = Self.columns(layout: layout, boxArt: usesBoxArt)
            let gridWidth = layout.hasSidePanel ? layout.heroWidth : geo.size.width - layout.margin * 2

            VStack(alignment: .leading, spacing: 0) {
                shelfBar
                    .padding(.horizontal, layout.margin)
                HStack(alignment: .top, spacing: layout.gap) {
                    grid(columns: columns, width: gridWidth, spacing: layout.compact ? 12 : 16)
                        .frame(width: gridWidth)
                    if layout.hasSidePanel {
                        selectedPanel
                            .frame(width: layout.panelWidth)
                            .padding(.top, 8)
                            .padding(.bottom, 4)
                    }
                }
                .padding(.horizontal, layout.margin)
                .padding(.top, layout.compact ? 8 : 12)
                .frame(maxHeight: .infinity, alignment: .top)
                // The outer display (Phase 17a): the selected game in a strip along the bottom.
                if layout.compact {
                    selectedStrip(portrait: layout.portrait)
                        .padding(.horizontal, layout.margin)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                }
                HintLine(hints: [("A", selectedItem?.category.isPlayable == false ? "Open" : "Play"), ("X", "Game Page"),
                                 ("Y", "Add"), ("L1 R1", "Shelf"), ("R3", sort == .recent ? "Most played" : "Recent"),
                                 ("≡", "Guide")],
                         touchText: "Tap to select · tap again to play · touch and hold to manage",
                         controllerConnected: controller.controllerName != nil)
                    .frame(height: layout.hintHeight)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .task(id: columns) { gridColumns = columns }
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

    /// Cards across: fewer in portrait, more on the outer display's wide grid (no side panel).
    private static func columns(layout: ConsoleLayout, boxArt: Bool) -> Int {
        if layout.compact { return layout.portrait ? (boxArt ? 3 : 4) : (boxArt ? 5 : 6) }
        return layout.portrait ? 3 : (boxArt ? 4 : 5)
    }

    // MARK: Shelves

    /// The shelves in one glass pill, with the count on the selected one.
    private var shelfBar: some View {
        HStack(spacing: 12) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        ForEach(shelves.indices, id: \.self) { i in
                            let active = i == shelfIndex
                            Button { switchShelf(to: i) } label: {
                                Text(active ? "\(shelves[i].title) · \(visible.count)" : shelves[i].title)
                                    .font(.themed(size: 14, weight: active ? .semibold : .medium))
                                    .foregroundStyle(active ? Theme.text : Theme.text.opacity(0.7))
                                    .padding(.horizontal, active ? 14 : 12)
                                    .padding(.vertical, 7)
                                    .background {
                                        if active { Capsule().fill(Theme.text.opacity(0.18)) }
                                    }
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .id(i)
                        }
                    }
                    .padding(4)
                    .glassEffect(Theme.glass, in: .capsule)
                }
                .scrollClipDisabled()
                .fixedSize(horizontal: false, vertical: true)
                .onChange(of: shelfIndex) { _, index in
                    withAnimation(.easeInOut(duration: 0.25)) { proxy.scrollTo(index, anchor: .center) }
                }
            }
            if controller.controllerName != nil {
                Text("L1 / R1")
                    .font(.themed(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .fixedSize()
            }
            Spacer(minLength: 0)
            // The sort (Phase 16c): R3, or tap.
            Button { toggleSort() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(sort.title)
                    if controller.controllerName != nil { ButtonGlyph("R3").opacity(0.7) }
                }
                .font(.themed(size: 13, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            .fixedSize()
        }
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.2), value: shelfIndex)
    }

    // MARK: Grid

    private func grid(columns: Int, width: CGFloat, spacing: CGFloat) -> some View {
        let list = visible
        let currentID = selectedItem?.id
        let cardWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let cardHeight = usesBoxArt ? cardWidth * 4 / 3 : cardWidth
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(cardWidth), spacing: spacing), count: columns),
                          alignment: .leading, spacing: spacing) {
                    ForEach(list) { item in
                        gameCard(item, width: cardWidth, height: cardHeight,
                                 selected: item.id == currentID, launching: item.id == launchingID)
                            .id(item.id)
                            .onTapGesture { tap(item) }
                            .contextMenu {
                                Button { nav.openGamePage(item.id) } label: { Label("Game Page", systemImage: "info.circle") }
                                Button { manage(item) } label: { Label("Manage", systemImage: "slider.horizontal.3") }
                                Button(role: .destructive) { store.delete(item.id) } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                    }
                }
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .overlay(alignment: .topLeading) {
                if list.isEmpty { EmptyShelfView(message: emptyMessage).padding(.top, 8) }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: shelfIndex) { _, _ in scroll(proxy, animated: false) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    /// A grid card: box art (or an app's icon on a blurred copy of itself) with the name on it.
    private func gameCard(_ item: LauncherItem, width: CGFloat, height: CGFloat, selected: Bool, launching: Bool) -> some View {
        let box = store.art(for: item, kind: .box)
        let art = usesBoxArt ? (box ?? store.art(for: item, kind: .tile)) : store.tileImage(for: item)
        let isIcon = usesBoxArt ? box == nil : true
        return ConsoleTile(title: item.name, subtitle: cardLine(item), focused: selected, launching: launching,
                           width: width, height: height) {
            if let art, isIcon {
                ZStack {
                    Color.clear.overlay {
                        Image(uiImage: art).resizable().scaledToFill().blur(radius: 18).opacity(0.55)
                    }
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFit()
                        .frame(width: width * 0.5, height: width * 0.5)
                        .clipShape(RoundedRectangle(cornerRadius: width * 0.11, style: .continuous))
                        .shadow(color: Theme.shadow.opacity(0.3), radius: 6, y: 3)
                        .offset(y: -height * 0.08)
                }
            } else {
                TileArt(image: art, symbol: item.category.symbol)
            }
        }
    }

    private func cardLine(_ item: LauncherItem) -> String {
        let kind = item.category == .cloud ? "Cloud" : (item.console?.title ?? item.category.singular)
        if sort == .mostPlayed {
            let total = playTime.total(for: item.id)
            return total > 0 ? "\(kind) · \(PlayTimeFormat.short(total))" : kind
        }
        guard let last = item.lastLaunched else { return kind }
        return "\(kind) · \(last.formatted(.relative(presentation: .named)))"
    }

    // MARK: Selected game

    @ViewBuilder
    private var selectedPanel: some View {
        if let item = selectedItem {
            VStack(alignment: .leading, spacing: 14) {
                TileArt(image: store.backdropImage(for: item) ?? store.art(for: item, kind: .box), symbol: item.category.symbol)
                    .frame(maxWidth: .infinity)
                    .frame(height: 132)
                    .background(Theme.tile)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous)
                            .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
                    }
                    .id(item.id)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.name.uppercased())
                        .font(.themed(size: 22, weight: .heavy))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(panelLine(item))
                        .font(.themed(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    panelFact("Last played", item.lastLaunched.map { $0.formatted(.relative(presentation: .named)) } ?? "Not yet")
                    panelFact("Play time", playTimeText(item))
                }
                if let minutes = steam.minutes(for: item) {
                    HStack(spacing: 8) {
                        panelFact("On Steam", PlayTimeFormat.steam(minutes: minutes))
                        panelFact("This week", weekText(item))
                    }
                }
                Spacer(minLength: 0)
                Button { launch(item) } label: {
                    Label(item.category.isPlayable ? "Play" : "Open", systemImage: "play.fill")
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.onProminent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(Theme.prominent))
                }
                .buttonStyle(.plain)
                Button { nav.openGamePage(item.id) } label: {
                    Text("Game Page")
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .frame(maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Theme.text)
            .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
        } else {
            Color.clear
        }
    }

    /// The outer display's version of the panel: art, name, one line of facts, Play and Game Page.
    @ViewBuilder
    private func selectedStrip(portrait: Bool) -> some View {
        if let item = selectedItem {
            HStack(spacing: 12) {
                TileArt(image: store.backdropImage(for: item) ?? store.art(for: item, kind: .box), symbol: item.category.symbol)
                    .frame(width: portrait ? 92 : 112, height: portrait ? 54 : 64)
                    .background(Theme.tile)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
                    .id(item.id)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name.uppercased())
                        .font(.themed(size: 17, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(stripLine(item))
                        .font(.themed(size: 12, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(portrait ? 2 : 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        stripPlayButton(item)
                        stripPageButton(item)
                    }
                    stripPlayButton(item)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12)
            .frame(height: portrait ? 80 : 86)
            .foregroundStyle(Theme.text)
            .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(20)))
        }
    }

    private func stripPlayButton(_ item: LauncherItem) -> some View {
        Button { launch(item) } label: {
            Label(item.category.isPlayable ? "Play" : "Open", systemImage: "play.fill")
                .font(.themed(size: 14, weight: .semibold))
                .foregroundStyle(Theme.onProminent)
                .padding(.horizontal, 16)
                .frame(height: 38)
                .background(Capsule().fill(Theme.prominent))
                .fixedSize()
        }
        .buttonStyle(.plain)
    }

    private func stripPageButton(_ item: LauncherItem) -> some View {
        Button { nav.openGamePage(item.id) } label: {
            Text("Game Page")
                .font(.themed(size: 14, weight: .semibold))
                .padding(.horizontal, 15)
                .frame(height: 38)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
                .fixedSize()
        }
        .buttonStyle(.plain)
    }

    /// "Wii · RewindBox · last played 2 hours ago · 31 h played · 4 h this week".
    private func stripLine(_ item: LauncherItem) -> String {
        var parts = [panelLine(item)]
        if let last = item.lastLaunched {
            parts.append("last played \(last.formatted(.relative(presentation: .named)))")
        }
        let total = playTime.total(for: item.id)
        if total > 0 { parts.append("\(PlayTimeFormat.short(total)) played") }
        let week = playTime.thisWeek(for: item.id)
        if week > 0 { parts.append("\(PlayTimeFormat.short(week)) this week") }
        return parts.joined(separator: " · ")
    }

    private func playTimeText(_ item: LauncherItem) -> String {
        let total = playTime.total(for: item.id)
        return total > 0 ? PlayTimeFormat.short(total) : "Not yet"
    }

    private func weekText(_ item: LauncherItem) -> String {
        let week = playTime.thisWeek(for: item.id)
        return week > 0 ? PlayTimeFormat.short(week) : "None"
    }

    private func panelLine(_ item: LauncherItem) -> String {
        if item.method == .cloudGear { return CloudGear.routeDescription(for: item) }
        if item.category == .cloud { return "GeForce NOW" }
        if let console = item.console { return console.title }
        return item.category.singular
    }

    private func panelFact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.themed(size: 12, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.66))
            Text(value)
                .font(.themed(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .fill(Theme.text.opacity(0.06))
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

    /// What an empty shelf says.
    private var emptyMessage: String {
        switch shelf {
        case .cloud: return "Press Y to add GeForce NOW games"
        case .console(let console): return "Press Y to add \(console.title) games"
        default: return "Press Y or tap + to add a game or app"
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedItem?.id else { return }
        let anchor = UnitPoint(x: 0.5, y: 0.3)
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
        case .up: move(by: -gridColumns)
        case .down: move(by: gridColumns)
        case .l1: switchShelf(by: -1)
        case .r1: switchShelf(by: 1)
        case .a: if let item = selectedItem { launch(item) }
        case .x: if let item = selectedItem { nav.openGamePage(item.id) }
        case .y: startAdding()
        case .r3: toggleSort()
        default: break
        }
    }

    /// Recently played ⇄ Most played. The selected game stays selected.
    private func toggleSort() {
        withAnimation(.easeInOut(duration: 0.2)) {
            sortRaw = (sort == .recent ? GamesSort.mostPlayed : .recent).rawValue
        }
        Haptics.tick()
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
        // Up and down move a row; past the first or last row they stay put.
        if abs(delta) > 1, !list.indices.contains(i + delta) {
            if delta > 0, i / max(gridColumns, 1) < (list.count - 1) / max(gridColumns, 1) {
                selectedID = list[list.count - 1].id
                Haptics.tick()
            } else {
                Haptics.bump()
            }
            return
        }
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
        let list = store.items(in: shelves[index], sort: sort)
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
                nav.showToast("Couldn't open \(item.name). Check how it opens in its Game Page (X › Manage).")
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
