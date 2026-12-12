import MediaPlayer
import SwiftUI

/// Floating glass window with a playlist's or album's songs. Pick any song to play from there,
/// or shuffle the whole thing. Controller: ↑/↓ move, A play, X shuffle, B close.
struct TrackListWindow: View {
    let item: MusicShelfItem
    let tracks: [MPMediaItem]
    let focus: Int
    let nowPlayingID: MPMediaEntityPersistentID?
    let isPlaying: Bool
    let controllerConnected: Bool
    let onPlay: (Int) -> Void
    let onShuffle: () -> Void
    let onClose: () -> Void

    private var summary: String {
        let count = tracks.count == 1 ? "1 song" : "\(tracks.count) songs"
        let seconds: Double = tracks.reduce(0.0) { $0 + max($1.playbackDuration, 0) }
        guard seconds > 0 else { return count }
        let minutes = Int(seconds / 60)
        let length = minutes >= 60 ? "\(minutes / 60) hr \(minutes % 60) min" : "\(max(minutes, 1)) min"
        return "\(count) · \(length)"
    }

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width - 32, 620)
            let height = max(min(geo.size.height - 24, 760), 200)

            ZStack {
                Theme.veil.opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)

                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(18)
                    Divider().overlay(Theme.text.opacity(0.15))
                    trackList
                    if controllerConnected {
                        HStack(spacing: 16) {
                            Hint(glyph: "A", text: "Play")
                            Hint(glyph: "X", text: "Shuffle")
                            Hint(glyph: "Y", text: "Pause")
                            Hint(glyph: "B", text: "Close")
                        }
                        .font(.themed(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                    }
                }
                .frame(width: width, height: height)
                .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(30)))
                .shadow(color: Theme.shadow.opacity(0.35), radius: 30, y: 10)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .foregroundStyle(Theme.text)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous).fill(Theme.text.opacity(0.1))
                if let art = item.artwork {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    Image(systemName: item.kind == .album ? "square.stack" : "music.note.list")
                        .font(.themed(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.5))
                }
            }
            .frame(width: 92, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                Text(item.name)
                    .font(.themed(size: 22, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                if !item.subtitle.isEmpty, item.kind == .album {
                    Text(item.subtitle)
                        .font(.themed(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .lineLimit(1)
                }
                Text(summary)
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button { onPlay(0) } label: {
                            Label("Play", systemImage: "play.fill")
                                .font(.themed(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.onProminent)
                        }
                        .prominentGlassButton()
                        Button(action: onShuffle) {
                            HStack(spacing: 6) {
                                Image(systemName: "shuffle")
                                Text("Shuffle")
                                if controllerConnected { ButtonGlyph("X") }
                            }
                            .font(.themed(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text)
                        }
                        .buttonStyle(.glass)
                    }
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.themed(size: 15, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
    }

    private var trackList: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(tracks.enumerated()), id: \.offset) { index, track in
                        TrackRow(
                            number: index + 1,
                            track: track,
                            showArtwork: item.kind == .playlist,
                            showArtist: item.kind == .playlist || (track.artist ?? "") != item.subtitle,
                            focused: index == focus,
                            playing: nowPlayingID == track.persistentID,
                            isPlaying: isPlaying
                        )
                        .id(index)
                        .onTapGesture { onPlay(index) }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 10)
            }
            .onAppear {
                if tracks.indices.contains(focus) { proxy.scrollTo(focus, anchor: .center) }
            }
            .onChange(of: focus) { _, newValue in
                withAnimation(.easeInOut(duration: 0.18)) {
                    proxy.scrollTo(newValue, anchor: .center)
                }
            }
        }
    }
}

private struct TrackRow: View {
    let number: Int
    let track: MPMediaItem
    let showArtwork: Bool
    let showArtist: Bool
    let focused: Bool
    let playing: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if showArtwork {
                    RoundedRectangle(cornerRadius: Theme.radius(6), style: .continuous).fill(Theme.text.opacity(0.1))
                    if let art = track.artwork?.image(at: CGSize(width: 80, height: 80)) {
                        Image(uiImage: art).resizable().scaledToFill()
                    }
                    if playing {
                        Theme.imageShade.opacity(0.45)
                        Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                            .font(.themed(size: 13, weight: .bold))
                            .foregroundStyle(Theme.onImage)
                    }
                } else if playing {
                    Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                        .font(.themed(size: 13, weight: .bold))
                } else {
                    Text("\(number)")
                        .font(.themed(size: 14, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.text.opacity(0.6))
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(6), style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(track.title ?? "Unknown song")
                    .font(.themed(size: 15, weight: playing ? .heavy : .semibold, design: .rounded))
                    .lineLimit(1)
                if showArtist, let artist = track.artist, !artist.isEmpty {
                    Text(artist)
                        .font(.themed(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.65))
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if track.playbackDuration > 0 {
                Text(PlayerView.format(ms: Int(track.playbackDuration * 1000)))
                    .font(.themed(size: 13, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                .fill(Theme.text.opacity(focused ? 0.18 : 0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                .strokeBorder(Theme.text.opacity(focused ? 0.65 : 0), lineWidth: 1.5)
        }
        .contentShape(Rectangle())
        .animation(.easeInOut(duration: 0.12), value: focused)
    }
}
