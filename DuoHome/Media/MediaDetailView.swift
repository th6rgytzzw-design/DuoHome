import SwiftUI

/// Where the controller is on a movie or show page.
enum DetailFocus: Hashable {
    /// The Play / Resume button.
    case play
    /// An episode in the current season.
    case episode(Int)
    /// A poster in the collection row (other movies in the same series).
    case collection(Int)
}

/// A movie or show page: artwork, info, seasons and episodes, the rest of the collection,
/// cast and crew.
///
/// With a controller: ↑/↓ move between Play, the episodes and the collection row, and past the
/// last of them ↓ scrolls a screen at a time (↑ comes back). The right stick scrolls the page
/// freely, so the cast, crew and versions can be reached too.
struct MediaDetailView: View {
    let title: MediaTitle
    let isActive: Bool
    let onPlay: (PlaybackRequest) -> Void
    /// Opens another title's page on top of this one (a movie from the collection row). Passes
    /// where focus was, so B lands back on the same poster.
    let onOpenTitle: (String, DetailFocus) -> Void
    /// A short message for the page's toast.
    let onMessage: (String) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var controller: ControllerInput

    @State private var season: Int
    @State private var focus: DetailFocus
    /// The collection poster ↓ returns to.
    @State private var collectionIndex: Int
    /// Screens paged past the last focusable thing with ↓; ↑ pages back the same way.
    @State private var pagedPastEnd = 0
    /// Asks the page to scroll back to whatever has focus.
    @State private var focusScrollTick = 0
    @State private var scroller = PageScroller()

    init(title: MediaTitle, isActive: Bool, initialFocus: DetailFocus? = nil,
         onPlay: @escaping (PlaybackRequest) -> Void,
         onOpenTitle: @escaping (String, DetailFocus) -> Void = { _, _ in },
         onMessage: @escaping (String) -> Void = { _ in },
         onClose: @escaping () -> Void) {
        self.title = title
        self.isActive = isActive
        self.onPlay = onPlay
        self.onOpenTitle = onOpenTitle
        self.onMessage = onMessage
        self.onClose = onClose
        _season = State(initialValue: title.seasonNumbers.first ?? 1)
        let start = initialFocus ?? .play
        _focus = State(initialValue: start)
        if case .collection(let index) = start {
            _collectionIndex = State(initialValue: index)
        } else {
            _collectionIndex = State(initialValue: 0)
        }
    }

    private var seasonEpisodes: [EpisodeInfo] { title.episodes(inSeason: season) }
    private var resume: ResumeTarget? { media.resumeTarget(for: title) }
    private var collectionEntries: [CollectionEntry] { media.collectionEntries(for: title) }
    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        let entries = collectionEntries

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width

            ZStack(alignment: .topTrailing) {
                HeroBackdrop(backdrop: Backdrop(
                    id: "detail-\(title.id)",
                    image: nil,
                    url: TMDBImage.url(title.backdropPath, size: "w1280")
                ), section: .watch)

                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            // The backdrop shows through here; ↑ back to Play returns to the very top.
                            Color.clear
                                .frame(height: portrait ? size.height * 0.18 : size.height * 0.22)
                                .id("top")
                            header(hasCollectionRow: !entries.isEmpty)
                            if title.kind == .show {
                                seasonPicker
                                episodeList(width: size.width)
                            }
                            if !entries.isEmpty {
                                collectionRow(entries, width: size.width)
                                    .id("collection")
                            }
                            if !title.cast.isEmpty { castRow }
                            if title.files.count > 1 { versions }
                        }
                        .padding(.horizontal, 32)
                        .padding(.bottom, 48)
                        .background(PageScrollerAnchor(scroller: scroller))
                    }
                    .onChange(of: focus) { _, newValue in
                        pagedPastEnd = 0
                        if case .collection(let index) = newValue { collectionIndex = index }
                        scroll(to: newValue, proxy: proxy)
                    }
                    .onChange(of: focusScrollTick) { _, _ in
                        scroll(to: focus, proxy: proxy)
                    }
                    .task {
                        // Coming back from a collection movie: bring its poster back into view.
                        guard focus != .play else { return }
                        try? await Task.sleep(nanoseconds: 80_000_000)
                        scroll(to: focus, proxy: proxy, animated: false)
                    }
                }

                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .padding(20)
            }
        }
        .foregroundStyle(Theme.text)
        .onReceive(controller.events) { button in
            if isActive { handle(button) }
        }
        .onReceive(controller.rightStick) { frame in
            if isActive { scroller.apply(frame) }
        }
        .task(id: title.id) {
            // Older movies learn their collection here if the background pass hasn't got to them.
            await media.prepareCollection(for: title)
        }
    }

    private func scroll(to target: DetailFocus, proxy: ScrollViewProxy, animated: Bool = true) {
        let episodes = seasonEpisodes
        let move = {
            switch target {
            case .play:
                proxy.scrollTo("top", anchor: .top)
            case .episode(let index):
                if episodes.indices.contains(index) { proxy.scrollTo(episodes[index].id, anchor: .center) }
            case .collection:
                proxy.scrollTo("collection", anchor: .center)
            }
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) { move() }
        } else {
            move()
        }
    }

    // MARK: Sections

    private func header(hasCollectionRow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TitleLogo(title: title, maxHeight: 100, fontSize: 44)
            if !title.metaLine.isEmpty {
                Text(title.metaLine)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.85))
            }
            if !title.genres.isEmpty {
                GlassEffectContainer(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach(title.genres.prefix(4), id: \.self) { genre in
                            Text(genre)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .glassEffect(.regular, in: .capsule)
                        }
                    }
                }
            }
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { playResume() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text(resume?.buttonLabel ?? "Play")
                            ButtonGlyph("A")
                        }
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onProminent)
                        .padding(.horizontal, 6)
                    }
                    .prominentGlassButton()
                    .controlSize(.large)
                    .overlay {
                        // A ring just outside the button, since the button itself is text-colored.
                        Capsule()
                            .strokeBorder(Theme.focus, lineWidth: focus == .play && controllerConnected ? 2 : 0)
                            .padding(-5)
                    }

                    if let resume, resume.fraction > 0 {
                        Button {
                            media.clearProgress(for: title)
                        } label: {
                            Label("Start over", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            }
            if let resume, resume.fraction > 0 {
                ProgressBar(fraction: resume.fraction)
                    .frame(width: 220, height: 4)
            }
            if let tagline = title.tagline, !tagline.isEmpty {
                Text(tagline)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .italic()
                    .foregroundStyle(Theme.text.opacity(0.8))
            }
            if let overview = title.overview, !overview.isEmpty {
                Text(overview)
                    .font(.system(size: 16, weight: .regular, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .frame(maxWidth: 640, alignment: .leading)
            }
            crewLines
            // The collection row below names the collection; without one (nothing else from it
            // is known yet), a line says which collection this is.
            if !hasCollectionRow, let name = media.collectionName(for: title) {
                (Text("Part of ").foregroundStyle(Theme.text.opacity(0.6)) + Text(name))
                    .font(.system(size: 14, weight: .medium, design: .rounded))
            }
        }
    }

    @ViewBuilder
    private var crewLines: some View {
        let grouped = Dictionary(grouping: title.crew, by: \.role)
        let order = ["Creator", "Director", "Screenplay", "Writer", "Story", "Novel", "Original Music Composer", "Executive Producer"]
        let labels = ["Creator": "Created by", "Director": "Director", "Screenplay": "Screenplay", "Writer": "Writers",
                      "Story": "Story", "Novel": "Based on the novel by", "Original Music Composer": "Music",
                      "Executive Producer": "Executive producers"]
        VStack(alignment: .leading, spacing: 4) {
            ForEach(order.filter { grouped[$0] != nil }, id: \.self) { role in
                let names = (grouped[role] ?? []).prefix(4).map(\.name).joined(separator: ", ")
                (Text("\(labels[role] ?? role): ").foregroundStyle(Theme.text.opacity(0.6)) + Text(names))
                    .font(.system(size: 14, weight: .medium, design: .rounded))
            }
        }
    }

    private var seasonPicker: some View {
        let seasons = title.seasonNumbers
        return ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if controllerConnected && seasons.count > 1 { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                    ForEach(seasons, id: \.self) { number in
                        let active = number == season
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { season = number }
                            focus = .episode(0)
                        } label: {
                            Text("Season \(number)")
                                .font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .pill(active: active)
                        }
                        .buttonStyle(.plain)
                    }
                    if controllerConnected && seasons.count > 1 { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                }
                .padding(.vertical, 4)
            }
        }
        .scrollClipDisabled()
    }

    private func episodeList(width: CGFloat) -> some View {
        let stillWidth = min(240, width * 0.28)
        return LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(Array(seasonEpisodes.enumerated()), id: \.element.id) { index, episode in
                EpisodeRow(
                    episode: episode,
                    stillWidth: stillWidth,
                    progress: episode.file.flatMap { media.savedProgress(for: $0) },
                    focused: focus == .episode(index)
                )
                .id(episode.id)
                .onTapGesture {
                    focus = .episode(index)
                    play(episode)
                }
            }
        }
    }

    /// The other movies in the collection, in release order. The ones in your library open their
    /// page; the rest are dimmed.
    private func collectionRow(_ entries: [CollectionEntry], width: CGFloat) -> some View {
        let posterWidth = min(max(width * 0.12, 96), 132)
        let focusedIndex: Int? = {
            if case .collection(let index) = focus { return index }
            return nil
        }()
        return VStack(alignment: .leading, spacing: 10) {
            Text(media.collectionName(for: title) ?? "Collection")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            CollectionPoster(entry: entry, width: posterWidth, focused: index == focusedIndex)
                                .id(entry.id)
                                .onTapGesture {
                                    focus = .collection(index)
                                    open(entry, at: index)
                                }
                        }
                    }
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
                .onAppear {
                    if let index = focusedIndex, entries.indices.contains(index) {
                        proxy.scrollTo(entries[index].id, anchor: UnitPoint(x: 0.1, y: 0.5))
                    }
                }
                .onChange(of: focusedIndex) { _, index in
                    guard let index, entries.indices.contains(index) else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                        proxy.scrollTo(entries[index].id, anchor: UnitPoint(x: 0.1, y: 0.5))
                    }
                }
            }
        }
    }

    private var castRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Cast")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(title.cast) { person in
                        VStack(spacing: 6) {
                            ZStack {
                                Circle().fill(Theme.text.opacity(0.12))
                                if let url = TMDBImage.url(person.profilePath, size: "w185") {
                                    AsyncImage(url: url) { phase in
                                        if let image = phase.image {
                                            image.resizable().scaledToFill()
                                        } else {
                                            Image(systemName: "person.fill").font(.system(size: 30)).opacity(0.5)
                                        }
                                    }
                                } else {
                                    Image(systemName: "person.fill").font(.system(size: 30)).opacity(0.5)
                                }
                            }
                            .frame(width: 84, height: 84)
                            .clipShape(Circle())
                            Text(person.name)
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            if !person.role.isEmpty {
                                Text(person.role)
                                    .font(.system(size: 12, weight: .regular, design: .rounded))
                                    .foregroundStyle(Theme.text.opacity(0.65))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .frame(width: 100)
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollClipDisabled()
        }
    }

    private var versions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Versions")
                .font(.system(size: 20, weight: .bold, design: .rounded))
            ForEach(title.files.sorted { $0.size > $1.size }) { file in
                Button {
                    onPlay(PlaybackRequest(file: file, heading: title.title, subheading: nil, startAt: 0))
                } label: {
                    HStack {
                        Image(systemName: "play.circle")
                        Text(file.name).lineLimit(1)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))
                            .foregroundStyle(Theme.text.opacity(0.6))
                    }
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .glassEffect(.regular, in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: Actions

    private func playResume() {
        guard let target = resume else { return }
        Haptics.launch()
        onPlay(media.request(for: target, in: title))
    }

    private func play(_ episode: EpisodeInfo) {
        guard let request = media.request(for: episode, in: title) else { return }
        Haptics.launch()
        onPlay(request)
    }

    /// A collection poster: its page if it's in your library, otherwise a short note.
    private func open(_ entry: CollectionEntry, at index: Int) {
        if let id = entry.libraryTitleID {
            Haptics.select()
            onOpenTitle(id, .collection(index))
        } else {
            Haptics.bump()
            onMessage("\(entry.title) isn't in your library.")
        }
    }

    private func close() {
        Haptics.back()
        onClose()
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        let episodes = seasonEpisodes
        let entries = collectionEntries
        switch button {
        case .b:
            close()
        case .a:
            switch focus {
            case .play:
                playResume()
            case .episode(let index):
                if episodes.indices.contains(index) { play(episodes[index]) } else { playResume() }
            case .collection(let index):
                if entries.indices.contains(index) { open(entries[index], at: index) }
            }
        case .up:
            moveUp(episodes: episodes, entries: entries)
        case .down:
            moveDown(episodes: episodes, entries: entries)
        case .left, .right:
            if case .collection(let index) = focus {
                let next = min(max(index + (button == .left ? -1 : 1), 0), max(entries.count - 1, 0))
                if next != index { focus = .collection(next); Haptics.tick() } else { Haptics.bump() }
            } else {
                switchSeason(by: button == .left ? -1 : 1)
            }
        case .l1, .r1:
            switchSeason(by: button == .l1 ? -1 : 1)
        default:
            break
        }
    }

    private func next(after current: DetailFocus, episodes: [EpisodeInfo], entries: [CollectionEntry]) -> DetailFocus? {
        let collection: DetailFocus? = entries.isEmpty ? nil : .collection(min(collectionIndex, entries.count - 1))
        switch current {
        case .play:
            return episodes.isEmpty ? collection : .episode(0)
        case .episode(let index):
            return index + 1 < episodes.count ? .episode(index + 1) : collection
        case .collection:
            return nil
        }
    }

    private func previous(before current: DetailFocus, episodes: [EpisodeInfo]) -> DetailFocus? {
        switch current {
        case .play:
            return nil
        case .episode(let index):
            return index > 0 ? .episode(index - 1) : .play
        case .collection:
            return episodes.isEmpty ? .play : .episode(episodes.count - 1)
        }
    }

    /// ↓: the next thing that takes focus; past the last one, a screen of the page at a time.
    private func moveDown(episodes: [EpisodeInfo], entries: [CollectionEntry]) {
        if pagedPastEnd == 0, let target = next(after: focus, episodes: episodes, entries: entries) {
            focus = target
            Haptics.tick()
        } else if scroller.page(1) {
            pagedPastEnd += 1
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    /// ↑: back up the screens ↓ paged through, then the previous thing that takes focus. On Play
    /// with the page scrolled down (by the right stick), back to the top.
    private func moveUp(episodes: [EpisodeInfo], entries: [CollectionEntry]) {
        if pagedPastEnd > 0 {
            pagedPastEnd -= 1
            if pagedPastEnd == 0 { focusScrollTick += 1 } else { scroller.page(-1) }
            Haptics.tick()
        } else if let target = previous(before: focus, episodes: episodes) {
            focus = target
            Haptics.tick()
        } else if !scroller.isAtTop {
            focusScrollTick += 1
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    private func switchSeason(by delta: Int) {
        let seasons = title.seasonNumbers
        guard title.kind == .show, seasons.count > 1, let i = seasons.firstIndex(of: season) else { return }
        let next = min(max(i + delta, 0), seasons.count - 1)
        if next != i {
            withAnimation(.easeInOut(duration: 0.2)) { season = seasons[next] }
            if case .episode = focus { focus = .episode(0) }
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }
}

/// A poster in a movie page's collection row. Parts that aren't in your library are dimmed and
/// say so.
private struct CollectionPoster: View {
    let entry: CollectionEntry
    let width: CGFloat
    let focused: Bool

    private var height: CGFloat { width * 1.5 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                LinearGradient(colors: [Theme.tile, Theme.tileDeep], startPoint: .top, endPoint: .bottom)
                if let url = TMDBImage.url(entry.posterPath, size: "w342") {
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
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .saturation(entry.inLibrary ? 1 : 0)
            .opacity(entry.inLibrary ? 1 : 0.42)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
            }
            .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.2), radius: focused ? 14 : 5, y: 4)
            // Visual only: scaleEffect never changes the row's layout.
            .scaleEffect(focused ? 1.06 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .foregroundStyle(Theme.text.opacity(entry.inLibrary ? 1 : 0.6))
                Text(caption)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(entry.inLibrary ? 0.65 : 0.5))
                    .lineLimit(2)
            }
            .frame(width: width, height: 52, alignment: .topLeading)
        }
        .contentShape(Rectangle())
    }

    private var caption: String {
        if entry.inLibrary { return entry.year.map { String($0) } ?? "In your library" }
        return "Not in your library"
    }

    private var placeholder: some View {
        Text(entry.title)
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .padding(8)
    }
}

private struct EpisodeRow: View {
    let episode: EpisodeInfo
    let stillWidth: CGFloat
    let progress: WatchProgress?
    let focused: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                Theme.text.opacity(0.08)
                if let url = TMDBImage.url(episode.stillPath, size: "w300") {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFill() } else { Theme.text.opacity(0.08) }
                    }
                }
                Image(systemName: "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .padding(8)
                    .glassEffect(.regular, in: .circle)
                    .padding(8)
                if let progress, progress.fraction > 0.01 {
                    ProgressBar(fraction: progress.fraction)
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 4)
                }
            }
            .frame(width: stillWidth, height: stillWidth * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("\(episode.episode). \(episode.displayName)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if let runtime = episode.runtime, runtime > 0 {
                        Text(MediaTitle.formatRuntime(runtime))
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.65))
                    }
                }
                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                        .lineLimit(3)
                }
            }
        }
        .padding(10)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.text.opacity(focused ? 0.16 : 0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.text.opacity(focused ? 0.7 : 0), lineWidth: 2)
        }
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.15), value: focused)
    }
}

struct ProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.progressTrack)
                Capsule().fill(Theme.progress).frame(width: g.size.width * min(max(fraction, 0), 1))
            }
        }
    }
}
