import Combine
import SwiftUI

/// Watch › For You. The focused title in a hero card (with Live Now beside it, Phase 15), rows of
/// posters underneath.
///
/// Every row is exactly the same height and snaps into one spot just under the hero, so moving
/// between rows never makes the list jump. The focused card's zoom is drawn on top of its
/// neighbours and never changes the layout.
///
/// Rows show their first ten titles and end with a Show all card, which opens the whole row in
/// a full-screen grid. ↑ from the first row reaches the Watch pills (For You, Live TV, TV Guide,
/// All Movies, All Shows, Search), which `WatchView` draws above.
struct MediaBrowseView: View {
    /// Presses from `WatchView` while its pills don't have the controller.
    let events: PassthroughSubject<PadButton, Never>
    /// False while the Watch pills have the controller (no title shows a focus ring then).
    let hasFocus: Bool
    let onExitTop: () -> Void

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @Environment(\.displayKind) private var display

    /// The focused row, by ID, so focus stays put when rows come and go (like Continue Watching).
    @State private var focusedRowID: String?
    @State private var columns: [String: Int] = [:]
    /// The row sitting at the top of the list. Drives the scroll position and follows touch scrolling.
    @State private var scrolledRowID: String?
    /// The day's row shuffle, kept for the whole visit so rows never move while you look.
    @State private var seed = MediaLibrary.daySeed()

    private func rowIndex(in rows: [MediaRow]) -> Int {
        guard let id = focusedRowID, let index = rows.firstIndex(where: { $0.id == id }) else { return 0 }
        return index
    }

    private func column(for row: MediaRow) -> Int {
        min(columns[row.id] ?? 0, row.lastIndex)
    }

    /// The Show all card at the end of a row.
    private func isShowAll(_ index: Int, in row: MediaRow) -> Bool {
        row.hasMore && index == MediaRow.visibleLimit
    }

    private func focusedItem(in rows: [MediaRow]) -> MediaRowItem? {
        guard !rows.isEmpty else { return nil }
        let row = rows[rowIndex(in: rows)]
        let col = column(for: row)
        guard !isShowAll(col, in: row) else { return nil }
        return row.items.indices.contains(col) ? row.items[col] : nil
    }

    /// The row whose Show all card has focus.
    private func focusedShowAll(in rows: [MediaRow]) -> MediaRow? {
        guard !rows.isEmpty else { return nil }
        let row = rows[rowIndex(in: rows)]
        return isShowAll(column(for: row), in: row) ? row : nil
    }

    var body: some View {
        let rows = media.rows(seed: seed)
        let currentRow = rowIndex(in: rows)
        let focused = focusedItem(in: rows)
        let showAllRow = focusedShowAll(in: rows)

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let heroHeight = size.height * (portrait ? 0.36 : 0.42)
            let metrics = MediaRowMetrics(size: size, portrait: portrait)
            let compactHero = (!portrait && size.height < 460) || display == .outer
            let listHeight = max(size.height - heroHeight, metrics.rowHeight)

            Group {
                if titlesEmpty {
                    LibraryStatusCard(state: media.scanState, configured: media.isConfigured,
                                      onSettings: { nav.showSettings = true },
                                      onScan: { Task { await media.scan() } })
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        // Phase 15: the hero is a card, with Live Now beside it in landscape.
                        HStack(alignment: .top, spacing: 16) {
                            Group {
                                if let showAllRow {
                                    HeroCard {
                                        LinearGradient(colors: [Theme.raised, Theme.tileDeep], startPoint: .topTrailing, endPoint: .bottomLeading)
                                    } content: {
                                        ShowAllHero(row: showAllRow, compact: compactHero,
                                                    onOpen: { openGrid(for: showAllRow) })
                                            .padding(display == .outer ? 20 : 28)
                                    }
                                } else {
                                    BrowseHero(item: focused, resumeLabel: focused.flatMap { resumeLabel(for: $0) },
                                               compact: compactHero,
                                               onPlay: { if let focused { play(focused) } },
                                               onInfo: { if let focused { openDetail(focused) } })
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            // Not on the outer display (Phase 17a), as in portrait: Live TV is a pill away.
                            if !portrait && display != .outer {
                                LiveNowPanel(rowCount: SidePanel<EmptyView>.rows(forHeight: heroHeight - 10))
                                    .frame(width: min(300, max(240, size.width * 0.24)))
                            }
                        }
                        .frame(height: heroHeight - 10)
                        .padding(.horizontal, display == .outer ? 18 : 28)
                        .padding(.bottom, 10)

                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    MediaRowView(
                                        row: row,
                                        focusedIndex: (index == currentRow && hasFocus) ? column(for: row) : nil,
                                        rememberedIndex: column(for: row),
                                        metrics: metrics,
                                        progress: media.progress,
                                        onTap: { itemIndex in tap(rowIndex: index, itemIndex: itemIndex, rows: rows) }
                                    )
                                    .frame(height: metrics.rowHeight, alignment: .top)
                                }
                            }
                            .scrollTargetLayout()
                            // Room after the last row so every row, the last one too, can sit at the top.
                            .padding(.bottom, max(listHeight - metrics.rowHeight, 0))
                        }
                        .frame(height: listHeight)
                        .scrollPosition(id: $scrolledRowID, anchor: .top)
                        .scrollTargetBehavior(.viewAligned)
                        .onScrollPhaseChange { oldPhase, newPhase in
                            // When a touch scroll settles, focus the row that landed on top.
                            guard newPhase == .idle,
                                  oldPhase == .interacting || oldPhase == .decelerating,
                                  let id = scrolledRowID, id != focusedRowID else { return }
                            focusedRowID = id
                        }
                    }
                }
            }
        }
        .onReceive(events) { handle($0, rows: rows) }
        .onAppear { updateBackdrop(focused) }
        .onChange(of: focused?.id) { _, _ in
            // The Show all card keeps the last title's backdrop.
            if showAllRow == nil { updateBackdrop(focused) }
        }
        .onChange(of: focusedRowID) { _, newID in
            guard let newID, newID != scrolledRowID else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { scrolledRowID = newID }
        }
    }

    private var titlesEmpty: Bool { media.titles.isEmpty }

    private func resumeLabel(for item: MediaRowItem) -> String {
        (item.resume ?? media.resumeTarget(for: item.title))?.buttonLabel ?? "Play"
    }

    private func updateBackdrop(_ item: MediaRowItem?) {
        guard let title = item?.title else {
            nav.backdrop = Backdrop(id: "media-empty", image: nil, url: nil)
            return
        }
        let still = item?.resume?.episode?.stillPath
        nav.backdrop = Backdrop(
            id: "media-\(title.id)",
            image: nil,
            url: TMDBImage.url(title.backdropPath ?? still, size: "w1280")
        )
    }

    // MARK: Actions

    private func openSearch() {
        withAnimation(.easeInOut(duration: 0.2)) { nav.showMediaSearch = true }
        Haptics.select()
    }

    /// Show all: every title in the row, in a full-screen grid.
    private func openGrid(for row: MediaRow) {
        Haptics.select()
        withAnimation(.easeInOut(duration: 0.2)) {
            nav.mediaGrid = MediaGridRequest(source: .row(row.id), title: row.title, items: row.items)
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

    private func tap(rowIndex index: Int, itemIndex: Int, rows: [MediaRow]) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        if isShowAll(itemIndex, in: row) {
            openGrid(for: row)
        } else if index == rowIndex(in: rows), column(for: row) == itemIndex, row.items.indices.contains(itemIndex) {
            let item = row.items[itemIndex]
            if item.resume != nil { play(item) } else { openDetail(item) }
        } else {
            focusedRowID = row.id
            columns[row.id] = itemIndex
            Haptics.tick()
        }
    }

    private func handle(_ button: PadButton, rows: [MediaRow]) {
        guard !rows.isEmpty else {
            switch button {
            case .a, .x: Task { await media.scan() }
            case .up: onExitTop()
            default: break
            }
            return
        }
        if button == .r3 {
            openSearch()
            return
        }

        let current = rowIndex(in: rows)
        let row = rows[current]
        let col = column(for: row)

        switch button {
        case .up:
            if current == 0 {
                // The Watch pills: For You, Live TV, TV Guide, All Movies, All Shows, Search.
                onExitTop()
            } else {
                focusedRowID = rows[current - 1].id
                Haptics.tick()
            }
        case .down:
            if current + 1 < rows.count {
                focusedRowID = rows[current + 1].id
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            let next = min(max(col + (button == .left ? -1 : 1), 0), row.lastIndex)
            if next != col { columns[row.id] = next; Haptics.tick() } else { Haptics.bump() }
        case .l1, .r1:
            let next = min(max(col + (button == .l1 ? -6 : 6), 0), row.lastIndex)
            columns[row.id] = next
            Haptics.tick()
        case .a:
            if isShowAll(col, in: row) {
                openGrid(for: row)
                return
            }
            guard row.items.indices.contains(col) else { return }
            let item = row.items[col]
            if item.resume != nil { play(item) } else { openDetail(item) }
        case .y:
            if isShowAll(col, in: row) {
                Haptics.bump()
            } else if row.items.indices.contains(col) {
                play(row.items[col])
            }
        case .x:
            Task { await media.scan() }
            nav.showToast("Refreshing your library…")
        default:
            break
        }
    }
}

/// Sizes shared by every row, so all rows are exactly the same height.
struct MediaRowMetrics {
    let posterWidth: CGFloat
    /// Every card in every row is this tall; wide cards are 16:9 at the same height.
    let cardHeight: CGFloat
    /// Room above and below the cards for the focused card's zoom and shadow.
    let cardPadding: CGFloat
    let titleHeight: CGFloat = 24
    let titleGap: CGFloat = 4
    let rowGap: CGFloat = 8

    init(size: CGSize, portrait: Bool) {
        posterWidth = portrait ? size.width * 0.27 : min(size.width * 0.115, size.height * 0.2)
        cardHeight = posterWidth * 1.5
        cardPadding = max(10, cardHeight * 0.05)
    }

    var rowHeight: CGFloat { titleHeight + titleGap + cardPadding * 2 + cardHeight + rowGap }

    func cardWidth(for style: MediaRow.Style) -> CGFloat {
        style == .wide ? cardHeight * 16 / 9 : posterWidth
    }
}

// MARK: - Hero

private struct BrowseHero: View {
    let item: MediaRowItem?
    let resumeLabel: String?
    let compact: Bool
    let onPlay: () -> Void
    let onInfo: () -> Void

    var body: some View {
        HeroCard {
            if let title = item?.title {
                let still = item?.resume?.episode?.stillPath
                TileArt(url: TMDBImage.url(title.backdropPath ?? still, size: "w1280"),
                        fallback: TMDBImage.url(still ?? title.backdropPath ?? title.posterPath, size: "w780"),
                        symbol: "film")
                    .id(title.id)
            }
        } content: {
            if let item {
                let title = item.title
                ZStack(alignment: .bottomLeading) {
                    if !title.genres.isEmpty {
                        ConsoleChip(text: title.genres.prefix(2).joined(separator: " · "))
                            .padding(16)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                    // The longest version that fits the card.
                    ViewThatFits(in: .vertical) {
                        block(item, level: 0)
                        block(item, level: 1)
                        block(item, level: 2)
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 18)
                    .padding(.bottom, 22)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }

    private func block(_ item: MediaRowItem, level: Int) -> some View {
        let title = item.title
        return VStack(alignment: .leading, spacing: 0) {
            if level < 2 {
                ConsoleChip(text: eyebrow(item), symbol: "play.tv", caps: true)
                    .padding(.bottom, 12)
            }
            Text(title.title.uppercased())
                .font(.themed(size: level == 0 && !compact ? 46 : (level < 2 ? 34 : 28), weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if level < 2 {
                Text(detail(item))
                    .font(.themed(size: 16, weight: .medium))
                    .opacity(0.8)
                    .lineLimit(1)
                    .padding(.top, 6)
            }
            if let fraction = item.resume?.fraction, fraction > 0 {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.text.opacity(0.25))
                        Capsule().fill(Theme.text).frame(width: g.size.width * fraction)
                    }
                }
                .frame(width: 260, height: 5)
                .padding(.top, level == 2 ? 8 : 12)
            } else if level == 0, !compact, let overview = title.overview, !overview.isEmpty {
                Text(overview)
                    .font(.themed(size: 14, weight: .regular))
                    .opacity(0.72)
                    .lineLimit(2)
                    .frame(maxWidth: 460, alignment: .leading)
                    .padding(.top, 8)
            }
            HStack(spacing: 12) {
                Button(action: onPlay) {
                    HStack(spacing: 9) {
                        Image(systemName: "play.fill")
                        Text(resumeLabel ?? "Play")
                    }
                    .font(.themed(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onProminent)
                    .padding(.horizontal, 22)
                    .frame(height: 46)
                    .background(Capsule().fill(Theme.prominent))
                    .overlay(Capsule().strokeBorder(Theme.focus.opacity(0.22), lineWidth: 4).padding(-5))
                }
                .buttonStyle(.plain)
                Button(action: onInfo) {
                    Text("More Info")
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 20)
                        .frame(height: 46)
                        .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
            }
            .fixedSize()
            .padding(.top, level == 2 ? 12 : 20)
        }
    }

    private func eyebrow(_ item: MediaRowItem) -> String {
        let kind = item.title.kind == .show ? "TV Show" : "Movie"
        return item.resume != nil ? "Continue Watching · \(kind)" : kind
    }

    private func detail(_ item: MediaRowItem) -> String {
        if let episode = item.resume?.episode { return "\(episode.code) · \(episode.displayName)" }
        return item.title.metaLine
    }
}

/// Watch's side panel: what's on your favorite channels now (or the first channels), and the
/// way into the TV Guide.
struct LiveNowPanel: View {
    /// How many channels fit.
    var rowCount = 3
    @EnvironmentObject private var live: LiveTVStore

    private var channels: [LiveChannel] {
        let favorites = live.channels.filter { live.isFavorite($0) }
        return Array((favorites.isEmpty ? live.channels : favorites).prefix(rowCount))
    }

    var body: some View {
        SidePanel(title: "Live Now") {
            if !live.isConfigured {
                Text("Add your Xtream login in Settings › Live TV to see what's on.")
                    .font(.themed(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.72))
                    .padding(.horizontal, 4)
                Spacer(minLength: 0)
            } else {
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 10) {
                        ForEach(channels) { channel in
                            PanelRow(title: channel.name, subtitle: nowLine(channel, at: context.date)) {
                                logo(channel)
                            }
                            .onTapGesture { openLiveTV() }
                        }
                    }
                }
                Spacer(minLength: 0)
                Button { openLiveTV(guide: true) } label: {
                    HStack {
                        Text("TV Guide")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                    .font(.themed(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 4)
                    .padding(.top, 8)
                    .overlay(alignment: .top) { Divider().overlay(Theme.text.opacity(0.1)) }
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear { channels.forEach { live.requestEPG(for: $0) } }
    }

    private func nowLine(_ channel: LiveChannel, at date: Date) -> String {
        if let now = live.nowAndNext(for: channel, at: date).now { return now.title }
        return channel.number.map { "Ch \($0)" } ?? "Live"
    }

    private func logo(_ channel: LiveChannel) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: Theme.radius(9), style: .continuous)
                .fill(Theme.tileDeep)
            AsyncImage(url: channel.logoURL) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit().padding(6)
                } else {
                    Text(channel.initials)
                        .font(.themed(size: 13, weight: .bold))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Text("LIVE")
                .font(.themed(size: 8, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.red))
                .padding(4)
        }
        .frame(width: 64, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(9), style: .continuous))
    }

    private func openLiveTV(guide: Bool = false) {
        Haptics.select()
        UserDefaults.standard.set((guide ? WatchMode.tvGuide : WatchMode.liveTV).rawValue, forKey: "watch.mode")
    }
}

/// The show or movie's title art from TMDB, or its name if there's no logo. Logos are drawn in
/// grayscale in Dark, and as a solid ink silhouette in Light (most TMDB logos are white).
struct TitleLogo: View {
    let title: MediaTitle
    var maxHeight: CGFloat = 84
    var fontSize: CGFloat = 40

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if let url = TMDBImage.url(title.logoPath, size: "w500") {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    logo(image)
                } else {
                    textTitle
                }
            }
            .frame(maxWidth: 380, maxHeight: maxHeight, alignment: .leading)
            .shadow(color: Theme.shadow.opacity(colorScheme == .dark ? 0.5 : 0), radius: 10)
        } else {
            textTitle
        }
    }

    @ViewBuilder
    private func logo(_ image: Image) -> some View {
        if colorScheme == .dark {
            image.resizable().scaledToFit().saturation(0)
        } else {
            image.renderingMode(.template).resizable().scaledToFit().foregroundStyle(Theme.text)
        }
    }

    private var textTitle: some View {
        Text(title.title)
            .font(.themed(size: fontSize, weight: .heavy, design: .rounded))
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .shadow(color: Theme.shadow.opacity(colorScheme == .dark ? 0.5 : 0), radius: 8)
    }
}
// MARK: - Rows

private struct MediaRowView: View {
    let row: MediaRow
    let focusedIndex: Int?
    /// Where this row was left, so it comes back scrolled to the same card.
    let rememberedIndex: Int
    let metrics: MediaRowMetrics
    let progress: [String: WatchProgress]
    let onTap: (Int) -> Void

    var body: some View {
        let cardWidth = metrics.cardWidth(for: row.style)
        VStack(alignment: .leading, spacing: metrics.titleGap) {
            Text(row.title)
                .font(.themed(size: 20, weight: .semibold))
                .foregroundStyle(focusedIndex != nil ? Theme.text : Theme.text.opacity(0.75))
                .lineLimit(1)
                .frame(height: metrics.titleHeight, alignment: .bottomLeading)
                .padding(.horizontal, 28)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(row.visibleItems.enumerated()), id: \.element.id) { index, item in
                            MediaCard(item: item, style: row.style, width: cardWidth, height: metrics.cardHeight,
                                      focused: index == focusedIndex, progress: progress)
                                .zIndex(index == focusedIndex ? 1 : 0)
                                .id(item.id)
                                .onTapGesture { onTap(index) }
                        }
                        if row.hasMore {
                            ShowAllCard(count: row.items.count, width: min(cardWidth, metrics.posterWidth * 1.1),
                                        height: metrics.cardHeight, focused: focusedIndex == MediaRow.visibleLimit)
                                .zIndex(focusedIndex == MediaRow.visibleLimit ? 1 : 0)
                                .id(Self.showAllID)
                                .onTapGesture { onTap(MediaRow.visibleLimit) }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, metrics.cardPadding)
                }
                .frame(height: metrics.cardHeight + metrics.cardPadding * 2)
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

    private static let showAllID = "show-all"

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool) {
        let id: String
        if row.hasMore && index == MediaRow.visibleLimit {
            id = Self.showAllID
        } else if row.items.indices.contains(index) {
            id = row.items[index].id
        } else {
            return
        }
        let anchor = UnitPoint(x: 0.05, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) { proxy.scrollTo(id, anchor: anchor) }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }
}

/// A poster (or a 16:9 card for Continue Watching). Focus adds a ring and a zoom that are drawn
/// over the card, so the row's layout never changes.
private struct MediaCard: View {
    let item: MediaRowItem
    let style: MediaRow.Style
    let width: CGFloat
    let height: CGFloat
    let focused: Bool
    let progress: [String: WatchProgress]

    private var imageURL: URL? {
        switch style {
        case .poster:
            return TMDBImage.url(item.title.posterPath, size: "w342")
        case .wide:
            let still = item.resume?.episode?.stillPath
            return TMDBImage.url(still ?? item.title.backdropPath, size: "w780")
        }
    }

    private var fraction: Double? {
        if let resume = item.resume, resume.fraction > 0 { return resume.fraction }
        return nil
    }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Theme.text.opacity(0.08)
            if let url = imageURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
            if style == .wide {
                LinearGradient(colors: [Theme.imageShade.opacity(0), Theme.imageShade.opacity(0.75)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title.title.uppercased())
                        .font(.themed(size: 14, weight: .bold))
                        .lineLimit(1)
                    if let episode = item.resume?.episode {
                        Text("\(episode.code) · \(episode.displayName)")
                            .font(.themed(size: 12, weight: .medium, design: .rounded))
                            .lineLimit(1)
                            .opacity(0.8)
                    }
                }
                .foregroundStyle(Theme.onImage)
                .padding(10)
                .padding(.bottom, fraction == nil ? 0 : 6)
            }
            if let fraction {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.onImage.opacity(0.35))
                        Capsule().fill(Theme.onImage).frame(width: g.size.width * fraction)
                    }
                }
                .frame(height: 4)
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
        .overlay(alignment: .topTrailing) {
            // Saved on the phone (or on its way).
            TitleDownloadBadge(titleID: item.title.id)
                .padding(6)
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous)
                .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
        }
        .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.25), radius: focused ? 18 : 8, y: 6)
        // Visual only: the zoom never changes the frame the row lays out.
        .consoleFocus(focused, radius: 18, zoom: 1.05)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Theme.tile, Theme.tileDeep], startPoint: .top, endPoint: .bottom)
            Text(item.title.title)
                .font(.themed(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .padding(8)
        }
    }
}

/// The last card in a row with more than ten titles.
private struct ShowAllCard: View {
    let count: Int
    let width: CGFloat
    let height: CGFloat
    let focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "square.grid.3x3.fill")
                .font(.themed(size: min(width * 0.24, 30), weight: .semibold))
            Text("Show all")
                .font(.themed(size: 15, weight: .bold, design: .rounded))
            Text("\(count) titles")
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
        }
        .foregroundStyle(Theme.text)
        .frame(width: width, height: height)
        .glassEffect(Theme.glass.interactive(), in: .rect(cornerRadius: Theme.radius(18)))
        .consoleFocus(focused, radius: 18, zoom: 1.05)
        .contentShape(Rectangle())
    }
}

/// The hero while a row's Show all card has focus.
private struct ShowAllHero: View {
    let row: MediaRow
    let compact: Bool
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Spacer(minLength: 0)
            Text(row.title)
                .font(.themed(size: compact ? 28 : 40, weight: .heavy, design: .rounded))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Text("All \(row.items.count) titles in a grid you can sort and filter by genre.")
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

// MARK: - Empty / setup state

private struct LibraryStatusCard: View {
    let state: ScanState
    let configured: Bool
    let onSettings: () -> Void
    let onScan: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 0)
            Image(systemName: "film.stack")
                .font(.themed(size: 40, weight: .semibold))
            if !configured {
                Text("Connect your TorBox library")
                    .font(.themed(size: 28, weight: .heavy, design: .rounded))
                Text("Add your TorBox WebDAV login and a free TMDB API key in Settings. DuoHome sorts your movies and shows, adds posters, cast and more, and plays them right here.")
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .frame(maxWidth: 560, alignment: .leading)
                Button(action: onSettings) {
                    Label("Open Settings", systemImage: "gearshape.fill")
                        .font(.themed(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            } else {
                switch state {
                case .working(let message):
                    Text("Building your library")
                        .font(.themed(size: 28, weight: .heavy, design: .rounded))
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.text)
                        Text(message)
                    }
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                case .failed(let message):
                    Text("Couldn't load your library")
                        .font(.themed(size: 28, weight: .heavy, design: .rounded))
                    Text(message)
                        .font(.themed(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .frame(maxWidth: 560, alignment: .leading)
                    HStack(spacing: 10) {
                        Button(action: onScan) {
                            Text("Try again").foregroundStyle(Theme.onProminent)
                        }
                        .prominentGlassButton()
                        Button(action: onSettings) {
                            Text("Settings").foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.glass)
                    }
                default:
                    Text("No videos yet")
                        .font(.themed(size: 28, weight: .heavy, design: .rounded))
                    Text("Scan your TorBox to find movies and shows.")
                        .font(.themed(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                    Button(action: onScan) {
                        Label("Scan now", systemImage: "arrow.clockwise")
                            .foregroundStyle(Theme.onProminent)
                    }
                    .prominentGlassButton()
                }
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
