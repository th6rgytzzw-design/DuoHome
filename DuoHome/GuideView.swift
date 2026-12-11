import SwiftUI
import UIKit

enum GuideRow: Identifiable, Equatable {
    /// Apple Music's Now Playing card, on top while a song is loaded.
    case nowPlaying
    case section(AppSection)
    case discord
    case discordApp
    case recent(LauncherItem)
    case add
    case settings

    var id: String {
        switch self {
        case .nowPlaying: return "nowPlaying"
        case .section(let section): return "section-\(section.rawValue)"
        case .discord: return "discord"
        case .discordApp: return "discordApp"
        case .recent(let item): return "recent-\(item.id.uuidString)"
        case .add: return "add"
        case .settings: return "settings"
        }
    }

    var title: String {
        switch self {
        case .nowPlaying: return "Now Playing"
        case .section(let section): return section.title
        case .discord: return "Discord"
        case .discordApp: return "Open the Discord app"
        case .recent(let item): return item.name
        case .add: return "Add to library"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .nowPlaying: return "music.note"
        case .section(let section): return section.symbol
        case .discord: return "bubble.left.and.bubble.right.fill"
        case .discordApp: return "arrow.up.forward.app.fill"
        case .recent(let item): return item.category.symbol
        case .add: return "plus.circle.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var group: String {
        switch self {
        case .nowPlaying: return "Now playing"
        case .section: return "Go to"
        case .discord, .discordApp: return "Social"
        case .recent: return "Recently played"
        case .add, .settings: return "DuoHome"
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                AvatarView(name: profileName, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profileName)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                    TimelineView(.everyMinute) { context in
                        Text(context.date, style: .time)
                    }
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
                }
            }
            .padding(.bottom, 10)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index == 0 || rows[index - 1].group != row.group {
                                Text(row.group.uppercased())
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.text.opacity(0.55))
                                    .padding(.top, index == 0 ? 0 : 12)
                                    .padding(.leading, 12)
                            }
                            if row == .nowPlaying {
                                GuideNowPlayingCard(highlighted: index == highlighted) {
                                    onHighlight(index)
                                }
                                .id(row.id)
                            } else {
                            Button { onSelect(index) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: row.symbol)
                                        .font(.system(size: 17, weight: .semibold))
                                        .frame(width: 28)
                                    Text(row.title)
                                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Theme.text.opacity(index == highlighted ? 0.2 : 0))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Theme.text.opacity(index == highlighted ? 0.6 : 0), lineWidth: 1.5)
                                )
                                .contentShape(Rectangle())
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

            HStack(spacing: 14) {
                if nowPlayingHighlighted {
                    Hint(glyph: "A", text: "Play / Pause")
                    Hint(glyph: "← →", text: "Skip")
                } else {
                    Hint(glyph: "A", text: "Select")
                }
                Hint(glyph: "B", text: "Close")
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.8))
            .padding(.leading, 6)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.text)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .animation(.easeInOut(duration: 0.15), value: highlighted)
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
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .lineLimit(1)
                        Text(info.artist.isEmpty ? info.album : info.artist)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !highlighted {
                        Image(systemName: music.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 14, weight: .semibold))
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
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.text.opacity(highlighted ? 0.2 : 0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.text.opacity(highlighted ? 0.6 : 0), lineWidth: 1.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.5))
                }
            }
        }
        .frame(width: 52, height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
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
                .font(.system(size: 12, weight: .semibold, design: .rounded))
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
                .font(.system(size: prominent ? 19 : 15, weight: .bold))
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
