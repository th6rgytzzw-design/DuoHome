import SwiftUI

/// How a Watch grid is ordered.
enum MediaGridSort: String, CaseIterable, Identifiable {
    /// The row's own order (Show all only).
    case row
    case name, added, year, rating, length

    var id: String { rawValue }

    var title: String {
        switch self {
        case .row: return "Row order"
        case .name: return "Name"
        case .added: return "Date added"
        case .year: return "Release year"
        case .rating: return "Rating"
        case .length: return "Length"
        }
    }

    var symbol: String {
        switch self {
        case .row: return "list.bullet"
        case .name: return "textformat"
        case .added: return "clock"
        case .year: return "calendar"
        case .rating: return "star"
        case .length: return "hourglass"
        }
    }
}

/// A full-screen poster grid: All Movies, All Shows, or every title in a row (Show all).
///
/// Sort with X (or the Sort menu) and filter by genre with L1/R1 (or the genre pills). A title
/// that stays highlighted for 5 seconds expands in place to show its overview, year, runtime,
/// rating, genres, director and top cast; moving on collapses it, and A still opens its page.
///
/// Controller: d-pad moves, A opens the page, Y plays, X changes the sort, L1/R1 change genre,
/// L2/R2 jump a few rows, B closes (or collapses the expanded title first).
struct MediaGridView: View {
    let request: MediaGridRequest

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var sort: MediaGridSort
    @State private var genre: String?
    @State private var shown: [MediaRowItem] = []
    @State private var genres: [String] = []
    @State private var focusIndex = 0
    @State private var gridColumns = 4
    @State private var expanded = false
    @State private var expandTask: Task<Void, Never>?
    @State private var focusedFrame: CGRect = .zero
    /// Touch-only: nothing looks highlighted until the first tap.
    @State private var touchFocus = false

    private static let side: CGFloat = 28
    private static let spacing: CGFloat = 16
    private static let expandDelay: UInt64 = 5_000_000_000

    init(request: MediaGridRequest) {
        self.request = request
        if case .row = request.source {
            _sort = State(initialValue: .row)
        } else {
            _sort = State(initialValue: .name)
        }
    }

    private var sorts: [MediaGridSort] {
        if case .row = request.source { return MediaGridSort.allCases }
        return MediaGridSort.allCases.filter { $0 != .row }
    }

    private var focusedItem: MediaRowItem? {
        shown.indices.contains(focusIndex) ? shown[focusIndex] : nil
    }

    private var backdrop: Backdrop {
        guard let title = (focusedItem ?? shown.first)?.title else {
            return Backdrop(id: "grid-empty", image: nil, url: nil)
        }
        return Backdrop(id: "grid-\(title.id)", image: nil, url: TMDBImage.url(title.backdropPath, size: "w1280"))
    }

    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let landscape = size.width > size.height
            let contentWidth = max(size.width - Self.side * 2, 200)
            let columns = Self.columns(for: contentWidth, landscape: landscape)

            ZStack {
                HeroBackdrop(backdrop: backdrop, section: .watch)

                VStack(alignment: .leading, spacing: 12) {
                    topBar
                    if genres.count > 1 { genrePills }
                    grid(width: contentWidth, columns: columns)
                    hints
                }
                .padding(.horizontal, Self.side)
                .padding(.vertical, 16)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .onChange(of: columns, initial: true) { _, newValue in gridColumns = newValue }
        }
        .foregroundStyle(Theme.text)
        .onReceive(nav.overlayEvents) { handle($0) }
        .onAppear { refresh(keepFocus: false) }
        .onChange(of: media.titles.count) { _, _ in refresh(keepFocus: true) }
        .onChange(of: sort) { _, _ in refresh(keepFocus: false) }
        .onChange(of: genre) { _, _ in refresh(keepFocus: false) }
        .onChange(of: focusIndex) { _, _ in restartExpandTimer() }
        // A movie page or the player on top: stop counting.
        .onChange(of: nav.mediaRoute != nil) { _, covered in
            if covered { collapse() } else { restartExpandTimer() }
        }
        .onDisappear { expandTask?.cancel() }
    }

    // MARK: Layout

    private static func columns(for width: CGFloat, landscape: Bool) -> Int {
        let target: CGFloat = landscape ? 128 : 112
        let fit = Int((width - 12 + spacing) / (target + spacing))
        return max(landscape ? 3 : 3, fit)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(request.title)
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(countLabel)
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
            }
            Spacer(minLength: 8)
            Menu {
                Picker("Sort by", selection: $sort) {
                    ForEach(sorts) { option in
                        Label(option.title, systemImage: option.symbol).tag(option)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text(sort.title)
                    if controllerConnected { ButtonGlyph("X") }
                }
                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.themed(size: 17, weight: .bold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }

    private var countLabel: String {
        let noun: String
        switch request.source {
        case .allMovies: noun = shown.count == 1 ? "movie" : "movies"
        case .allShows: noun = shown.count == 1 ? "show" : "shows"
        case .row: noun = shown.count == 1 ? "title" : "titles"
        }
        if let genre { return "\(shown.count) \(noun) · \(genre)" }
        return "\(shown.count) \(noun)"
    }

    private var genrePills: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if controllerConnected { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                        pill(nil)
                        ForEach(genres, id: \.self) { name in pill(name) }
                        if controllerConnected { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                    }
                    .padding(.vertical, 3)
                }
            }
            .scrollClipDisabled()
            .onChange(of: genre) { _, newValue in
                withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(newValue ?? "all", anchor: .center) }
            }
        }
    }

    private func pill(_ name: String?) -> some View {
        let active = name == genre
        return Button {
            guard name != genre else { return }
            Haptics.tick()
            genre = name
        } label: {
            Text(name ?? "All genres")
                .font(.themed(size: 14, weight: active ? .bold : .medium, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .pill(active: active)
        }
        .buttonStyle(.plain)
        .id(name ?? "all")
    }

    private func grid(width: CGFloat, columns: Int) -> some View {
        let inner = width - 12
        let posterWidth = max((inner - CGFloat(columns - 1) * Self.spacing) / CGFloat(columns), 60)
        let items = Array(repeating: GridItem(.fixed(posterWidth), spacing: Self.spacing, alignment: .top), count: columns)

        return GeometryReader { box in
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: items, alignment: .leading, spacing: 20) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
                            let isFocused = index == focusIndex && (controllerConnected || touchFocus)
                            GridPosterCard(item: item, width: posterWidth, focused: isFocused,
                                           progress: media.resumeTarget(for: item.title)?.fraction ?? 0)
                                .background {
                                    if index == focusIndex {
                                        GeometryReader { cell in
                                            Color.clear.preference(key: FocusedCellFrameKey.self,
                                                                   value: cell.frame(in: .named("mediaGrid")))
                                        }
                                    }
                                }
                                .id(item.id)
                                .onTapGesture { tap(index) }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 14)
                }
                .onChange(of: focusIndex) { _, newValue in
                    guard shown.indices.contains(newValue) else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(shown[newValue].id, anchor: .center) }
                }
                .onChange(of: shown.map(\.id)) { _, ids in
                    if let first = ids.first { proxy.scrollTo(first, anchor: .top) }
                }
            }
            .overlay(alignment: .topLeading) {
                if expanded, let item = focusedItem, focusedFrame != .zero {
                    expandedCard(item, cell: focusedFrame, posterWidth: posterWidth, bounds: box.size)
                }
            }
            .overlay {
                if shown.isEmpty {
                    Text(media.titles.isEmpty ? "Nothing here yet" : "No titles in this genre")
                        .font(.themed(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                }
            }
        }
        .coordinateSpace(.named("mediaGrid"))
        .onPreferenceChange(FocusedCellFrameKey.self) { frame in focusedFrame = frame }
        .frame(maxHeight: .infinity)
    }

    /// The highlighted title, grown in place over its neighbours.
    private func expandedCard(_ item: MediaRowItem, cell: CGRect, posterWidth: CGFloat, bounds: CGSize) -> some View {
        let width = min(max(posterWidth * 3.4, 440), bounds.width - 12)
        let height = min(max(posterWidth * 1.5 + 64, 300), bounds.height - 12)
        let x = min(max(cell.midX, width / 2 + 6), bounds.width - width / 2 - 6)
        let y = min(max(cell.minY + posterWidth * 0.75, height / 2 + 6), bounds.height - height / 2 - 6)
        return GridExpandedCard(item: item, posterWidth: min(posterWidth * 1.08, height * 0.56),
                                resumeLabel: media.resumeTarget(for: item.title)?.buttonLabel ?? "Play",
                                controllerConnected: controllerConnected,
                                onOpen: { open(item) }, onPlay: { play(item) })
            .frame(width: width, height: height)
            .position(x: x, y: y)
            .transition(.scale(scale: 0.86).combined(with: .opacity))
            .zIndex(5)
    }

    @ViewBuilder
    private var hints: some View {
        if controllerConnected {
            HStack(spacing: 14) {
                Hint(glyph: "A", text: "Details")
                Hint(glyph: "Y", text: "Play")
                Hint(glyph: "X", text: "Sort")
                if genres.count > 1 { Hint(glyph: "L1 R1", text: "Genre") }
                Hint(glyph: "B", text: expanded ? "Less" : "Close")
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

    // MARK: Data

    private var baseItems: [MediaRowItem] {
        switch request.source {
        case .allMovies:
            return media.titles.filter { $0.kind == .movie }
                .map { MediaRowItem(id: "allMovies|\($0.id)", title: $0, resume: nil) }
        case .allShows:
            return media.titles.filter { $0.kind == .show }
                .map { MediaRowItem(id: "allShows|\($0.id)", title: $0, resume: nil) }
        case .row:
            // Fresh copies of the titles, in case a scan updated them.
            return request.items.map { item in
                var copy = item
                if let latest = media.title(withID: item.title.id) { copy.title = latest }
                return copy
            }
        }
    }

    private func refresh(keepFocus: Bool) {
        let base = baseItems
        var counts: [String: Int] = [:]
        for item in base { for name in item.title.genres { counts[name, default: 0] += 1 } }
        genres = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        if let current = genre, counts[current] == nil { genre = nil }

        let filtered = genre.map { name in base.filter { $0.title.genres.contains(name) } } ?? base
        let previous = focusedItem?.id
        shown = Self.sorted(filtered, by: sort)
        collapse()
        if keepFocus, let previous, let index = shown.firstIndex(where: { $0.id == previous }) {
            focusIndex = index
        } else {
            focusIndex = 0
        }
        restartExpandTimer()
    }

    private static func sorted(_ items: [MediaRowItem], by sort: MediaGridSort) -> [MediaRowItem] {
        func name(_ a: MediaRowItem, _ b: MediaRowItem) -> Bool {
            a.title.title.localizedCaseInsensitiveCompare(b.title.title) == .orderedAscending
        }
        switch sort {
        case .row:
            return items
        case .name:
            return items.sorted(by: name)
        case .added:
            return items.sorted { $0.title.addedAt != $1.title.addedAt ? $0.title.addedAt > $1.title.addedAt : name($0, $1) }
        case .year:
            return items.sorted { ($0.title.year ?? 0) != ($1.title.year ?? 0) ? ($0.title.year ?? 0) > ($1.title.year ?? 0) : name($0, $1) }
        case .rating:
            return items.sorted { ($0.title.rating ?? 0) != ($1.title.rating ?? 0) ? ($0.title.rating ?? 0) > ($1.title.rating ?? 0) : name($0, $1) }
        case .length:
            return items.sorted { $0.title.totalMinutes != $1.title.totalMinutes ? $0.title.totalMinutes > $1.title.totalMinutes : name($0, $1) }
        }
    }

    // MARK: Expanding

    private func restartExpandTimer() {
        expandTask?.cancel()
        if expanded { withAnimation(.easeOut(duration: 0.15)) { expanded = false } }
        guard focusedItem != nil, nav.mediaRoute == nil, controllerConnected || touchFocus else { return }
        expandTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.expandDelay)
            guard !Task.isCancelled, nav.mediaRoute == nil, focusedItem != nil else { return }
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) { expanded = true }
        }
    }

    private func collapse() {
        expandTask?.cancel()
        if expanded { withAnimation(.easeOut(duration: 0.15)) { expanded = false } }
    }

    // MARK: Actions

    private func close() {
        collapse()
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.mediaGrid = nil }
    }

    private func open(_ item: MediaRowItem) {
        collapse()
        Haptics.select()
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: nil)
    }

    private func play(_ item: MediaRowItem) {
        guard let target = item.resume ?? media.resumeTarget(for: item.title) else {
            open(item)
            return
        }
        collapse()
        Haptics.launch()
        nav.mediaRoute = MediaRoute(titleID: item.title.id, autoplay: media.request(for: target, in: item.title))
    }

    /// Touch: the first tap highlights a title (and starts its 5 seconds), the second opens it.
    private func tap(_ index: Int) {
        guard shown.indices.contains(index) else { return }
        if index == focusIndex && (controllerConnected || touchFocus) {
            open(shown[index])
            return
        }
        touchFocus = true
        Haptics.tick()
        if index == focusIndex {
            restartExpandTimer()
        } else {
            focusIndex = index
        }
    }

    private func move(by delta: Int) {
        guard !shown.isEmpty else { return }
        let next = min(max(focusIndex + delta, 0), shown.count - 1)
        if next != focusIndex { focusIndex = next; Haptics.tick() } else { Haptics.bump() }
    }

    private func moveRows(_ rows: Int) {
        let columns = max(gridColumns, 1)
        let row = focusIndex / columns
        let lastRow = (shown.count - 1) / columns
        let targetRow = min(max(row + rows, 0), lastRow)
        guard targetRow != row else {
            Haptics.bump()
            return
        }
        focusIndex = min(targetRow * columns + focusIndex % columns, shown.count - 1)
        Haptics.tick()
    }

    private func cycleSort() {
        let options = sorts
        let index = options.firstIndex(of: sort) ?? 0
        sort = options[(index + 1) % options.count]
        Haptics.select()
        nav.showToast("Sorted by \(sort.title.lowercased())")
    }

    private func cycleGenre(by delta: Int) {
        guard genres.count > 1 else {
            Haptics.bump()
            return
        }
        // nil ("All genres") sits before the first genre.
        let all: [String?] = [nil] + genres.map { Optional($0) }
        let index = all.firstIndex(of: genre) ?? 0
        genre = all[(index + delta + all.count) % all.count]
        Haptics.tick()
    }

    private func handle(_ button: PadButton) {
        // The page or player is on top and takes the controller itself.
        guard nav.mediaRoute == nil else { return }
        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .up: moveRows(-1)
        case .down: moveRows(1)
        case .l2: moveRows(-3)
        case .r2: moveRows(3)
        case .l1: cycleGenre(by: -1)
        case .r1: cycleGenre(by: 1)
        case .x: cycleSort()
        case .a:
            if let item = focusedItem { open(item) }
        case .y:
            if let item = focusedItem { play(item) }
        case .b:
            if expanded { collapse(); Haptics.back() } else { close() }
        default:
            break
        }
    }
}

private struct FocusedCellFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero { value = next }
    }
}

// MARK: - Cards

/// A grid poster with its name and year (or seasons) underneath.
private struct GridPosterCard: View {
    let item: MediaRowItem
    let width: CGFloat
    let focused: Bool
    let progress: Double

    private var subtitle: String {
        let title = item.title
        var parts: [String] = []
        if let year = title.year { parts.append(String(year)) }
        switch title.kind {
        case .movie:
            if let runtime = title.runtime, runtime > 0 { parts.append(MediaTitle.formatRuntime(runtime)) }
        case .show:
            let seasons = title.seasonNumbers.count
            if seasons > 0 { parts.append(seasons == 1 ? "1 season" : "\(seasons) seasons") }
        case .other:
            break
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .bottom) {
                Theme.text.opacity(0.08)
                if let url = TMDBImage.url(item.title.posterPath, size: "w342") {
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
                if progress > 0 {
                    ProgressBar(fraction: progress)
                        .frame(height: 4)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 6)
                }
            }
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
            }
            .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.22), radius: focused ? 14 : 5, y: 4)
            .scaleEffect(focused ? Theme.zoom(1.06) : 1)

            Text(item.title.title)
                .font(.themed(size: 13, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(subtitle)
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .zIndex(focused ? 1 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Theme.tile, Theme.tileDeep], startPoint: .top, endPoint: .bottom)
            Text(item.title.title)
                .font(.themed(size: 13, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(8)
        }
    }
}

/// Everything about a title at a glance: shown after it's been highlighted for 5 seconds.
private struct GridExpandedCard: View {
    let item: MediaRowItem
    let posterWidth: CGFloat
    let resumeLabel: String
    let controllerConnected: Bool
    let onOpen: () -> Void
    let onPlay: () -> Void

    private var title: MediaTitle { item.title }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            poster
            VStack(alignment: .leading, spacing: 7) {
                Text(title.title)
                    .font(.themed(size: 22, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if !title.metaLine.isEmpty {
                    Text(title.metaLine)
                        .font(.themed(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.85))
                }
                if !title.genres.isEmpty {
                    Text(title.genres.prefix(4).joined(separator: " · "))
                        .font(.themed(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
                if let overview = title.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.themed(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .lineLimit(5)
                        .fixedSize(horizontal: false, vertical: true)
                }
                people
                Spacer(minLength: 0)
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        Button(action: onPlay) {
                            HStack(spacing: 6) {
                                Image(systemName: "play.fill")
                                Text(resumeLabel)
                                if controllerConnected { ButtonGlyph("Y") }
                            }
                            .font(.themed(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.onProminent)
                        }
                        .prominentGlassButton()
                        Button(action: onOpen) {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle")
                                Text("Details")
                                if controllerConnected { ButtonGlyph("A") }
                            }
                            .font(.themed(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .foregroundStyle(Theme.text)
        .background {
            ZStack {
                if let url = TMDBImage.url(title.backdropPath, size: "w780") {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill().saturation(Theme.artSaturation).opacity(0.35)
                        }
                    }
                }
                LinearGradient(colors: [Theme.scrim.opacity(0.2), Theme.scrim.opacity(0.75)],
                               startPoint: .top, endPoint: .bottom)
            }
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(22), style: .continuous))
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(22)))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(22), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: 2.5)
        }
        .shadow(color: Theme.shadow.opacity(0.5), radius: 24, y: 10)
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius(22), style: .continuous))
        .onTapGesture(perform: onOpen)
    }

    private var poster: some View {
        ZStack {
            Theme.text.opacity(0.08)
            if let url = TMDBImage.url(title.posterPath, size: "w342") {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .frame(width: posterWidth, height: posterWidth * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
    }

    @ViewBuilder
    private var people: some View {
        let directors = title.directors.prefix(2).map(\.name)
        let cast = title.cast.prefix(4).map(\.name)
        VStack(alignment: .leading, spacing: 3) {
            if !directors.isEmpty {
                (Text(title.kind == .show ? "Created by " : "Directed by ").foregroundStyle(Theme.text.opacity(0.6))
                    + Text(directors.joined(separator: ", ")))
                    .lineLimit(1)
            }
            if !cast.isEmpty {
                (Text("Starring ").foregroundStyle(Theme.text.opacity(0.6)) + Text(cast.joined(separator: ", ")))
                    .lineLimit(2)
            }
        }
        .font(.themed(size: 12, weight: .medium, design: .rounded))
    }
}
