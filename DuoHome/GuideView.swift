import SwiftUI
import UIKit

enum GuideRow: Identifiable, Equatable {
    /// Movies and episodes downloading right now, on top while anything is.
    case downloads
    /// Apple Music's Now Playing card, on top while a song is loaded (under downloads).
    case nowPlaying
    case section(AppSection)
    case discord
    case discordApp
    case recent(LauncherItem)
    case add
    case settings
    /// Phase 17b: move DuoHome to the iPhone (on a TV) or back to the connected display.
    case display(toPhone: Bool, name: String)

    var id: String {
        switch self {
        case .downloads: return "downloads"
        case .nowPlaying: return "nowPlaying"
        case .section(let section): return "section-\(section.rawValue)"
        case .discord: return "discord"
        case .discordApp: return "discordApp"
        case .recent(let item): return "recent-\(item.id.uuidString)"
        case .add: return "add"
        case .settings: return "settings"
        case .display(let toPhone, _): return toPhone ? "display-phone" : "display-tv"
        }
    }

    var title: String {
        switch self {
        case .downloads: return "Downloads"
        case .nowPlaying: return "Now Playing"
        case .section(let section): return section.title
        case .discord: return "Discord"
        case .discordApp: return "Open the Discord app"
        case .recent(let item): return item.name
        case .add: return "Add to library"
        case .settings: return "Settings"
        case .display(let toPhone, let name): return toPhone ? "Show on the iPhone" : "Show on \(name)"
        }
    }

    var symbol: String {
        switch self {
        case .downloads: return "arrow.down.circle"
        case .nowPlaying: return "music.note"
        case .section(let section): return section.symbol
        case .discord: return "bubble.left.and.bubble.right.fill"
        case .discordApp: return "arrow.up.forward.app.fill"
        case .recent(let item): return item.category.symbol
        case .add: return "plus.circle.fill"
        case .settings: return "gearshape.fill"
        case .display(let toPhone, _): return toPhone ? "iphone" : "tv"
        }
    }

    /// The colored square behind the row's icon (Phase 15).
    var tint: Color {
        switch self {
        case .downloads: return Color(red: 0.16, green: 0.66, blue: 0.36)
        case .nowPlaying: return Color(red: 0.91, green: 0.23, blue: 0.32)
        case .section(let section):
            switch section {
            case .home: return Color(red: 0.45, green: 0.47, blue: 0.52)
            case .games: return Color(red: 0.9, green: 0.24, blue: 0.3)
            case .store: return Color(red: 0.58, green: 0.32, blue: 0.86)
            case .watch: return Color(red: 0.2, green: 0.42, blue: 0.87)
            case .music: return Color(red: 0.92, green: 0.3, blue: 0.52)
            case .smartHome: return Color(red: 0.95, green: 0.6, blue: 0.15)
            case .browser: return Color(red: 0.14, green: 0.6, blue: 0.68)
            }
        case .discord, .discordApp: return Color(red: 0.36, green: 0.37, blue: 0.86)
        case .recent: return Color(red: 0.3, green: 0.34, blue: 0.42)
        case .add: return Color(red: 0.16, green: 0.66, blue: 0.36)
        case .settings: return Color(red: 0.45, green: 0.47, blue: 0.52)
        case .display: return Color(red: 0.2, green: 0.42, blue: 0.87)
        }
    }

    var group: String {
        switch self {
        case .downloads: return "Downloading"
        case .nowPlaying: return "Now playing"
        case .section: return "Go to"
        case .discord, .discordApp: return "Social"
        case .recent: return "Recently played"
        case .add, .settings, .display: return "DuoHome"
        }
    }
}

/// Slide-out glass panel opened with the Menu button.
struct GuideView: View {
    let rows: [GuideRow]
    let highlighted: Int
    let profileName: String
    let onSelect: (Int) -> Void
    /// Touch on the Now Playing card highlights it (its buttons only show then).
    var onHighlight: (Int) -> Void = { _ in }

    private var nowPlayingHighlighted: Bool {
        rows.indices.contains(highlighted) && rows[highlighted] == .nowPlaying
    }

    private var downloadsHighlighted: Bool {
        rows.indices.contains(highlighted) && rows[highlighted] == .downloads
    }

    @ObservedObject private var friends = SteamFriends.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                AvatarView(name: profileName, size: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profileName)
                        .font(.themed(size: 20, weight: .bold))
                    TimelineView(.everyMinute) { context in
                        Text(context.date, style: .time)
                    }
                    .font(.themed(size: 14, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.66))
                }
                Spacer(minLength: 0)
                if !friends.online.isEmpty {
                    HStack(spacing: 6) {
                        Circle().fill(Color.green).frame(width: 8, height: 8)
                        Text("\(friends.online.count) online")
                    }
                    .font(.themed(size: 13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(Theme.text.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(Theme.text.opacity(0.12), lineWidth: 1))
                }
            }
            .padding(.bottom, 12)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if case .section = row, index == 0 || rows[index - 1].group != row.group {
                                friendsSection
                            }
                            if index == 0 || rows[index - 1].group != row.group {
                                Text(row.group.uppercased())
                                    .font(.themed(size: 12, weight: .bold))
                                    .tracking(0.6)
                                    .foregroundStyle(Theme.text.opacity(0.55))
                                    .padding(.top, index == 0 ? 0 : 12)
                                    .padding(.leading, 8)
                                    .padding(.bottom, 2)
                            }
                            if row == .downloads {
                                // Tapping it opens the title, like A.
                                GuideDownloadsCard(highlighted: index == highlighted) {
                                    onSelect(index)
                                }
                                .id(row.id)
                            } else if row == .nowPlaying {
                                GuideNowPlayingCard(highlighted: index == highlighted) {
                                    onHighlight(index)
                                }
                                .id(row.id)
                            } else {
                            Button { onSelect(index) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: row.symbol)
                                        .font(.themed(size: 14, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(width: 30, height: 30)
                                        .background {
                                            RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous)
                                                .fill(LinearGradient(colors: [row.tint.opacity(0.85), row.tint],
                                                                     startPoint: .top, endPoint: .bottom))
                                        }
                                    Text(row.title)
                                        .font(.themed(size: 16, weight: .medium))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                                        .fill(Theme.text.opacity(index == highlighted ? 0.12 : 0.05))
                                )
                                .contentShape(Rectangle())
                                .consoleFocus(index == highlighted, radius: 14, zoom: 1.02)
                            }
                            .buttonStyle(.plain)
                            .id(row.id)
                            }
                        }
                    }
                }
                // Five tabs plus everything else can run past a short screen.
                .onChange(of: highlighted) { _, index in
                    guard rows.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(rows[index].id, anchor: .center) }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 18) {
                if nowPlayingHighlighted {
                    Hint(glyph: "A", text: "Play / Pause")
                    Hint(glyph: "← →", text: "Skip")
                } else if downloadsHighlighted {
                    Hint(glyph: "A", text: "Open")
                } else {
                    Hint(glyph: "A", text: "Select")
                }
                Hint(glyph: "B", text: "Close")
            }
            .font(.themed(size: 14, weight: .medium))
            .foregroundStyle(Theme.text.opacity(0.72))
            .padding(.leading, 6)
        }
        .padding(22)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(34)))
        .animation(.easeInOut(duration: 0.15), value: highlighted)
        .onAppear { friends.refresh() }
    }

    /// Steam friends online (Phase 15), above "Go to". To look at; Home has them too.
    @ViewBuilder
    private var friendsSection: some View {
        let online = friends.online
        if !online.isEmpty {
            Text("FRIENDS · \(online.count) ONLINE")
                .font(.themed(size: 12, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Theme.text.opacity(0.55))
                .padding(.top, 12)
                .padding(.leading, 8)
                .padding(.bottom, 2)
            ForEach(online.prefix(3)) { friend in
                HStack(spacing: 10) {
                    FriendAvatar(friend: friend, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(friend.name)
                            .font(.themed(size: 14, weight: .semibold))
                            .lineLimit(1)
                        Text(friend.status)
                            .font(.themed(size: 12, weight: .medium))
                            .foregroundStyle(Theme.text.opacity(0.66))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }
        }
    }
}

/// The Guide's Now Playing card: album art, song and artist, a progress bar with the time
/// left, and (while highlighted) previous, play/pause and next. Shown whenever Apple Music has
/// a song loaded, so a paused song can be resumed from here.
struct GuideNowPlayingCard: View {
    let highlighted: Bool
    let onTap: () -> Void
    @EnvironmentObject private var music: MusicController

    var body: some View {
        if let info = music.nowPlaying {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    artwork(info.artwork)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(info.title)
                            .font(.themed(size: 16, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(info.artist.isEmpty ? info.album : info.artist)
                            .font(.themed(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !highlighted {
                        Image(systemName: music.isPlaying ? "waveform" : "pause.fill")
                            .font(.themed(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.text.opacity(0.6))
                            .symbolEffect(.variableColor.iterative, isActive: music.isPlaying)
                    }
                }
                progress(info)
                if highlighted {
                    GlassEffectContainer(spacing: 10) {
                        HStack(spacing: 10) {
                            control("backward.fill") { music.previous() }
                            control(music.isPlaying ? "pause.fill" : "play.fill", prominent: true) {
                                music.togglePlayPause()
                            }
                            control("forward.fill") { music.next() }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                    .fill(Theme.text.opacity(highlighted ? 0.2 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                    .strokeBorder(Theme.text.opacity(highlighted ? 0.6 : 0), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous))
            .onTapGesture(perform: onTap)
            .animation(.easeInOut(duration: 0.18), value: highlighted)
        }
    }

    private func artwork(_ image: UIImage?) -> some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Theme.tile
                    Image(systemName: "music.note")
                        .font(.themed(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.5))
                }
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(9), style: .continuous))
    }

    private func progress(_ info: NowPlayingInfo) -> some View {
        let duration = max(info.duration, 0)
        let elapsed = min(max(music.elapsed, 0), duration)
        let fraction = duration > 0 ? elapsed / duration : 0
        return HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.text.opacity(0.18))
                    Capsule().fill(Theme.text.opacity(0.85))
                        .frame(width: max(geo.size.width * fraction, 3))
                }
            }
            .frame(height: 4)
            Text(duration > 0 ? "-" + Self.clock(duration - elapsed) : "")
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.text.opacity(0.7))
                .frame(minWidth: 40, alignment: .trailing)
        }
        .animation(.linear(duration: 0.9), value: elapsed)
    }

    private func control(_ symbol: String, prominent: Bool = false, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.select()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.themed(size: prominent ? 19 : 15, weight: .bold))
                .frame(width: prominent ? 28 : 22, height: prominent ? 28 : 22)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    static func clock(_ seconds: Double) -> String {
        let total = max(Int(seconds.rounded()), 0)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// The Guide's downloads card: what's downloading, a progress bar, the percentage and about how
/// long is left. One line per movie, or per season of a show ("Season 2: 4 of 10"); with more
/// than two, the first two and "+3 more". Shown only while something is actually downloading.
struct GuideDownloadsCard: View {
    let highlighted: Bool
    let onTap: () -> Void
    @ObservedObject private var downloads = Downloads.shared
    @EnvironmentObject private var media: MediaLibrary

    var body: some View {
        let groups = downloads.activeGroups
        if !groups.isEmpty {
            // Ticks every second, so the time left keeps moving between progress updates.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(groups.prefix(2)) { group in
                        line(for: group, now: context.date, compact: groups.count > 1)
                    }
                    if groups.count > 2 {
                        Text("+\(groups.count - 2) more")
                            .font(.themed(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                    .fill(Theme.text.opacity(highlighted ? 0.2 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous)
                    .strokeBorder(Theme.text.opacity(highlighted ? 0.6 : 0), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous))
            .onTapGesture(perform: onTap)
            .animation(.easeInOut(duration: 0.18), value: highlighted)
        }
    }

    private func line(for group: DownloadGroup, now: Date, compact: Bool) -> some View {
        let title = media.title(withID: group.titleID)
        let (done, total) = downloads.progress(of: group)
        let fraction = total > 0 ? min(Double(done) / Double(total), 1) : 0
        let percent = Int((fraction * 100).rounded(.down))
        return HStack(alignment: .center, spacing: 12) {
            poster(title, compact: compact)
            VStack(alignment: .leading, spacing: 4) {
                Text(heading(group, title: title))
                    .font(.themed(size: compact ? 14 : 16, weight: .bold, design: .rounded))
                    .lineLimit(1)
                if let detail = detail(group, title: title) {
                    Text(detail)
                        .font(.themed(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(1)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.text.opacity(0.18))
                        Capsule().fill(Theme.text.opacity(0.85))
                            .frame(width: max(geo.size.width * fraction, 3))
                    }
                }
                .frame(height: 4)
                .animation(.linear(duration: 0.5), value: fraction)
                Text("\(percent)% · " + downloads.timeLeft(for: group, now: now).text)
                    .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .lineLimit(1)
            }
        }
    }

    /// "Severance · S2:E4" for one episode, "Severance" for a season, the title for a movie.
    private func heading(_ group: DownloadGroup, title: MediaTitle?) -> String {
        let name = title?.title ?? group.items.first?.file.name ?? "Download"
        guard group.items.count == 1, let item = group.items.first, let season = item.season,
              let number = item.episodeNumber else { return name }
        return "\(name) · S\(season):E\(number)"
    }

    /// The episode's name for one episode, "Season 2: 4 of 10" for several.
    private func detail(_ group: DownloadGroup, title: MediaTitle?) -> String? {
        guard let season = group.season else { return nil }
        if group.items.count == 1, let id = group.items.first?.episodeID {
            return title?.episodes.first { $0.id == id }?.name
        }
        let saved = group.items.filter { $0.state == .done }.count
        return "Season \(season): \(saved) of \(group.items.count)"
    }

    private func poster(_ title: MediaTitle?, compact: Bool) -> some View {
        let width: CGFloat = compact ? 34 : 40
        return ZStack {
            Theme.tile
            if let url = TMDBImage.url(title?.posterPath, size: "w342") {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "arrow.down.circle")
                            .font(.themed(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.text.opacity(0.5))
                    }
                }
            } else {
                Image(systemName: "arrow.down.circle")
                    .font(.themed(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text.opacity(0.5))
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(6), style: .continuous))
    }
}
