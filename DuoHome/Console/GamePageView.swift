import SwiftUI
import UIKit

/// A library game's page (Phase 15): a big art card with Play and Manage, a few facts, and more
/// from the same shelf. X on a game in Games opens it; B closes it.
struct GamePageView: View {
    let itemID: UUID

    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.displayKind) private var display
    @ObservedObject private var playTime = PlayTime.shared
    @ObservedObject private var steam = SteamLibrary.shared

    /// 0: the buttons, 1: the shelf row.
    @State private var focusRow = 0
    /// 0: Play, 1: Manage.
    @State private var buttonIndex = 0
    @State private var rowIndex = 0
    @State private var launching = false

    private var item: LauncherItem? { store.items.first { $0.id == itemID } }

    private var shelf: Shelf {
        guard let item else { return .all }
        if item.category == .cloud { return .cloud }
        if let console = item.console { return .console(console) }
        return .native
    }

    private var more: [LauncherItem] {
        Array(store.items(in: shelf).filter { $0.id != itemID }.prefix(12))
    }

    var body: some View {
        GeometryReader { geo in
            let layout = ConsoleLayout(size: geo.size, display: display)
            ZStack(alignment: .topLeading) {
                HeroBackdrop(backdrop: Backdrop(id: "game-page-\(itemID.uuidString)",
                                                image: item.flatMap { store.backdropImage(for: $0) }, url: nil))
                if let item {
                    VStack(alignment: .leading, spacing: 0) {
                        topBar(item)
                            .padding(.horizontal, layout.margin)
                            .padding(.top, 14)
                        hero(item, layout: layout)
                            .frame(height: min(layout.heroHeight + 30, geo.size.height * 0.5))
                            .padding(.horizontal, layout.margin)
                            .padding(.top, 14)
                        facts(item)
                            .padding(.horizontal, layout.margin)
                            .padding(.top, 16)
                        if !more.isEmpty {
                            Text("More on \(shelf.title)")
                                .font(.themed(size: 20, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, layout.margin)
                                .padding(.top, 18)
                                .padding(.bottom, 6)
                            moreRow(layout: layout)
                        }
                        Spacer(minLength: 0)
                        HintLine(hints: [("A", focusRow == 0 ? (buttonIndex == 0 ? "Play" : "Manage") : "Open"),
                                         ("X", "Manage"), ("B", "Back")],
                                 controllerConnected: controller.controllerName != nil)
                            .frame(height: layout.hintHeight)
                            .padding(.bottom, 8)
                    }
                } else {
                    Text("This game was removed.")
                        .font(.themed(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onReceive(nav.gamePageEvents) { handle($0) }
    }

    // MARK: Parts

    private func topBar(_ item: LauncherItem) -> some View {
        HStack(spacing: 14) {
            Button { close() } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left")
                        .font(.themed(size: 13, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Theme.text.opacity(0.16)))
                    Text("Games")
                        .font(.themed(size: 16, weight: .semibold))
                }
                .padding(.leading, 6)
                .padding(.trailing, 16)
                .frame(height: 42)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
            }
            .buttonStyle(.plain)
            Text(shelf.title)
                .font(.themed(size: 15, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.6))
            Spacer()
        }
        .foregroundStyle(Theme.text)
    }

    private func hero(_ item: LauncherItem, layout: ConsoleLayout) -> some View {
        HeroCard {
            TileArt(image: store.backdropImage(for: item) ?? store.art(for: item, kind: .box), symbol: item.category.symbol)
        } content: {
            ZStack(alignment: .bottomLeading) {
                ConsoleChip(text: opensLine(item))
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                VStack(alignment: .leading, spacing: 0) {
                    ConsoleChip(text: eyebrow(item), symbol: item.category == .cloud ? "cloud.fill" : nil, caps: true)
                    Text(item.name.uppercased())
                        .font(.themed(size: 50, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.top, 12)
                    if item.method == .cloudGear {
                        Text(CloudGear.routeDescription(for: item))
                            .font(.themed(size: 16, weight: .medium))
                            .opacity(0.8)
                            .lineLimit(2)
                            .padding(.top, 8)
                    }
                    HStack(spacing: 12) {
                        Button { launch(item) } label: {
                            HStack(spacing: 9) {
                                Image(systemName: "play.fill")
                                Text(item.category.isPlayable ? "Play" : "Open")
                            }
                            .font(.themed(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.onProminent)
                            .padding(.horizontal, 28)
                            .frame(height: 50)
                            .background(Capsule().fill(Theme.prominent))
                        }
                        .buttonStyle(.plain)
                        .consoleButtonFocus(focusRow == 0 && buttonIndex == 0)
                        Button { manage(item) } label: {
                            Label("Manage", systemImage: "slider.horizontal.3")
                                .font(.themed(size: 16, weight: .semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 20)
                                .frame(height: 50)
                                .glassEffect(Theme.glass.interactive(), in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .consoleButtonFocus(focusRow == 0 && buttonIndex == 1)
                    }
                    .padding(.top, 22)
                    .scaleEffect(launching ? Theme.zoom(1.04) : 1, anchor: .leading)
                }
                .frame(maxWidth: max(layout.heroWidth * 0.6, 360), alignment: .leading)
                .padding(.horizontal, 32)
                .padding(.bottom, 30)
            }
        }
    }

    private func facts(_ item: LauncherItem) -> some View {
        HStack(spacing: 16) {
            fact("Last played", item.lastLaunched.map { $0.formatted(.relative(presentation: .named)) } ?? "Not yet")
            fact("Play time", playTimeLine(item))
            if let minutes = steam.minutes(for: item) {
                fact("On Steam", PlayTimeFormat.steam(minutes: minutes))
            } else {
                fact("Times played", item.launchCount > 0 ? "\(item.launchCount)" : "None yet")
            }
            fact("Opens with", opensWith(item))
            fact("Shelf", shelf.title)
        }
    }

    /// DuoHome's play time (Phase 16c), with this week's when there is some.
    private func playTimeLine(_ item: LauncherItem) -> String {
        let total = playTime.total(for: item.id)
        guard total > 0 else { return "Not yet" }
        let week = playTime.thisWeek(for: item.id)
        return week > 0 && week < total
            ? "\(PlayTimeFormat.short(total)) · \(PlayTimeFormat.short(week)) this week"
            : PlayTimeFormat.short(total)
    }

    private func fact(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.themed(size: 13, weight: .medium))
                .foregroundStyle(Theme.text.opacity(0.66))
            Text(value)
                .font(.themed(size: 22, weight: .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(18)))
    }

    private func moreRow(layout: ConsoleLayout) -> some View {
        let list = more
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: layout.gap) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { index, other in
                        ConsoleTile(title: other.name, subtitle: subtitle(other),
                                    focused: focusRow == 1 && index == rowIndex,
                                    width: layout.tileWidth, height: layout.tileHeight) {
                            TileArt(image: store.art(for: other, kind: .hero) ?? store.art(for: other, kind: .tile)
                                    ?? store.art(for: other, kind: .box), symbol: other.category.symbol)
                        }
                        .id(other.id)
                        .onTapGesture { nav.gamePage = other.id }
                    }
                }
                .padding(.horizontal, layout.margin)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .frame(height: layout.tileHeight + 16)
            .onChange(of: rowIndex) { _, index in
                guard list.indices.contains(index) else { return }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) {
                    proxy.scrollTo(list[index].id, anchor: UnitPoint(x: 0.05, y: 0.5))
                }
            }
        }
    }

    // MARK: Words

    private func eyebrow(_ item: LauncherItem) -> String {
        if item.category == .cloud {
            return item.cloudStore.isEmpty ? "Cloud · GeForce NOW" : "Cloud · \(GFNGame.storeName(item.cloudStore))"
        }
        return item.console?.title ?? item.category.singular
    }

    private func opensWith(_ item: LauncherItem) -> String {
        switch item.method {
        case .bundleID: return "The app"
        case .shortcut: return "A shortcut"
        case .url: return "Its link"
        case .rewindBox: return "RewindBox"
        case .cloudGear: return "CloudGear"
        }
    }

    private func opensLine(_ item: LauncherItem) -> String {
        if let console = item.console { return "\(console.title) · \(opensWith(item))" }
        return "Opens with \(opensWith(item).lowercased())"
    }

    private func subtitle(_ item: LauncherItem) -> String {
        item.lastLaunched.map { "Played \($0.formatted(.relative(presentation: .named)))" } ?? "Not played yet"
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        guard let item else {
            if button == .b { close() }
            return
        }
        let list = more
        switch button {
        case .b:
            close()
        case .left, .right:
            let step = button == .left ? -1 : 1
            if focusRow == 0 {
                let next = min(max(buttonIndex + step, 0), 1)
                if next != buttonIndex { buttonIndex = next; Haptics.tick() } else { Haptics.bump() }
            } else {
                let next = min(max(rowIndex + step, 0), list.count - 1)
                if next != rowIndex { rowIndex = next; Haptics.tick() } else { Haptics.bump() }
            }
        case .down:
            if focusRow == 0 && !list.isEmpty { focusRow = 1; Haptics.tick() } else { Haptics.bump() }
        case .up:
            if focusRow == 1 { focusRow = 0; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if focusRow == 0 {
                if buttonIndex == 0 { launch(item) } else { manage(item) }
            } else if list.indices.contains(rowIndex) {
                Haptics.select()
                nav.gamePage = list[rowIndex].id
            }
        case .x:
            manage(item)
        default:
            break
        }
    }

    private func close() {
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.gamePage = nil }
    }

    private func manage(_ item: LauncherItem) {
        Haptics.select()
        nav.editing = item
    }

    private func launch(_ item: LauncherItem) {
        guard !launching else { return }
        launching = true
        Haptics.launch()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)
            let opened = await AppLauncher.launch(item)
            launching = false
            if opened {
                store.markLaunched(item.id)
            } else {
                nav.showToast("Couldn't open \(item.name). Check how it opens in Manage.")
            }
        }
    }
}

extension View {
    /// The focus ring on a capsule button (Play, Manage) while the controller is on it.
    func consoleButtonFocus(_ focused: Bool) -> some View {
        self
            .overlay {
                Capsule()
                    .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
                    .padding(-5)
            }
            .overlay {
                Capsule()
                    .strokeBorder(Theme.focus.opacity(focused ? 0.18 : 0), lineWidth: 4)
                    .padding(-10)
            }
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: focused)
    }
}
