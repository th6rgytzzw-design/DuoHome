import SwiftUI

/// Netflix-style browse: the focused title fills the top, rows of posters underneath.
struct MediaBrowseView: View {
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var rowIndex = 0
    @State private var columns: [String: Int] = [:]

    private var rows: [MediaRow] { media.rows() }

    private func focusedItem(in rows: [MediaRow]) -> MediaRowItem? {
        guard rows.indices.contains(rowIndex) else { return rows.first?.items.first }
        let row = rows[rowIndex]
        let col = min(columns[row.id] ?? 0, max(row.items.count - 1, 0))
        return row.items.indices.contains(col) ? row.items[col] : nil
    }

    var body: some View {
        let rows = self.rows
        let focused = focusedItem(in: rows)

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let posterWidth = portrait ? size.width * 0.27 : min(size.width * 0.115, size.height * 0.2)
            let heroHeight = size.height * (portrait ? 0.36 : 0.42)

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

                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                LazyVStack(alignment: .leading, spacing: 18) {
                                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                        MediaRowView(
                                            row: row,
                                            focusedIndex: index == rowIndex ? min(columns[row.id] ?? 0, row.items.count - 1) : nil,
                                            posterWidth: posterWidth,
                                            progress: media.progress,
                                            onTap: { itemIndex in tap(rowIndex: index, itemIndex: itemIndex, rows: rows) }
                                        )
                                        .id(row.id)
                                    }
                                }
                                .padding(.top, 14)
                                .padding(.bottom, 40)
                            }
                            .scrollClipDisabled()
                            .onChange(of: rowIndex) { _, newValue in
                                guard rows.indices.contains(newValue) else { return }
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.88)) {
                                    proxy.scrollTo(rows[newValue].id, anchor: .top)
                                }
                            }
                        }
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                if case .working(let message) = media.scanState, !titlesEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(.white)
                        Text(message).lineLimit(1)
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.trailing, 28)
                }
            }
        }
        .onReceive(nav.sectionEvents) { handle($0, rows: rows) }
        .onAppear { updateBackdrop(focused) }
        .onChange(of: focused?.id) { _, _ in updateBackdrop(focused) }
    }

    private var titlesEmpty: Bool { media.titles.isEmpty }

    private func resumeLabel(for item: MediaRowItem) -> String {
        (item.resume ?? media.resumeTarget(for: item.title))?.buttonLabel ?? "Play"
    }

    private func updateBackdrop(_ item: MediaRowItem?) {
        guard let title = item?.title else {
            nav.backdrop = Backdrop(id: "media-empty", image: nil, url: nil, accentHex: "#1C2440", symbol: "film.fill")
            return
        }
        let still = item?.resume?.episode?.stillPath
        nav.backdrop = Backdrop(
            id: "media-\(title.id)",
            image: nil,
            url: TMDBImage.url(title.backdropPath ?? still, size: "w1280"),
            accentHex: "#1C2440",
            symbol: title.kind == .show ? "tv.fill" : "film.fill"
        )
    }

    // MARK: Actions

    private func openDetail(_ item: MediaRowItem) {
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: nil)
    }

    private func play(_ item: MediaRowItem) {
        guard let target = item.resume ?? media.resumeTarget(for: item.title) else {
            openDetail(item)
            return
        }
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: media.request(for: target, in: item.title))
    }

    private func tap(rowIndex index: Int, itemIndex: Int, rows: [MediaRow]) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        if index == rowIndex, (columns[row.id] ?? 0) == itemIndex, row.items.indices.contains(itemIndex) {
            let item = row.items[itemIndex]
            item.resume != nil ? play(item) : openDetail(item)
        } else {
            rowIndex = index
            columns[row.id] = itemIndex
            Haptics.tick()
        }
    }

    private func handle(_ button: PadButton, rows: [MediaRow]) {
        guard !rows.isEmpty else {
            if button == .a || button == .x { Task { await media.scan() } }
            return
        }
        let safeRow = min(rowIndex, rows.count - 1)
        let row = rows[safeRow]
        let col = min(columns[row.id] ?? 0, max(row.items.count - 1, 0))

        switch button {
        case .up, .down:
            let next = min(max(safeRow + (button == .up ? -1 : 1), 0), rows.count - 1)
            if next != rowIndex { rowIndex = next; Haptics.tick() } else { Haptics.bump() }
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
            item.resume != nil ? play(item) : openDetail(item)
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
                    .foregroundStyle(Color.white.opacity(0.85))
                if !title.genres.isEmpty {
                    Text(title.genres.prefix(3).joined(separator: " · "))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.7))
                }
                if let overview = title.overview, !overview.isEmpty, !compact {
                    Text(overview)
                        .font(.system(size: 14, weight: .regular, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.85))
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
                        }
                        .buttonStyle(.glassProminent)
                        .tint(.white.opacity(0.25))
                        Button(action: onInfo) {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                Text("Details")
                                ButtonGlyph("A")
                            }
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.top, 2)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }
}

/// The show or movie's title art from TMDB, or its name if there's no logo.
struct TitleLogo: View {
    let title: MediaTitle
    var maxHeight: CGFloat = 84
    var fontSize: CGFloat = 40

    var body: some View {
        if let url = TMDBImage.url(title.logoPath, size: "w500") {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    textTitle
                }
            }
            .frame(maxWidth: 380, maxHeight: maxHeight, alignment: .leading)
            .shadow(color: .black.opacity(0.5), radius: 10)
        } else {
            textTitle
        }
    }

    private var textTitle: some View {
        Text(title.title)
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
            .lineLimit(2)
            .minimumScaleFactor(0.6)
            .shadow(color: .black.opacity(0.5), radius: 8)
    }
}

// MARK: - Rows

private struct MediaRowView: View {
    let row: MediaRow
    let focusedIndex: Int?
    let posterWidth: CGFloat
    let progress: [String: WatchProgress]
    let onTap: (Int) -> Void

    private var cardWidth: CGFloat { row.style == .wide ? posterWidth * 1.9 : posterWidth }
    private var cardHeight: CGFloat { row.style == .wide ? cardWidth * 9 / 16 : posterWidth * 1.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(row.title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(focusedIndex != nil ? Color.white : Color.white.opacity(0.75))
                .padding(.horizontal, 28)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(Array(row.items.enumerated()), id: \.element.id) { index, item in
                            MediaCard(item: item, style: row.style, width: cardWidth, height: cardHeight,
                                      focused: index == focusedIndex, progress: progress)
                                .id(item.id)
                                .onTapGesture { onTap(index) }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                }
                .scrollClipDisabled()
                .onChange(of: focusedIndex) { _, newValue in
                    guard let newValue, row.items.indices.contains(newValue) else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                        proxy.scrollTo(row.items[newValue].id, anchor: UnitPoint(x: 0.05, y: 0.5))
                    }
                }
            }
        }
    }
}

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
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                Color.white.opacity(0.08)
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
                    LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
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
                    .foregroundStyle(.white)
                    .padding(10)
                    .padding(.bottom, fraction == nil ? 0 : 6)
                }
                if let fraction {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.3))
                            Capsule().fill(Color.red).frame(width: g.size.width * fraction)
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
                    .strokeBorder(Color.white, lineWidth: focused ? 3 : 0)
            }
            .shadow(color: .black.opacity(focused ? 0.6 : 0.35), radius: focused ? 16 : 6, y: 4)
            .scaleEffect(focused ? 1.07 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        }
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2B3558"), Color(hex: "#11152A")], startPoint: .top, endPoint: .bottom)
            Text(item.title.title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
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
                    .foregroundStyle(Color.white.opacity(0.8))
                    .frame(maxWidth: 560, alignment: .leading)
                Button(action: onSettings) {
                    Label("Open Settings", systemImage: "gearshape.fill")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                .buttonStyle(.glassProminent)
            } else {
                switch state {
                case .working(let message):
                    Text("Building your library")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    HStack(spacing: 10) {
                        ProgressView().tint(.white)
                        Text(message)
                    }
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                case .failed(let message):
                    Text("Couldn't load your library")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text(message)
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.8))
                        .frame(maxWidth: 560, alignment: .leading)
                    HStack(spacing: 10) {
                        Button("Try again", action: onScan).buttonStyle(.glassProminent)
                        Button("Settings", action: onSettings).buttonStyle(.glass)
                    }
                default:
                    Text("No videos yet")
                        .font(.system(size: 28, weight: .heavy, design: .rounded))
                    Text("Scan your TorBox to find movies and shows.")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.8))
                    Button(action: onScan) {
                        Label("Scan now", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.glassProminent)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.vertical, 20)
    }
}
