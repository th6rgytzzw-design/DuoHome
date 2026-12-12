import MediaPlayer
import SwiftUI
import UIKit

/// Home: a summary of what you've been up to, in up to four rows: recent movies and TV
/// (Continue Watching, then recently added), recently played games, recent cloud games and
/// recently played music.
/// A plays or opens the focused item right here. X opens a movie's or show's page (Details);
/// on a game it jumps to Games (on the Cloud shelf for a cloud game), on an album to Music.
struct HomeSummaryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.scenePhase) private var scenePhase

    @State private var focusedRowID: HomeRowID = .watch
    @State private var columns: [HomeRowID: Int] = [:]
    @State private var launchingID: UUID?

    var body: some View {
        let rows = homeRows
        let current = rowIndex(in: rows)
        let focused = focusedEntry(in: rows)

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let compact = !portrait && size.height < 460
            let heroHeight = size.height * (portrait ? 0.3 : (compact ? 0.3 : 0.36))
            let hintsHeight: CGFloat = 44
            let listHeight = max(size.height - heroHeight - hintsHeight, 120)
            let metrics = HomeRowMetrics(listHeight: listHeight, width: size.width, portrait: portrait)

            if rows.isEmpty {
                WelcomeCard(onGo: { go(to: $0) })
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HomeHero(entry: focused, store: store, compact: compact,
                             primaryLabel: focused.map { primaryLabel(for: $0) } ?? "Open",
                             secondaryLabel: focused.map { secondaryLabel(for: $0) } ?? "See all",
                             onPrimary: { if let focused { activate(focused) } },
                             onSecondary: { if let focused { secondary(for: focused) } })
                        .frame(height: heroHeight, alignment: .bottomLeading)
                        .padding(.horizontal, 28)

                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    HomeRowView(
                                        row: row,
                                        focusedIndex: index == current ? column(for: row) : nil,
                                        rememberedIndex: column(for: row),
                                        metrics: metrics,
                                        store: store,
                                        progress: media.progress,
                                        launchingID: launchingID,
                                        onTap: { tap(row: row, index: $0, rows: rows) }
                                    )
                                    .frame(height: metrics.rowHeight, alignment: .top)
                                    .id(row.id)
                                }
                            }
                        }
                        .frame(height: listHeight)
                        .onChange(of: focusedRowID) { _, id in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.9)) {
                                proxy.scrollTo(id, anchor: .top)
                            }
                        }
                    }

                    HomeHints(controllerConnected: controller.controllerName != nil,
                              primaryLabel: focused.map { hintPrimaryLabel(for: $0) } ?? "Open",
                              secondaryLabel: focused.map { secondaryLabel(for: $0) } ?? "See all",
                              playsWithY: focused.map(isWatch) ?? false)
                        .frame(height: hintsHeight, alignment: .center)
                        .padding(.horizontal, 28)
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
        }
        .onReceive(nav.sectionEvents) { handle($0, rows: rows) }
        .onAppear {
            music.loadRecent()
            updateBackdrop(focused)
        }
        .onChange(of: focused?.id) { _, _ in updateBackdrop(focused) }
        .onChange(of: music.nowPlaying?.id) { _, _ in music.loadRecent() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { music.loadRecent() }
        }
    }

    // MARK: Rows

    private var homeRows: [HomeRow] {
        var rows: [HomeRow] = []

        let watch = media.recentForHome()
        if !watch.isEmpty {
            let continuing = watch.contains { $0.resume != nil }
            rows.append(HomeRow(id: .watch,
                                title: continuing ? "Continue Watching & Recently Added" : "Recently Added",
                                entries: watch.map { .watch($0) }))
        }

        let games = store.items.filter { $0.category == .game || $0.category == .emulator }
        let played = games.filter { $0.lastLaunched != nil }
            .sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }
        if !played.isEmpty {
            rows.append(HomeRow(id: .games, title: "Recently Played", entries: played.prefix(16).map { .game($0) }))
        } else if !games.isEmpty {
            let sorted = games.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            rows.append(HomeRow(id: .games, title: "Your Games", entries: sorted.prefix(16).map { .game($0) }))
        }

        let cloud = store.items(in: .category(.cloud))
        if cloud.contains(where: { $0.lastLaunched != nil }) {
            let played = cloud.filter { $0.lastLaunched != nil }
            rows.append(HomeRow(id: .cloud, title: "Recent Cloud Games", entries: played.prefix(16).map { .game($0) }))
        } else if !cloud.isEmpty {
            rows.append(HomeRow(id: .cloud, title: "Cloud Games", entries: cloud.prefix(16).map { .game($0) }))
        }

        if !music.recent.isEmpty {
            rows.append(HomeRow(id: .music, title: "Recently Played Music", entries: music.recent.map { .music($0) }))
        }
        return rows
    }

    private func rowIndex(in rows: [HomeRow]) -> Int {
        rows.firstIndex { $0.id == focusedRowID } ?? 0
    }

    private func column(for row: HomeRow) -> Int {
        min(columns[row.id] ?? 0, max(row.entries.count - 1, 0))
    }

    private func focusedEntry(in rows: [HomeRow]) -> HomeEntry? {
        guard !rows.isEmpty else { return nil }
        let row = rows[rowIndex(in: rows)]
        let col = column(for: row)
        return row.entries.indices.contains(col) ? row.entries[col] : nil
    }

    private func updateBackdrop(_ entry: HomeEntry?) {
        switch entry {
        case .watch(let item):
            let still = item.resume?.episode?.stillPath
            nav.backdrop = Backdrop(id: "home-watch-\(item.title.id)", image: nil,
                                    url: TMDBImage.url(item.title.backdropPath ?? still, size: "w1280"))
        case .game(let game):
            nav.backdrop = Backdrop(id: "home-game-\(game.id.uuidString)-\(game.hasArt)-\(game.hasHero)",
                                    image: store.backdropImage(for: game), url: nil)
        case .music(let item):
            nav.backdrop = Backdrop(id: "home-music-\(item.id)-\(item.artwork != nil)", image: item.artwork, url: nil)
        case nil:
            nav.backdrop = .empty
        }
    }

    // MARK: Labels

    private func primaryLabel(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item):
            if let resume = item.resume { return resume.buttonLabel }
            return "Details"
        case .game: return "Play"
        case .music: return "Play"
        }
    }

    /// X: a movie's or show's page; for games and music, their tab.
    private func secondaryLabel(for entry: HomeEntry) -> String {
        switch entry {
        case .watch: return "Details"
        case .game(let game): return game.category == .cloud ? "Cloud games" : "All games"
        case .music: return "Music"
        }
    }

    private func isWatch(_ entry: HomeEntry) -> Bool {
        if case .watch = entry { return true }
        return false
    }

    /// The hint bar's word for A: short, since the hero's button already says Resume S2:E3.
    private func hintPrimaryLabel(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item): return item.resume != nil ? "Resume" : "Details"
        case .game, .music: return "Play"
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton, rows: [HomeRow]) {
        guard !rows.isEmpty else {
            switch button {
            case .a: go(to: .games)
            default: break
            }
            return
        }
        let current = rowIndex(in: rows)
        let row = rows[current]
        let col = column(for: row)

        switch button {
        case .up, .down:
            let next = current + (button == .up ? -1 : 1)
            if rows.indices.contains(next) {
                focusedRowID = rows[next].id
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            let next = min(max(col + (button == .left ? -1 : 1), 0), row.entries.count - 1)
            if next != col { columns[row.id] = next; Haptics.tick() } else { Haptics.bump() }
        case .l1, .r1:
            let next = min(max(col + (button == .l1 ? -5 : 5), 0), row.entries.count - 1)
            if next != col { columns[row.id] = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if row.entries.indices.contains(col) { activate(row.entries[col]) }
        case .y:
            // Y plays straight away, like in Watch (A on a new title opens its page).
            if row.entries.indices.contains(col), case .watch(let item) = row.entries[col] { play(item) }
        case .x:
            if row.entries.indices.contains(col) { secondary(for: row.entries[col]) }
        default:
            break
        }
    }

    private func tap(row: HomeRow, index: Int, rows: [HomeRow]) {
        guard row.entries.indices.contains(index) else { return }
        if row.id == rows[rowIndex(in: rows)].id, column(for: row) == index {
            activate(row.entries[index])
        } else {
            focusedRowID = row.id
            columns[row.id] = index
            Haptics.tick()
        }
    }

    // MARK: Actions

    private func activate(_ entry: HomeEntry) {
        switch entry {
        case .watch(let item):
            if item.resume != nil { play(item) } else { openDetail(item) }
        case .game(let game):
            launch(game)
        case .music(let item):
            music.play(item)
            nav.showToast("Playing \(item.name)")
            Haptics.select()
        }
    }

    private func openDetail(_ item: MediaRowItem) {
        Haptics.select()
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: nil)
    }

    private func play(_ item: MediaRowItem) {
        guard let target = item.resume ?? media.resumeTarget(for: item.title) else {
            openDetail(item)
            return
        }
        Haptics.launch()
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: media.request(for: target, in: item.title))
    }

    private func launch(_ game: LauncherItem) {
        guard launchingID == nil else { return }
        launchingID = game.id
        Haptics.launch()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)   // let the launch animation play
            let opened = await AppLauncher.launch(game)
            launchingID = nil
            if opened {
                store.markLaunched(game.id)
                // It moves to the front of its row; keep it selected.
                columns[game.category == .cloud ? .cloud : .games] = 0
            } else {
                nav.showToast("Couldn't open \(game.name). Check how it opens in Games (X).")
            }
        }
    }

    /// X: a movie or show opens its page (the same page A opens for a new title); a game or an
    /// album jumps to its tab.
    private func secondary(for entry: HomeEntry) {
        switch entry {
        case .watch(let item): openDetail(item)
        case .game(let game):
            // Games opens on the shelf the game is on: Cloud for cloud games, otherwise All Games.
            nav.gamesShelfRequest = game.category == .cloud ? .cloud : .all
            go(to: .games)
        case .music: go(to: .music)
        }
    }

    private func go(to section: AppSection) {
        withAnimation(.easeInOut(duration: 0.25)) { nav.section = section }
        Haptics.tab()
    }
}

// MARK: - Model

enum HomeRowID: String, Hashable {
    case watch, games, cloud, music
}

struct HomeRow: Identifiable {
    let id: HomeRowID
    let title: String
    let entries: [HomeEntry]
}

enum HomeEntry: Identifiable {
    case watch(MediaRowItem)
    case game(LauncherItem)
    case music(MusicShelfItem)

    var id: String {
        switch self {
        case .watch(let item): return "watch|\(item.id)"
        case .game(let game): return "game|\(game.id.uuidString)"
        case .music(let item): return "music|\(item.id)"
        }
    }

    /// True for the game that's launching.
    func isGame(_ id: UUID?) -> Bool {
        if case .game(let game) = self, let id { return game.id == id }
        return false
    }

    /// Width / height of the card.
    var aspect: CGFloat {
        switch self {
        case .watch: return 16.0 / 9.0
        case .game: return 2.0 / 3.0
        case .music: return 1
        }
    }
}

/// Every row is the same height, whatever its cards' shape, so moving between rows never
/// makes the page jump.
struct HomeRowMetrics {
    let titleHeight: CGFloat = 26
    let titleGap: CGFloat = 4
    let captionHeight: CGFloat = 38
    let cardPadding: CGFloat
    let cardHeight: CGFloat

    init(listHeight: CGFloat, width: CGFloat, portrait: Bool) {
        let padding: CGFloat = 10
        cardPadding = padding
        if portrait {
            // Tall screens fit all three rows.
            let fromHeight = listHeight / 3 - 26 - 4 - 38 - padding * 2
            cardHeight = min(max(fromHeight, 84), width * 0.42)
        } else {
            // Like Watch: about a row and a half shows, and the focused row scrolls up under
            // the hero, so the cards stay big enough to read.
            cardHeight = min(max(listHeight * 0.42, 96), 240)
        }
    }

    var rowHeight: CGFloat { titleHeight + titleGap + cardPadding * 2 + cardHeight + captionHeight }
}

// MARK: - Hero

private struct HomeHero: View {
    let entry: HomeEntry?
    let store: LibraryStore
    let compact: Bool
    let primaryLabel: String
    let secondaryLabel: String
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Spacer(minLength: 0)
            if let entry {
                chip(for: entry)
                title(for: entry)
                if let detail = detail(for: entry) {
                    Text(detail)
                        .font(.themed(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .lineLimit(1)
                }
                if !compact, case .watch(let item) = entry, let overview = item.title.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.themed(size: 14, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .lineLimit(2)
                        .frame(maxWidth: 520, alignment: .leading)
                }
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button(action: onPrimary) {
                            HStack(spacing: 8) {
                                ButtonGlyph("A")
                                Text(primaryLabel)
                            }
                            .font(.themed(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.onProminent)
                        }
                        .prominentGlassButton()
                        Button(action: onSecondary) {
                            HStack(spacing: 8) {
                                ButtonGlyph("X")
                                Text(secondaryLabel)
                            }
                            .font(.themed(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.top, 2)
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: entry?.id)
    }

    private func chip(for entry: HomeEntry) -> some View {
        let label: (String, String)
        switch entry {
        case .watch(let item):
            label = item.resume != nil ? ("Continue Watching", "play.circle.fill") : ("Recently Added", "sparkles")
        case .game(let game):
            let name = game.category == .cloud ? "GeForce NOW" : (game.console?.title ?? game.category.singular)
            label = (name, game.category.symbol)
        case .music(let item):
            label = (item.kind == .album ? "Album" : "Playlist", item.kind == .album ? "square.stack.fill" : "music.note.list")
        }
        return Label(label.0, systemImage: label.1)
            .font(.themed(size: 13, weight: .semibold, design: .rounded))
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .glassEffect(Theme.glass, in: .capsule)
    }

    @ViewBuilder
    private func title(for entry: HomeEntry) -> some View {
        switch entry {
        case .watch(let item):
            TitleLogo(title: item.title, maxHeight: compact ? 50 : 80, fontSize: compact ? 28 : 40)
        case .game(let game):
            if let logo = store.art(for: game, kind: .logo) {
                logoImage(logo)
                    .frame(maxWidth: 360, maxHeight: compact ? 50 : 80, alignment: .leading)
                    .accessibilityLabel(game.name)
            } else {
                bigText(game.name)
            }
        case .music(let item):
            bigText(item.name)
        }
    }

    private func bigText(_ text: String) -> some View {
        Text(text)
            .font(.themed(size: compact ? 28 : 40, weight: .heavy, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
    }

    private func detail(for entry: HomeEntry) -> String? {
        switch entry {
        case .watch(let item):
            if let episode = item.resume?.episode { return "\(episode.code) · \(episode.displayName)" }
            let meta = item.title.metaLine
            return meta.isEmpty ? nil : meta
        case .game(let game):
            if let last = game.lastLaunched {
                return "Played \(last.formatted(.relative(presentation: .named)))"
            }
            return "Not played yet"
        case .music(let item):
            var parts = [item.subtitle]
            if let last = item.lastPlayed { parts.append("Played \(last.formatted(.relative(presentation: .named)))") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }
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

// MARK: - Rows

private struct HomeRowView: View {
    let row: HomeRow
    let focusedIndex: Int?
    let rememberedIndex: Int
    let metrics: HomeRowMetrics
    let store: LibraryStore
    let progress: [String: WatchProgress]
    let launchingID: UUID?
    let onTap: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.titleGap) {
            Text(row.title)
                .font(.themed(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(focusedIndex != nil ? Theme.text : Theme.text.opacity(0.75))
                .lineLimit(1)
                .frame(height: metrics.titleHeight, alignment: .bottomLeading)
                .padding(.horizontal, 28)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(row.entries.enumerated()), id: \.element.id) { index, entry in
                            HomeCard(entry: entry, height: metrics.cardHeight, captionHeight: metrics.captionHeight,
                                     focused: index == focusedIndex, store: store, progress: progress,
                                     launching: entry.isGame(launchingID))
                                .zIndex(index == focusedIndex ? 1 : 0)
                                .id(entry.id)
                                .onTapGesture { onTap(index) }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, metrics.cardPadding)
                }
                .frame(height: metrics.cardHeight + metrics.cardPadding * 2 + metrics.captionHeight)
                .scrollClipDisabled()
                .onAppear {
                    if rememberedIndex > 0 { scroll(proxy, to: rememberedIndex, animated: false) }
                }
                .onChange(of: rememberedIndex) { _, newValue in
                    scroll(proxy, to: newValue, animated: true)
                }
            }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool) {
        guard row.entries.indices.contains(index) else { return }
        let id = row.entries[index].id
        let anchor = UnitPoint(x: 0.05, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) { proxy.scrollTo(id, anchor: anchor) }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }
}

/// One card: 16:9 for movies and TV, box art for games, square for music, with two lines of
/// caption underneath. Focus adds a ring and a zoom that never change the layout.
private struct HomeCard: View {
    let entry: HomeEntry
    let height: CGFloat
    let captionHeight: CGFloat
    let focused: Bool
    let store: LibraryStore
    let progress: [String: WatchProgress]
    let launching: Bool

    private var width: CGFloat { height * entry.aspect }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Theme.tile
                art
                if case .watch(let item) = entry, let fraction = item.resume?.fraction, fraction > 0 {
                    progressBar(fraction)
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
                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
            }
            .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.22), radius: focused ? 16 : 6, y: 4)
            .scaleEffect(launching ? Theme.zoom(1.12) : (focused ? Theme.zoom(1.06) : 1))
            .brightness(launching ? 0.1 : 0)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
            .animation(.easeOut(duration: 0.2), value: launching)

            VStack(alignment: .leading, spacing: 1) {
                Text(caption.title)
                    .font(.themed(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(caption.subtitle)
                    .font(.themed(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.65))
                    .lineLimit(1)
            }
            .foregroundStyle(Theme.text)
            .frame(width: width, height: captionHeight - 6, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private var art: some View {
        switch entry {
        case .watch(let item):
            let still = item.resume?.episode?.stillPath
            if let url = TMDBImage.url(still ?? item.title.backdropPath ?? item.title.posterPath, size: "w780") {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder(item.title.title, symbol: "film")
                    }
                }
            } else {
                placeholder(item.title.title, symbol: "film")
            }
        case .game(let game):
            if let image = store.art(for: game, kind: .box) ?? store.art(for: game, kind: .tile) {
                Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
            } else {
                placeholder(game.name, symbol: game.category.symbol)
            }
        case .music(let item):
            if let image = item.artwork {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                placeholder(item.name, symbol: "music.note.list")
            }
        }
    }

    private func placeholder(_ name: String, symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.themed(size: min(height, width) * 0.22, weight: .regular))
                .foregroundStyle(Theme.text.opacity(0.5))
            Text(name)
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.85))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 8)
        }
    }

    private func progressBar(_ fraction: Double) -> some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.onImage.opacity(0.35))
                Capsule().fill(Theme.onImage).frame(width: g.size.width * fraction)
            }
        }
        .frame(height: 4)
        .padding(.horizontal, 8)
        .padding(.bottom, 7)
    }

    private var caption: (title: String, subtitle: String) {
        switch entry {
        case .watch(let item):
            if let episode = item.resume?.episode {
                return (item.title.title, "\(episode.code) · \(episode.displayName)")
            }
            if item.resume != nil {
                return (item.title.title, "Resume")
            }
            var parts: [String] = ["New"]
            if let year = item.title.year { parts.append(String(year)) }
            parts.append(item.title.kind == .show ? "Show" : "Movie")
            return (item.title.title, parts.joined(separator: " · "))
        case .game(let game):
            var parts: [String] = []
            if let console = game.console { parts.append(console.title) }
            parts.append(game.lastLaunched.map { $0.formatted(.relative(presentation: .named)) } ?? "Not played yet")
            return (game.name, parts.joined(separator: " · "))
        case .music(let item):
            return (item.name, item.subtitle)
        }
    }
}

// MARK: - Hints and empty state

private struct HomeHints: View {
    let controllerConnected: Bool
    /// What A and X do for the focused item (Resume / Details for a show, Play / All games…).
    let primaryLabel: String
    let secondaryLabel: String
    /// Movies and shows also play straight away with Y.
    let playsWithY: Bool

    var body: some View {
        HStack(spacing: 18) {
            if controllerConnected {
                Hint(glyph: "A", text: primaryLabel)
                if playsWithY { Hint(glyph: "Y", text: "Play") }
                Hint(glyph: "X", text: secondaryLabel)
                Hint(glyph: "L2 R2", text: "Tabs")
                Hint(glyph: "≡", text: "Guide")
            } else {
                Text("Tap to select · tap again to play or open")
            }
        }
        .font(.themed(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.8))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .glassEffect(Theme.glass, in: .capsule)
    }
}

private struct WelcomeCard: View {
    let onGo: (AppSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "house.fill")
                .font(.themed(size: 40, weight: .semibold))
            Text("Welcome home")
                .font(.themed(size: 28, weight: .heavy, design: .rounded))
            Text("What you watch, play and listen to shows up here. Add games in Games, connect your TorBox library in Watch, and allow Apple Music in Music.")
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 560, alignment: .leading)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach([AppSection.games, .watch, .music], id: \.self) { section in
                        Button { onGo(section) } label: {
                            Label(section.title, systemImage: section.symbol)
                                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.text)
    }
}
