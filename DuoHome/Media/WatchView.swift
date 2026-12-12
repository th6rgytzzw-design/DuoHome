import Combine
import SwiftUI

/// What the Watch tab shows under its pills.
enum WatchMode: String, CaseIterable {
    case forYou, liveTV, tvGuide

    var title: String {
        switch self {
        case .forYou: return "For You"
        case .liveTV: return "Live TV"
        case .tvGuide: return "TV Guide"
        }
    }

    var symbol: String {
        switch self {
        case .forYou: return "sparkles.tv"
        case .liveTV: return "dot.radiowaves.left.and.right"
        case .tvGuide: return "calendar.day.timeline.left"
        }
    }
}

/// The Watch tab: a row of pills along the top (For You · Live TV · TV Guide, then All Movies,
/// All Shows and Search), with the chosen view under them.
///
/// The pills get the controller with ↑ from the top of the view below; ←/→ move, A picks, ↓ or B
/// goes back down. Everything else goes to the view below.
struct WatchView: View {
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var store: LiveTVStore
    @EnvironmentObject private var controller: ControllerInput

    @AppStorage("watch.mode") private var modeRaw = WatchMode.forYou.rawValue
    /// The highlighted pill while the pills have the controller.
    @State private var pillFocus: Pill?
    /// Presses for the view below.
    @State private var childEvents = PassthroughSubject<PadButton, Never>()

    enum Pill: Hashable {
        case mode(WatchMode)
        case allMovies, allShows, search
    }

    private var mode: WatchMode { WatchMode(rawValue: modeRaw) ?? .forYou }

    private var pills: [Pill] {
        var list = WatchMode.allCases.map { Pill.mode($0) }
        if media.titles.contains(where: { $0.kind == .movie }) { list.append(.allMovies) }
        if media.titles.contains(where: { $0.kind == .show }) { list.append(.allShows) }
        list.append(.search)
        return list
    }

    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            pillRow
            Group {
                switch mode {
                case .forYou:
                    MediaBrowseView(events: childEvents, hasFocus: pillFocus == nil, onExitTop: { focusPills() })
                case .liveTV:
                    LiveTVView(events: childEvents, hasFocus: pillFocus == nil, onExitTop: { focusPills() })
                case .tvGuide:
                    LiveGuideView(events: childEvents, hasFocus: pillFocus == nil, onExitTop: { focusPills() })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0) }
    }

    // MARK: Pills

    /// The pills always sit in a sideways scroller as wide as the screen: with room to spare the
    /// second group sits at the right; without it, the row scrolls, and no label ever shrinks.
    /// Room above and below keeps the focus ring and zoom from being clipped (Phase 15).
    private var pillRow: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    pillContent(spread: true)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 8)
                        .frame(minWidth: geo.size.width, alignment: .leading)
                }
                .scrollClipDisabled()
                .onChange(of: pillFocus) { _, pill in
                    guard let pill else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(pill, anchor: .center) }
                }
            }
        }
        .frame(height: 58)
    }

    private func pillContent(spread: Bool) -> some View {
        HStack(spacing: 8) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(WatchMode.allCases, id: \.self) { item in
                        modePill(item)
                    }
                }
            }
            if spread { Spacer(minLength: 16) } else { Color.clear.frame(width: 10, height: 1) }
            status
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(pills.filter { if case .mode = $0 { return false } else { return true } }, id: \.self) { pill in
                        actionButton(pill)
                    }
                }
            }
        }
    }

    private func modePill(_ item: WatchMode) -> some View {
        let active = item == mode
        let focused = pillFocus == .mode(item) && controllerConnected
        return Button { select(item) } label: {
            Label(item.title, systemImage: item.symbol)
                .font(.themed(size: 15, weight: active ? .bold : .semibold, design: .rounded))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .pill(active: active)
        }
        .buttonStyle(.plain)
        .overlay {
            Capsule()
                .strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0)
                .padding(-4)
        }
        .scaleEffect(focused ? Theme.zoom(1.06) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .id(Pill.mode(item))
    }

    private func actionButton(_ pill: Pill) -> some View {
        let focused = pillFocus == pill && controllerConnected
        return Button { activate(pill) } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol(of: pill))
                Text(title(of: pill))
                if pill == .search && controllerConnected && mode == .forYou { ButtonGlyph("R3") }
            }
            .font(.themed(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .fixedSize()
        }
        .buttonStyle(.glass)
        .overlay {
            Capsule().strokeBorder(Theme.focus, lineWidth: focused ? 2.5 : 0)
        }
        .scaleEffect(focused ? Theme.zoom(1.08) : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .id(pill)
    }

    /// Library scans and channel loads, shown next to the pills.
    @ViewBuilder
    private var status: some View {
        if case .working(let message) = media.scanState, mode == .forYou {
            statusCapsule(message)
        } else if case .loading(let message) = store.state, mode != .forYou {
            statusCapsule(message)
        } else if case .loading(let message) = store.guideState, mode != .forYou {
            statusCapsule(message)
        }
    }

    private func statusCapsule(_ message: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).tint(Theme.text)
            Text(message).lineLimit(1)
        }
        .font(.themed(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(Theme.glass, in: .capsule)
    }

    private func title(of pill: Pill) -> String {
        switch pill {
        case .mode(let item): return item.title
        case .allMovies: return "All Movies"
        case .allShows: return "All Shows"
        case .search: return "Search"
        }
    }

    private func symbol(of pill: Pill) -> String {
        switch pill {
        case .mode(let item): return item.symbol
        case .allMovies: return "film"
        case .allShows: return "tv"
        case .search: return "magnifyingglass"
        }
    }

    // MARK: Actions

    private func focusPills() {
        pillFocus = .mode(mode)
        Haptics.tick()
    }

    private func select(_ item: WatchMode) {
        pillFocus = nil
        guard item != mode else { return }
        Haptics.tab()
        withAnimation(.easeInOut(duration: 0.2)) { modeRaw = item.rawValue }
    }

    private func activate(_ pill: Pill) {
        switch pill {
        case .mode(let item):
            select(item)
        case .search:
            pillFocus = nil
            Haptics.select()
            withAnimation(.easeInOut(duration: 0.2)) { nav.showMediaSearch = true }
        case .allMovies:
            pillFocus = nil
            Haptics.select()
            withAnimation(.easeInOut(duration: 0.2)) {
                nav.mediaGrid = MediaGridRequest(source: .allMovies, title: "All Movies")
            }
        case .allShows:
            pillFocus = nil
            Haptics.select()
            withAnimation(.easeInOut(duration: 0.2)) {
                nav.mediaGrid = MediaGridRequest(source: .allShows, title: "All Shows")
            }
        }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        guard let focus = pillFocus else {
            childEvents.send(button)
            return
        }
        let list = pills
        let index = list.firstIndex(of: focus) ?? 0
        switch button {
        case .left, .right:
            let next = index + (button == .left ? -1 : 1)
            if list.indices.contains(next) {
                pillFocus = list[next]
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .a:
            activate(focus)
        case .down, .b:
            pillFocus = nil
            Haptics.tick()
        case .up:
            Haptics.bump()
        case .x:
            // Refresh whatever's showing.
            if mode == .forYou {
                Task { await media.scan() }
                nav.showToast("Refreshing your library…")
            } else if mode == .tvGuide {
                Task { await store.loadGuide(force: true) }
                nav.showToast("Downloading the TV guide again…")
            } else {
                Task { await store.refresh() }
                nav.showToast("Refreshing your channels…")
            }
        case .r3:
            if mode == .forYou { activate(.search) }
        default:
            break
        }
    }
}
