import SwiftUI
import UIKit

/// Console-dashboard home: header, shelves, selected game details, a row of tiles,
/// and a slide-out Guide (Menu button) with Discord.
struct HomeView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var discord: DiscordWeb
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("profileName") private var profileName = "Player 1"

    @State private var shelfIndex = 0
    @State private var selectedID: UUID?
    @State private var shelfMemory: [Int: UUID] = [:]
    @State private var editing: LauncherItem?
    @State private var showSettings = false
    @State private var showDiscord = false
    @State private var showGuide = false
    @State private var guideIndex = 0
    @State private var toast: String?
    @State private var launchingID: UUID?
    @State private var scrollTick = 0

    private let shelves = Shelf.allShelves
    private var shelf: Shelf { shelves[shelfIndex] }
    private var visible: [LauncherItem] { store.items(in: shelf) }

    private var selectedIndex: Int? {
        let list = visible
        guard !list.isEmpty else { return nil }
        if let id = selectedID, let i = list.firstIndex(where: { $0.id == id }) { return i }
        return 0
    }

    private var selectedItem: LauncherItem? {
        guard let i = selectedIndex else { return nil }
        return visible[i]
    }

    private var accent: Color { Color(hex: selectedItem?.accentHex ?? "#5B8CFF") }

    private var guideRows: [GuideRow] {
        let recent = store.items
            .filter { $0.lastLaunched != nil }
            .sorted { ($0.lastLaunched ?? .distantPast) > ($1.lastLaunched ?? .distantPast) }
            .prefix(4)
        return [.discord, .discordApp] + recent.map { GuideRow.recent($0) } + [.add, .settings]
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let tile = portrait ? size.width * 0.34 : min(size.height * 0.30, size.width * 0.17)

            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) {
                    HeaderBar(
                        profileName: profileName,
                        controllerName: controller.controllerName,
                        onAdd: { startAdding() },
                        onGuide: { openGuide() }
                    )
                    ShelfPills(
                        shelves: shelves,
                        selected: shelfIndex,
                        accent: accent,
                        showShoulderHints: controller.controllerName != nil,
                        onSelect: { switchShelf(to: $0) }
                    )
                    .padding(.top, 14)
                    Spacer(minLength: 10)
                    HeroDetails(
                        item: selectedItem,
                        accent: accent,
                        compact: !portrait && size.height < 500,
                        onPlay: { if let item = selectedItem { launch(item) } },
                        onManage: { if let item = selectedItem { editing = item } }
                    )
                    .padding(.horizontal, 28)
                    tileRow(tile: tile)
                        .padding(.top, 12)
                    HintBar(controllerConnected: controller.controllerName != nil)
                        .padding(.horizontal, 28)
                        .padding(.top, 8)
                }
                .padding(.vertical, 14)
                .frame(width: size.width, height: size.height, alignment: .topLeading)

                if showGuide {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { closeGuide() }
                        .transition(.opacity)
                    GuideView(
                        rows: guideRows,
                        highlighted: guideIndex,
                        profileName: profileName,
                        onSelect: { activateGuide(at: $0) }
                    )
                    .frame(width: portrait ? size.width * 0.84 : min(400, size.width * 0.42))
                    .padding(14)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                }
            }
            .frame(width: size.width, height: size.height)
            .background {
                HeroBackdrop(item: selectedItem, art: selectedItem.flatMap { store.art(for: $0) })
            }
            .overlay(alignment: .top) {
                if let toast {
                    ToastView(text: toast)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
        }
        .onReceive(controller.events) { handle($0) }
        .sheet(item: $editing) { item in
            EditorView(item: item, isNew: !store.contains(item.id), initialArt: store.art(for: item))
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(store)
                .environmentObject(controller)
        }
        .fullScreenCover(isPresented: $showDiscord) {
            DiscordPanel()
                .environmentObject(discord)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scrollTick += 1 }
        }
    }

    // MARK: Tile row

    private func tileRow(tile: CGFloat) -> some View {
        let list = visible
        let currentID = selectedItem?.id
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: tile * 0.12) {
                    ForEach(list) { item in
                        TileView(
                            item: item,
                            art: store.art(for: item),
                            size: tile,
                            selected: item.id == currentID,
                            launching: item.id == launchingID
                        )
                        .id(item.id)
                        .onTapGesture { tap(item) }
                        .contextMenu {
                            Button { editing = item } label: { Label("Manage", systemImage: "slider.horizontal.3") }
                            Button(role: .destructive) { store.delete(item.id) } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, tile * 0.1)
            }
            .scrollClipDisabled()
            .frame(height: tile * 1.2)
            .overlay(alignment: .leading) {
                if list.isEmpty { EmptyShelfView().padding(.leading, 28) }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: shelfIndex) { _, _ in scroll(proxy, animated: false) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedItem?.id else { return }
        // Keeps the selected tile near the left edge, like a console home row.
        let anchor = UnitPoint(x: 0.04, y: 0.5)
        if animated {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                proxy.scrollTo(id, anchor: anchor)
            }
        } else {
            proxy.scrollTo(id, anchor: anchor)
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        // Sheets and the Discord panel are touch-driven; B closes them.
        if editing != nil || showSettings || showDiscord {
            if button == .b {
                editing = nil
                showSettings = false
                showDiscord = false
            }
            return
        }

        if showGuide {
            switch button {
            case .up: moveGuide(by: -1)
            case .down: moveGuide(by: 1)
            case .a: activateGuide(at: guideIndex)
            case .b, .menu: closeGuide()
            default: break
            }
            return
        }

        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .l2: move(by: -5)
        case .r2: move(by: 5)
        case .up, .l1: switchShelf(by: -1)
        case .down, .r1: switchShelf(by: 1)
        case .a: if let item = selectedItem { launch(item) }
        case .x: if let item = selectedItem { editing = item }
        case .y: startAdding()
        case .menu: openGuide()
        case .options: showSettings = true
        case .b: break
        }
    }

    private func tap(_ item: LauncherItem) {
        if item.id == selectedItem?.id {
            launch(item)
        } else {
            selectedID = item.id
            Haptics.tick()
        }
    }

    private func move(by delta: Int) {
        let list = visible
        guard let i = selectedIndex, !list.isEmpty else { return }
        let next = min(max(i + delta, 0), list.count - 1)
        if next != i {
            selectedID = list[next].id
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    private func switchShelf(by delta: Int) {
        switchShelf(to: (shelfIndex + delta + shelves.count) % shelves.count)
    }

    private func switchShelf(to index: Int) {
        guard index != shelfIndex, shelves.indices.contains(index) else { return }
        if let current = selectedItem?.id { shelfMemory[shelfIndex] = current }
        let list = store.items(in: shelves[index])
        let remembered = shelfMemory[index].flatMap { id in list.contains { $0.id == id } ? id : nil }
        withAnimation(.easeInOut(duration: 0.2)) {
            shelfIndex = index
            selectedID = remembered ?? list.first?.id
        }
        Haptics.tick()
    }

    private func startAdding() {
        var item = LauncherItem(name: "", category: .game, method: .shortcut, target: "")
        if case .category(let category) = shelf { item.category = category }
        editing = item
    }

    // MARK: Guide

    private func openGuide() {
        guideIndex = 0
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { showGuide = true }
        Haptics.tick()
    }

    private func closeGuide() {
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) { showGuide = false }
    }

    private func moveGuide(by delta: Int) {
        let count = guideRows.count
        guard count > 0 else { return }
        let next = min(max(guideIndex + delta, 0), count - 1)
        if next != guideIndex {
            guideIndex = next
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    private func activateGuide(at index: Int) {
        let rows = guideRows
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        closeGuide()
        switch row {
        case .discord:
            showDiscord = true
        case .discordApp:
            if let url = URL(string: "discord://") {
                UIApplication.shared.open(url) { opened in
                    if !opened {
                        Task { @MainActor in showToast("The Discord app isn't installed.") }
                    }
                }
            }
        case .recent(let item):
            launch(item)
        case .add:
            startAdding()
        case .settings:
            showSettings = true
        }
    }

    // MARK: Launching

    private func launch(_ item: LauncherItem) {
        guard launchingID == nil else { return }
        launchingID = item.id
        Haptics.launch()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 220_000_000)   // let the launch animation play
            let opened = await AppLauncher.launch(item)
            launchingID = nil
            if opened {
                store.markLaunched(item.id)
                selectedID = item.id
                scrollTick += 1
            } else {
                showToast("Couldn't open \(item.name). Press X to check how it opens.")
            }
        }
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { toast = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            if toast == text {
                withAnimation(.easeOut(duration: 0.25)) { toast = nil }
            }
        }
    }
}
