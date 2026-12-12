import Combine
import SwiftUI

/// The live player's video, drawn over the whole app: in the corner slot a list reports
/// (`previewSlot`), full screen, or in the quad box's boxes. The same video view grows from the
/// corner to full screen (and into the quad box's first box), so nothing reconnects. With two
/// or more streams, a second player sits behind the picture while the next channel starts, or in
/// the full-screen channel list's preview window.
struct LivePlayerLayer: View {
    let size: CGSize
    let insets: EdgeInsets

    @EnvironmentObject private var live: LivePlayer

    /// The whole display, safe areas included, in the root view's coordinates.
    private var fullRect: CGRect {
        CGRect(x: -insets.leading, y: -insets.top,
               width: size.width + insets.leading + insets.trailing,
               height: size.height + insets.top + insets.bottom)
    }

    private struct SurfaceLayout {
        var rect: CGRect
        var visible: Bool
        var corner: CGFloat
        var z: Double

    }

    private func layout(for stream: LiveStream) -> SurfaceLayout {
        if live.mode == .quad { return quadLayout(for: stream) }
        let full = live.mode == .fullScreen
        let pictureRect = full ? fullRect : live.previewSlot
        let corner: CGFloat = full ? 0 : 14
        if stream.slot == live.mainIndex {
            return SurfaceLayout(rect: pictureRect, visible: live.channel != nil && pictureRect.width > 1,
                                 corner: corner, z: 2)
        }
        guard stream.slot == live.standbyIndex else { return hidden }
        if full && live.peek != nil {
            return SurfaceLayout(rect: live.peekSlot, visible: live.peekSlot.width > 1, corner: 12, z: 3)
        }
        // Behind the picture while the next channel starts.
        return SurfaceLayout(rect: pictureRect, visible: live.pending != nil && pictureRect.width > 1,
                             corner: corner, z: 1)
    }

    /// The quad box's boxes, in the root view's coordinates.
    private var quadRects: [CGRect] {
        QuadGeometry.rects(layout: live.quadLayout, count: live.quadBoxes.count,
                           in: CGRect(origin: .zero, size: fullRect.size))
            .map { $0.offsetBy(dx: fullRect.minX, dy: fullRect.minY) }
    }

    private func quadLayout(for stream: LiveStream) -> SurfaceLayout {
        let rects = quadRects
        for (index, box) in live.quadBoxes.enumerated() where index < rects.count {
            let big = live.quadZoomed && index == live.quadFocus
            let shown = !live.quadZoomed || big
            let rect = big ? fullRect : rects[index]
            let corner: CGFloat = big ? 0 : 10
            if box.stream == stream.slot {
                return SurfaceLayout(rect: rect, visible: shown && box.channel != nil, corner: corner, z: big ? 3 : 2)
            }
            if box.pending == stream.slot {
                // The box's next channel, starting behind its picture.
                return SurfaceLayout(rect: rect, visible: shown, corner: corner, z: big ? 2.5 : 1)
            }
        }
        return hidden
    }

    /// A stream that isn't showing waits, invisible, over the whole display, so a box that
    /// starts using it grows into place rather than flying in from a corner.
    private var hidden: SurfaceLayout {
        SurfaceLayout(rect: fullRect, visible: false, corner: 0, z: 0)
    }

    var body: some View {
        let full = live.mode == .fullScreen
        let quad = live.mode == .quad
        ZStack(alignment: .topLeading) {
            if full || quad {
                Color.black
                    .frame(width: fullRect.width, height: fullRect.height)
                    .position(x: fullRect.midX, y: fullRect.midY)
                    .zIndex(0)
            }
            ForEach(live.streams, id: \.slot) { stream in
                let place = layout(for: stream)
                VLCVideoSurface(view: stream.view)
                    .frame(width: max(place.rect.width, 1), height: max(place.rect.height, 1))
                    .clipShape(RoundedRectangle(cornerRadius: place.corner, style: .continuous))
                    .position(x: place.rect.midX, y: place.rect.midY)
                    .opacity(place.visible ? 1 : 0)
                    .allowsHitTesting(false)
                    .zIndex(place.z)
                    // Streams going out of sight disappear at once instead of animating away.
                    .transaction { transaction in
                        if !place.visible { transaction.animation = nil }
                    }
            }
            if full {
                LiveFullScreenView()
                    .frame(width: size.width, height: size.height)
                    .environment(\.colorScheme, .dark)
                    .zIndex(5)
            } else if quad {
                LiveQuadView(size: fullRect.size, insets: insets)
                    .frame(width: fullRect.width, height: fullRect.height)
                    .position(x: fullRect.midX, y: fullRect.midY)
                    .environment(\.colorScheme, .dark)
                    .zIndex(5)
            } else if live.mode == .preview, live.previewSlot.width > 1 {
                previewStatus
                    .frame(width: live.previewSlot.width, height: live.previewSlot.height)
                    .position(x: live.previewSlot.midX, y: live.previewSlot.midY)
                    .allowsHitTesting(false)
                    .zIndex(4)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: full)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: quad)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: live.quadZoomed)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: live.quadLayout)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: live.quadBoxes.map(\.id))
        .onChange(of: fullRect.size, initial: true) { _, newSize in live.setFullSize(newSize) }
    }

    /// A spinner while the corner preview starts, or a note if it couldn't.
    @ViewBuilder
    private var previewStatus: some View {
        if live.failed {
            VStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.themed(size: 20, weight: .semibold))
                Text("Couldn't play this channel")
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(Color.white)
        } else if live.isBuffering {
            ProgressView()
                .controlSize(.regular)
                .tint(Color.white)
        }
    }
}

// MARK: - Full screen

/// The controls over full-screen live TV.
///
/// Controller: ↑/↓ or L1/R1 change channel, A shows the info banner (←/→ then pick Channels,
/// Favorite, Audio, Subtitles or Fit, and A again), X opens the channel list over the video, Y
/// goes back to the last channel, B returns to the corner preview.
struct LiveFullScreenView: View {
    @EnvironmentObject private var live: LivePlayer
    @EnvironmentObject private var store: LiveTVStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var infoVisible = true
    @State private var hideTask: Task<Void, Never>?
    /// The highlighted button in the info banner (controller), if any.
    @State private var stripFocus: Int?
    @State private var listOpen = false
    @State private var listGroup: LiveGroup = .all
    @State private var listChannels: [LiveChannel] = []
    @State private var listFocus = 0
    @State private var trackPanel: TrackKind?
    @State private var panelOptions: [TrackOption] = []
    @State private var panelCurrent: Int32 = -1
    @State private var panelFocus = 0
    @State private var banner: String?
    @State private var now = Date()

    private let clock = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    enum StripButton: CaseIterable {
        case channels, quad, favorite, audio, subtitles, fit
    }

    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { toggleInfo() }

                if live.isBuffering && !live.failed {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Theme.text)
                        .padding(22)
                        .glassEffect(Theme.glass, in: .circle)
                }

                if live.failed {
                    failureCard
                }

                if infoVisible && !listOpen && !live.failed {
                    infoBanner(width: size.width)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    closeButton
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(24)
                        .transition(.opacity)
                }

                if listOpen {
                    channelList(size: size)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }

                if let kind = trackPanel {
                    TrackPanel(
                        kind: kind,
                        options: panelOptions,
                        current: panelCurrent,
                        focus: panelFocus,
                        controllerConnected: controllerConnected,
                        onSelect: { selectTrack(at: $0) },
                        onSwitch: { openPanel($0) },
                        onClose: { closePanel() }
                    )
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                    .zIndex(2)
                }

                if let banner {
                    Text(banner)
                        .font(.themed(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .glassEffect(Theme.glass, in: .capsule)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 24)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.22), value: infoVisible)
        .animation(.easeInOut(duration: 0.22), value: listOpen)
        .onReceive(nav.liveEvents) { handle($0) }
        .onReceive(clock) { now = $0 }
        .onAppear {
            now = Date()
            poke()
            if let channel = live.channel { store.requestEPG(for: channel) }
        }
        .onChange(of: live.changeCount) { _, _ in
            now = Date()
            stripFocus = nil
            poke()
            if let channel = live.channel { store.requestEPG(for: channel) }
        }
        .onDisappear {
            hideTask?.cancel()
            live.endPeek()
        }
    }

    // MARK: Info banner

    private func infoBanner(width: CGFloat) -> some View {
        let channel = live.channel
        let info = channel.map { store.nowAndNext(for: $0, at: now) }
        return VStack(alignment: .leading, spacing: 12) {
            if let channel {
                HStack(spacing: 14) {
                    ChannelLogo(channel: channel, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            if let number = channel.number {
                                Text("\(number)")
                                    .font(.themed(size: 18, weight: .heavy, design: .rounded).monospacedDigit())
                                    .foregroundStyle(Theme.text.opacity(0.6))
                            }
                            Text(channel.name)
                                .font(.themed(size: 22, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            if store.isFavorite(channel) {
                                Image(systemName: "star.fill")
                                    .font(.themed(size: 14, weight: .bold))
                            }
                        }
                        Text(live.group.title)
                            .font(.themed(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(now, style: .time)
                        .font(.themed(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                }
                LiveNowNext(now: info?.now, next: info?.next, date: now, showsDetail: width > 600, detailLines: 2)
            }
            strip
            if controllerConnected {
                HStack(spacing: 14) {
                    Hint(glyph: "↑↓", text: "Channel")
                    Hint(glyph: "Y", text: "Last channel")
                    Hint(glyph: "X", text: "Channels")
                    Hint(glyph: "B", text: "Back")
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .padding(18)
        .frame(maxWidth: min(width - 48, 760), alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
    }

    /// The banner's buttons, with their names when they fit (icons only on narrow screens, with
    /// the highlighted one's name).
    private var strip: some View {
        ViewThatFits(in: .horizontal) {
            stripRow(compact: false)
            stripRow(compact: true)
        }
    }

    private func stripRow(compact: Bool) -> some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(Array(StripButton.allCases.enumerated()), id: \.offset) { index, button in
                    let focused = stripFocus == index && controllerConnected
                    Button { activate(button) } label: {
                        if compact && !focused {
                            Image(systemName: symbol(of: button))
                                .font(.themed(size: 14, weight: .semibold))
                        } else {
                            Label(title(of: button), systemImage: symbol(of: button))
                                .font(.themed(size: 14, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.glass)
                    .overlay {
                        Capsule().strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0)
                    }
                    .scaleEffect(focused ? Theme.zoom(1.06) : 1)
                    .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func title(of button: StripButton) -> String {
        switch button {
        case .channels: return "Channels"
        case .quad: return "Quad box"
        case .favorite:
            if let channel = live.channel, store.isFavorite(channel) { return "Favorite" }
            return "Add to Favorites"
        case .audio: return "Audio"
        case .subtitles: return "Subtitles"
        case .fit: return live.fit.title
        }
    }

    private func symbol(of button: StripButton) -> String {
        switch button {
        case .channels: return "list.bullet"
        case .quad: return "square.grid.2x2"
        case .favorite:
            if let channel = live.channel, store.isFavorite(channel) { return "star.fill" }
            return "star"
        case .audio: return TrackKind.audio.symbol
        case .subtitles: return TrackKind.subtitles.symbol
        case .fit: return live.fit.symbol
        }
    }

    private func activate(_ button: StripButton) {
        switch button {
        case .channels:
            openList()
        case .quad:
            openQuad()
        case .favorite:
            toggleFavorite(live.channel)
        case .audio:
            openPanel(.audio)
        case .subtitles:
            openPanel(.subtitles)
        case .fit:
            let next = live.cycleFit()
            flash("\(next.title): \(next.detail)")
            poke()
        }
    }

    private var closeButton: some View {
        Button { close() } label: {
            Image(systemName: "xmark")
                .font(.themed(size: 17, weight: .bold))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
    }

    private var failureCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle.fill").font(.themed(size: 34))
            Text("\(live.channel?.name ?? "This channel") couldn't be played.")
                .font(.themed(size: 17, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
            Text("The provider may be busy, or the channel may be off the air. Check your login in Settings › Live TV if no channel plays.")
                .font(.themed(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .multilineTextAlignment(.center)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button { live.retry() } label: {
                        HStack(spacing: 8) {
                            if controllerConnected { ButtonGlyph("A") }
                            Text("Try again")
                        }
                        .foregroundStyle(Theme.onProminent)
                    }
                    .prominentGlassButton()
                    Button { close() } label: {
                        HStack(spacing: 8) {
                            if controllerConnected { ButtonGlyph("B") }
                            Text("Close")
                        }
                        .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.glass)
                }
            }
            if controllerConnected {
                Text("↑/↓ to try another channel")
                    .font(.themed(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
        }
        .foregroundStyle(Theme.text)
        .padding(28)
        .frame(maxWidth: 460)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
    }

    // MARK: Channel list over the video

    private func channelList(size: CGSize) -> some View {
        let landscape = size.width > size.height
        let panelWidth = landscape ? min(max(size.width * 0.42, 340), 480) : size.width - 32
        let highlighted = listChannels.indices.contains(listFocus) ? listChannels[listFocus] : nil
        let twoStreams = store.allowsTwoStreams
        return HStack(alignment: .top, spacing: 16) {
            LiveChannelListPanel(
                group: listGroup,
                channels: listChannels,
                focus: listFocus,
                date: now,
                playing: Set([live.channel?.id].compactMap { $0 }),
                controllerConnected: controllerConnected,
                hints: [("A", "Watch"), ("Y", "Favorite"), ("L1 R1", "Page"), ("B", "Close")],
                width: panelWidth,
                onTap: { tapList($0) }
            )

            if landscape, let highlighted {
                VStack(alignment: .leading, spacing: 12) {
                    if twoStreams && highlighted.id != live.channel?.id {
                        // The second stream previews the highlighted channel here.
                        let previewWidth = min(size.width - panelWidth - 80, 420)
                        ZStack {
                            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                                .fill(Color.black.opacity(0.6))
                            if !live.peekReady {
                                ProgressView().tint(Color.white)
                            }
                        }
                        .frame(width: previewWidth, height: previewWidth * 9 / 16)
                        .onGeometryChange(for: CGRect.self) { proxy in
                            proxy.frame(in: .named(LivePlayer.rootSpace))
                        } action: { rect in
                            live.peekSlot = rect
                        }
                    }
                    HStack(spacing: 10) {
                        ChannelLogo(channel: highlighted, height: 34)
                        Text(highlighted.name)
                            .font(.themed(size: 17, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                    }
                    let info = store.nowAndNext(for: highlighted, at: now)
                    LiveNowNext(now: info.now, next: info.next, date: now, showsDetail: true, detailLines: 4)
                }
                .padding(16)
                .frame(maxWidth: 452, alignment: .leading)
                .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func openList() {
        let group = live.group
        listGroup = group
        listChannels = live.list.isEmpty ? store.channels(in: group) : live.list
        listFocus = live.channel.flatMap { current in listChannels.firstIndex { $0.id == current.id } } ?? 0
        stripFocus = nil
        Haptics.select()
        withAnimation { listOpen = true }
        hideTask?.cancel()
        peekHighlighted()
    }

    private func closeList() {
        Haptics.back()
        live.endPeek()
        withAnimation { listOpen = false }
        poke()
    }

    /// Groups the list moves through with ←/→: empty Favorites and Recently Watched are skipped.
    private var listGroups: [LiveGroup] {
        store.groups.filter { group in
            switch group {
            case .favorites, .recents: return !store.channels(in: group).isEmpty
            default: return true
            }
        }
    }

    private func switchGroup(by delta: Int) {
        let groups = listGroups
        guard !groups.isEmpty else { return }
        let index = groups.firstIndex(of: listGroup) ?? 0
        let next = groups[((index + delta) % groups.count + groups.count) % groups.count]
        listGroup = next
        listChannels = store.channels(in: next)
        listFocus = live.channel.flatMap { current in listChannels.firstIndex { $0.id == current.id } } ?? 0
        Haptics.tick()
        peekHighlighted()
    }

    private func moveList(by delta: Int) {
        guard !listChannels.isEmpty else { Haptics.bump(); return }
        let next = min(max(listFocus + delta, 0), listChannels.count - 1)
        if next != listFocus {
            listFocus = next
            Haptics.tick()
            peekHighlighted()
        } else {
            Haptics.bump()
        }
    }

    private func peekHighlighted() {
        guard listChannels.indices.contains(listFocus) else {
            live.endPeek()
            return
        }
        let channel = listChannels[listFocus]
        store.requestEPG(for: channel)
        live.showPeek(channel)
    }

    private func chooseFromList() {
        guard listChannels.indices.contains(listFocus) else { return }
        let channel = listChannels[listFocus]
        Haptics.select()
        live.setList(listChannels, group: listGroup)
        live.choose(channel)
        withAnimation { listOpen = false }
        poke()
    }

    private func tapList(_ index: Int) {
        if index == listFocus {
            chooseFromList()
        } else {
            listFocus = index
            Haptics.tick()
            peekHighlighted()
        }
    }

    // MARK: Tracks

    private func openPanel(_ kind: TrackKind) {
        let options = kind == .audio ? live.audioTracks : live.subtitleTracks
        let current = kind == .audio ? live.currentAudio : live.currentSubtitle
        panelOptions = options
        panelCurrent = current
        panelFocus = options.firstIndex { $0.id == current } ?? 0
        if trackPanel == nil { Haptics.select() } else { Haptics.tick() }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) { trackPanel = kind }
        hideTask?.cancel()
    }

    private func closePanel() {
        Haptics.back()
        withAnimation(.easeOut(duration: 0.2)) { trackPanel = nil }
        poke()
    }

    private func selectTrack(at index: Int) {
        guard let kind = trackPanel, panelOptions.indices.contains(index) else { return }
        let option = panelOptions[index]
        if kind == .audio { live.setAudio(option.id) } else { live.setSubtitle(option.id) }
        panelCurrent = option.id
        panelFocus = index
        Haptics.select()
        flash("\(kind.title): \(option.name)")
        withAnimation(.easeOut(duration: 0.2)) { trackPanel = nil }
        poke()
    }

    // MARK: Behaviour

    private func toggleInfo() {
        if infoVisible {
            withAnimation { infoVisible = false }
            stripFocus = nil
        } else {
            poke()
        }
    }

    /// Shows the banner and hides it again after a few seconds without input.
    private func poke() {
        if !infoVisible { withAnimation { infoVisible = true } }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, trackPanel == nil, !listOpen, !live.failed else { return }
            withAnimation(.easeInOut(duration: 0.3)) { infoVisible = false }
            stripFocus = nil
        }
    }

    private func flash(_ text: String) {
        withAnimation { banner = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if banner == text { withAnimation { banner = nil } }
        }
    }

    private func toggleFavorite(_ channel: LiveChannel?) {
        guard let channel else { return }
        store.toggleFavorite(channel)
        Haptics.select()
        flash(store.isFavorite(channel) ? "Added \(channel.name) to Favorites" : "Removed \(channel.name) from Favorites")
    }

    private func close() {
        Haptics.back()
        hideTask?.cancel()
        live.exitFullScreen()
    }

    /// Quad box: this channel in the first box, the rest from last time (or the channel list
    /// for the next one).
    private func openQuad() {
        guard store.streamLimit >= 2 else {
            Haptics.bump()
            flash("The quad box needs Streams at once set to 2 or more (Settings › Live TV)")
            return
        }
        hideTask?.cancel()
        Haptics.select()
        if !live.enterQuad() {
            Haptics.bump()
            flash("Couldn't open the quad box")
        }
    }

    private func handle(_ button: PadButton) {
        if trackPanel != nil {
            switch button {
            case .up, .down:
                let next = min(max(panelFocus + (button == .up ? -1 : 1), 0), max(panelOptions.count - 1, 0))
                if next != panelFocus { panelFocus = next; Haptics.tick() } else { Haptics.bump() }
            case .a: selectTrack(at: panelFocus)
            case .x: if trackPanel != .audio { openPanel(.audio) }
            case .y: if trackPanel != .subtitles { openPanel(.subtitles) }
            case .b: closePanel()
            default: break
            }
            return
        }

        if listOpen {
            switch button {
            case .up: moveList(by: -1)
            case .down: moveList(by: 1)
            case .l1: moveList(by: -8)
            case .r1: moveList(by: 8)
            case .left: switchGroup(by: -1)
            case .right: switchGroup(by: 1)
            case .a: chooseFromList()
            case .y:
                if listChannels.indices.contains(listFocus) { toggleFavorite(listChannels[listFocus]) }
            case .b, .x, .menu: closeList()
            default: break
            }
            return
        }

        if live.failed {
            switch button {
            case .a: live.retry()
            case .b: close()
            case .up, .l1: live.step(-1)
            case .down, .r1: live.step(1)
            case .x: openList()
            case .y: lastChannel()
            default: break
            }
            return
        }

        switch button {
        case .up, .l1:
            Haptics.tick()
            live.step(-1)
        case .down, .r1:
            Haptics.tick()
            live.step(1)
        case .left, .right:
            let count = StripButton.allCases.count
            if !infoVisible || stripFocus == nil {
                stripFocus = button == .left ? count - 1 : 0
                Haptics.tick()
            } else if let focus = stripFocus {
                let next = min(max(focus + (button == .left ? -1 : 1), 0), count - 1)
                if next == focus { Haptics.bump() } else { stripFocus = next; Haptics.tick() }
            }
            poke()
        case .a:
            if infoVisible, let focus = stripFocus, StripButton.allCases.indices.contains(focus) {
                activate(StripButton.allCases[focus])
            } else {
                Haptics.select()
                toggleInfo()
            }
        case .x:
            openList()
        case .y:
            lastChannel()
        case .b:
            close()
        case .menu:
            toggleInfo()
        default:
            poke()
        }
    }

    private func lastChannel() {
        if live.lastChannel() {
            Haptics.select()
        } else {
            Haptics.bump()
            flash("No channel before this one yet")
        }
    }
}
