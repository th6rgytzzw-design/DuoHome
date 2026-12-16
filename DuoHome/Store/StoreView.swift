import Combine
import SwiftUI

/// The Store tab (Phase 13): pills along the top (App Store · Steam on GeForce NOW, then Search
/// and Wishlist), and the chosen store's rows under them, with the highlighted game filling the
/// top.
///
/// Controller: d-pad moves, A opens a game's page (or a row's Show all), Y adds to or removes
/// from the Wishlist, X refreshes, L1/R1 switch stores, R3 searches, ↑ from the first row
/// reaches the pills.
struct StoreView: View {
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.displayKind) private var display
    @ObservedObject private var model = StoreModel.shared

    @AppStorage("store.kind") private var kindRaw = StoreKind.appStore.rawValue
    @State private var pillFocus: Pill?
    /// The focused row in each store, by ID, so focus stays put when rows come and go.
    @State private var focusedRow: [StoreKind: String] = [:]
    @State private var columns: [String: Int] = [:]
    @State private var scrolledRowID: String?

    enum Pill: Hashable {
        case store(StoreKind)
        case search, wishlist
    }

    private var kind: StoreKind { StoreKind(rawValue: kindRaw) ?? .appStore }
    private var controllerConnected: Bool { controller.controllerName != nil }
    private var pills: [Pill] { StoreKind.allCases.map { Pill.store($0) } + [.search, .wishlist] }

    var body: some View {
        let rows = displayRows
        let rowIndex = currentRowIndex(in: rows)
        VStack(alignment: .leading, spacing: 10) {
            pillRow
            browse(rows: rows, rowIndex: rowIndex)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0, rows: rows) }
        .task(id: kindRaw) {
            await model.load(kind)
            let rows = displayRows
            model.prepare(rowsAround: currentRowIndex(in: rows), in: rows)
        }
        .onChange(of: focusedRow[kind]) { _, _ in
            let rows = displayRows
            model.prepare(rowsAround: currentRowIndex(in: rows), in: rows)
        }
        .onAppear { updateBackdrop() }
        .onChange(of: focusedGameKey) { _, _ in updateBackdrop() }
    }

    // MARK: Rows

    /// The store's rows, minus ones the controller filter left empty once their checks are done.
    /// The focused row always stays, so focus never jumps.
    private var displayRows: [StoreRow] {
        let focused = focusedRow[kind]
        return model.rows(for: kind).filter { row in
            row.id == focused || model.rowNeedsWork(row) || !model.visibleGames(in: row).isEmpty
        }
    }

    private func currentRowIndex(in rows: [StoreRow]) -> Int {
        guard let id = focusedRow[kind], let index = rows.firstIndex(where: { $0.id == id }) else { return 0 }
        return index
    }

    private func column(for row: StoreRow, visible: Int) -> Int {
        min(columns[row.id] ?? 0, visible)
    }

    private struct Focus {
        let row: StoreRow
        let games: [StoreGame]
        let column: Int
        var game: StoreGame? { games.indices.contains(column) && column < StoreRow.visibleLimit ? games[column] : nil }
        var onShowAll: Bool { column >= min(games.count, StoreRow.visibleLimit) }
    }

    private func focus(in rows: [StoreRow]) -> Focus? {
        guard !rows.isEmpty else { return nil }
        let row = rows[currentRowIndex(in: rows)]
        let games = model.visibleGames(in: row)
        return Focus(row: row, games: games, column: column(for: row, visible: min(games.count, StoreRow.visibleLimit)))
    }

    /// Changes when the backdrop should.
    private var focusedGameKey: String {
        guard let focus = focus(in: displayRows) else { return "none" }
        guard let game = focus.game else { return "showall-\(focus.row.id)" }
        return "\(game.id)-\(game.heroURL?.absoluteString ?? "")"
    }

    private func updateBackdrop() {
        guard let game = focus(in: displayRows)?.game else {
            if nav.backdrop.id.hasPrefix("store-") == false { nav.backdrop = .empty }
            return
        }
        nav.backdrop = Backdrop(id: "store-\(game.id)", image: nil, url: game.heroURL ?? game.headerURL)
    }

    /// How many Wishlist games fit beside the hero (set from its height).
    @State private var wishlistRows = 3

    /// The Wishlist, price drops first, beside the hero.
    private var wishlistPanel: some View {
        let entries = model.wishlist.sorted {
            ($0.droppedAt ?? .distantPast, $0.addedAt) > ($1.droppedAt ?? .distantPast, $1.addedAt)
        }
        let hasDrops = entries.contains { $0.dropFrom != nil }
        return SidePanel(title: hasDrops ? "Price Drops" : "Wishlist") {
            if entries.isEmpty {
                Text("Press Y on a game to add it to your Wishlist. Its price drops show here.")
                    .font(.themed(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.72))
                    .padding(.horizontal, 4)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: 10) {
                    ForEach(entries.prefix(wishlistRows)) { entry in
                        PanelRow(title: entry.game.name, subtitle: entry.game.kind == .steam ? "Steam" : "App Store") {
                            AsyncImage(url: entry.game.iconURL ?? entry.game.posterURL ?? entry.game.headerURL) { phase in
                                if let image = phase.image { image.resizable().scaledToFill() } else { Theme.tileDeep }
                            }
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous))
                        } trailing: {
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(entry.game.formattedPrice ?? "")
                                    .font(.themed(size: 14, weight: .bold))
                                    .foregroundStyle(entry.dropFrom != nil ? Color.green : Theme.text)
                                if let from = entry.dropFrom {
                                    Text(StoreFormat.money(from, currency: entry.game.currency))
                                        .font(.themed(size: 11, weight: .medium))
                                        .strikethrough()
                                        .foregroundStyle(Theme.text.opacity(0.55))
                                }
                            }
                        }
                        .onTapGesture { nav.openStoreGame(entry.game) }
                    }
                }
                Spacer(minLength: 0)
                Button { openWishlist() } label: {
                    HStack {
                        Text("Wishlist · \(entries.count) game\(entries.count == 1 ? "" : "s")")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.themed(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func browse(rows: [StoreRow], rowIndex: Int) -> some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            // The outer display (Phase 17a): the short hero, and no Wishlist panel beside it.
            let outer = display == .outer
            let compact = (!portrait && size.height < 460) || outer
            // A little shorter than Watch's, so the bigger store art still leaves room for rows.
            let heroHeight = size.height * (portrait ? 0.32 : 0.4)
            let metrics = StoreRowMetrics(size: size, portrait: portrait, kind: kind)
            let listHeight = max(size.height - heroHeight, metrics.rowHeight)
            let state = model.state(for: kind)

            if rows.isEmpty {
                StoreStatusCard(kind: kind, state: state, onRetry: { reload() })
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                let current = focus(in: rows)
                VStack(alignment: .leading, spacing: 0) {
                    // Phase 15: the hero is a card, with the Wishlist and price drops beside it.
                    HStack(alignment: .top, spacing: 16) {
                        HeroCard {
                            if let game = current?.game {
                                TileArt(url: game.heroURL ?? game.headerURL ?? game.posterURL ?? game.iconURL, symbol: "bag")
                                    .id(game.id)
                            } else {
                                LinearGradient(colors: [Theme.raised, Theme.tileDeep], startPoint: .topTrailing, endPoint: .bottomLeading)
                            }
                        } content: {
                            Group {
                                if let current, current.onShowAll {
                                    StoreShowAllHero(row: current.row, compact: compact,
                                                     onOpen: { openGrid(current.row) })
                                } else {
                                    StoreHero(game: current?.game, compact: compact,
                                              wishlisted: current?.game.map { model.isWishlisted($0.id) } ?? false,
                                              owned: current?.game.map { model.owns($0) } ?? false,
                                              onOpen: { if let game = current?.game { nav.openStoreGame(game) } },
                                              onWishlist: { if let game = current?.game { toggleWishlist(game) } })
                                }
                            }
                            .padding(.horizontal, outer ? 20 : 28)
                            .padding(.bottom, outer ? 16 : 22)
                            .padding(.top, outer ? 14 : 18)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if !portrait && !outer {
                            wishlistPanel
                                .frame(width: min(300, max(240, size.width * 0.24)))
                                .task(id: heroHeight) { wishlistRows = SidePanel<EmptyView>.rows(forHeight: heroHeight - 10, rowHeight: 66) }
                        }
                    }
                    .frame(height: heroHeight - 10)
                    .padding(.horizontal, outer ? 18 : 28)
                    .padding(.bottom, 10)

                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                let games = model.visibleGames(in: row)
                                StoreRowView(
                                    row: row,
                                    games: games,
                                    status: status(for: row, shown: games.count),
                                    loading: model.isLoading(row) || !row.loaded,
                                    focusedIndex: (index == rowIndex && pillFocus == nil)
                                        ? column(for: row, visible: min(games.count, StoreRow.visibleLimit)) : nil,
                                    rememberedIndex: column(for: row, visible: min(games.count, StoreRow.visibleLimit)),
                                    metrics: metrics,
                                    wishlist: Set(model.wishlist.map(\.id)),
                                    onTap: { tap(rowIndex: index, column: $0, rows: rows) }
                                )
                                .frame(height: metrics.rowHeight, alignment: .top)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.bottom, max(listHeight - metrics.rowHeight, 0))
                    }
                    .frame(height: listHeight)
                    .scrollPosition(id: $scrolledRowID, anchor: .top)
                    .scrollTargetBehavior(.viewAligned)
                    .onScrollPhaseChange { oldPhase, newPhase in
                        guard newPhase == .idle, oldPhase == .interacting || oldPhase == .decelerating,
                              let id = scrolledRowID, id != focusedRow[kind] else { return }
                        focusedRow[kind] = id
                    }
                    .onChange(of: focusedRow[kind]) { _, id in
                        guard let id, id != scrolledRowID else { return }
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { scrolledRowID = id }
                    }
                    .onChange(of: kindRaw) { _, _ in
                        scrolledRowID = focusedRow[kind] ?? rows.first?.id
                    }
                }
            }
        }
    }

    /// "Checking 34 games for controller support…" next to a row's name.
    private func status(for row: StoreRow, shown: Int) -> String? {
        if model.isLoading(row) { return "Loading…" }
        let checking = model.checkingCount(in: row)
        if checking > 0 { return "checking \(checking) for controller support" }
        if shown == 0 && !row.gameIDs.isEmpty {
            return model.uncheckedCount(in: row) > 0
                ? "no controller games found yet · Show all checks the rest"
                : "none with controller support · Show all for everything"
        }
        return nil
    }

    // MARK: Pills

    /// The pills always sit in a sideways scroller as wide as the screen: with room to spare the
    /// second group sits at the right; without it, the row scrolls, and no label ever shrinks.
    /// Room above and below keeps the focus ring and zoom from being clipped (Phase 15).
    private var pillRow: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    pillContent(spread: true)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 8)
                        .frame(minWidth: geo.size.width, alignment: .leading)
                }
                .scrollClipDisabled()
                .onChange(of: pillFocus) { _, pill in
                    guard let pill else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(pill, anchor: .center) }
                }
            }
        }
        .frame(height: 58)
    }

    private func pillContent(spread: Bool) -> some View {
        HStack(spacing: 8) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if controllerConnected { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                    ForEach(StoreKind.allCases) { store in storePill(store) }
                    if controllerConnected { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                }
            }
            if spread { Spacer(minLength: 16) } else { Color.clear.frame(width: 10, height: 1) }
            statusCapsule
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    actionButton(.search)
                    actionButton(.wishlist)
                }
            }
        }
    }

    private func storePill(_ store: StoreKind) -> some View {
        let active = store == kind
        let focused = pillFocus == .store(store) && controllerConnected
        return Button { select(store) } label: {
            Label(store.title, systemImage: store.symbol)
                .font(.themed(size: 15, weight: active ? .bold : .semibold, design: .rounded))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .pill(active: active)
        }
        .buttonStyle(.plain)
        .overlay {
            Capsule().strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0).padding(-4)
        }
        .scaleEffect(focused ? Theme.zoom(1.06) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .id(Pill.store(store))
    }

    private func actionButton(_ pill: Pill) -> some View {
        let focused = pillFocus == pill && controllerConnected
        let count = model.wishlist.count
        return Button { activate(pill) } label: {
            HStack(spacing: 7) {
                Image(systemName: pill == .search ? "magnifyingglass" : "heart")
                Text(pill == .search ? "Search" : (count > 0 ? "Wishlist · \(count)" : "Wishlist"))
                if pill == .search && controllerConnected { ButtonGlyph("R3") }
            }
            .font(.themed(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(.glass)
        .overlay { Capsule().strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0) }
        .scaleEffect(focused ? Theme.zoom(1.08) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .id(pill)
    }

    @ViewBuilder
    private var statusCapsule: some View {
        if case .loading(let message) = model.state(for: kind) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(Theme.text)
                Text(message).lineLimit(1)
            }
            .font(.themed(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(Theme.glass, in: .capsule)
        } else if kind == .appStore && model.pendingChecks > 0 && model.controllerOnly {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small).tint(Theme.text)
                Text("Checking \(model.pendingChecks) for controllers").lineLimit(1)
            }
            .font(.themed(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.85))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(Theme.glass, in: .capsule)
        }
    }

    // MARK: Actions

    private func select(_ store: StoreKind) {
        pillFocus = nil
        guard store != kind else { return }
        Haptics.tab()
        withAnimation(.easeInOut(duration: 0.2)) { kindRaw = store.rawValue }
    }

    private func switchStore(by delta: Int) {
        let all = StoreKind.allCases
        let index = all.firstIndex(of: kind) ?? 0
        let next = all[(index + delta + all.count) % all.count]
        Haptics.tab()
        withAnimation(.easeInOut(duration: 0.2)) { kindRaw = next.rawValue }
        if case .store = pillFocus { pillFocus = .store(next) }
    }

    private func activate(_ pill: Pill) {
        switch pill {
        case .store(let store):
            select(store)
        case .search:
            pillFocus = nil
            openSearch()
        case .wishlist:
            pillFocus = nil
            openWishlist()
        }
    }

    private func openSearch() {
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) { nav.showStoreSearch = true }
    }

    private func openWishlist() {
        Haptics.select()
        let ids = model.wishlist
            .sorted { ($0.droppedAt ?? .distantPast, $0.addedAt) > ($1.droppedAt ?? .distantPast, $1.addedAt) }
            .map(\.id)
        withAnimation(.easeInOut(duration: 0.2)) {
            nav.storeGrid = StoreGridRequest(source: .wishlist, title: "Wishlist", kind: nil, gameIDs: ids,
                                             orderName: "Price drops first")
        }
    }

    private func openGrid(_ row: StoreRow) {
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) {
            nav.storeGrid = StoreGridRequest(source: .row(row.id), title: row.title, kind: row.kind,
                                             gameIDs: row.gameIDs, roomID: row.roomID, orderName: row.orderName)
        }
    }

    private func toggleWishlist(_ game: StoreGame) {
        let added = model.toggleWishlist(game)
        Haptics.select()
        nav.showToast(added ? "Added \(game.name) to your Wishlist." : "Removed \(game.name) from your Wishlist.")
    }

    private func reload() {
        Task { await model.load(kind, force: true) }
    }

    private func tap(rowIndex index: Int, column: Int, rows: [StoreRow]) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        let games = model.visibleGames(in: row)
        let visible = min(games.count, StoreRow.visibleLimit)
        if index == currentRowIndex(in: rows) && self.column(for: row, visible: visible) == column {
            if column >= visible { openGrid(row) } else if games.indices.contains(column) { nav.openStoreGame(games[column]) }
        } else {
            focusedRow[kind] = row.id
            columns[row.id] = column
            Haptics.tick()
        }
    }

    // MARK: Controller

    private func handle(_ button: PadButton, rows: [StoreRow]) {
        switch button {
        case .l1: switchStore(by: -1); return
        case .r1: switchStore(by: 1); return
        case .r3: openSearch(); return
        default: break
        }
        if let pill = pillFocus {
            handlePills(button, focus: pill)
            return
        }
        guard !rows.isEmpty else {
            switch button {
            case .a, .x: reload()
            case .up: pillFocus = .store(kind); Haptics.tick()
            default: break
            }
            return
        }
        let index = currentRowIndex(in: rows)
        let row = rows[index]
        let games = model.visibleGames(in: row)
        let visible = min(games.count, StoreRow.visibleLimit)
        let col = column(for: row, visible: visible)
        switch button {
        case .up:
            if index == 0 {
                pillFocus = .store(kind)
                Haptics.tick()
            } else {
                focusedRow[kind] = rows[index - 1].id
                Haptics.tick()
            }
        case .down:
            if index + 1 < rows.count {
                focusedRow[kind] = rows[index + 1].id
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            let next = min(max(col + (button == .left ? -1 : 1), 0), visible)
            if next != col { columns[row.id] = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if col >= visible { openGrid(row) } else if games.indices.contains(col) { nav.openStoreGame(games[col]) }
        case .y:
            if col < visible, games.indices.contains(col) { toggleWishlist(games[col]) } else { Haptics.bump() }
        case .x:
            reload()
            nav.showToast("Refreshing \(kind.title)…")
        default:
            break
        }
    }

    private func handlePills(_ button: PadButton, focus: Pill) {
        let list = pills
        let index = list.firstIndex(of: focus) ?? 0
        switch button {
        case .left, .right:
            let next = index + (button == .left ? -1 : 1)
            if list.indices.contains(next) { pillFocus = list[next]; Haptics.tick() } else { Haptics.bump() }
        case .a:
            activate(focus)
        case .down, .b:
            pillFocus = nil
            Haptics.tick()
        case .up:
            Haptics.bump()
        case .x:
            reload()
            nav.showToast("Refreshing \(kind.title)…")
        default:
            break
        }
    }
}

// MARK: - Metrics

/// Sizes for a store's rows: square icons for the App Store, portrait art for Steam.
struct StoreRowMetrics {
    let cardWidth: CGFloat
    let artAspect: CGFloat
    let cardPadding: CGFloat
    let captionHeight: CGFloat = 44
    let titleHeight: CGFloat = 24
    let titleGap: CGFloat = 4
    let rowGap: CGFloat = 8

    // About 45% bigger than the first version (Dec 12, 2026): Steam's art a little bigger than
    // Watch's posters, App Store icons a quarter of the screen's height.
    init(size: CGSize, portrait: Bool, kind: StoreKind) {
        if kind == .appStore {
            artAspect = 1
            cardWidth = portrait ? size.width * 0.31 : min(size.width * 0.145, size.height * 0.25)
        } else {
            artAspect = 1.5
            cardWidth = portrait ? size.width * 0.33 : min(size.width * 0.135, size.height * 0.22)
        }
        cardPadding = max(10, cardWidth * artAspect * 0.05)
    }

    var cardHeight: CGFloat { cardWidth * artAspect + captionHeight }
    var rowHeight: CGFloat { titleHeight + titleGap + cardPadding * 2 + cardHeight + rowGap }
}

// MARK: - Row

private struct StoreRowView: View {
    let row: StoreRow
    let games: [StoreGame]
    let status: String?
    let loading: Bool
    let focusedIndex: Int?
    let rememberedIndex: Int
    let metrics: StoreRowMetrics
    let wishlist: Set<String>
    let onTap: (Int) -> Void

    private var shown: [StoreGame] { Array(games.prefix(StoreRow.visibleLimit)) }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.titleGap) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(row.title)
                    .font(.themed(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(focusedIndex != nil ? Theme.text : Theme.text.opacity(0.75))
                if let status {
                    Text(status)
                        .font(.themed(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.55))
                }
            }
            .lineLimit(1)
            .frame(height: metrics.titleHeight, alignment: .bottomLeading)
            .padding(.horizontal, 28)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, game in
                            StoreGameCard(game: game, width: metrics.cardWidth, aspect: metrics.artAspect,
                                          focused: index == focusedIndex, wishlisted: wishlist.contains(game.id))
                                .zIndex(index == focusedIndex ? 1 : 0)
                                .id(game.id)
                                .onTapGesture { onTap(index) }
                        }
                        if loading && shown.isEmpty {
                            StorePlaceholderCard(text: "Loading…", width: metrics.cardWidth,
                                                 height: metrics.cardWidth * metrics.artAspect)
                        }
                        StoreShowAllCard(count: row.gameIDs.count, width: metrics.cardWidth,
                                         height: metrics.cardWidth * metrics.artAspect,
                                         focused: focusedIndex == shown.count)
                            .zIndex(focusedIndex == shown.count ? 1 : 0)
                            .id(Self.showAllID)
                            .onTapGesture { onTap(shown.count) }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, metrics.cardPadding)
                }
                .frame(height: metrics.cardHeight + metrics.cardPadding * 2)
                .scrollClipDisabled()
                .onAppear {
                    if rememberedIndex > 0 { scroll(proxy, to: rememberedIndex, animated: false) }
                }
                .onChange(of: rememberedIndex) { _, newValue in scroll(proxy, to: newValue, animated: true) }
            }
        }
    }

    private static let showAllID = "store-show-all"

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool) {
        let id: String
        if index >= shown.count {
            id = Self.showAllID
        } else {
            id = shown[index].id
        }
        let anchor = UnitPoint(x: 0.05, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) { proxy.scrollTo(id, anchor: anchor) }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }
}

// MARK: - Cards

/// A game's card: its App Store icon or Steam art, with the name and price underneath.
struct StoreGameCard: View {
    let game: StoreGame
    let width: CGFloat
    /// Art height / width: 1 for App Store icons, 1.5 for Steam's portrait art.
    let aspect: CGFloat
    let focused: Bool
    var wishlisted = false

    private var corner: CGFloat { game.kind == .appStore && aspect < 1.1 ? width * 0.22 : Theme.radius(18) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            art
                .frame(width: width, height: width * aspect)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .overlay(alignment: .bottomLeading) { marks.padding(6) }
                .overlay(alignment: .topTrailing) {
                    if game.discountPercent > 0 {
                        Text("-\(game.discountPercent)%")
                            .font(.themed(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.inverseText)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.text))
                            .padding(6)
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
                }
                .overlay {
                    // Phase 15: the console focus halo.
                    RoundedRectangle(cornerRadius: corner + 4, style: .continuous)
                        .strokeBorder(Theme.focus.opacity(focused ? 0.18 : 0), lineWidth: 4)
                        .padding(-4)
                }
                .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.22), radius: focused ? 16 : 6, y: 6)
                .scaleEffect(focused ? Theme.zoom(1.05) : 1)
                .animation(.spring(response: 0.26, dampingFraction: 0.78), value: focused)
            Text(game.name)
                .font(.themed(size: width > 150 ? 15 : 13, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(game.cardCaption)
                .font(.themed(size: width > 150 ? 13 : 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.text)
        .frame(width: width, alignment: .leading)
        .zIndex(focused ? 1 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var art: some View {
        ZStack {
            Theme.tile
            if let url = game.cardArtURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        if game.kind == .appStore && aspect > 1.1 {
                            // An icon in a portrait card: on a blurred copy of itself.
                            ZStack {
                                Color.clear.overlay {
                                    image.resizable().scaledToFill().blur(radius: 16).opacity(0.55)
                                }
                                image.resizable().scaledToFit()
                                    .frame(width: width * 0.66, height: width * 0.66)
                                    .clipShape(RoundedRectangle(cornerRadius: width * 0.15, style: .continuous))
                            }
                        } else {
                            Color.clear.overlay { image.resizable().scaledToFill() }
                        }
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        Text(game.name)
            .font(.themed(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.8))
            .multilineTextAlignment(.center)
            .padding(8)
    }

    /// Small marks on the art: controller, iPhone Duo, on your Wishlist.
    @ViewBuilder
    private var marks: some View {
        let controller = game.controller.supported
        let duo = game.madeForDuo
        if controller || duo || wishlisted {
            HStack(spacing: 5) {
                if controller { Image(systemName: "gamecontroller.fill") }
                if duo { Image(systemName: "iphone") }
                if wishlisted { Image(systemName: "heart.fill") }
            }
            .font(.themed(size: width > 150 ? 12 : 10, weight: .bold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .glassEffect(Theme.glass, in: .capsule)
        }
    }
}

private struct StoreShowAllCard: View {
    let count: Int
    let width: CGFloat
    let height: CGFloat
    let focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.themed(size: min(width * 0.22, 28), weight: .semibold))
            Text("Show all")
                .font(.themed(size: 14, weight: .bold, design: .rounded))
            Text(count == 1 ? "1 game" : "\(count) games")
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
        }
        .foregroundStyle(Theme.text)
        .frame(width: width, height: height)
        .glassEffect(Theme.glass.interactive(), in: .rect(cornerRadius: Theme.radius(12)))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
        }
        .scaleEffect(focused ? Theme.zoom(1.06) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
    }
}

private struct StorePlaceholderCard: View {
    let text: String
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        VStack(spacing: 8) {
            ProgressView().tint(Theme.text)
            Text(text)
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
        }
        .frame(width: width, height: height)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(12)))
    }
}

// MARK: - Hero

/// The highlighted game: name, price, rating, marks, a line about it, and its buttons.
private struct StoreHero: View {
    let game: StoreGame?
    let compact: Bool
    let wishlisted: Bool
    let owned: Bool
    let onOpen: () -> Void
    let onWishlist: () -> Void

    var body: some View {
        if let game {
            // The longest version that fits the card.
            ViewThatFits(in: .vertical) {
                block(game, level: 0)
                block(game, level: 1)
                block(game, level: 2)
            }
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .animation(.easeInOut(duration: 0.2), value: game.id)
        }
    }

    private func block(_ game: StoreGame, level: Int) -> some View {
        VStack(alignment: .leading, spacing: level == 0 && !compact ? 9 : 6) {
            if level < 2 {
                ConsoleChip(text: game.kind == .steam ? "Steam on GeForce NOW" : "App Store",
                            symbol: game.kind == .steam ? "cloud.fill" : "bag.fill", caps: true)
            }
            Text(game.name.uppercased())
                .font(.themed(size: level == 0 && !compact ? 40 : (level < 2 ? 32 : 28), weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            StorePriceLine(game: game, size: 15)
            if level == 0, !game.genres.isEmpty || !game.developer.isEmpty {
                Text(([game.developer].filter { !$0.isEmpty } + game.genres.filter { $0 != "Games" }.prefix(3)).joined(separator: " · "))
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .lineLimit(1)
            }
            if level < 2 {
                StoreBadges(game: game, wishlisted: wishlisted, owned: owned)
            }
            if level == 0, let summary = game.summary, !summary.isEmpty, !compact {
                Text(summary)
                    .font(.themed(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .lineLimit(2)
                    .frame(maxWidth: 560, alignment: .leading)
            }
            HStack(spacing: 12) {
                Button(action: onOpen) {
                    HStack(spacing: 9) {
                        Image(systemName: "info.circle")
                        Text("Details")
                    }
                    .font(.themed(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onProminent)
                    .padding(.horizontal, 22)
                    .frame(height: 46)
                    .background(Capsule().fill(Theme.prominent))
                    .overlay(Capsule().strokeBorder(Theme.focus.opacity(0.22), lineWidth: 4).padding(-5))
                }
                .buttonStyle(.plain)
                Button(action: onWishlist) {
                    HStack(spacing: 8) {
                        Image(systemName: wishlisted ? "heart.fill" : "heart")
                        Text(wishlisted ? "On Wishlist" : "Wishlist")
                    }
                    .font(.themed(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                    .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .fixedSize()
            .padding(.top, 6)
        }
    }
}

private struct StoreShowAllHero: View {
    let row: StoreRow
    let compact: Bool
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Spacer(minLength: 0)
            Text(row.title)
                .font(.themed(size: compact ? 28 : 38, weight: .heavy, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text("All \(row.gameIDs.count) games in a grid you can sort and filter.")
                .font(.themed(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
            Button(action: onOpen) {
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.3x3")
                    Text("Show all")
                    ButtonGlyph("A")
                }
                .font(.themed(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.onProminent)
            }
            .prominentGlassButton()
            .padding(.top, 2)
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Free · ★ 4.8 · 1.1M ratings", or a sale price next to the old one.
struct StorePriceLine: View {
    let game: StoreGame
    var size: CGFloat = 15
    var dropFrom: Double? = nil

    var body: some View {
        HStack(spacing: 8) {
            if let price = game.priceLabel {
                Text(price)
                    .font(.themed(size: size, weight: .bold, design: .rounded))
            }
            if let old = game.formattedOriginalPrice ?? dropFrom.map({ StoreFormat.money($0, currency: game.currency) }),
               game.onSale || dropFrom != nil {
                Text(old)
                    .font(.themed(size: size - 1, weight: .medium, design: .rounded))
                    .strikethrough()
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            if game.discountPercent > 0 {
                Text("-\(game.discountPercent)%")
                    .font(.themed(size: size - 2, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.inverseText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Theme.text))
            }
            if let rating = game.ratingLabel {
                Text(rating)
                    .font(.themed(size: size - 1, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.85))
            }
        }
        .lineLimit(1)
    }
}

/// Controller, iPhone Duo, Arcade, library and Wishlist marks, as small glass capsules.
struct StoreBadges: View {
    let game: StoreGame
    var wishlisted = false
    var owned = false

    private var items: [(String, String)] {
        var list: [(String, String)] = []
        switch (game.kind, game.controller) {
        case (.appStore, .full): list.append(("gamecontroller.fill", "Controller"))
        case (.steam, .full): list.append(("gamecontroller.fill", "Full controller support"))
        case (.steam, .partial): list.append(("gamecontroller", "Partial controller support"))
        case (.appStore, .unknown): list.append(("hourglass", "Checking controller"))
        default: break
        }
        if game.madeForDuo {
            list.append(("iphone", "Made for iPhone Duo"))
        } else if game.mentionsDuo {
            list.append(("iphone", "Mentions iPhone Duo"))
        }
        if game.isArcade { list.append(("star.circle", "Apple Arcade")) }
        if owned { list.append(("checkmark.circle.fill", "In your library")) }
        if wishlisted { list.append(("heart.fill", "On your Wishlist")) }
        return list
    }

    var body: some View {
        let list = items
        if !list.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(list.indices, id: \.self) { index in
                        Label(list[index].1, systemImage: list[index].0)
                            .font(.themed(size: 12, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .glassEffect(Theme.glass, in: .capsule)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }
}

// MARK: - Status

/// Loading, or a store that couldn't be reached (the other store keeps working).
private struct StoreStatusCard: View {
    let kind: StoreKind
    let state: StoreModel.LoadState
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: kind == .appStore ? "applelogo" : "cloud")
                .font(.themed(size: 36, weight: .semibold))
            switch state {
            case .failed(let message):
                Text("Couldn't load \(kind.title)")
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                Text(message)
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .frame(maxWidth: 560, alignment: .leading)
                Text("These sources are unofficial and can change. The other store still works (L1/R1).")
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.65))
                Button(action: onRetry) {
                    HStack(spacing: 8) {
                        Text("Try again")
                        ButtonGlyph("A")
                    }
                    .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            case .loading(let message):
                Text(kind.title)
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.text)
                    Text(message)
                }
                .font(.themed(size: 15, weight: .medium, design: .rounded))
            default:
                Text(kind.title)
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                Text("Nothing to show yet.")
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                Button(action: onRetry) {
                    HStack(spacing: 8) {
                        Text("Load")
                        ButtonGlyph("A")
                    }
                    .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.vertical, 20)
    }
}
