import SwiftUI
import UIKit

/// The Home section: shelves, the selected game's details and the row of tiles.
struct LauncherSection: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var nav: NavState
    @Environment(\.scenePhase) private var scenePhase

    @State private var shelfIndex = 0
    @State private var selectedID: UUID?
    @State private var shelfMemory: [Int: UUID] = [:]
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

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width
            let short = !portrait && size.height < 460
            let tile = portrait
                ? size.width * 0.34
                : min(size.height * (short ? 0.30 : 0.36), size.width * 0.17)

            VStack(alignment: .leading, spacing: 0) {
                ShelfPills(
                    shelves: shelves,
                    selected: shelfIndex,
                    accent: accent,
                    showShoulderHints: controller.controllerName != nil,
                    onSelect: { switchShelf(to: $0) }
                )
                Spacer(minLength: 8)
                HeroDetails(
                    item: selectedItem,
                    accent: accent,
                    compact: short,
                    onPlay: { if let item = selectedItem { launch(item) } },
                    onManage: { if let item = selectedItem { nav.editing = item } }
                )
                .padding(.horizontal, 28)
                tileRow(tile: tile)
                    .padding(.top, 10)
                HintBar(controllerConnected: controller.controllerName != nil)
                    .padding(.horizontal, 28)
                    .padding(.top, 6)
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0) }
        .onAppear { updateBackdrop() }
        .onChange(of: selectedID) { _, _ in updateBackdrop() }
        .onChange(of: shelfIndex) { _, _ in updateBackdrop() }
        .onChange(of: store.items) { _, _ in updateBackdrop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { scrollTick += 1 }
        }
    }

    private func updateBackdrop() {
        guard let item = selectedItem else {
            nav.backdrop = .empty
            return
        }
        nav.backdrop = Backdrop(
            id: "launcher-\(item.id.uuidString)-\(item.hasArt)-\(item.accentHex)",
            image: store.art(for: item),
            url: nil,
            accentHex: item.accentHex,
            symbol: item.category.symbol
        )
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
                            Button { nav.editing = item } label: { Label("Manage", systemImage: "slider.horizontal.3") }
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
        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .up, .l1: switchShelf(by: -1)
        case .down, .r1: switchShelf(by: 1)
        case .a: if let item = selectedItem { launch(item) }
        case .x: if let item = selectedItem { nav.editing = item }
        case .y: startAdding()
        default: break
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
        nav.editing = item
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
                nav.showToast("Couldn't open \(item.name). Press X to check how it opens.")
            }
        }
    }
}
