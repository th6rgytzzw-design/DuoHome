import SwiftUI

/// A movie or show page: artwork, info, seasons and episodes, cast and crew.
struct MediaDetailView: View {
    let title: MediaTitle
    let isActive: Bool
    let onPlay: (PlaybackRequest) -> Void
    let onClose: () -> Void

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var controller: ControllerInput

    @State private var season: Int
    /// -1 is the Play button; 0... are episodes in the current season.
    @State private var focus = -1

    init(title: MediaTitle, isActive: Bool, onPlay: @escaping (PlaybackRequest) -> Void, onClose: @escaping () -> Void) {
        self.title = title
        self.isActive = isActive
        self.onPlay = onPlay
        self.onClose = onClose
        _season = State(initialValue: title.seasonNumbers.first ?? 1)
    }

    private var seasonEpisodes: [EpisodeInfo] { title.episodes(inSeason: season) }
    private var resume: ResumeTarget? { media.resumeTarget(for: title) }

    var body: some View {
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
                            Spacer(minLength: portrait ? size.height * 0.18 : size.height * 0.22)
                            header
                                .id("top")
                            if title.kind == .show {
                                seasonPicker
                                episodeList(width: size.width)
                            }
                            if !title.cast.isEmpty { castRow }
                            if title.files.count > 1 { versions }
                        }
                        .padding(.horizontal, 32)
                        .padding(.bottom, 48)
                    }
                    .onChange(of: focus) { _, newValue in
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if newValue < 0 {
                                proxy.scrollTo("top", anchor: .top)
                            } else if seasonEpisodes.indices.contains(newValue) {
                                proxy.scrollTo(seasonEpisodes[newValue].id, anchor: .center)
                            }
                        }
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
    }

    // MARK: Sections

    private var header: some View {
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
                            .strokeBorder(Theme.focus, lineWidth: focus == -1 && controller.controllerName != nil ? 2 : 0)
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
            collectionLine
        }
    }

    /// Collection rows left the main page in Phase 7; a movie's page still says which
    /// collection it belongs to and which other parts are in the library.
    @ViewBuilder
    private var collectionLine: some View {
        if let collection = title.collection {
            let others = media.titles
                .filter { $0.collection == collection && $0.id != title.id }
                .sorted { ($0.year ?? 0) < ($1.year ?? 0) }
            VStack(alignment: .leading, spacing: 4) {
                (Text("Part of ").foregroundStyle(Theme.text.opacity(0.6)) + Text(collection))
                if !others.isEmpty {
                    (Text("Also in your library: ").foregroundStyle(Theme.text.opacity(0.6))
                        + Text(others.map { other in other.year.map { "\(other.title) (\($0))" } ?? other.title }.joined(separator: ", ")))
                        .lineLimit(2)
                }
            }
            .font(.system(size: 14, weight: .medium, design: .rounded))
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
                    if controller.controllerName != nil && seasons.count > 1 { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                    ForEach(seasons, id: \.self) { number in
                        let active = number == season
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) { season = number }
                            focus = 0
                        } label: {
                            Text("Season \(number)")
                                .font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .pill(active: active)
                        }
                        .buttonStyle(.plain)
                    }
                    if controller.controllerName != nil && seasons.count > 1 { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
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
                    focused: index == focus
                )
                .id(episode.id)
                .onTapGesture {
                    focus = index
                    play(episode)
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

    private func close() {
        Haptics.back()
        onClose()
    }

    private func handle(_ button: PadButton) {
        let episodes = seasonEpisodes
        let seasons = title.seasonNumbers
        switch button {
        case .b:
            close()
        case .a:
            if focus >= 0, episodes.indices.contains(focus) { play(episodes[focus]) } else { playResume() }
        case .up:
            if focus >= 0 { focus -= 1; Haptics.tick() } else { Haptics.bump() }
        case .down:
            if focus + 1 < episodes.count { focus += 1; Haptics.tick() } else { Haptics.bump() }
        case .left, .right, .l1, .r1:
            guard title.kind == .show, seasons.count > 1, let i = seasons.firstIndex(of: season) else { return }
            let delta = (button == .left || button == .l1) ? -1 : 1
            let next = min(max(i + delta, 0), seasons.count - 1)
            if next != i {
                withAnimation(.easeInOut(duration: 0.2)) { season = seasons[next] }
                focus = focus >= 0 ? 0 : -1
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        default:
            break
        }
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
