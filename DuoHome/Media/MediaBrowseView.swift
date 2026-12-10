import SwiftUI

/// Netflix-style browse: the focused title fills the top, rows of posters underneath.
///
/// Every row is exactly the same height and snaps into one spot just under the hero, so moving
/// between rows never makes the list jump. The focused card's zoom is drawn on top of its
/// neighbours and never changes the layout.
struct MediaBrowseView: View {
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    /// The focused row, by ID, so focus stays put when rows come and go (like Continue Watching).
    @State private var focusedRowID: String?
    @State private var columns: [String: Int] = [:]
    /// The row sitting at the top of the list. Drives the scroll position and follows touch scrolling.
    @State private var scrolledRowID: String?
    /// The Search button above the rows has focus (press up from the first row).
    @State private var searchFocused = false

    private func rowIndex(in rows: [MediaRow]) -> Int {
        guard let id = focusedRowID, let index = rows.firstIndex(where: { $0.id == id }) else { return 0 }
        return index
    }

    private func column(for row: MediaRow) -> Int {
        min(columns[row.id] ?? 0, max(row.items.count - 1, 0))
    }

    private func focusedItem(in rows: [MediaRow]) -> MediaRowItem? {
        guard !rows.isEmpty else { return nil }
        let row = rows[rowIndex(in: rows)]
        let col = column(for: row)
        return row.items.indices.contains(col) ? row.items[col] : nil
    }

    var body: some View {
        let rows = media.rows()
        let currentRow = rowIndex(in: rows)
        let focused = focusedItem(in: rows)

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let heroHeight = size.height * (portrait ? 0.36 : 0.42)
            let metrics = MediaRowMetrics(size: size, portrait: portrait)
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
                        BrowseHero(item: focused, resumeLabel: focused.flatMap { resumeLabel(for: $0) },
                                   compact: !portrait && size.height < 460,
                                   onPlay: { if let focused { play(focused) } },
                                   onInfo: { if let focused { openDetail(focused) } })
                            .frame(height: heroHeight, alignment: .bottomLeading)
                            .padding(.horizontal, 28)

                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                    MediaRowView(
                                        row: row,
                                        focusedIndex: (index == currentRow && !searchFocused) ? column(for: row) : nil,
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
                            searchFocused = false
                        }
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if !titlesEmpty {
                    HStack(spacing: 10) {
                        if case .working(let message) = media.scanState {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small).tint(Theme.text)
                                Text(message).lineLimit(1)
                            }
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect(.regular, in: .capsule)
                        }
                        searchButton
                    }
                    .padding(.trailing, 28)
                }
            }
        }
        .onReceive(nav.sectionEvents) { handle($0, rows: rows) }
        .onAppear { updateBackdrop(focused) }
        .onChange(of: focused?.id) { _, _ in updateBackdrop(focused) }
        .onChange(of: focusedRowID) { _, newID in
            guard let newID, newID != scrolledRowID else { return }
            withAnimation(.spring(response: 0.38, dampingFraction: 0.9)) { scrolledRowID = newID }
        }
    }

    private var titlesEmpty: Bool { media.titles.isEmpty }

    private var searchButton: some View {
        Button { openSearch() } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                Text("Search")
                if controller.controllerName != nil { ButtonGlyph("R3") }
            }
            .font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text)
        }
        .buttonStyle(.glass)
        .overlay {
            Capsule().strokeBorder(Theme.focus, lineWidth: searchFocused ? 2.5 : 0)
        }
        .scaleEffect(searchFocused ? 1.08 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: searchFocused)
    }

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
        searchFocused = false
        withAnimation(.easeInOut(duration: 0.2)) { nav.showMediaSearch = true }
        Haptics.select()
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
        searchFocused = false
        if index == rowIndex(in: rows), column(for: row) == itemIndex, row.items.indices.contains(itemIndex) {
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
            if button == .a || button == .x { Task { await media.scan() } }
            return
        }
        if button == .r3 {
            openSearch()
            return
        }

        if searchFocused {
            switch button {
            case .a:
                openSearch()
            case .down, .b:
                searchFocused = false
                Haptics.tick()
            case .x:
                Task { await media.scan() }
                nav.showToast("Refreshing your library…")
            case .up, .left, .right:
                Haptics.bump()
            default:
                break
            }
            return
        }

        let current = rowIndex(in: rows)
        let row = rows[current]
        let col = column(for: row)

        switch button {
        case .up:
            if current == 0 {
                searchFocused = true
            } else {
                focusedRowID = rows[current - 1].id
            }
            Haptics.tick()
        case .down:
            if current + 1 < rows.count {
                focusedRowID = rows[current + 1].id
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            let next = min(max(col + (button == .left ? -1 : 1), 0), row.items.count - 1)
            if next != col { columns[row.id] = next; Haptics.tick() } else { Haptics.bump() }
        case .l1, .r1:
            let next = min(max(col + (button == .l1 ? -6 : 6), 0), row.items.count - 1)
            columns[row.id] = next
            Haptics.tick()
        case .a:
            guard row.items.indices.contains(col) else { return }
            let item = row.items[col]
            if item.resume != nil { play(item) } else { openDetail(item) }
        case .y:
            if row.items.indices.contains(col) { play(row.items[col]) }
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
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            Spacer(minLength: 0)
            if let title = item?.title {
                TitleLogo(title: title, maxHeight: compact ? 54 : 84, fontSize: compact ? 28 : 40)
                Text(title.metaLine)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.85))
                if !title.genres.isEmpty {
                    Text(title.genres.prefix(3).joined(separator: " · "))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
                if let overview = title.overview, !overview.isEmpty, !compact {
                    Text(overview)
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .lineLimit(3)
                        .frame(maxWidth: 520, alignment: .leading)
                }
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button(action: onPlay) {
                            HStack(spacing: 8) {
                                Image(systemName: "play.fill")
                                Text(resumeLabel ?? "Play")
                                ButtonGlyph("Y")
                            }
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.onProminent)
                        }
                        .prominentGlassButton()
                        Button(action: onInfo) {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                Text("Details")
                                ButtonGlyph("A")
                            }
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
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
        .animation(.easeInOut(duration: 0.2), value: item?.id)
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
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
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
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(focusedIndex != nil ? Theme.text : Theme.text.opacity(0.75))
                .lineLimit(1)
                .frame(height: metrics.titleHeight, alignment: .bottomLeading)
                .padding(.horizontal, 28)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(row.items.enumerated()), id: \.element.id) { index, item in
                            MediaCard(item: item, style: row.style, width: cardWidth, height: metrics.cardHeight,
                                      focused: index == focusedIndex, progress: progress)
                                .zIndex(index == focusedIndex ? 1 : 0)
                                .id(item.id)
                                .onTapGesture { onTap(index) }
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

    private func scroll(_ proxy: ScrollViewProxy, to index: Int, animated: Bool) {
        guard row.items.indices.contains(index) else { return }
        let id = row.items[index].id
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
                    Text(item.title.title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    if let episode = item.resume?.episode {
                        Text("\(episode.code) · \(episode.displayName)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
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
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
        }
        .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.25), radius: focused ? 16 : 6, y: 4)
        // Visual only: scaleEffect never changes the frame the row lays out.
        .scaleEffect(focused ? 1.06 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Theme.tile, Theme.tileDeep], startPoint: .top, endPoint: .bottom)
            Text(item.title.title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.center)
                .padding(8)
        }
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
                .font(.system(size: 40, weight: .semibold))
            if !configured {
                Text("Connect your TorBox library")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                Text("Add your TorBox WebDAV login and a free TMDB API key in Settings. DuoHome sorts your movies and shows, adds posters, cast and more, and plays them right here.")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .frame(maxWidth: 560, alignment: .leading)
                Button(action: onSettings) {
                    Label("Open Settings", systemImage: "gearshape.fill")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            } else {
                switch state {
                case .working(let message):
                    Text("Building your library")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.text)
                        Text(message)
                    }
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                case .failed(let message):
                    Text("Couldn't load your library")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text(message)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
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
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text("Scan your TorBox to find movies and shows.")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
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
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.vertical, 20)
    }
}
