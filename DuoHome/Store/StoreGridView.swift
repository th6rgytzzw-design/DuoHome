import SwiftUI

/// Show all, search results or the Wishlist: every game in a full-screen grid you can sort and
/// filter, like Watch's All Movies.
///
/// Controller: d-pad moves, A opens the game's page, Y adds to or removes from the Wishlist,
/// X changes the sort, L1/R1 change the category (genre on Steam), Menu (≡) opens the filters,
/// L2/R2 jump a few rows, B closes.
struct StoreGridView: View {
    let request: StoreGridRequest

    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var model = StoreModel.shared

    @State private var ids: [String]
    @State private var sort: StoreSort = .rowOrder
    @State private var filters: StoreFilters
    @State private var focusedID: String?
    @State private var gridColumns = 4
    @State private var filtersOpen = false
    @State private var filterFocus = 0
    @State private var loadingRoom = false
    /// Touch only: nothing looks highlighted until the first tap.
    @State private var touchFocus = false

    private static let side: CGFloat = 28
    private static let spacing: CGFloat = 16

    init(request: StoreGridRequest) {
        self.request = request
        _ids = State(initialValue: request.gameIDs)
        _filters = State(initialValue: StoreFilters.defaults(for: request.kind))
    }

    private var controllerConnected: Bool { controller.controllerName != nil }
    private var sorts: [StoreSort] { StoreSort.options(for: request.kind) }
    private var artAspect: CGFloat { request.kind == .appStore ? 1 : 1.5 }

    /// Every game in the list, before filters.
    private var base: [StoreGame] {
        var list = ids.compactMap { model.game($0) }
        if request.source == .wishlist { list = list.filter { model.isWishlisted($0.id) } }
        return list
    }

    private func visible(from base: [StoreGame]) -> [StoreGame] {
        model.sort(model.filter(base, with: filters), by: sort)
    }

    private func focusIndex(in shown: [StoreGame]) -> Int {
        guard let id = focusedID, let index = shown.firstIndex(where: { $0.id == id }) else { return 0 }
        return index
    }

    var body: some View {
        let all = base
        let shown = visible(from: all)
        let index = focusIndex(in: shown)
        let focused = shown.indices.contains(index) ? shown[index] : nil
        let categories = categoryList(all)

        GeometryReader { geo in
            let size = geo.size
            let landscape = size.width > size.height
            let contentWidth = max(size.width - Self.side * 2, 200)
            let columns = Self.columns(for: contentWidth, landscape: landscape, aspect: artAspect)

            ZStack(alignment: .topTrailing) {
                HeroBackdrop(backdrop: Backdrop(id: "storegrid-\(focused?.id ?? "none")", image: nil,
                                                url: focused?.heroURL ?? focused?.headerURL), section: .store)
                VStack(alignment: .leading, spacing: 12) {
                    topBar(count: shown.count, total: all.count)
                    if categories.count > 1 { categoryPills(categories) }
                    if let note = note(all: all) {
                        Text(note)
                            .font(.themed(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                    grid(shown, focusIndex: index, width: contentWidth, columns: columns, totalBeforeFilters: all.count)
                    hints(hasCategories: categories.count > 1)
                }
                .padding(.horizontal, Self.side)
                .padding(.vertical, 16)
                .frame(width: size.width, height: size.height, alignment: .topLeading)

                if filtersOpen {
                    filterPanel
                        .frame(width: min(420, size.width - 40))
                        .padding(.top, 70)
                        .padding(.trailing, 20)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .onChange(of: columns, initial: true) { _, newValue in gridColumns = newValue }
        }
        .foregroundStyle(Theme.text)
        .onReceive(nav.overlayEvents) { handle($0) }
        .task { await start() }
        .onChange(of: filters.controller) { _, _ in prepare() }
        .onChange(of: filters.category) { _, _ in focusedID = nil }
        .onChange(of: sort) { _, _ in focusedID = nil }
    }

    // MARK: Layout

    private static func columns(for width: CGFloat, landscape: Bool, aspect: CGFloat) -> Int {
        let target: CGFloat = aspect > 1.1 ? (landscape ? 170 : 140) : (landscape ? 160 : 128)
        let fit = Int((width - 12 + spacing) / (target + spacing))
        return max(3, fit)
    }

    private func topBar(count: Int, total: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(request.title)
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(countLabel(count: count, total: total))
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Menu {
                Picker("Sort by", selection: $sort) {
                    ForEach(sorts) { option in
                        Label(option.title(rowOrder: request.orderName), systemImage: option.symbol).tag(option)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(sort.title(rowOrder: request.orderName))
                    if controllerConnected { ButtonGlyph("X") }
                }
                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
            }
            Button { toggleFilters() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                    Text(filters.activeCount > 0 ? "Filters · \(filters.activeCount)" : "Filters")
                    if controllerConnected { ButtonGlyph("≡") }
                }
                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
            }
            .buttonStyle(.glass)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.themed(size: 17, weight: .bold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }

    private func countLabel(count: Int, total: Int) -> String {
        var text = count == 1 ? "1 game" : "\(count) games"
        if count != total { text += " of \(total)" }
        if let category = filters.category { text += " · \(category)" }
        return text
    }

    /// Why the grid may be short: controller checks still running, or a room still loading.
    private func note(all: [StoreGame]) -> String? {
        if loadingRoom { return "Loading Apple's full list…" }
        guard request.kind == .appStore || request.kind == nil, filters.controller != .any else { return nil }
        let unchecked = all.filter { $0.kind == .appStore && $0.controller == .unknown }.count
        guard unchecked > 0 else { return nil }
        return model.pendingChecks > 0
            ? "Checking \(unchecked) more for controller support; they show up here as they're checked."
            : "\(unchecked) not checked for controller support yet (Filters › Controller › Everything shows them)."
    }

    private func categoryList(_ all: [StoreGame]) -> [String] {
        guard request.kind != nil else { return [] }
        return model.categories(in: all)
    }

    private func categoryPills(_ categories: [String]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if controllerConnected { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                        categoryPill(nil)
                        ForEach(categories, id: \.self) { name in categoryPill(name) }
                        if controllerConnected { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                    }
                    .padding(.vertical, 3)
                }
            }
            .scrollClipDisabled()
            .onChange(of: filters.category) { _, newValue in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(newValue ?? "all", anchor: .center) }
            }
        }
    }

    private func categoryPill(_ name: String?) -> some View {
        let active = name == filters.category
        return Button {
            guard name != filters.category else { return }
            Haptics.tick()
            filters.category = name
        } label: {
            Text(name ?? (request.kind == .steam ? "All genres" : "All categories"))
                .font(.themed(size: 14, weight: active ? .bold : .medium, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .pill(active: active)
        }
        .buttonStyle(.plain)
        .id(name ?? "all")
    }

    private func grid(_ shown: [StoreGame], focusIndex: Int, width: CGFloat, columns: Int, totalBeforeFilters: Int) -> some View {
        let inner = width - 12
        let cardWidth = max((inner - CGFloat(columns - 1) * Self.spacing) / CGFloat(columns), 60)
        let items = Array(repeating: GridItem(.fixed(cardWidth), spacing: Self.spacing, alignment: .top), count: columns)
        let wished = Set(model.wishlist.map(\.id))

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: items, alignment: .leading, spacing: 20) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, game in
                        StoreGameCard(game: game, width: cardWidth, aspect: artAspect,
                                      focused: index == focusIndex && (controllerConnected || touchFocus) && !filtersOpen,
                                      wishlisted: wished.contains(game.id))
                            .id(game.id)
                            .onTapGesture { tap(game, at: index, focusIndex: focusIndex) }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 14)
            }
            .onChange(of: focusedID) { _, id in
                guard let id else { return }
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
        .overlay {
            if shown.isEmpty {
                VStack(spacing: 8) {
                    Text(totalBeforeFilters == 0 ? "Nothing here yet" : "No games match these filters")
                        .font(.themed(size: 18, weight: .bold, design: .rounded))
                    if totalBeforeFilters > 0 {
                        Text("Change them with Filters (≡), or pick All categories.")
                            .font(.themed(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func hints(hasCategories: Bool) -> some View {
        if controllerConnected {
            HStack(spacing: 14) {
                if filtersOpen {
                    Hint(glyph: "↑↓", text: "Filter")
                    Hint(glyph: "←→", text: "Change")
                    Hint(glyph: "B", text: "Done")
                } else {
                    Hint(glyph: "A", text: "Details")
                    Hint(glyph: "Y", text: "Wishlist")
                    Hint(glyph: "X", text: "Sort")
                    if hasCategories { Hint(glyph: "L1 R1", text: request.kind == .steam ? "Genre" : "Category") }
                    Hint(glyph: "≡", text: "Filters")
                    Hint(glyph: "B", text: "Close")
                }
            }
            .font(.themed(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(Theme.glass, in: .capsule)
        }
    }

    // MARK: Filters

    private struct FilterOption {
        let title: String
        let values: [String]
        let index: Int
        let set: (Int) -> Void
    }

    private var filterOptions: [FilterOption] {
        var list: [FilterOption] = []
        let dollars = StoreSettings.usesDollars
        switch request.kind {
        case .some(.appStore):
            let prices = PriceFilter.options(for: .appStore)
            list.append(FilterOption(title: "Price", values: prices.map { $0.title(dollars: dollars) },
                                     index: prices.firstIndex(of: filters.price) ?? 0,
                                     set: { filters.price = prices[$0] }))
            let stars: [Double] = [0, 4, 4.5]
            list.append(FilterOption(title: "Rating", values: ["Any", "4★ and up", "4.5★ and up"],
                                     index: stars.firstIndex(of: filters.minStars) ?? 0,
                                     set: { filters.minStars = stars[$0] }))
            let counts = [0, 100, 1_000, 10_000]
            list.append(FilterOption(title: "Ratings", values: ["Any number", "100 or more", "1,000 or more", "10,000 or more"],
                                     index: counts.firstIndex(of: filters.minRatings) ?? 0,
                                     set: { filters.minRatings = counts[$0] }))
            let controllers = ControllerFilter.options(for: .appStore)
            list.append(FilterOption(title: "Controller", values: controllers.map { $0.title(for: .appStore) },
                                     index: controllers.firstIndex(of: filters.controller) ?? 0,
                                     set: { filters.controller = controllers[$0] }))
            let duo = DuoFilter.allCases
            list.append(FilterOption(title: "iPhone Duo", values: duo.map(\.title),
                                     index: duo.firstIndex(of: filters.duo) ?? 0,
                                     set: { filters.duo = duo[$0] }))
        case .some(.steam):
            let prices = PriceFilter.options(for: .steam)
            list.append(FilterOption(title: "Price", values: prices.map { $0.title(dollars: dollars) },
                                     index: prices.firstIndex(of: filters.price) ?? 0,
                                     set: { filters.price = prices[$0] }))
            let reviews = [0, 70, 80, 90, 95]
            list.append(FilterOption(title: "Reviews",
                                     values: ["Any", "Mostly Positive and up (70%)", "Very Positive and up (80%)", "90% and up", "95% and up"],
                                     index: reviews.firstIndex(of: filters.minReviewPercent) ?? 0,
                                     set: { filters.minReviewPercent = reviews[$0] }))
            let controllers = ControllerFilter.options(for: .steam)
            list.append(FilterOption(title: "Controller", values: controllers.map { $0.title(for: .steam) },
                                     index: controllers.firstIndex(of: filters.controller) ?? 0,
                                     set: { filters.controller = controllers[$0] }))
            if !model.ownedSteam.isEmpty {
                let owned = OwnedFilter.allCases
                list.append(FilterOption(title: "Library", values: owned.map(\.title),
                                         index: owned.firstIndex(of: filters.owned) ?? 0,
                                         set: { filters.owned = owned[$0] }))
            }
        case .none:
            let stores: [StoreKind?] = [nil, .appStore, .steam]
            list.append(FilterOption(title: "Store", values: ["Both", "App Store", "Steam on GeForce NOW"],
                                     index: stores.firstIndex(of: filters.store) ?? 0,
                                     set: { filters.store = stores[$0] }))
            let prices: [PriceFilter] = [.any, .free, .onSale]
            list.append(FilterOption(title: "Price", values: prices.map { $0.title(dollars: dollars) },
                                     index: prices.firstIndex(of: filters.price) ?? 0,
                                     set: { filters.price = prices[$0] }))
        }
        return list
    }

    private var filterPanel: some View {
        let options = filterOptions
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Filters")
                    .font(.themed(size: 20, weight: .heavy, design: .rounded))
                Spacer()
                if filters.activeCount > 0 {
                    Button("Reset") {
                        let keepCategory = filters.category
                        filters = StoreFilters()
                        filters.category = keepCategory
                        Haptics.tick()
                    }
                    .font(.themed(size: 14, weight: .semibold, design: .rounded))
                    .buttonStyle(.glass)
                }
                Button { toggleFilters() } label: {
                    Image(systemName: "xmark").font(.themed(size: 14, weight: .bold)).frame(width: 22, height: 22)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let focused = index == filterFocus && controllerConnected
                HStack(spacing: 10) {
                    Text(option.title)
                        .font(.themed(size: 15, weight: .semibold, design: .rounded))
                    Spacer(minLength: 8)
                    Button { change(option, by: -1) } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(.plain)
                    Text(option.values[min(option.index, option.values.count - 1)])
                        .font(.themed(size: 15, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Button { change(option, by: 1) } label: { Image(systemName: "chevron.right") }
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                        .fill(Theme.text.opacity(focused ? 0.14 : 0.05))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                        .strokeBorder(Theme.focus, lineWidth: focused ? 2 : 0)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    filterFocus = index
                    change(option, by: 1)
                }
            }
            Text(filterFooter)
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
        .shadow(color: Theme.shadow.opacity(0.35), radius: 20, y: 8)
    }

    private var filterFooter: String {
        switch request.kind {
        case .some(.appStore):
            return "Controller and iPhone Duo marks fill in as DuoHome checks games (each game's App Store page, once a week). Made for iPhone Duo means Apple's Great Games on iPhone Duo list."
        case .some(.steam):
            return "Steam's prices, reviews and controller support, read once a day. Only games on GeForce NOW are listed."
        case .none:
            return "Your Wishlist's prices are checked once a day; drops show at the top."
        }
    }

    private func change(_ option: FilterOption, by delta: Int) {
        let count = option.values.count
        guard count > 1 else { return }
        option.set((option.index + delta + count) % count)
        Haptics.tick()
    }

    private func toggleFilters() {
        if filtersOpen { Haptics.back() } else { Haptics.select() }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) { filtersOpen.toggle() }
        filterFocus = 0
    }

    // MARK: Data

    private func start() async {
        prepare()
        guard let room = request.roomID else { return }
        loadingRoom = true
        if let loaded = await model.loadRoom(room) {
            let extra = ids.filter { !loaded.contains($0) }
            ids = loaded + extra
            prepare()
        }
        loadingRoom = false
    }

    private func prepare() {
        let wantsChecks = filters.controller != .any && request.kind != .steam
        model.prepare(gridIDs: ids, checks: wantsChecks)
    }

    // MARK: Actions

    private func close() {
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.storeGrid = nil }
    }

    private func tap(_ game: StoreGame, at index: Int, focusIndex: Int) {
        if index == focusIndex && (controllerConnected || touchFocus) {
            nav.openStoreGame(game)
            return
        }
        touchFocus = true
        focusedID = game.id
        Haptics.tick()
    }

    private func toggleWishlist(_ game: StoreGame) {
        let added = model.toggleWishlist(game)
        Haptics.select()
        nav.showToast(added ? "Added \(game.name) to your Wishlist." : "Removed \(game.name) from your Wishlist.")
    }

    private func cycleSort() {
        let options = sorts
        let index = options.firstIndex(of: sort) ?? 0
        sort = options[(index + 1) % options.count]
        Haptics.select()
        nav.showToast("Sorted by \(sort.title(rowOrder: request.orderName).lowercased())")
    }

    private func cycleCategory(by delta: Int) {
        let categories = categoryList(base)
        guard categories.count > 1 else {
            Haptics.bump()
            return
        }
        let all: [String?] = [nil] + categories.map { Optional($0) }
        let index = all.firstIndex(of: filters.category) ?? 0
        filters.category = all[(index + delta + all.count) % all.count]
        Haptics.tick()
    }

    private func handle(_ button: PadButton) {
        if filtersOpen {
            let options = filterOptions
            switch button {
            case .up:
                if filterFocus > 0 { filterFocus -= 1; Haptics.tick() } else { Haptics.bump() }
            case .down:
                if filterFocus + 1 < options.count { filterFocus += 1; Haptics.tick() } else { Haptics.bump() }
            case .left, .right, .a:
                if options.indices.contains(filterFocus) { change(options[filterFocus], by: button == .left ? -1 : 1) }
            case .b, .menu, .options:
                toggleFilters()
            case .x:
                cycleSort()
            default:
                break
            }
            return
        }
        let shown = visible(from: base)
        let index = focusIndex(in: shown)
        switch button {
        case .left, .right, .up, .down:
            switch GridFocus.move(index, by: button, count: shown.count, columns: gridColumns) {
            case .moved(let next):
                focusedID = shown[next].id
                Haptics.tick()
            case .edge, .leaveTop:
                Haptics.bump()
            }
        case .l2, .r2:
            guard !shown.isEmpty else { return }
            let columns = max(gridColumns, 1)
            let next = min(max(index + (button == .l2 ? -3 : 3) * columns, 0), shown.count - 1)
            if next != index { focusedID = shown[next].id; Haptics.tick() } else { Haptics.bump() }
        case .l1: cycleCategory(by: -1)
        case .r1: cycleCategory(by: 1)
        case .x: cycleSort()
        case .menu, .options: toggleFilters()
        case .a:
            if shown.indices.contains(index) { nav.openStoreGame(shown[index]) }
        case .y:
            if shown.indices.contains(index) { toggleWishlist(shown[index]) }
        case .b:
            close()
        default:
            break
        }
    }
}
