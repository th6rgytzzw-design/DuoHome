import SwiftUI

/// The console-style home: shelves across the top, a carousel of tiles, button hints at the bottom.
struct HomeView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.scenePhase) private var scenePhase

    @State private var shelfIndex = 0
    @State private var selectedID: UUID?
    @State private var shelfMemory: [Int: UUID] = [:]
    @State private var editing: LauncherItem?
    @State private var showSettings = false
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

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let tile = portrait
                ? geo.size.width * 0.42
                : min(geo.size.height * 0.40, geo.size.width * 0.24)

            VStack(spacing: 0) {
                TopBar(
                    shelves: shelves,
                    shelfIndex: shelfIndex,
                    controllerName: controller.controllerName,
                    onSelectShelf: { switchShelf(to: $0) },
                    onAdd: { startAdding() },
                    onSettings: { showSettings = true }
                )
                Spacer(minLength: 8)
                HeroInfo(item: selectedItem)
                    .padding(.horizontal, 32)
                carousel(tile: tile, width: geo.size.width)
                Spacer(minLength: 8)
                HintBar(controllerConnected: controller.controllerName != nil)
            }
            .padding(.vertical, 12)
            .frame(width: geo.size.width, height: geo.size.height)
            .background {
                BackdropView(item: selectedItem, art: selectedItem.flatMap { store.art(for: $0) })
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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scrollTick += 1 }
        }
    }

    // MARK: Carousel

    private func carousel(tile: CGFloat, width: CGFloat) -> some View {
        let list = visible
        let currentID = selectedItem?.id
        return ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: tile * 0.14) {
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
                            Button { editing = item } label: { Label("Edit", systemImage: "pencil") }
                            Button(role: .destructive) { store.delete(item.id) } label: {
                                Label("Remove", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, max(24, (width - tile) / 2))
                .padding(.vertical, tile * 0.14)
            }
            .frame(height: tile * 1.32)
            .overlay {
                if list.isEmpty { EmptyShelfView() }
            }
            .onAppear { scroll(proxy, animated: false) }
            .onChange(of: selectedID) { _, _ in scroll(proxy, animated: true) }
            .onChange(of: shelfIndex) { _, _ in scroll(proxy, animated: false) }
            .onChange(of: scrollTick) { _, _ in scroll(proxy, animated: true) }
        }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let id = selectedItem?.id else { return }
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.86)) {
                proxy.scrollTo(id, anchor: .center)
            }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        // While a sheet is up, B closes it and everything else is left to touch.
        if editing != nil || showSettings {
            if button == .b {
                editing = nil
                showSettings = false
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
        case .menu: showSettings = true
        case .b, .options: break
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
                showToast("Couldn't open \(item.name). Press X (or hold the tile) to check how it opens.")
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
