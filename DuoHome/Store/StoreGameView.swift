import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A Store game's page: big art, the price (a sale price next to the old one), rating or review
/// score, categories, marks, screenshots and description, with the store's buttons.
///
/// App Store: Get (Apple's App Store sheet, inside DuoHome; touch only), Add to Games (a Native
/// tile by bundle ID, which turns into Play once the game is installed), App Store page (in
/// DuoHome's Browser).
/// Steam: Play in CloudGear (Phase 8's one-press launch, for games you own), Add to Cloud, Buy on
/// Steam (in DuoHome's Browser). Both: Wishlist.
///
/// Controller: ←/→ move between buttons, A presses one, ↓ goes to the screenshots (←/→, A shows
/// one full screen), Y adds to or removes from the Wishlist, the right stick scrolls, B closes.
struct StoreGameView: View {
    let route: StoreGameRoute

    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject private var model = StoreModel.shared

    @State private var focus: Focus = .button(0)
    @State private var shotIndex = 0
    @State private var viewingShot: Int?
    /// Bundle IDs installed on this iPhone (nil until known).
    @State private var installed: Set<String>?
    @State private var scroller = PageScroller()
    @State private var working = false

    enum Focus: Hashable {
        case button(Int)
        case screenshots
    }

    enum Action: Hashable {
        case get, addToGames, play, openAppStore
        case playInCloudGear, addToCloud, buyOnSteam
        case wishlist
    }

    private var game: StoreGame { model.game(route.game.id) ?? route.game }
    private var controllerConnected: Bool { controller.controllerName != nil }

    /// The Games tile that opens this App Store game, if there is one.
    private var libraryTile: LauncherItem? {
        let bundle = game.bundleID
        guard game.kind == .appStore, !bundle.isEmpty else { return nil }
        return store.items.first { $0.method == .bundleID && $0.target == bundle }
    }

    private var isInstalled: Bool {
        guard let installed, !game.bundleID.isEmpty else { return false }
        return installed.contains(game.bundleID)
    }

    /// GeForce NOW's Steam copy of this game.
    private var gfnMatch: StoreModel.GFNMatch? {
        game.kind == .steam ? model.gfnSteam[game.storeID] : nil
    }

    /// The Cloud tile for this Steam game, if it's on the Cloud shelf.
    private var cloudTile: LauncherItem? {
        guard game.kind == .steam else { return nil }
        let key = GFNCatalog.fold(gfnMatch?.game.title ?? game.name)
        let cms = gfnMatch?.variant.id
        return store.items.first { item in
            item.category == .cloud && ((cms != nil && item.cloudCmsID == cms) || GFNCatalog.fold(item.name) == key)
        }
    }

    private var actions: [Action] {
        switch game.kind {
        case .appStore:
            let tile = libraryTile
            return [.get, (tile != nil && isInstalled) ? .play : .addToGames, .openAppStore, .wishlist]
        case .steam:
            return [.playInCloudGear, .addToCloud, .buyOnSteam, .wishlist]
        }
    }

    var body: some View {
        let current = game
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width

            ZStack(alignment: .topTrailing) {
                HeroBackdrop(backdrop: Backdrop(id: "storegame-\(current.id)", image: nil,
                                                url: current.heroURL ?? current.headerURL), section: .store)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            Color.clear
                                .frame(height: portrait ? size.height * 0.1 : size.height * 0.12)
                                .id("top")
                            header(current, portrait: portrait, width: size.width)
                            buttons(current)
                            if !current.screenshots.isEmpty {
                                screenshots(current, height: portrait ? 260 : min(220, size.height * 0.38))
                                    .id("shots")
                            }
                            about(current)
                            facts(current)
                        }
                        .padding(.horizontal, 32)
                        .padding(.bottom, 48)
                        .background(PageScrollerAnchor(scroller: scroller))
                    }
                    .onChange(of: focus) { _, newValue in
                        withAnimation(.easeInOut(duration: 0.25)) {
                            switch newValue {
                            case .button: proxy.scrollTo("top", anchor: .top)
                            case .screenshots: proxy.scrollTo("shots", anchor: .center)
                            }
                        }
                    }
                }

                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.themed(size: 17, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .padding(20)

                if let viewingShot, current.screenshots.indices.contains(viewingShot) {
                    screenshotViewer(current.screenshots, index: viewingShot)
                        .transition(.opacity)
                        .zIndex(2)
                }
            }
        }
        .foregroundStyle(Theme.text)
        .onReceive(nav.storeGameEvents) { handle($0) }
        .onReceive(controller.rightStick) { frame in
            if viewingShot == nil { scroller.apply(frame) }
        }
        .onChange(of: controllerConnected, initial: true) { _, on in controller.setRightStickStream(on) }
        .onDisappear { controller.setRightStickStream(false) }
        .task(id: route.game.id) {
            await model.loadDetails(route.game.id)
        }
        .task {
            guard route.game.kind == .appStore else { return }
            let list = await Task.detached(priority: .utility) { InstalledApps.list()?.map(\.bundleID) }.value
            installed = list.map { Set($0) } ?? []
        }
    }

    // MARK: Sections

    private func header(_ game: StoreGame, portrait: Bool, width: CGFloat) -> some View {
        let artWidth: CGFloat = game.kind == .appStore ? (portrait ? 120 : 150) : (portrait ? 130 : 160)
        return HStack(alignment: .bottom, spacing: 22) {
            art(game, width: artWidth)
            VStack(alignment: .leading, spacing: 8) {
                Text(game.name)
                    .font(.themed(size: portrait ? 30 : 38, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if !game.developer.isEmpty {
                    Text(game.developer)
                        .font(.themed(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                }
                StorePriceLine(game: game, size: 17, dropFrom: model.priceDrop(for: game))
                let categories = game.genres.filter { $0 != "Games" }
                if !categories.isEmpty {
                    Text(categories.prefix(4).joined(separator: " · "))
                        .font(.themed(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(1)
                }
                StoreBadges(game: game, wishlisted: model.isWishlisted(game.id), owned: model.owns(game))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private func art(_ game: StoreGame, width: CGFloat) -> some View {
        let isIcon = game.kind == .appStore
        let height = isIcon ? width : width * 1.5
        let corner = isIcon ? width * 0.22 : 14
        ZStack {
            Theme.tile
            if let url = isIcon ? game.iconURL : (game.posterURL ?? game.headerURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        Color.clear.overlay { image.resizable().scaledToFill() }
                    }
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: Theme.shadow.opacity(0.4), radius: 14, y: 6)
    }

    private func buttons(_ game: StoreGame) -> some View {
        let list = actions
        return ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach(Array(list.enumerated()), id: \.element) { index, action in
                        actionButton(action, index: index, prominent: index == 0)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func actionButton(_ action: Action, index: Int, prominent: Bool) -> some View {
        let focused = focus == .button(index) && controllerConnected && viewingShot == nil
        let label = HStack(spacing: 8) {
            Image(systemName: symbol(for: action))
            Text(title(for: action))
            if focused { ButtonGlyph("A") } else if action == .wishlist && controllerConnected { ButtonGlyph("Y") }
        }
        .font(.themed(size: 16, weight: .bold, design: .rounded))
        .lineLimit(1)

        Group {
            if prominent {
                Button { perform(action) } label: { label.foregroundStyle(Theme.onProminent) }
                    .prominentGlassButton()
            } else {
                Button { perform(action) } label: { label.foregroundStyle(Theme.text) }
                    .buttonStyle(.glass)
            }
        }
        .controlSize(.large)
        .overlay { Capsule().strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0).padding(-4) }
        .scaleEffect(focused ? Theme.zoom(1.05) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .disabled(working)
    }

    private func screenshots(_ game: StoreGame, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Screenshots")
                .font(.themed(size: 18, weight: .bold, design: .rounded))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(game.screenshots.enumerated()), id: \.offset) { index, url in
                            let focused = focus == .screenshots && index == shotIndex && controllerConnected
                            AsyncImage(url: url) { phase in
                                if let image = phase.image {
                                    image.resizable().scaledToFit()
                                } else {
                                    Theme.tile.frame(width: height * 1.6)
                                }
                            }
                            .frame(height: height)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
                            }
                            .scaleEffect(focused ? Theme.zoom(1.03) : 1)
                            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
                            .id(index)
                            .onTapGesture {
                                shotIndex = index
                                withAnimation(.easeInOut(duration: 0.2)) { viewingShot = index }
                            }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
                .onChange(of: shotIndex) { _, index in
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(index, anchor: .center) }
                }
            }
        }
    }

    @ViewBuilder
    private func about(_ game: StoreGame) -> some View {
        let text = game.details ?? game.summary
        if let text, !text.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("About")
                    .font(.themed(size: 18, weight: .bold, design: .rounded))
                Text(text)
                    .font(.themed(size: 15, weight: .regular, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.88))
                    .frame(maxWidth: 760, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if game.kind == .steam || !game.hasDetails {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.text)
                Text("Loading the description…")
                    .font(.themed(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
            }
        }
    }

    private func facts(_ game: StoreGame) -> some View {
        var rows: [(String, String)] = []
        if let date = game.releaseDate { rows.append(("Released", StoreFormat.shortDate.string(from: date))) }
        if let size = game.sizeBytes, size > 0 { rows.append(("Size", StoreFormat.bytes(size))) }
        if let age = game.ageRating, !age.isEmpty { rows.append(("Age rating", age)) }
        if let count = game.ratingCount, count > 0 { rows.append(("Ratings", StoreFormat.count(count))) }
        if let count = game.reviewCount, count > 0 { rows.append(("Steam reviews", StoreFormat.count(count))) }
        if !game.tags.isEmpty { rows.append(("Tags", game.tags.prefix(6).joined(separator: ", "))) }
        if game.kind == .steam, let match = gfnMatch {
            rows.append(("GeForce NOW", match.variant.available ? "Available (Steam copy)" : "Under maintenance"))
        }
        if game.kind == .appStore {
            rows.append(("Controller", controllerText(game)))
        }
        return VStack(alignment: .leading, spacing: 8) {
            if !rows.isEmpty {
                Text("Information")
                    .font(.themed(size: 18, weight: .bold, design: .rounded))
                ForEach(rows.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 12) {
                        Text(rows[index].0)
                            .foregroundStyle(Theme.text.opacity(0.6))
                            .frame(width: 130, alignment: .leading)
                        Text(rows[index].1)
                            .frame(maxWidth: 560, alignment: .leading)
                    }
                    .font(.themed(size: 14, weight: .medium, design: .rounded))
                }
            }
        }
    }

    private func controllerText(_ game: StoreGame) -> String {
        switch game.controller {
        case .full, .partial: return "Supported (from the App Store page)"
        case .none: return "Not listed on the App Store page"
        case .unknown: return "Checking…"
        }
    }

    private func screenshotViewer(_ shots: [URL], index: Int) -> some View {
        ZStack {
            Color.black.opacity(0.92).ignoresSafeArea()
            AsyncImage(url: shots[index]) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    ProgressView().tint(.white)
                }
            }
            .padding(24)
            VStack {
                Spacer()
                Text("\(index + 1) of \(shots.count)" + (controllerConnected ? "  ·  ←/→ more  ·  B close" : ""))
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(.bottom, 16)
            }
        }
        .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { viewingShot = nil } }
    }

    // MARK: Buttons

    private func title(for action: Action) -> String {
        switch action {
        case .get:
            if game.isArcade { return "Get · Apple Arcade" }
            if let price = game.price, price > 0, let label = game.priceLabel { return "Get · \(label)" }
            return "Get"
        case .addToGames: return libraryTile != nil ? "In Games" : "Add to Games"
        case .play: return "Play"
        case .openAppStore: return "App Store page"
        case .playInCloudGear: return "Play in CloudGear"
        case .addToCloud: return cloudTile != nil ? "In Cloud" : "Add to Cloud"
        case .buyOnSteam: return model.owns(game) ? "Steam page" : "Buy on Steam"
        case .wishlist: return model.isWishlisted(game.id) ? "On Wishlist" : "Wishlist"
        }
    }

    private func symbol(for action: Action) -> String {
        switch action {
        case .get: return "bag"
        case .addToGames: return libraryTile != nil ? "checkmark" : "plus"
        case .play: return "play.fill"
        case .openAppStore: return "safari"
        case .playInCloudGear: return "play.fill"
        case .addToCloud: return cloudTile != nil ? "checkmark" : "cloud"
        case .buyOnSteam: return "cart"
        case .wishlist: return model.isWishlisted(game.id) ? "heart.fill" : "heart"
        }
    }

    private func perform(_ action: Action) {
        let game = self.game
        switch action {
        case .get:
            Haptics.select()
            if !StoreProductSheet.shared.present(trackID: game.storeID) { openAppStorePage(game) }
        case .addToGames:
            addToGames(game)
        case .play:
            guard let tile = libraryTile else { return }
            Haptics.launch()
            Task { @MainActor in
                if await AppLauncher.launch(tile) {
                    store.markLaunched(tile.id)
                } else {
                    nav.showToast("Couldn't open \(tile.name).")
                }
            }
        case .openAppStore:
            Haptics.select()
            openAppStorePage(game)
        case .playInCloudGear:
            playInCloudGear(game)
        case .addToCloud:
            addToCloud(game)
        case .buyOnSteam:
            guard let url = game.storePageURL else { return }
            Haptics.select()
            nav.openInBrowser(url)
        case .wishlist:
            let added = model.toggleWishlist(game)
            Haptics.select()
            nav.showToast(added ? "Added \(game.name) to your Wishlist." : "Removed \(game.name) from your Wishlist.")
        }
    }

    /// The game's App Store web page, in DuoHome's Browser (links stay in DuoHome).
    private func openAppStorePage(_ game: StoreGame) {
        let country = StoreSettings.country.lowercased()
        guard let url = URL(string: "https://apps.apple.com/\(country)/app/id\(game.storeID)") ?? game.storePageURL else { return }
        nav.openInBrowser(url)
    }

    /// A Native tile by bundle ID, with the App Store icon and art from SteamGridDB.
    private func addToGames(_ game: StoreGame) {
        if let tile = libraryTile {
            Haptics.bump()
            nav.showToast(isInstalled ? "\(tile.name) is in Games." : "\(tile.name) is in Games; it plays once it's installed (Get).")
            return
        }
        guard !game.bundleID.isEmpty else {
            Haptics.bump()
            nav.showToast("The App Store didn't give this game's bundle ID yet. Try again in a moment.")
            return
        }
        working = true
        Haptics.select()
        Task { @MainActor in
            var item = LauncherItem(name: game.name, category: .game, method: .bundleID, target: game.bundleID)
            if let url = game.iconURL, let (data, _) = try? await URLSession.shared.data(from: url),
               let icon = UIImage(data: data) {
                store.setArt(icon, for: item.id)
                item.hasArt = true
            }
            store.upsert(item)
            working = false
            nav.showToast("Added \(game.name) to Games (Native).")
            await ArtFetcher.shared.fillIn(item.id, store: store)
        }
    }

    /// The Cloud tile if there is one, or a one-off tile for the game's Steam copy.
    private func cloudItem(for game: StoreGame) -> LauncherItem? {
        if let tile = cloudTile { return tile }
        guard let match = gfnMatch else { return nil }
        var item = LauncherItem(name: match.game.title, category: .cloud, method: .cloudGear, target: "")
        if let appID = match.game.appID { item.cloudGameID = appID }
        item.cloudCmsID = match.variant.id
        item.cloudStore = match.variant.store
        return item
    }

    private func playInCloudGear(_ game: StoreGame) {
        guard let item = cloudItem(for: game) else {
            Haptics.bump()
            nav.showToast("GeForce NOW's list doesn't have this game's Steam copy right now.")
            return
        }
        if StoreSettings.hasSteamAccount && !model.ownedSteam.isEmpty && !model.owns(game) {
            nav.showToast("Not in your Steam library: GeForce NOW only plays games you own.")
        }
        Haptics.launch()
        let isTile = cloudTile != nil
        Task { @MainActor in
            let opened = await CloudGear.open(item)
            if opened && isTile { store.markLaunched(item.id) }
            if !opened { nav.showToast("Couldn't open CloudGear. Check Settings › Cloud.") }
        }
    }

    private func addToCloud(_ game: StoreGame) {
        if let tile = cloudTile {
            Haptics.bump()
            nav.showToast("\(tile.name) is already in Cloud.")
            return
        }
        guard let item = cloudItem(for: game) else {
            Haptics.bump()
            nav.showToast("GeForce NOW's list doesn't have this game's Steam copy right now.")
            return
        }
        store.upsert(item)
        Haptics.select()
        nav.showToast("Added \(item.name) to Cloud.")
        let id = item.id
        Task { @MainActor in await ArtFetcher.shared.fillIn(id, store: store) }
    }

    private func close() {
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.storeGame = nil }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        let shots = game.screenshots
        if let viewing = viewingShot {
            switch button {
            case .left, .right, .l1, .r1:
                let next = viewing + (button == .left || button == .l1 ? -1 : 1)
                if shots.indices.contains(next) {
                    viewingShot = next
                    shotIndex = next
                    Haptics.tick()
                } else {
                    Haptics.bump()
                }
            case .a, .b:
                Haptics.back()
                withAnimation(.easeInOut(duration: 0.2)) { viewingShot = nil }
            default:
                break
            }
            return
        }
        let list = actions
        switch button {
        case .b:
            close()
        case .y:
            perform(.wishlist)
        case .left, .right:
            let step = button == .left ? -1 : 1
            switch focus {
            case .button(let index):
                let next = index + step
                if list.indices.contains(next) { focus = .button(next); Haptics.tick() } else { Haptics.bump() }
            case .screenshots:
                let next = shotIndex + step
                if shots.indices.contains(next) { shotIndex = next; Haptics.tick() } else { Haptics.bump() }
            }
        case .down:
            switch focus {
            case .button:
                if !shots.isEmpty {
                    focus = .screenshots
                    Haptics.tick()
                } else if !scroller.page(1) {
                    Haptics.bump()
                }
            case .screenshots:
                if !scroller.page(1) { Haptics.bump() }
            }
        case .up:
            switch focus {
            case .button:
                if scroller.isAtTop { Haptics.bump() } else { scroller.scrollToTop() }
            case .screenshots:
                focus = .button(0)
                Haptics.tick()
            }
        case .a:
            switch focus {
            case .button(let index):
                if list.indices.contains(index) { perform(list[index]) }
            case .screenshots:
                if shots.indices.contains(shotIndex) {
                    Haptics.select()
                    withAnimation(.easeInOut(duration: 0.2)) { viewingShot = shotIndex }
                }
            }
        default:
            break
        }
    }
}
