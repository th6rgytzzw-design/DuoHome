import SwiftUI
import UIKit

/// Where the controller is on a movie or show page.
enum DetailFocus: Hashable {
    /// The Play / Resume button.
    case play
    /// An episode in the current season.
    case episode(Int)
    /// A poster in the collection row (other movies in the same series).
    case collection(Int)
    /// Open on Letterboxd, → from Play on a movie.
    case letterboxd
}

/// A movie or show page: artwork, info, seasons and episodes, the rest of the collection,
/// cast and crew.
///
/// With a controller: ↑/↓ move between Play, the episodes and the collection row, and past the
/// last of them ↓ scrolls a screen at a time (↑ comes back). The right stick scrolls the page
/// freely, so the cast, crew and versions can be reached too. X downloads what's highlighted
/// (the movie, an episode, or on a show's Play button the whole season), and pauses or carries
/// on a download in progress; Y twice removes a download.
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
    @EnvironmentObject private var nav: NavState
    @ObservedObject private var letterboxd = Letterboxd.shared

    @State private var season: Int
    @State private var focus: DetailFocus
    /// The collection poster ↓ returns to.
    @State private var collectionIndex: Int
    /// Screens paged past the last focusable thing with ↓; ↑ pages back the same way.
    @State private var pagedPastEnd = 0
    /// Asks the page to scroll back to whatever has focus.
    @State private var focusScrollTick = 0
    @State private var scroller = PageScroller()
    /// Y was pressed once on this download; a second Y removes it.
    @State private var removeArmed: String?
    @State private var removeArmTask: Task<Void, Never>?
    /// Downloads the touch Remove button asks about.
    @State private var pendingRemoval: (hrefs: [String], label: String)?
    @State private var showRemoveDialog = false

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
    /// Movies with a TMDB ID can open on Letterboxd.
    private var letterboxdID: Int? { title.kind == .movie ? title.tmdbID : nil }
    private var letterboxdRecord: LetterboxdRecord? { letterboxd.record(for: title) }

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
        .confirmationDialog("Remove the download of \(pendingRemoval?.label ?? "this")?",
                            isPresented: $showRemoveDialog, titleVisibility: .visible) {
            Button("Remove download", role: .destructive) {
                if let removal = pendingRemoval { remove(removal.hrefs, label: removal.label) }
            }
        }
        .onDisappear { removeArmTask?.cancel() }
    }

    private func scroll(to target: DetailFocus, proxy: ScrollViewProxy, animated: Bool = true) {
        let episodes = seasonEpisodes
        let move = {
            switch target {
            case .play, .letterboxd:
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
            infoLine
            if let record = letterboxdRecord, let watched = record.watchedText {
                Text("Watched \(watched)" + (record.rewatch == true ? " (rewatch)" : "") + " · Letterboxd")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.65))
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

                    if title.kind != .show, let file = Downloads.shared.preferredFile(for: title) {
                        DownloadButton(file: file, glyph: controllerConnected && focus == .play ? "X" : nil) {
                            toggleDownload(file, episode: nil)
                        }
                        if Downloads.shared.item(for: file) != nil {
                            Button {
                                askToRemove([file.href], label: title.title)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                        }
                    }

                    if letterboxdID != nil {
                        Button { openLetterboxd() } label: {
                            // The full name where there's room, shorter where there isn't.
                            ViewThatFits(in: .horizontal) {
                                Label("Open on Letterboxd", systemImage: "arrow.up.right.square")
                                Label("Letterboxd", systemImage: "arrow.up.right.square")
                                Image(systemName: "arrow.up.right.square")
                            }
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .accessibilityLabel("Open on Letterboxd")
                        .overlay {
                            Capsule()
                                .strokeBorder(Theme.focus, lineWidth: focus == .letterboxd && controllerConnected ? 2 : 0)
                                .padding(-5)
                        }
                    }
                }
            }
            if let resume, resume.fraction > 0 {
                ProgressBar(fraction: resume.fraction)
                    .frame(width: 220, height: 4)
            }
            if controllerConnected && !title.files.isEmpty || controllerConnected && !title.playableEpisodes.isEmpty {
                HStack(spacing: 14) {
                    Hint(glyph: "X", text: title.kind == .show ? "Download (season, or the episode)" : "Download")
                    Hint(glyph: "Y Y", text: "Remove download")
                    if letterboxdID != nil { Hint(glyph: "→", text: "Letterboxd") }
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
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

    /// The year, certification, length and TMDB rating, then your Letterboxd stars and a heart
    /// if you liked it ("2014 · PG-13 · 2h 49m · ★ 8.4 · You ★★★★½ ♥").
    @ViewBuilder
    private var infoLine: some View {
        let record = letterboxdRecord
        let mine: String? = {
            guard let record else { return nil }
            let parts = [record.stars, record.liked == true ? "♥" : nil].compactMap { $0 }
            return parts.isEmpty ? nil : "You " + parts.joined(separator: " ")
        }()
        if !title.metaLine.isEmpty || mine != nil {
            let meta = Text(title.metaLine).foregroundStyle(Theme.text.opacity(0.85))
            let separator = title.metaLine.isEmpty || mine == nil ? "" : "  ·  "
            (meta + Text(separator).foregroundStyle(Theme.text.opacity(0.85)) + Text(mine ?? "").foregroundStyle(Theme.text))
                .font(.system(size: 15, weight: .semibold, design: .rounded))
        }
    }

    private func openLetterboxd() {
        guard let id = letterboxdID, let url = Letterboxd.filmURL(tmdbID: id) else { return }
        Haptics.select()
        // The Letterboxd app if it's installed (a universal link); otherwise DuoHome's Browser.
        UIApplication.shared.open(url, options: [.universalLinksOnly: true]) { opened in
            if !opened {
                Task { @MainActor in nav.openInBrowser(url) }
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
                    SeasonDownloadButton(title: title, season: season,
                                         glyph: controllerConnected && focus == .play ? "X" : nil) {
                        toggleSeason(season)
                    }
                    if !seasonDownloads(season).isEmpty {
                        Button {
                            askToRemove(seasonDownloads(season), label: "season \(season)")
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.glass)
                    }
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
                .contextMenu {
                    if let file = episode.file {
                        Button {
                            toggleDownload(file, episode: episode)
                        } label: {
                            Label(episodeMenuTitle(file), systemImage: "arrow.down.circle")
                        }
                        if Downloads.shared.item(for: file) != nil {
                            Button(role: .destructive) {
                                remove([file.href], label: episode.code)
                            } label: {
                                Label("Remove download", systemImage: "trash")
                            }
                        }
                    }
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
                HStack(spacing: 8) {
                    Button {
                        onPlay(PlaybackRequest(file: file, heading: title.title, subheading: nil, startAt: 0))
                    } label: {
                        HStack {
                            Image(systemName: "play.circle")
                            Text(file.name).lineLimit(1)
                            Spacer()
                            DownloadMark(file: file, size: 15)
                            Text(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file))
                                .foregroundStyle(Theme.text.opacity(0.6))
                        }
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .glassEffect(.regular, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                    // Each copy can be downloaded on its own (a smaller one saves space).
                    Button {
                        toggleDownload(file, episode: nil)
                    } label: {
                        Image(systemName: Downloads.shared.item(for: file) == nil ? "arrow.down.circle" : "arrow.down.circle.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .padding(8)
                            .glassEffect(.regular, in: .circle)
                    }
                    .buttonStyle(.plain)
                }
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

    // MARK: Downloads

    private enum DownloadTarget {
        case file(MediaFile, EpisodeInfo?)
        case season(Int)
    }

    /// What X and Y act on: the movie, the highlighted episode, or on a show's Play button the
    /// season showing.
    private var focusedDownloadTarget: DownloadTarget? {
        switch focus {
        case .play, .letterboxd:
            if title.kind == .show {
                return title.seasonNumbers.isEmpty ? nil : .season(season)
            }
            return Downloads.shared.preferredFile(for: title).map { DownloadTarget.file($0, nil) }
        case .episode(let index):
            let episodes = seasonEpisodes
            guard episodes.indices.contains(index), let file = episodes[index].file else { return nil }
            return .file(file, episodes[index])
        case .collection:
            return nil
        }
    }

    private func downloadFocused() {
        switch focusedDownloadTarget {
        case .file(let file, let episode)?: toggleDownload(file, episode: episode)
        case .season(let number)?: toggleSeason(number)
        case nil: Haptics.bump()
        }
    }

    private func episodeMenuTitle(_ file: MediaFile) -> String {
        switch Downloads.shared.item(for: file)?.state {
        case nil: return "Download episode"
        case .queued?, .downloading?: return "Pause download"
        case .paused?, .failed?: return "Carry on downloading"
        case .done?: return "Downloaded"
        }
    }

    /// Downloads a file, or pauses or carries on one that has started.
    private func toggleDownload(_ file: MediaFile, episode: EpisodeInfo?) {
        let downloads = Downloads.shared
        let name = episode?.code ?? title.title
        switch downloads.item(for: file)?.state {
        case nil:
            Haptics.select()
            let title = self.title
            Task { @MainActor in
                if let problem = await downloads.download(file, title: title, episode: episode) {
                    onMessage(problem)
                } else {
                    onMessage("Downloading \(name) (\(ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)))")
                }
            }
        case .queued?, .downloading?:
            Haptics.select()
            Task { @MainActor in await downloads.pause(file.href) }
            onMessage("Paused \(name)")
        case .paused?, .failed?:
            Haptics.select()
            Task { @MainActor in await downloads.resume(file.href) }
            onMessage("Downloading \(name) again")
        case .done?:
            Haptics.bump()
            onMessage(controllerConnected ? "\(name) is downloaded. Press Y twice to remove it." : "\(name) is downloaded.")
        }
    }

    /// The season's episodes that aren't downloaded start (paused ones carry on); if they're
    /// all on their way, they pause.
    private func toggleSeason(_ number: Int) {
        let downloads = Downloads.shared
        let files = title.episodes(inSeason: number).compactMap(\.file)
        guard !files.isEmpty else { Haptics.bump(); return }
        let states = files.map { downloads.item(for: $0)?.state }
        let waiting = states.filter { $0 == nil || $0 == .paused || $0 == .failed }.count
        if waiting > 0 {
            Haptics.select()
            let title = self.title
            Task { @MainActor in
                if let problem = await downloads.download(season: number, of: title) {
                    onMessage(problem)
                } else {
                    onMessage("Downloading season \(number): \(waiting) \(waiting == 1 ? "episode" : "episodes")")
                }
            }
        } else if states.contains(where: { $0 == .queued || $0 == .downloading }) {
            Haptics.select()
            Task { @MainActor in
                for file in files where downloads.item(for: file)?.isActive == true {
                    await downloads.pause(file.href)
                }
            }
            onMessage("Paused season \(number)")
        } else {
            Haptics.bump()
            onMessage(controllerConnected ? "Season \(number) is downloaded. Press Y twice to remove it." : "Season \(number) is downloaded.")
        }
    }

    /// The season's downloads (finished or not).
    private func seasonDownloads(_ number: Int) -> [String] {
        title.episodes(inSeason: number).compactMap(\.file)
            .filter { Downloads.shared.item(for: $0) != nil }
            .map(\.href)
    }

    /// Y: the first press asks, a second within three seconds removes.
    private func removeFocused() {
        let downloads = Downloads.shared
        let key: String
        let hrefs: [String]
        let label: String
        switch focusedDownloadTarget {
        case .file(let file, let episode)?:
            key = file.href
            hrefs = downloads.item(for: file) != nil ? [file.href] : []
            label = episode?.code ?? title.title
        case .season(let number)?:
            key = "season-\(number)"
            hrefs = seasonDownloads(number)
            label = "season \(number)"
        case nil:
            Haptics.bump()
            return
        }
        guard !hrefs.isEmpty else {
            Haptics.bump()
            onMessage("Nothing downloaded here")
            return
        }
        if removeArmed == key {
            removeArmTask?.cancel()
            removeArmed = nil
            remove(hrefs, label: label)
        } else {
            Haptics.tick()
            removeArmed = key
            let bytes = hrefs.compactMap { downloads.items[$0] }.reduce(Int64(0)) { $0 + max($1.totalBytes, $1.file.size) }
            onMessage("Press Y again to remove \(label) (\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)))")
            removeArmTask?.cancel()
            removeArmTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                if !Task.isCancelled { removeArmed = nil }
            }
        }
    }

    private func askToRemove(_ hrefs: [String], label: String) {
        pendingRemoval = (hrefs, label)
        showRemoveDialog = true
    }

    private func remove(_ hrefs: [String], label: String) {
        Haptics.select()
        Task { @MainActor in
            for href in hrefs { await Downloads.shared.remove(href) }
        }
        onMessage("Removed the download of \(label)")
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
            case .letterboxd:
                openLetterboxd()
            }
        case .up:
            moveUp(episodes: episodes, entries: entries)
        case .down:
            moveDown(episodes: episodes, entries: entries)
        case .right where focus == .play && letterboxdID != nil:
            focus = .letterboxd
            Haptics.tick()
        case .left where focus == .letterboxd:
            focus = .play
            Haptics.tick()
        case .right where focus == .letterboxd:
            Haptics.bump()
        case .left, .right:
            if case .collection(let index) = focus {
                let next = min(max(index + (button == .left ? -1 : 1), 0), max(entries.count - 1, 0))
                if next != index { focus = .collection(next); Haptics.tick() } else { Haptics.bump() }
            } else {
                switchSeason(by: button == .left ? -1 : 1)
            }
        case .l1, .r1:
            switchSeason(by: button == .l1 ? -1 : 1)
        case .x:
            downloadFocused()
        case .y:
            removeFocused()
        default:
            break
        }
    }

    private func next(after current: DetailFocus, episodes: [EpisodeInfo], entries: [CollectionEntry]) -> DetailFocus? {
        let collection: DetailFocus? = entries.isEmpty ? nil : .collection(min(collectionIndex, entries.count - 1))
        switch current {
        case .play, .letterboxd:
            return episodes.isEmpty ? collection : .episode(0)
        case .episode(let index):
            return index + 1 < episodes.count ? .episode(index + 1) : collection
        case .collection:
            return nil
        }
    }

    private func previous(before current: DetailFocus, episodes: [EpisodeInfo]) -> DetailFocus? {
        switch current {
        case .play, .letterboxd:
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
                    if let file = episode.file {
                        DownloadMark(file: file, size: 16)
                    }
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

/// Download / Downloading 34% / Paused / Downloaded, for a movie.
private struct DownloadButton: View {
    let file: MediaFile
    let glyph: String?
    let action: () -> Void

    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        let item = downloads.item(for: file)
        Button(action: action) {
            HStack(spacing: 8) {
                icon(item)
                Text(label(item))
                    .monospacedDigit()
                    .lineLimit(1)
                if let glyph { ButtonGlyph(glyph) }
            }
            .font(.system(size: 15, weight: .semibold, design: .rounded))
        }
        .buttonStyle(.glass)
        .controlSize(.large)
    }

    @ViewBuilder
    private func icon(_ item: DownloadItem?) -> some View {
        if let item {
            switch item.state {
            case .queued, .downloading: DownloadRing(fraction: downloads.fraction(for: item), size: 16)
            case .paused: Image(systemName: "pause.circle")
            case .failed: Image(systemName: "arrow.clockwise.circle")
            case .done: Image(systemName: "checkmark.circle.fill")
            }
        } else {
            Image(systemName: "arrow.down.circle")
        }
    }

    private func label(_ item: DownloadItem?) -> String {
        guard let item else {
            return "Download · " + ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)
        }
        let percent = Int((downloads.fraction(for: item) * 100).rounded(.down))
        switch item.state {
        case .queued: return item.attempts > 0 ? "Retrying · \(percent)%" : "Waiting"
        case .downloading: return "Downloading \(percent)%"
        case .paused: return "Paused \(percent)%"
        case .failed: return "Retry download"
        case .done: return "Downloaded"
        }
    }
}

/// The season's download button, next to the season pills.
private struct SeasonDownloadButton: View {
    let title: MediaTitle
    let season: Int
    let glyph: String?
    let action: () -> Void

    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        let files = title.episodes(inSeason: season).compactMap(\.file)
        let items = files.compactMap { downloads.item(for: $0) }
        let done = items.filter { $0.state == .done }.count
        let active = items.filter(\.isActive)
        Button(action: action) {
            HStack(spacing: 6) {
                if !active.isEmpty {
                    DownloadRing(fraction: fraction(items), size: 14, lineWidth: 2)
                } else {
                    Image(systemName: done == files.count && !files.isEmpty ? "checkmark.circle.fill" : "arrow.down.circle")
                }
                Text(label(total: files.count, done: done, active: active.count, items: items))
                    .monospacedDigit()
                    .lineLimit(1)
                if let glyph { ButtonGlyph(glyph) }
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect(.regular, in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func fraction(_ items: [DownloadItem]) -> Double {
        var done: Double = 0
        var total: Double = 0
        for item in items {
            let size = Double(max(item.totalBytes, item.file.size, 1))
            total += size
            done += size * downloads.fraction(for: item)
        }
        return total > 0 ? done / total : 0
    }

    private func label(total: Int, done: Int, active: Int, items: [DownloadItem]) -> String {
        if total > 0 && done == total { return "Season downloaded" }
        if active > 0 { return "Downloading \(done) of \(total) · \(Int((fraction(items) * 100).rounded(.down)))%" }
        if items.isEmpty {
            let bytes = title.episodes(inSeason: season).compactMap(\.file).reduce(Int64(0)) { $0 + max($1.size, 0) }
            return "Download season · " + ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        return "\(done) of \(total) downloaded · Download the rest"
    }
}
