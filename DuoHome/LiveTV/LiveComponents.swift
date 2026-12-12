import SwiftUI

// Pieces shared by the Live TV page, the TV Guide and the full-screen live player.

/// A channel's logo on a plain plate (logos are often transparent and wide), or its initials.
struct ChannelLogo: View {
    let channel: LiveChannel
    var height: CGFloat = 46

    private var width: CGFloat { height * 1.45 }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.22, style: .continuous)
                .fill(Theme.tile)
            if let url = channel.logoURL {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(height * 0.12)
                    } else {
                        initials
                    }
                }
            } else {
                initials
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: height * 0.22, style: .continuous))
    }

    private var initials: some View {
        Text(channel.initials)
            .font(.themed(size: height * 0.34, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.75))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .padding(.horizontal, 4)
    }
}

/// A thin progress bar for how far into a show we are.
struct LiveProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.progressTrack)
                Capsule().fill(Theme.progress)
                    .frame(width: max(geo.size.width * min(max(fraction, 0), 1), 0))
            }
        }
    }
}

/// One channel in a list: number, logo, name, and what's on now with a progress bar.
struct LiveChannelRow: View {
    let channel: LiveChannel
    let now: LiveProgram?
    let date: Date
    let focused: Bool
    let favorite: Bool
    /// The channel on screen (in the corner or full screen).
    let playing: Bool
    var compact: Bool = false

    static func height(compact: Bool) -> CGFloat { compact ? 58 : 66 }

    var body: some View {
        HStack(spacing: 12) {
            if let number = channel.number {
                Text("\(number)")
                    .font(.themed(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .lineLimit(1)
                    .frame(minWidth: 30, alignment: .trailing)
            }
            ChannelLogo(channel: channel, height: compact ? 36 : 42)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(channel.name)
                        .font(.themed(size: compact ? 15 : 16, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    if favorite {
                        Image(systemName: "star.fill")
                            .font(.themed(size: 11, weight: .bold))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                    if playing {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.themed(size: 11, weight: .bold))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                }
                if let now {
                    Text(now.title)
                        .font(.themed(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                        .lineLimit(1)
                    LiveProgressBar(fraction: now.progress(at: date))
                        .frame(maxWidth: 220)
                        .frame(height: 3)
                }
            }
            Spacer(minLength: 6)
            if let now, !compact {
                Text(now.remaining(at: date))
                    .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .lineLimit(1)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .frame(height: Self.height(compact: compact))
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .fill(Theme.text.opacity(focused ? 0.16 : 0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0)
        }
        .contentShape(Rectangle())
    }
}

/// Now and next for a channel, under a preview.
struct LiveNowNext: View {
    let now: LiveProgram?
    let next: LiveProgram?
    let date: Date
    var showsDetail = true
    var detailLines = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let now {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text("NOW")
                            .font(.themed(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.6))
                        Text(now.timeRange)
                            .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.text.opacity(0.7))
                        Spacer(minLength: 4)
                        Text(now.remaining(at: date))
                            .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.text.opacity(0.6))
                    }
                    Text(now.title)
                        .font(.themed(size: 17, weight: .bold, design: .rounded))
                        .lineLimit(2)
                    LiveProgressBar(fraction: now.progress(at: date))
                        .frame(height: 4)
                    if showsDetail, let detail = now.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.themed(size: 13, weight: .regular, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.8))
                            .lineLimit(detailLines)
                    }
                }
            }
            if let next {
                HStack(spacing: 8) {
                    Text("NEXT")
                        .font(.themed(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.6))
                    Text(LiveProgram.clock.string(from: next.start))
                        .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.text.opacity(0.7))
                    Text(next.title)
                        .font(.themed(size: 14, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                }
            }
            if now == nil && next == nil {
                Text("No guide information for this channel")
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.65))
            }
        }
        .foregroundStyle(Theme.text)
    }
}

/// The channel list over full-screen video (and the quad box's channel picker): the group's
/// name with ←/→, its channels with what's on now, and controller hints.
struct LiveChannelListPanel: View {
    /// Shown before the group's name ("Box 2").
    var label: String? = nil
    let group: LiveGroup
    let channels: [LiveChannel]
    let focus: Int
    let date: Date
    /// Channels marked with a speaker.
    let playing: Set<Int>
    let controllerConnected: Bool
    let hints: [(glyph: String, text: String)]
    let width: CGFloat
    let onTap: (Int) -> Void

    @EnvironmentObject private var store: LiveTVStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let label {
                Text(label)
                    .font(.themed(size: 12, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .textCase(.uppercase)
            }
            HStack(spacing: 8) {
                if controllerConnected { ButtonGlyph("←").foregroundStyle(Theme.text.opacity(0.6)) }
                Image(systemName: group.symbol)
                Text(group.title)
                    .font(.themed(size: 18, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if controllerConnected { ButtonGlyph("→").foregroundStyle(Theme.text.opacity(0.6)) }
                Spacer(minLength: 4)
                Text("\(channels.count)")
                    .font(.themed(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            if channels.isEmpty {
                Text(group == .favorites ? "No favorites yet. Press Y on a channel to add it." : "No channels here.")
                    .font(.themed(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
                    .padding(.vertical, 12)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                                LiveChannelRow(channel: channel,
                                               now: store.nowAndNext(for: channel, at: date).now,
                                               date: date,
                                               focused: index == focus,
                                               favorite: store.isFavorite(channel),
                                               playing: playing.contains(channel.id),
                                               compact: true)
                                    .id(channel.id)
                                    .onAppear { store.requestEPG(for: channel) }
                                    .onTapGesture { onTap(index) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onAppear {
                        if channels.indices.contains(focus) { proxy.scrollTo(channels[focus].id, anchor: .center) }
                    }
                    .onChange(of: focus) { _, index in
                        guard channels.indices.contains(index) else { return }
                        withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(channels[index].id, anchor: .center) }
                    }
                    .onChange(of: group) { _, _ in
                        guard channels.indices.contains(focus) else { return }
                        proxy.scrollTo(channels[focus].id, anchor: .center)
                    }
                }
            }
            if controllerConnected {
                HStack(spacing: 12) {
                    ForEach(hints.indices, id: \.self) { index in
                        Hint(glyph: hints[index].glyph, text: hints[index].text)
                    }
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .padding(14)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
    }
}

extension View {
    /// Reports where the corner preview goes, so the live player can draw the video there.
    func livePreviewSlot(_ player: LivePlayer, owner: String) -> some View {
        onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(LivePlayer.rootSpace))
        } action: { rect in
            player.setPreviewSlot(rect, owner: owner)
        }
        .onDisappear { player.clearPreviewSlot(owner: owner) }
    }
}

extension LivePlayer {
    /// The root view's coordinate space, which the player's video layer is drawn in.
    static let rootSpace = "duohome-root"
}
