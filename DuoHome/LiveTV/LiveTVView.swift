import Combine
import SwiftUI

/// Watch › Live TV: a grid of the provider's categories (Favorites, Recently Watched and All
/// Channels first). A category opens its channel list, with logos, what's on now and a progress
/// bar, next to a live preview of the highlighted channel. A watches it full screen.
///
/// Controller: in the grid the d-pad moves and A opens; in a list ↑/↓ move, L1/R1 page, ←/→
/// switch category, A watches, Y adds to Favorites and B goes back to the grid. X refreshes
/// the channel list. ↑ from the top reaches the Watch pills.
struct LiveTVView: View {
    let events: PassthroughSubject<PadButton, Never>
    /// The Watch pills don't have the controller.
    let hasFocus: Bool
    let onExitTop: () -> Void

    @EnvironmentObject private var store: LiveTVStore
    @EnvironmentObject private var live: LivePlayer
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var openGroup: LiveGroup?
    @State private var groupFocus = 0
    @State private var channelFocus = 0
    @State private var gridColumns = 3
    @State private var now = Date()

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    private static let side: CGFloat = 28
    private static let owner = "live-tv"

    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            Group {
                if !store.isConfigured {
                    setupCard
                } else if store.channels.isEmpty || !store.channelsMatchLogin {
                    statusCard
                } else if let group = openGroup {
                    channelScreen(group, size: size)
                } else {
                    groupGrid(size: size)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .foregroundStyle(Theme.text)
        .onReceive(events) { handle($0) }
        .onReceive(clock) { now = $0 }
        .onAppear {
            now = Date()
            nav.backdrop = Backdrop(id: "live-tv", image: nil, url: nil)
            if store.needsRefresh {
                Task { await store.refresh() }
            } else {
                // Now and next for every channel at once (and the TV Guide) come from the XMLTV guide.
                Task { await store.loadGuide() }
            }
            if let group = openGroup { startPreview(in: group) }
        }
        .onDisappear { live.stopPreview(owner: Self.owner) }
        // Back from full screen: land on the channel that was being watched (it may be in
        // another category after using the channel list there).
        .onChange(of: live.mode) { oldMode, newMode in
            guard oldMode == .fullScreen, newMode == .preview, let channel = live.channel else { return }
            let group = live.group
            if openGroup != group { openGroup = group }
            let list = store.channels(in: group)
            if let index = list.firstIndex(where: { $0.id == channel.id }) { channelFocus = index }
        }
    }

    // MARK: Setup and status

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.themed(size: 38, weight: .semibold))
            Text("Watch live TV")
                .font(.themed(size: 28, weight: .heavy, design: .rounded))
            Text("Add your IPTV provider (Xtream Codes) in Settings › Live TV: its server address, your username and your password. You can also paste your M3U link there and DuoHome fills in the rest.")
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 560, alignment: .leading)
            Button { nav.showSettings = true } label: {
                HStack(spacing: 8) {
                    if controllerConnected { ButtonGlyph("A") }
                    Label("Open Settings", systemImage: "gearshape.fill")
                }
                .font(.themed(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.onProminent)
            }
            .prominentGlassButton()
        }
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.horizontal, Self.side)
        .padding(.vertical, 12)
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch store.state {
            case .failed(let message):
                Text("Couldn't load your channels")
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                Text(message)
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .frame(maxWidth: 560, alignment: .leading)
                HStack(spacing: 10) {
                    Button { Task { await store.refresh() } } label: {
                        HStack(spacing: 8) {
                            if controllerConnected { ButtonGlyph("A") }
                            Text("Try again")
                        }
                        .foregroundStyle(Theme.onProminent)
                    }
                    .prominentGlassButton()
                    Button { nav.showSettings = true } label: {
                        Text("Settings").foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.glass)
                }
            case .loading(let message):
                Text("Loading live TV")
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                HStack(spacing: 10) {
                    ProgressView().tint(Theme.text)
                    Text(message)
                }
                .font(.themed(size: 15, weight: .medium, design: .rounded))
            default:
                Text(store.channels.isEmpty ? "No channels yet" : "Your login changed")
                    .font(.themed(size: 26, weight: .heavy, design: .rounded))
                Text("Load the channel list from your provider.")
                    .font(.themed(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                Button { Task { await store.refresh() } } label: {
                    HStack(spacing: 8) {
                        if controllerConnected { ButtonGlyph("A") }
                        Label("Load channels", systemImage: "arrow.clockwise")
                    }
                    .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            }
        }
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.horizontal, Self.side)
        .padding(.vertical, 12)
    }

    // MARK: Categories

    private static func columns(for width: CGFloat) -> Int {
        max(2, Int((width - side * 2 + 14) / (230 + 14)))
    }

    private func groupGrid(size: CGSize) -> some View {
        let groups = store.groups
        let columns = Self.columns(for: size.width)
        let cardWidth = max((size.width - Self.side * 2 - CGFloat(columns - 1) * 14) / CGFloat(columns), 120)
        let items = Array(repeating: GridItem(.fixed(cardWidth), spacing: 14), count: columns)
        return VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: items, alignment: .leading, spacing: 14) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            LiveGroupCard(group: group,
                                          count: store.channels(in: group).count,
                                          focused: hasFocus && controllerConnected && index == groupFocus)
                                .frame(width: cardWidth, height: 78)
                                .id(group.id)
                                .onTapGesture { tapGroup(index) }
                        }
                    }
                    .padding(.horizontal, Self.side)
                    .padding(.vertical, 10)
                }
                .scrollClipDisabled()
                .onChange(of: groupFocus) { _, index in
                    guard groups.indices.contains(index) else { return }
                    withAnimation(.easeInOut(duration: 0.18)) { proxy.scrollTo(groups[index].id, anchor: .center) }
                }
            }
            hintBar {
                Hint(glyph: "A", text: "Open")
                Hint(glyph: "X", text: "Refresh")
                Hint(glyph: "L2 R2", text: "Tabs")
            }
        }
        .onChange(of: columns, initial: true) { _, value in gridColumns = value }
    }

    private func tapGroup(_ index: Int) {
        if index == groupFocus {
            open(groupAt: index)
        } else {
            groupFocus = index
            Haptics.tick()
        }
    }

    private func open(groupAt index: Int) {
        let groups = store.groups
        guard groups.indices.contains(index) else { return }
        let group = groups[index]
        Haptics.select()
        let list = store.channels(in: group)
        channelFocus = live.channel.flatMap { current in list.firstIndex { $0.id == current.id } } ?? 0
        withAnimation(.easeInOut(duration: 0.2)) { openGroup = group }
        startPreview(in: group)
    }

    // MARK: Channels

    private func channelScreen(_ group: LiveGroup, size: CGSize) -> some View {
        let channels = store.channels(in: group)
        let portrait = size.height > size.width
        let focused = channels.indices.contains(channelFocus) ? channels[channelFocus] : nil
        let previewWidth = portrait
            ? min(size.width - Self.side * 2, (size.height * 0.3) * 16 / 9)
            : min(max(size.width * 0.36, 260), 520)
        // The preview comes first: on the left in landscape, on top in portrait. One layout for
        // both keeps the preview's identity (and the playing channel) when the screen turns.
        let layout = portrait
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 22))
        return layout {
            VStack(alignment: .leading, spacing: 12) {
                previewBox(focused, width: previewWidth)
                if let focused {
                    let info = store.nowAndNext(for: focused, at: now)
                    if portrait {
                        LiveNowNext(now: info.now, next: info.next, date: now, showsDetail: false)
                    } else {
                        HStack(spacing: 10) {
                            ChannelLogo(channel: focused, height: 30)
                            Text(focused.name)
                                .font(.themed(size: 17, weight: .heavy, design: .rounded))
                                .lineLimit(1)
                        }
                        LiveNowNext(now: info.now, next: info.next, date: now, showsDetail: true,
                                    detailLines: size.height > 520 ? 5 : 3)
                    }
                }
            }
            .frame(width: previewWidth, alignment: .leading)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if controllerConnected { ButtonGlyph("←").foregroundStyle(Theme.text.opacity(0.6)) }
                    Image(systemName: group.symbol)
                    Text(group.title)
                        .font(.themed(size: 20, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if controllerConnected { ButtonGlyph("→").foregroundStyle(Theme.text.opacity(0.6)) }
                    Spacer(minLength: 4)
                    Text(channels.count == 1 ? "1 channel" : "\(channels.count) channels")
                        .font(.themed(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.6))
                }
                if channels.isEmpty {
                    Text(emptyMessage(for: group))
                        .font(.themed(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                        .padding(.vertical, 12)
                    Spacer(minLength: 0)
                } else {
                    channelList(channels)
                }
                hintBar {
                    Hint(glyph: "A", text: "Watch")
                    Hint(glyph: "Y", text: "Favorite")
                    Hint(glyph: "←→", text: "Category")
                    Hint(glyph: "B", text: "Categories")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, Self.side)
        .padding(.top, 4)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func emptyMessage(for group: LiveGroup) -> String {
        switch group {
        case .favorites: return "No favorites yet. Press Y on a channel (or use its banner's Add to Favorites) to keep it here."
        case .recents: return "Channels you watch full screen show up here."
        default: return "No channels in this category."
        }
    }

    private func channelList(_ channels: [LiveChannel]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 2) {
                    ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                        LiveChannelRow(channel: channel,
                                       now: store.nowAndNext(for: channel, at: now).now,
                                       date: now,
                                       focused: index == channelFocus && (hasFocus || !controllerConnected),
                                       favorite: store.isFavorite(channel),
                                       playing: live.channel?.id == channel.id && live.isActive)
                            .id(channel.id)
                            .onAppear { store.requestEPG(for: channel) }
                            .onTapGesture { tapChannel(index, in: channels) }
                    }
                }
                .padding(.vertical, 4)
            }
            .onAppear {
                if channels.indices.contains(channelFocus) { proxy.scrollTo(channels[channelFocus].id, anchor: .center) }
            }
            .onChange(of: channelFocus) { _, index in
                guard channels.indices.contains(index) else { return }
                withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(channels[index].id, anchor: .center) }
            }
            .onChange(of: openGroup) { _, _ in
                if channels.indices.contains(channelFocus) { proxy.scrollTo(channels[channelFocus].id, anchor: .center) }
            }
        }
    }

    /// The corner preview: the live player draws the video over this box.
    private func previewBox(_ channel: LiveChannel?, width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .fill(Color.black.opacity(0.55))
            if let channel {
                VStack(spacing: 8) {
                    ChannelLogo(channel: channel, height: 40)
                    Text("Preview")
                        .font(.themed(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let channel { watch(channel) }
        }
        .livePreviewSlot(live, owner: Self.owner)
        .onDisappear { live.stopPreview(owner: Self.owner) }
    }

    private func tapChannel(_ index: Int, in channels: [LiveChannel]) {
        if index == channelFocus {
            watch(channels[index])
        } else {
            channelFocus = index
            Haptics.tick()
            focusChanged()
        }
    }

    // MARK: Playback

    private func startPreview(in group: LiveGroup) {
        let channels = store.channels(in: group)
        guard channels.indices.contains(channelFocus) else { return }
        live.setList(channels, group: group)
        store.requestEPG(for: channels[channelFocus])
        live.preview(channels[channelFocus], owner: Self.owner)
    }

    private func focusChanged() {
        guard let group = openGroup else { return }
        startPreview(in: group)
    }

    private func watch(_ channel: LiveChannel) {
        guard let group = openGroup else { return }
        Haptics.launch()
        live.setList(store.channels(in: group), group: group)
        live.watch(channel)
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        if !store.isConfigured {
            if button == .a { nav.showSettings = true } else if button == .up { onExitTop() }
            return
        }
        if store.channels.isEmpty || !store.channelsMatchLogin {
            switch button {
            case .a, .x: Task { await store.refresh() }
            case .up: onExitTop()
            default: break
            }
            return
        }
        if let group = openGroup {
            handleChannels(button, group: group)
        } else {
            handleGrid(button)
        }
    }

    private func handleGrid(_ button: PadButton) {
        let count = store.groups.count
        guard count > 0 else { return }
        let columns = max(gridColumns, 1)
        switch button {
        case .left, .right:
            let next = groupFocus + (button == .left ? -1 : 1)
            if next >= 0 && next < count && next / columns == groupFocus / columns {
                groupFocus = next
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .up:
            if groupFocus - columns >= 0 {
                groupFocus -= columns
                Haptics.tick()
            } else {
                onExitTop()
            }
        case .down:
            if groupFocus + columns < count {
                groupFocus += columns
                Haptics.tick()
            } else if groupFocus / columns < (count - 1) / columns {
                groupFocus = count - 1
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .a:
            open(groupAt: groupFocus)
        case .x:
            refresh()
        default:
            break
        }
    }

    private func handleChannels(_ button: PadButton, group: LiveGroup) {
        let channels = store.channels(in: group)
        switch button {
        case .up:
            if channelFocus > 0 {
                channelFocus -= 1
                Haptics.tick()
                focusChanged()
            } else {
                onExitTop()
            }
        case .down:
            if channelFocus + 1 < channels.count {
                channelFocus += 1
                Haptics.tick()
                focusChanged()
            } else {
                Haptics.bump()
            }
        case .l1, .r1:
            guard !channels.isEmpty else { return }
            let next = min(max(channelFocus + (button == .l1 ? -8 : 8), 0), channels.count - 1)
            if next != channelFocus {
                channelFocus = next
                Haptics.tick()
                focusChanged()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            switchGroup(by: button == .left ? -1 : 1, from: group)
        case .a:
            if channels.indices.contains(channelFocus) { watch(channels[channelFocus]) }
        case .y:
            guard channels.indices.contains(channelFocus) else { return }
            let channel = channels[channelFocus]
            store.toggleFavorite(channel)
            Haptics.select()
            nav.showToast(store.isFavorite(channel) ? "Added \(channel.name) to Favorites" : "Removed \(channel.name) from Favorites")
            if group == .favorites {
                let remaining = store.channels(in: group)
                channelFocus = min(channelFocus, max(remaining.count - 1, 0))
                live.setList(remaining, group: group)
            }
        case .x:
            refresh()
        case .b:
            Haptics.back()
            live.stopPreview(owner: Self.owner)
            if let index = store.groups.firstIndex(of: group) { groupFocus = index }
            withAnimation(.easeInOut(duration: 0.2)) { openGroup = nil }
        default:
            break
        }
    }

    /// ←/→ in a channel list: the previous or next category (empty Favorites and Recently
    /// Watched are skipped).
    private func switchGroup(by delta: Int, from group: LiveGroup) {
        let groups = store.groups.filter { candidate in
            switch candidate {
            case .favorites, .recents: return !store.channels(in: candidate).isEmpty || candidate == group
            default: return true
            }
        }
        guard groups.count > 1, let index = groups.firstIndex(of: group) else {
            Haptics.bump()
            return
        }
        let next = groups[((index + delta) % groups.count + groups.count) % groups.count]
        let list = store.channels(in: next)
        channelFocus = live.channel.flatMap { current in list.firstIndex { $0.id == current.id } } ?? 0
        openGroup = next
        if let gridIndex = store.groups.firstIndex(of: next) { groupFocus = gridIndex }
        Haptics.tick()
        startPreview(in: next)
    }

    private func refresh() {
        Task { await store.refresh() }
        nav.showToast("Refreshing your channels…")
    }

    // MARK: Hints

    @ViewBuilder
    private func hintBar<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if controllerConnected {
            HStack(spacing: 16) { content() }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect(Theme.glass, in: .capsule)
                .padding(.horizontal, openGroup == nil ? Self.side : 0)
                .padding(.bottom, 4)
        }
    }
}

/// A category on the Live TV grid.
private struct LiveGroupCard: View {
    let group: LiveGroup
    let count: Int
    let focused: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: group.symbol)
                .font(.themed(size: 19, weight: .semibold))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(group.title)
                    .font(.themed(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(count == 1 ? "1 channel" : "\(count) channels")
                    .font(.themed(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glassEffect(Theme.glass.interactive(), in: .rect(cornerRadius: Theme.radius(18)))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
        }
        .scaleEffect(focused ? Theme.zoom(1.04) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
    }
}
