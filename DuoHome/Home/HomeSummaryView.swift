import MediaPlayer
import SwiftUI
import UIKit

/// Home (Phase 15, the console look): a hero card for the focused item beside a side panel
/// (Steam friends online, or what's playing and downloading), then one Continue row with
/// everything recent (shows, movies, games, cloud games and music, newest first) and a row of
/// shortcuts.
/// A plays or opens the focused item. X opens a movie's or show's page (Details); on a game it
/// jumps to Games (on the Cloud shelf for a cloud game), on music to Music. Y plays a movie or
/// show straight away.
struct HomeSummaryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var friends = SteamFriends.shared
    @Environment(\.displayKind) private var display
    @ObservedObject private var downloads = Downloads.shared
    @ObservedObject private var playTime = PlayTime.shared

    /// 0: the Continue row, 1: the shortcuts.
    @State private var focusedRow = 0
    @State private var continueIndex = 0
    @State private var shortcutIndex = 0
    /// The shortcuts are a two-column grid (the outer display in portrait), for ↑/↓.
    @State private var shortcutsInGrid = false
    @State private var launchingID: UUID?
    /// The side panel's height, for how many friends fit.
    @State private var panelHeight: CGFloat = 300

    var body: some View {
        let entries = continueEntries
        let shortcuts = HomeShortcut.all
        let focused = entries.indices.contains(clampedContinue(entries)) ? entries[clampedContinue(entries)] : nil

        GeometryReader { geo in
            let layout = ConsoleLayout(size: geo.size, display: display)

            if entries.isEmpty {
                WelcomeCard(onGo: { go(to: $0) })
                    .padding(.horizontal, layout.margin)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: layout.gap) {
                        hero(for: focused, layout: layout)
                            .frame(width: layout.heroWidth, height: layout.heroHeight)
                        if layout.hasSidePanel {
                            sidePanel
                                .frame(width: layout.panelWidth, height: layout.heroHeight)
                                .task(id: layout.heroHeight) { panelHeight = layout.heroHeight }
                        }
                    }
                    .padding(.horizontal, layout.margin)

                    Spacer(minLength: layout.compact ? 6 : 10)

                    rowTitle("Continue", trailing: "\(entries.count) recent")
                        .padding(.horizontal, layout.margin)
                    continueRow(entries, layout: layout)

                    Spacer(minLength: layout.compact ? 4 : 8)

                    shortcutRow(shortcuts, layout: layout)

                    Spacer(minLength: layout.compact ? 4 : 6)

                    HintLine(hints: hints(for: focused),
                             touchText: "Tap to select · tap again to play or open",
                             controllerConnected: controller.controllerName != nil)
                        .frame(height: layout.hintHeight)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .task(id: layout.compact && layout.portrait) { shortcutsInGrid = layout.compact && layout.portrait }
            }
        }
        .onReceive(nav.sectionEvents) { handle($0, entries: entries, shortcuts: shortcuts) }
        .onAppear {
            music.loadRecent()
            friends.refresh()
            updateBackdrop(focused)
        }
        .onChange(of: focused?.id) { _, _ in updateBackdrop(focused) }
        .onChange(of: music.nowPlaying?.id) { _, _ in music.loadRecent() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                music.loadRecent()
                friends.refresh()
            }
        }
        .task {
            // Friends refresh every minute while Home is on screen.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                friends.refresh()
            }
        }
    }

    // MARK: Entries

    /// Everything recent, newest first: shows and movies you're partway through, a few new
    /// titles, games and cloud games you've played, and music you've played.
    private var continueEntries: [HomeEntry] {
        var dated: [(Date, HomeEntry)] = []

        let watch = media.recentForHome()
        var newTitles = 0
        for item in watch {
            if let resume = item.resume {
                let date = media.progress[resume.file.href]?.updatedAt ?? item.title.addedAt
                dated.append((date, .watch(item)))
            } else if newTitles < 3 {
                newTitles += 1
                dated.append((item.title.addedAt, .watch(item)))
            }
        }

        let games = store.items.filter { $0.category == .game || $0.category == .emulator || $0.category == .cloud }
        let played = games.filter { $0.lastLaunched != nil }
        for game in played {
            dated.append((game.lastLaunched ?? .distantPast, .game(game)))
        }

        for item in music.recent {
            if let last = item.lastPlayed { dated.append((last, .music(item))) }
        }

        var entries = dated.sorted { $0.0 > $1.0 }.prefix(20).map(\.1)
        // Nothing played yet: your games A–Z, so Home isn't empty.
        if played.isEmpty && entries.count < 8 {
            let sorted = games.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            entries += sorted.prefix(8 - entries.count).map { .game($0) }
        }
        return Array(entries)
    }

    private func clampedContinue(_ entries: [HomeEntry]) -> Int {
        min(continueIndex, max(entries.count - 1, 0))
    }

    private func updateBackdrop(_ entry: HomeEntry?) {
        switch entry {
        case .watch(let item):
            let still = item.resume?.episode?.stillPath
            nav.backdrop = Backdrop(id: "home-watch-\(item.title.id)", image: nil,
                                    url: TMDBImage.url(item.title.backdropPath ?? still, size: "w780"))
        case .game(let game):
            nav.backdrop = Backdrop(id: "home-game-\(game.id.uuidString)-\(game.hasArt)-\(game.hasHero)",
                                    image: store.backdropImage(for: game), url: nil)
        case .music(let item):
            nav.backdrop = Backdrop(id: "home-music-\(item.id)-\(item.artwork != nil)", image: item.artwork, url: nil)
        case nil:
            nav.backdrop = .empty
        }
    }

    // MARK: Hero

    @ViewBuilder
    private func hero(for entry: HomeEntry?, layout: ConsoleLayout) -> some View {
        HeroCard {
            heroArt(for: entry)
        } content: {
            if let entry {
                ZStack(alignment: .bottomLeading) {
                    let badge = heroBadge(for: entry)
                    // With no side panel (the outer display, portrait), friends online are a chip.
                    let friendsChip = !layout.hasSidePanel && badge?.symbol != "person.2.fill" && !friends.online.isEmpty
                    if badge != nil || friendsChip {
                        HStack(spacing: 8) {
                            if let badge { ConsoleChip(text: badge.text, symbol: badge.symbol) }
                            if friendsChip {
                                let count = friends.online.count
                                ConsoleChip(text: count == 1 ? "\(friends.online[0].name) online" : "\(count) friends online",
                                            symbol: "person.2.fill")
                            }
                        }
                        .padding(layout.compact ? 12 : 16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    }
                    heroText(for: entry, layout: layout)
                        .padding(.horizontal, layout.heroPadding)
                        .padding(.top, layout.compact ? 14 : 18)
                        .padding(.bottom, layout.compact ? 18 : 22)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: entry?.id)
    }

    @ViewBuilder
    private func heroArt(for entry: HomeEntry?) -> some View {
        switch entry {
        case .watch(let item):
            let still = item.resume?.episode?.stillPath
            TileArt(url: TMDBImage.url(item.title.backdropPath ?? still, size: "w1280"), symbol: "film")
                .id(item.id)
        case .game(let game):
            TileArt(image: store.backdropImage(for: game) ?? store.art(for: game, kind: .box), symbol: game.category.symbol)
                .id(game.id)
        case .music(let item):
            TileArt(image: item.artwork, symbol: "music.note")
                .id(item.id)
        case nil:
            Color.clear
        }
    }

    /// The hero's words and buttons, in the longest version that fits the card: everything, then
    /// without the extra line and with a smaller title, then just the title and buttons.
    private func heroText(for entry: HomeEntry, layout: ConsoleLayout) -> some View {
        ViewThatFits(in: .vertical) {
            heroBlock(for: entry, layout: layout, level: 0)
            heroBlock(for: entry, layout: layout, level: 1)
            heroBlock(for: entry, layout: layout, level: 2)
        }
        .frame(maxWidth: max(layout.heroWidth * 0.62, 320), alignment: .leading)
    }

    private func heroBlock(for entry: HomeEntry, layout: ConsoleLayout, level: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if level < 2 {
                ConsoleChip(text: eyebrow(for: entry), symbol: eyebrowSymbol(for: entry), caps: true)
                    .padding(.bottom, 12)
            }
            Text(title(for: entry).uppercased())
                .font(.themed(size: level == 0 ? 46 : (level == 1 ? 34 : 28), weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            if level < 2, let detail = detail(for: entry) {
                Text(detail)
                    .font(.themed(size: 16, weight: .medium))
                    .opacity(0.8)
                    .lineLimit(1)
                    .padding(.top, 6)
            }
            if level == 0, let extra = extraLine(for: entry) {
                Text(extra)
                    .font(.themed(size: 14, weight: .regular))
                    .opacity(0.72)
                    .lineLimit(2)
                    .frame(maxWidth: 460, alignment: .leading)
                    .padding(.top, 8)
            }
            HStack(spacing: 12) {
                Button { activate(entry) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: primarySymbol(for: entry))
                        Text(primaryLabel(for: entry))
                    }
                    .font(.themed(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.onProminent)
                    .padding(.horizontal, 22)
                    .frame(height: 46)
                    .background(Capsule().fill(Theme.prominent))
                    .overlay(Capsule().strokeBorder(Theme.focus.opacity(0.22), lineWidth: 4).padding(-5))
                }
                .buttonStyle(.plain)
                Button { secondary(for: entry) } label: {
                    Text(secondaryLabel(for: entry))
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 20)
                        .frame(height: 46)
                        .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                if case .watch(let item) = entry, item.resume == nil {
                    Button { play(item) } label: {
                        Label("Play", systemImage: "play.circle")
                            .font(.themed(size: 16, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, 4)
                }
            }
            .fixedSize()
            .padding(.top, level == 2 ? 12 : 20)
        }
    }

    // MARK: Side panel

    @ViewBuilder
    private var sidePanel: some View {
        let online = friends.online
        if !online.isEmpty {
            SidePanel(title: "Friends Online") {
                VStack(spacing: 10) {
                    ForEach(online.prefix(SidePanel<EmptyView>.rows(forHeight: panelHeight))) { friend in
                        PanelRow(title: friend.name, subtitle: friend.status) {
                            FriendAvatar(friend: friend)
                        }
                    }
                }
                Spacer(minLength: 0)
                Divider().overlay(Theme.text.opacity(0.1))
                Text(online.count > 1 ? "\(online.count) friends online · Steam" : "Steam")
                    .font(.themed(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .padding(.horizontal, 4)
            }
        } else {
            SidePanel(title: "Now") {
                VStack(alignment: .leading, spacing: 10) {
                    if music.nowPlaying != nil {
                        GuideNowPlayingCard(highlighted: false, onTap: { music.togglePlayPause() })
                    }
                    // Both cards only when the panel is tall enough for them.
                    if !downloads.activeGroups.isEmpty && (music.nowPlaying == nil || panelHeight >= 330) {
                        GuideDownloadsCard(highlighted: false, onTap: { openFirstDownload() })
                    }
                    if music.nowPlaying == nil && downloads.activeGroups.isEmpty {
                        Text("What's playing and downloading shows here.")
                            .font(.themed(size: 14, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.72))
                            .padding(.horizontal, 4)
                    }
                }
                Spacer(minLength: 0)
                Text(friendsNote)
                    .font(.themed(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .padding(.horizontal, 4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var friendsNote: String {
        switch friends.status {
        case .notSetUp: return "Add your Steam account in Settings › Store to see friends here."
        case .unavailable: return "Steam didn't share your friends list. Set it to public in Steam's privacy settings."
        case .loading: return "Looking for your Steam friends…"
        case .ready: return "No Steam friends online right now."
        }
    }

    // MARK: Rows

    private func rowTitle(_ title: String, trailing: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.themed(size: 20, weight: .semibold))
            Spacer()
            Text(trailing)
                .font(.themed(size: 14, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.6))
        }
        .foregroundStyle(Theme.text)
        .padding(.bottom, 8)
    }

    private func continueRow(_ entries: [HomeEntry], layout: ConsoleLayout) -> some View {
        let current = clampedContinue(entries)
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: layout.gap) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        ConsoleTile(title: tileTitle(for: entry), subtitle: tileSubtitle(for: entry),
                                    progress: tileProgress(for: entry),
                                    focused: focusedRow == 0 && index == current,
                                    launching: entry.isGame(launchingID),
                                    width: layout.tileWidth, height: layout.tileHeight) {
                            tileArt(for: entry)
                        }
                        .id(entry.id)
                        .onTapGesture { tapContinue(index, entries: entries) }
                    }
                }
                .padding(.horizontal, layout.margin)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .frame(height: layout.tileHeight + 16)
            .onChange(of: continueIndex) { _, index in
                guard entries.indices.contains(index) else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                    proxy.scrollTo(entries[index].id, anchor: UnitPoint(x: 0.05, y: 0.5))
                }
            }
        }
    }

    @ViewBuilder
    private func shortcutRow(_ shortcuts: [HomeShortcut], layout: ConsoleLayout) -> some View {
        if layout.compact {
            compactShortcuts(shortcuts, layout: layout)
        } else {
            tileShortcuts(shortcuts, layout: layout)
        }
    }

    /// The outer display (Phase 17a): the shortcuts as chips, in one row (two columns in
    /// portrait).
    @ViewBuilder
    private func compactShortcuts(_ shortcuts: [HomeShortcut], layout: ConsoleLayout) -> some View {
        if layout.portrait {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(shortcuts.enumerated()), id: \.element) { index, shortcut in
                    shortcutChip(shortcut, index: index, fill: true)
                }
            }
            .padding(.horizontal, layout.margin)
            .padding(.vertical, 4)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(shortcuts.enumerated()), id: \.element) { index, shortcut in
                        shortcutChip(shortcut, index: index, fill: false)
                    }
                }
                .padding(.horizontal, layout.margin)
                .padding(.vertical, 6)
            }
            .scrollClipDisabled()
        }
    }

    private func shortcutChip(_ shortcut: HomeShortcut, index: Int, fill: Bool) -> some View {
        ShortcutChip(title: chipTitle(shortcut), symbol: shortcut.symbol, tint: shortcut.tint,
                     focused: focusedRow == 1 && index == shortcutIndex, fill: fill)
            .onTapGesture {
                focusedRow = 1
                shortcutIndex = index
                open(shortcut)
            }
    }

    private func chipTitle(_ shortcut: HomeShortcut) -> String {
        if shortcut == .thisWeek {
            let total = thisWeek.total
            return total > 0 ? "This week · \(PlayTimeFormat.short(total))" : "This week"
        }
        return shortcutTitle(shortcut)
    }

    private func tileShortcuts(_ shortcuts: [HomeShortcut], layout: ConsoleLayout) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: layout.gap) {
                ForEach(Array(shortcuts.enumerated()), id: \.element) { index, shortcut in
                    Group {
                        if shortcut == .thisWeek {
                            ThisWeekTile(week: thisWeek, focused: focusedRow == 1 && index == shortcutIndex,
                                         width: layout.tileWidth * 1.9)
                        } else {
                            ShortcutTile(title: shortcutTitle(shortcut), symbol: shortcut.symbol, tint: shortcut.tint,
                                         focused: focusedRow == 1 && index == shortcutIndex,
                                         width: layout.tileWidth)
                        }
                    }
                    .onTapGesture {
                        focusedRow = 1
                        shortcutIndex = index
                        open(shortcut)
                    }
                }
            }
            .padding(.horizontal, layout.margin)
            .padding(.vertical, 6)
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private func tileArt(for entry: HomeEntry) -> some View {
        switch entry {
        case .watch(let item):
            let still = item.resume?.episode?.stillPath
            TileArt(url: TMDBImage.url(still ?? item.title.backdropPath ?? item.title.posterPath, size: "w780"), symbol: "film")
        case .game(let game):
            TileArt(image: store.art(for: game, kind: .hero) ?? store.art(for: game, kind: .tile) ?? store.art(for: game, kind: .box),
                    symbol: game.category.symbol)
        case .music(let item):
            TileArt(image: item.artwork, symbol: "music.note.list")
        }
    }

    // MARK: Words

    private func title(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item): return item.title.title
        case .game(let game): return game.name
        case .music(let item): return item.name
        }
    }

    private func tileTitle(for entry: HomeEntry) -> String { title(for: entry) }

    private func tileSubtitle(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item):
            if let episode = item.resume?.episode { return "\(episode.code) · \(episode.displayName)" }
            if item.resume != nil { return "Resume" }
            var parts = ["New"]
            if let year = item.title.year { parts.append(String(year)) }
            parts.append(item.title.kind == .show ? "Show" : "Movie")
            return parts.joined(separator: " · ")
        case .game(let game):
            var parts: [String] = [game.category == .cloud ? "Cloud" : (game.console?.title ?? game.category.singular)]
            parts.append(game.lastLaunched.map { $0.formatted(.relative(presentation: .named)) } ?? "Not played yet")
            return parts.joined(separator: " · ")
        case .music(let item):
            return item.subtitle
        }
    }

    private func tileProgress(for entry: HomeEntry) -> Double? {
        if case .watch(let item) = entry { return item.resume?.fraction }
        return nil
    }

    private func eyebrow(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item):
            let kind = item.title.kind == .show ? "TV Show" : "Movie"
            return item.resume != nil ? "Continue Watching · \(kind)" : "Recently Added · \(kind)"
        case .game(let game):
            if game.category == .cloud { return "Continue Playing · Cloud" }
            return game.lastLaunched == nil ? (game.console?.title ?? "Game") : "Continue Playing · \(game.console?.title ?? game.category.singular)"
        case .music(let item):
            return item.kind == .album ? "Music · Album" : "Music · Playlist"
        }
    }

    private func eyebrowSymbol(for entry: HomeEntry) -> String? {
        switch entry {
        case .watch: return "play.tv"
        case .game(let game): return game.category == .cloud ? "cloud.fill" : nil
        case .music: return "music.note"
        }
    }

    private func detail(for entry: HomeEntry) -> String? {
        switch entry {
        case .watch(let item):
            if let episode = item.resume?.episode { return "\(episode.code) · \(episode.displayName)" }
            let meta = item.title.metaLine
            return meta.isEmpty ? nil : meta
        case .game(let game):
            if game.method == .cloudGear { return CloudGear.routeDescription(for: game) }
            if let last = game.lastLaunched { return "Played \(last.formatted(.relative(presentation: .named)))" }
            return "Not played yet"
        case .music(let item):
            var parts = [item.subtitle]
            if let last = item.lastPlayed { parts.append("Played \(last.formatted(.relative(presentation: .named)))") }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    private func extraLine(for entry: HomeEntry) -> String? {
        switch entry {
        case .watch(let item):
            let overview = item.title.overview ?? ""
            return overview.isEmpty ? nil : overview
        case .game(let game):
            guard game.category == .cloud, let last = game.lastLaunched else { return nil }
            return "Played \(last.formatted(.relative(presentation: .named)))"
        case .music:
            return nil
        }
    }

    /// The chip in the hero's corner: friends playing this game, or what kind of thing it is.
    private func heroBadge(for entry: HomeEntry) -> (text: String, symbol: String?)? {
        switch entry {
        case .watch(let item):
            if let year = item.title.year { return ("\(year)", nil) }
            return nil
        case .game(let game):
            let playing = friends.online.filter { $0.game?.localizedCaseInsensitiveCompare(game.name) == .orderedSame }
            if !playing.isEmpty {
                return (playing.count == 1 ? "\(playing[0].name) is playing" : "\(playing.count) friends playing", "person.2.fill")
            }
            return nil
        case .music:
            return ("Apple Music", "music.note")
        }
    }

    private func primaryLabel(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item):
            if let resume = item.resume { return resume.buttonLabel }
            return "Details"
        case .game(let game): return game.lastLaunched == nil ? "Play" : "Resume Game"
        case .music: return "Play"
        }
    }

    private func primarySymbol(for entry: HomeEntry) -> String {
        if case .watch(let item) = entry, item.resume == nil { return "info.circle" }
        return "play.fill"
    }

    /// X: a movie's or show's page; for games and music, their tab.
    private func secondaryLabel(for entry: HomeEntry) -> String {
        switch entry {
        case .watch: return "More Info"
        case .game(let game): return game.category == .cloud ? "Cloud Games" : "All Games"
        case .music: return "Music"
        }
    }

    private func hints(for entry: HomeEntry?) -> [(glyph: String, text: String)] {
        var list: [(glyph: String, text: String)] = [("A", "Select")]
        if focusedRow == 0, let entry {
            list = [("A", hintPrimary(for: entry)), ("X", secondaryLabel(for: entry))]
            if case .watch = entry { list.append(("Y", "Play")) }
        }
        list.append(("L2 R2", "Tabs"))
        list.append(("≡", "Guide"))
        return list
    }

    private func hintPrimary(for entry: HomeEntry) -> String {
        switch entry {
        case .watch(let item): return item.resume != nil ? "Resume" : "Details"
        case .game, .music: return "Play"
        }
    }

    /// This week's play time and the three most played (Phase 16c).
    private var thisWeek: (total: TimeInterval, names: [String]) {
        let week = playTime.week()
        let names = week.top.compactMap { entry in store.items.first { $0.id == entry.tileID }?.name }
        return (week.total, Array(names.prefix(3)))
    }

    private func shortcutTitle(_ shortcut: HomeShortcut) -> String {
        switch shortcut {
        case .music: return music.recent.first?.name ?? "Music"
        case .downloads:
            let count = downloads.activeGroups.count
            return count > 0 ? "Downloads · \(count)" : "Downloads"
        default: return shortcut.title
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton, entries: [HomeEntry], shortcuts: [HomeShortcut]) {
        guard !entries.isEmpty else {
            if button == .a { go(to: .games) }
            return
        }
        let current = clampedContinue(entries)
        switch button {
        case .up, .down:
            // The outer display's portrait has the shortcuts in two columns: ↑/↓ move between
            // their rows before leaving them.
            if focusedRow == 1 && shortcutsInGrid {
                let next = shortcutIndex + (button == .up ? -2 : 2)
                if shortcuts.indices.contains(next) {
                    shortcutIndex = next
                    Haptics.tick()
                    return
                }
                if button == .down {
                    Haptics.bump()
                    return
                }
            }
            let next = focusedRow + (button == .up ? -1 : 1)
            if (0...1).contains(next) {
                focusedRow = next
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            let step = button == .left ? -1 : 1
            if focusedRow == 0 {
                let next = min(max(current + step, 0), entries.count - 1)
                if next != current { continueIndex = next; Haptics.tick() } else { Haptics.bump() }
            } else {
                let next = min(max(shortcutIndex + step, 0), shortcuts.count - 1)
                if next != shortcutIndex { shortcutIndex = next; Haptics.tick() } else { Haptics.bump() }
            }
        case .l1, .r1:
            guard focusedRow == 0 else { return }
            let next = min(max(current + (button == .l1 ? -5 : 5), 0), entries.count - 1)
            if next != current { continueIndex = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if focusedRow == 0 {
                activate(entries[current])
            } else if shortcuts.indices.contains(shortcutIndex) {
                open(shortcuts[shortcutIndex])
            }
        case .y:
            if focusedRow == 0, case .watch(let item) = entries[current] { play(item) }
        case .x:
            if focusedRow == 0 { secondary(for: entries[current]) }
        default:
            break
        }
    }

    private func tapContinue(_ index: Int, entries: [HomeEntry]) {
        guard entries.indices.contains(index) else { return }
        if focusedRow == 0 && clampedContinue(entries) == index {
            activate(entries[index])
        } else {
            focusedRow = 0
            continueIndex = index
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
                // It moves to the front of the row; keep it selected.
                continueIndex = 0
            } else {
                nav.showToast("Couldn't open \(game.name). Check how it opens in Games (X).")
            }
        }
    }

    /// X: a movie or show opens its page; a game jumps to its shelf in Games, music to Music.
    private func secondary(for entry: HomeEntry) {
        switch entry {
        case .watch(let item): openDetail(item)
        case .game(let game):
            nav.gamesShelfRequest = game.category == .cloud ? .cloud : .all
            go(to: .games)
        case .music: go(to: .music)
        }
    }

    private func open(_ shortcut: HomeShortcut) {
        Haptics.select()
        switch shortcut {
        case .music:
            if let item = music.recent.first {
                music.play(item)
                nav.showToast("Playing \(item.name)")
            } else {
                go(to: .music)
            }
        case .liveTV:
            UserDefaults.standard.set(WatchMode.liveTV.rawValue, forKey: "watch.mode")
            go(to: .watch)
        case .downloads:
            openFirstDownload()
        case .discord:
            nav.showDiscord = true
        case .settings:
            nav.showSettings = true
        case .store:
            go(to: .store)
        case .thisWeek:
            // Games, all of them, most played first.
            UserDefaults.standard.set(GamesSort.mostPlayed.rawValue, forKey: GamesSort.storageKey)
            nav.gamesShelfRequest = .all
            go(to: .games)
        }
    }

    /// The first download's page, or a grid of everything downloaded.
    private func openFirstDownload() {
        if let group = downloads.activeGroups.first {
            nav.mediaRoute = MediaRoute(titleID: group.titleID, autoplay: nil)
            return
        }
        let items = downloads.titleIDs.compactMap { media.title(withID: $0) }
            .map { MediaRowItem(id: "home-downloaded|\($0.id)", title: $0, resume: nil) }
        if items.isEmpty {
            nav.showToast("Nothing downloaded yet. Download movies and shows from their pages in Watch.")
        } else {
            nav.mediaGrid = MediaGridRequest(source: .row("home-downloads"), title: "Downloads", items: items)
        }
    }

    private func go(to section: AppSection) {
        withAnimation(.easeInOut(duration: 0.25)) { nav.section = section }
        Haptics.tab()
    }
}

// MARK: - Model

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
}

/// Home's shortcut row.
enum HomeShortcut: CaseIterable, Hashable {
    case music, liveTV, downloads, discord, settings, store
    /// This week's play time (Phase 16c), first once anything has been played.
    case thisWeek

    static var all: [HomeShortcut] {
        let rest: [HomeShortcut] = [.music, .liveTV, .downloads, .discord, .settings, .store]
        return PlayTime.shared.hasAnySessions ? [.thisWeek] + rest : rest
    }

    var title: String {
        switch self {
        case .thisWeek: return "This week"
        case .music: return "Music"
        case .liveTV: return "Live TV"
        case .downloads: return "Downloads"
        case .discord: return "Discord"
        case .settings: return "Settings"
        case .store: return "Store"
        }
    }

    var symbol: String {
        switch self {
        case .thisWeek: return "chart.bar.fill"
        case .music: return "music.note"
        case .liveTV: return "dot.radiowaves.left.and.right"
        case .downloads: return "arrow.down"
        case .discord: return "bubble.left.and.bubble.right.fill"
        case .settings: return "gearshape.fill"
        case .store: return "bag.fill"
        }
    }

    var tint: Color {
        switch self {
        case .thisWeek: return Color(red: 0.55, green: 0.36, blue: 0.9)
        case .music: return Color(red: 0.91, green: 0.23, blue: 0.32)
        case .liveTV: return Color(red: 0.2, green: 0.42, blue: 0.87)
        case .downloads: return Color(red: 0.16, green: 0.66, blue: 0.36)
        case .discord: return Color(red: 0.36, green: 0.37, blue: 0.86)
        case .settings: return Color(red: 0.45, green: 0.47, blue: 0.52)
        case .store: return Color(red: 0.95, green: 0.5, blue: 0.15)
        }
    }
}

// MARK: - This week

/// Home's This week card: hours played this week and the top three.
private struct ThisWeekTile: View {
    let week: (total: TimeInterval, names: [String])
    var focused = false
    var width: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.bar.fill")
                .font(.themed(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous)
                        .fill(HomeShortcut.thisWeek.tint)
                }
            VStack(alignment: .leading, spacing: 1) {
                Text(week.total > 0 ? "This week · \(PlayTimeFormat.short(week.total))" : "This week · nothing yet")
                    .font(.themed(size: 15, weight: .semibold))
                    .lineLimit(1)
                Text(week.names.isEmpty ? "Most played shows here" : week.names.joined(separator: " · "))
                    .font(.themed(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .lineLimit(1)
            }
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(width: width, height: 54)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(16)))
        .consoleFocus(focused, radius: 16)
    }
}

// MARK: - Empty state

private struct WelcomeCard: View {
    let onGo: (AppSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer(minLength: 0)
            DuoMark(size: 44)
            Text("Welcome home")
                .font(.themed(size: 30, weight: .heavy))
            Text("What you watch, play and listen to shows up here. Add games in Games, connect your TorBox library in Watch, and allow Apple Music in Music.")
                .font(.themed(size: 15, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 560, alignment: .leading)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ForEach([AppSection.games, .watch, .music], id: \.self) { section in
                        Button { onGo(section) } label: {
                            Label(section.title, systemImage: section.symbol)
                                .font(.themed(size: 15, weight: .semibold))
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

/// A shortcut on the outer display (Phase 17a): a small colored square and the name, in a glass
/// chip.
private struct ShortcutChip: View {
    let title: String
    let symbol: String
    let tint: Color
    var focused = false
    /// Fills its grid column (portrait) instead of hugging its name.
    var fill = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.gradient))
            Text(title)
                .font(.themed(size: 13, weight: .medium))
                .lineLimit(1)
            if fill { Spacer(minLength: 0) }
        }
        .padding(.leading, 9)
        .padding(.trailing, 13)
        .frame(height: 42)
        .frame(maxWidth: fill ? .infinity : nil, alignment: .leading)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass.interactive(), in: .rect(cornerRadius: Theme.radius(14)))
        .consoleFocus(focused, radius: 14)
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
