import MediaPlayer
import SwiftUI

/// The Music section: a big Now Playing card plus your playlists and recently added albums.
struct MusicView: View {
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.displayKind) private var display

    @State private var rowIndex = 0
    @State private var columns: [Int: Int] = [:]
    /// The playlist or album whose songs are showing in the floating window.
    @State private var openItem: MusicShelfItem?
    @State private var windowTracks: [MPMediaItem] = []
    @State private var trackFocus = 0
    @State private var isPortrait = false

    private var shelves: [(title: String, items: [MusicShelfItem])] {
        var result: [(title: String, items: [MusicShelfItem])] = []
        if !music.playlists.isEmpty { result.append(("Playlists", music.playlists)) }
        if !music.albums.isEmpty { result.append(("Recently Added", music.albums)) }
        return result
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            // Stacked: in portrait, and on the outer display (Phase 17a), where Recently Played
            // joins the shelves instead of sitting beside Now Playing.
            let portrait = size.height > size.width || display == .outer

            Group {
                if !music.isAuthorized {
                    accessCard
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if portrait {
                    VStack(alignment: .leading, spacing: 18) {
                        NowPlayingCard(artSize: min(size.width * 0.42, 220), compact: true)
                            .padding(.horizontal, 28)
                        shelfStack(cardSize: size.width * 0.3)
                    }
                } else {
                    // Phase 15: a Now Playing card with Recently Played beside it, then the shelves.
                    let layout = ConsoleLayout(size: size, display: display)
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: layout.gap) {
                            MusicHeroCard(onSearch: { openSearch() })
                                .frame(width: layout.heroWidth, height: layout.heroHeight)
                            recentPanel
                                .frame(width: layout.panelWidth, height: layout.heroHeight)
                        }
                        .padding(.horizontal, layout.margin)
                        .padding(.bottom, 12)
                        shelfStack(cardSize: min(size.height * 0.2, 150))
                            .padding(.leading, layout.margin - 4)
                            .frame(maxHeight: .infinity)
                        HintLine(hints: [("A", "Songs"), ("Y", "Play / Pause"), ("L1 R1", "Skip"), ("R3", "Search")],
                                 controllerConnected: controller.controllerName != nil)
                            .frame(height: layout.hintHeight)
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .task(id: portrait) { isPortrait = portrait }
        }
        .overlay(alignment: .topTrailing) {
            if music.isAuthorized, let size = portraitSearchSpot {
                Button { openSearch() } label: {
                    Label("Search", systemImage: "magnifyingglass")
                        .font(.themed(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }
                .buttonStyle(.glass)
                .padding(.trailing, size)
            }
        }
        .overlay {
            if let openItem {
                TrackListWindow(
                    item: openItem,
                    tracks: windowTracks,
                    focus: trackFocus,
                    nowPlayingID: music.nowPlayingItemID,
                    isPlaying: music.isPlaying,
                    controllerConnected: controller.controllerName != nil,
                    onPlay: { playTrack(at: $0) },
                    onShuffle: { shuffleOpenItem() },
                    onClose: { closeTracks() }
                )
                .transition(.scale(scale: 0.94).combined(with: .opacity))
            }
        }
        .onReceive(nav.sectionEvents) { handle($0) }
        .onAppear {
            music.refresh()
            music.loadLibrary()
            updateBackdrop()
        }
        .onChange(of: music.nowPlaying) { _, _ in updateBackdrop() }
    }

    /// In portrait the Search button sits top right (in landscape it's on the Now Playing card).
    private var portraitSearchSpot: CGFloat? { isPortrait ? 28 : nil }

    /// Recently played playlists and albums, beside the Now Playing card.
    private var recentPanel: some View {
        SidePanel(title: "Recently Played") {
            if music.recent.isEmpty {
                Text("Playlists and albums you play show up here.")
                    .font(.themed(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.72))
                    .padding(.horizontal, 4)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(music.recent.prefix(6)) { item in
                            Button {
                                music.play(item)
                                nav.showToast("Playing \(item.name)")
                                Haptics.select()
                            } label: {
                                HStack(spacing: 10) {
                                    ZStack {
                                        Theme.tileDeep
                                        if let art = item.artwork {
                                            Image(uiImage: art).resizable().scaledToFill()
                                        } else {
                                            Image(systemName: "music.note.list").foregroundStyle(Theme.text.opacity(0.5))
                                        }
                                    }
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.themed(size: 14, weight: .semibold))
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(.themed(size: 12, weight: .medium))
                                            .foregroundStyle(Theme.text.opacity(0.66))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onAppear { music.loadRecent() }
    }

    private func updateBackdrop() {
        nav.backdrop = Backdrop(
            id: "music-\(music.nowPlaying?.id ?? "none")-\(music.nowPlaying?.artwork != nil)",
            image: music.nowPlaying?.artwork,
            url: nil
        )
    }

    private var accessCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "music.note.house.fill")
                .font(.themed(size: 40, weight: .semibold))
            Text("Connect Apple Music")
                .font(.themed(size: 28, weight: .heavy, design: .rounded))
            Text(music.authorization == .denied
                 ? "Access is turned off. Turn on Media & Apple Music for DuoHome in the Settings app."
                 : "Let DuoHome see what's playing and control the Music app with your controller.")
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 520, alignment: .leading)
            if music.authorization == .denied {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Text("Open Settings").foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            } else {
                Button {
                    music.requestAccess()
                } label: {
                    Label("Allow access", systemImage: "checkmark.circle.fill")
                        .font(.themed(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            }
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: 600, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.top, 20)
    }

    private func shelfStack(cardSize: CGFloat) -> some View {
        let shelves = self.shelves
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                if shelves.isEmpty {
                    Text("Your playlists and albums will show up here.")
                        .font(.themed(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                        .padding(.horizontal, 28)
                }
                ForEach(Array(shelves.enumerated()), id: \.offset) { index, shelf in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(shelf.title)
                            .font(.themed(size: 20, weight: .semibold))
                            .foregroundStyle(index == rowIndex ? Theme.text : Theme.text.opacity(0.75))
                            .padding(.horizontal, 4)
                        ScrollViewReader { proxy in
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(Array(shelf.items.enumerated()), id: \.element.id) { itemIndex, item in
                                        MusicCard(item: item, size: cardSize,
                                                  focused: index == rowIndex && itemIndex == (columns[index] ?? 0))
                                            .id(item.id)
                                            .onTapGesture {
                                                rowIndex = index
                                                columns[index] = itemIndex
                                                openTracks(for: item)
                                            }
                                    }
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 4)
                                .padding(.trailing, 28)
                            }
                            .scrollClipDisabled()
                            .onChange(of: columns[index] ?? 0) { _, newValue in
                                guard shelf.items.indices.contains(newValue) else { return }
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                                    proxy.scrollTo(shelf.items[newValue].id, anchor: UnitPoint(x: 0.05, y: 0.5))
                                }
                            }
                        }
                    }
                }
                if controller.controllerName != nil && portraitSearchSpot != nil {
                    HStack(spacing: 16) {
                        Hint(glyph: "A", text: "Songs")
                        Hint(glyph: "Y", text: "Pause")
                        Hint(glyph: "L1", text: "Previous")
                        Hint(glyph: "R1", text: "Next")
                    }
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.85))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .glassEffect(Theme.glass, in: .capsule)
                }
            }
            .padding(.bottom, 30)
        }
    }

    // MARK: Track list window

    private func openTracks(for item: MusicShelfItem) {
        let tracks = item.collection.items
        guard !tracks.isEmpty else {
            nav.showToast("\(item.name) has no songs on this iPhone.")
            return
        }
        windowTracks = tracks
        // Start on the song that's playing if it's in here, otherwise the first song.
        trackFocus = tracks.firstIndex { $0.persistentID == music.nowPlayingItemID } ?? 0
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) { openItem = item }
        Haptics.select()
    }

    private func closeTracks() {
        Haptics.back()
        withAnimation(.easeOut(duration: 0.2)) { openItem = nil }
    }

    private func playTrack(at index: Int) {
        guard let item = openItem, windowTracks.indices.contains(index) else { return }
        trackFocus = index
        music.play(item, from: windowTracks[index])
        Haptics.select()
    }

    private func shuffleOpenItem() {
        guard let item = openItem else { return }
        music.play(item, shuffled: true)
        nav.showToast("Shuffling \(item.name)")
        Haptics.select()
    }

    private func handleTracks(_ button: PadButton) {
        switch button {
        case .up, .down:
            let next = min(max(trackFocus + (button == .up ? -1 : 1), 0), max(windowTracks.count - 1, 0))
            if next != trackFocus { trackFocus = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            playTrack(at: trackFocus)
        case .x:
            shuffleOpenItem()
        case .y:
            music.togglePlayPause()
        case .l1:
            music.previous()
        case .r1:
            music.next()
        case .b:
            closeTracks()
        default:
            break
        }
    }

    // MARK: Input

    private func openSearch() {
        withAnimation(.easeInOut(duration: 0.2)) { nav.showMusicSearch = true }
        Haptics.select()
    }

    private func handle(_ button: PadButton) {
        if openItem != nil {
            handleTracks(button)
            return
        }
        if button == .r3 && music.isAuthorized {
            openSearch()
            return
        }
        let shelves = self.shelves
        switch button {
        case .y:
            music.togglePlayPause()
            return
        case .l1:
            music.previous()
            return
        case .r1:
            music.next()
            return
        default:
            break
        }
        if !music.isAuthorized {
            if button == .a { music.requestAccess() }
            return
        }
        guard !shelves.isEmpty else { return }
        let row = min(rowIndex, shelves.count - 1)
        let items = shelves[row].items
        let col = min(columns[row] ?? 0, max(items.count - 1, 0))
        switch button {
        case .up, .down:
            let next = min(max(row + (button == .up ? -1 : 1), 0), shelves.count - 1)
            if next != rowIndex { rowIndex = next; Haptics.tick() } else { Haptics.bump() }
        case .left, .right:
            let next = min(max(col + (button == .left ? -1 : 1), 0), items.count - 1)
            if next != col { columns[row] = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if items.indices.contains(col) { openTracks(for: items[col]) }
        default:
            break
        }
    }
}

/// Big artwork with track info and glass transport controls.
struct NowPlayingCard: View {
    @EnvironmentObject private var music: MusicController
    let artSize: CGFloat
    let compact: Bool

    var body: some View {
        let info = music.nowPlaying
        let layout = compact ? AnyLayout(HStackLayout(alignment: .center, spacing: 18)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
        layout {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous).fill(Theme.text.opacity(0.1))
                if let art = info?.artwork {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.themed(size: artSize * 0.3, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.5))
                }
            }
            .frame(width: artSize, height: artSize)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
            .shadow(color: Theme.shadow.opacity(0.35), radius: 20, y: 8)

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(info?.title ?? "Nothing playing")
                        .font(.themed(size: 22, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                    if let info {
                        Text(info.artist)
                            .font(.themed(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.8))
                            .lineLimit(1)
                        if !info.album.isEmpty {
                            Text(info.album)
                                .font(.themed(size: 14, weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.text.opacity(0.6))
                                .lineLimit(1)
                        }
                    } else {
                        Text("Pick a playlist or album to start")
                            .font(.themed(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.65))
                    }
                }
                if let info, info.duration > 0 {
                    VStack(spacing: 4) {
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.text.opacity(0.25))
                                Capsule().fill(Theme.text)
                                    .frame(width: g.size.width * min(max(music.elapsed / info.duration, 0), 1))
                            }
                        }
                        .frame(height: 5)
                        HStack {
                            Text(PlayerView.format(ms: Int(music.elapsed * 1000)))
                            Spacer()
                            Text("-" + PlayerView.format(ms: Int(max(0, info.duration - music.elapsed) * 1000)))
                        }
                        .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.text.opacity(0.7))
                    }
                    .frame(maxWidth: compact ? .infinity : artSize)
                }
                GlassEffectContainer(spacing: 14) {
                    HStack(spacing: 14) {
                        transport("backward.fill", size: 20) { music.previous() }
                        transport(music.isPlaying ? "pause.fill" : "play.fill", size: 28) { music.togglePlayPause() }
                        transport("forward.fill", size: 20) { music.next() }
                    }
                }
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.top, 6)
    }

    private func transport(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.themed(size: size, weight: .bold))
                .frame(width: size * 1.7, height: size * 1.7)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }
}

private struct MusicCard: View {
    let item: MusicShelfItem
    let size: CGFloat
    let focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous).fill(Theme.text.opacity(0.1))
                if let art = item.artwork {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note.list")
                        .font(.themed(size: size * 0.28, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.5))
                }
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous)
                    .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: Theme.shadow.opacity(focused ? 0.45 : 0.22), radius: focused ? 16 : 6, y: 6)
            .consoleFocus(focused, radius: 18, zoom: 1.05)

            Text(item.name)
                .font(.themed(size: 14, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(item.subtitle)
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.65))
                .lineLimit(1)
        }
        .foregroundStyle(Theme.text)
        .frame(width: size, alignment: .leading)
    }
}

/// Music's hero (Phase 15): the album art on a glow of itself, the song, a progress bar and big
/// transport controls.
struct MusicHeroCard: View {
    @EnvironmentObject private var music: MusicController
    let onSearch: () -> Void

    var body: some View {
        let info = music.nowPlaying
        GeometryReader { geo in
            let art = max(geo.size.height - 64, 120)
            ZStack(alignment: .topLeading) {
                Theme.tile
                if let artwork = info?.artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 50)
                        .opacity(0.55)
                }
                Theme.scrim.opacity(0.35)
                HStack(alignment: .center, spacing: 32) {
                    ZStack {
                        Theme.tileDeep
                        if let artwork = info?.artwork {
                            Image(uiImage: artwork).resizable().scaledToFill()
                        } else {
                            Image(systemName: "music.note")
                                .font(.themed(size: art * 0.28, weight: .semibold))
                                .foregroundStyle(Theme.text.opacity(0.5))
                        }
                    }
                    .frame(width: art, height: art)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(22), style: .continuous))
                    .shadow(color: Theme.shadow.opacity(0.5), radius: 24, y: 12)

                    VStack(alignment: .leading, spacing: 0) {
                        ConsoleChip(text: info == nil ? "Apple Music" : "Now Playing · Apple Music",
                                    symbol: "music.note", caps: true)
                        Text((info?.title ?? "Nothing playing").uppercased())
                            .font(.themed(size: 38, weight: .heavy))
                            .lineLimit(2)
                            .minimumScaleFactor(0.5)
                            .padding(.top, 14)
                        Text(info.map { [$0.artist, $0.album].filter { !$0.isEmpty }.joined(separator: " · ") }
                             ?? "Pick a playlist or album to start")
                            .font(.themed(size: 17, weight: .medium))
                            .opacity(0.8)
                            .lineLimit(1)
                            .padding(.top, 6)
                        if let info, info.duration > 0 {
                            VStack(spacing: 5) {
                                GeometryReader { g in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Theme.text.opacity(0.22))
                                        Capsule().fill(Theme.text)
                                            .frame(width: g.size.width * min(max(music.elapsed / info.duration, 0), 1))
                                    }
                                }
                                .frame(height: 5)
                                HStack {
                                    Text(PlayerView.format(ms: Int(music.elapsed * 1000)))
                                    Spacer()
                                    Text("-" + PlayerView.format(ms: Int(max(0, info.duration - music.elapsed) * 1000)))
                                }
                                .font(.themed(size: 12, weight: .semibold).monospacedDigit())
                                .opacity(0.66)
                            }
                            .padding(.top, 20)
                        }
                        Spacer(minLength: 12)
                        HStack(spacing: 26) {
                            transport("backward.fill", label: "Previous") { music.previous() }
                            Button { music.togglePlayPause() } label: {
                                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.themed(size: 26, weight: .bold))
                                    .foregroundStyle(Theme.onProminent)
                                    .frame(width: 66, height: 66)
                                    .background(Circle().fill(Theme.prominent))
                                    .overlay(Circle().strokeBorder(Theme.focus.opacity(0.22), lineWidth: 4).padding(-6))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(music.isPlaying ? "Pause" : "Play")
                            transport("forward.fill", label: "Next") { music.next() }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
                .padding(32)
                Button(action: onSearch) {
                    Label("Search", systemImage: "magnifyingglass")
                        .font(.themed(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .topTrailing)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(26), style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.radius(26), style: .continuous)
                    .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
            }
            .shadow(color: Theme.shadow.opacity(0.35), radius: 24, y: 12)
            .foregroundStyle(Theme.text)
        }
    }

    private func transport(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.themed(size: 22, weight: .bold))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Compact now-playing pill for the header. Tapping it opens the Music section.
struct MiniPlayer: View {
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var nav: NavState

    var body: some View {
        if let info = music.nowPlaying {
            HStack(spacing: 10) {
                Group {
                    if let art = info.artwork {
                        Image(uiImage: art).resizable().scaledToFill()
                    } else {
                        Image(systemName: "music.note").font(.themed(size: 14, weight: .bold))
                    }
                }
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius(7), style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text(info.title)
                        .font(.themed(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    Text(info.artist)
                        .font(.themed(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(1)
                }
                .frame(maxWidth: 150, alignment: .leading)
                Button {
                    music.togglePlayPause()
                } label: {
                    Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                        .font(.themed(size: 15, weight: .bold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
            }
            .foregroundStyle(Theme.text)
            .padding(.leading, 6)
            .padding(.trailing, 12)
            .padding(.vertical, 5)
            .glassEffect(Theme.glass.interactive(), in: .capsule)
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.25)) { nav.section = .music }
            }
        }
    }
}
