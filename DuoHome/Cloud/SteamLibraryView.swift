import SwiftUI
import UIKit

/// Add your Steam library (Phase 16b), full screen: every game you own that's on GeForce NOW, all
/// ticked, with the ones already in Cloud marked. One press adds the rest as Cloud tiles on their
/// Steam copy. Opened from Games › Cloud (Y › Add › Your Steam library) and Settings › Cloud.
///
/// Controller: ↑↓ move (L1/R1 a page), A ticks or unticks, X ticks all or none, Y adds,
/// B closes.
struct SteamLibraryView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.displayKind) private var display
    @ObservedObject private var library = SteamLibrary.shared
    @ObservedObject private var catalog = GFNCatalog.shared

    @State private var list: [SteamLibrary.Candidate] = []
    @State private var unticked: Set<Int> = []
    @State private var focus = 0
    @State private var loaded = false

    private var addable: [SteamLibrary.Candidate] { list.filter { !$0.added } }
    private var chosen: [SteamLibrary.Candidate] { addable.filter { !unticked.contains($0.id) } }
    private var alreadyAdded: Int { list.filter(\.added).count }

    var body: some View {
        GeometryReader { geo in
            let layout = ConsoleLayout(size: geo.size, display: display)
            ZStack {
                Theme.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.horizontal, layout.margin)
                        .padding(.top, 18)
                    content(width: min(geo.size.width - layout.margin * 2, 900))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.top, 14)
                    HintLine(hints: hints, touchText: "Tap a game to tick or untick it",
                             controllerConnected: controller.controllerName != nil)
                        .frame(height: layout.hintHeight)
                        .padding(.bottom, 6)
                }
            }
            .foregroundStyle(Theme.text)
        }
        .onReceive(nav.overlayEvents) { handle($0) }
        .task {
            await catalog.load()
            await library.refreshIfStale()
            rebuild()
            loaded = true
        }
        .onChange(of: catalog.state) { _, _ in rebuild() }
        .onChange(of: library.games) { _, _ in rebuild() }
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your Steam library")
                    .font(.themed(size: 28, weight: .heavy))
                Text(summary)
                    .font(.themed(size: 15, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.72))
                    .lineLimit(2)
            }
            Spacer(minLength: 12)
            if !addable.isEmpty {
                Button { toggleAll() } label: {
                    Text(chosen.count == addable.count ? "Tick none" : "Tick all")
                        .font(.themed(size: 15, weight: .semibold))
                        .padding(.horizontal, 18)
                        .frame(height: 44)
                        .glassEffect(Theme.glass.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)
                Button { addChosen() } label: {
                    Label(chosen.isEmpty ? "Add" : "Add \(chosen.count)", systemImage: "plus")
                        .font(.themed(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.onProminent)
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(Capsule().fill(Theme.prominent))
                }
                .buttonStyle(.plain)
                .disabled(chosen.isEmpty)
            }
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.themed(size: 16, weight: .bold))
                    .frame(width: 44, height: 44)
                    .glassEffect(Theme.glass.interactive(), in: .circle)
            }
            .buttonStyle(.plain)
        }
    }

    private var summary: String {
        switch library.status {
        case .notSetUp:
            return "Add your SteamID and Steam Web API key in Settings › Store first."
        case .loading:
            return "Looking at your Steam library…"
        case .failed(let message):
            return message
        case .idle, .ready:
            if catalog.state == .loading || (catalog.games.isEmpty && catalog.state != .failed) {
                return "Loading GeForce NOW's games…"
            }
            if catalog.state == .failed && catalog.games.isEmpty {
                return "Couldn't load GeForce NOW's game list. Try again in a moment."
            }
            if list.isEmpty {
                return library.games.isEmpty ? "No games found on your Steam account."
                    : "None of your \(library.games.count) Steam games are on GeForce NOW."
            }
            var parts = ["\(list.count) of your \(library.games.count) Steam games are on GeForce NOW"]
            if alreadyAdded > 0 { parts.append("\(alreadyAdded) already in Cloud") }
            return parts.joined(separator: " · ")
        }
    }

    @ViewBuilder
    private func content(width: CGFloat) -> some View {
        if list.isEmpty {
            VStack(spacing: 14) {
                if library.status == .loading || catalog.state == .loading || !loaded {
                    ProgressView()
                } else if case .failed = library.status {
                    Button("Try again") { retry() }
                        .buttonStyle(.glass)
                } else if library.status == .notSetUp {
                    Text("Settings › Store › Steam account")
                        .font(.themed(size: 15, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
            }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, candidate in
                            row(candidate, focused: index == focus)
                                .id(candidate.id)
                                .onTapGesture {
                                    focus = index
                                    toggle(candidate)
                                }
                        }
                    }
                    .frame(width: width)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .scrollClipDisabled()
                .onChange(of: focus) { _, index in
                    guard list.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(list[index].id, anchor: .center)
                    }
                }
            }
        }
    }

    private func row(_ candidate: SteamLibrary.Candidate, focused: Bool) -> some View {
        let ticked = !candidate.added && !unticked.contains(candidate.id)
        return HStack(spacing: 14) {
            Image(systemName: candidate.added ? "checkmark.seal.fill" : (ticked ? "checkmark.circle.fill" : "circle"))
                .font(.themed(size: 22, weight: .semibold))
                .foregroundStyle(candidate.added ? Theme.text.opacity(0.45) : Theme.text)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name)
                    .font(.themed(size: 17, weight: .semibold))
                    .lineLimit(1)
                Text(detail(candidate))
                    .font(.themed(size: 13, weight: .medium))
                    .foregroundStyle(Theme.text.opacity(0.66))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if candidate.added {
                ConsoleChip(text: "In Cloud", symbol: "cloud.fill")
            } else if !candidate.variant.available {
                ConsoleChip(text: "Maintenance", symbol: "wrench.and.screwdriver")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 60)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(16)))
        .opacity(candidate.added ? 0.7 : 1)
        .consoleFocus(focused && controller.controllerName != nil, radius: 16, zoom: 1.01)
    }

    private func detail(_ candidate: SteamLibrary.Candidate) -> String {
        var parts = ["Steam"]
        if candidate.owned.minutes > 0 {
            parts.append("\(PlayTimeFormat.steam(minutes: candidate.owned.minutes)) on Steam")
        } else {
            parts.append("Not played on Steam")
        }
        if let genre = candidate.game.genres.first { parts.append(genre) }
        return parts.joined(separator: " · ")
    }

    private var hints: [(glyph: String, text: String)] {
        guard !list.isEmpty else { return [("B", "Close")] }
        return [("A", "Tick"), ("X", "All / none"), ("Y", chosen.isEmpty ? "Add" : "Add \(chosen.count)"),
                ("L1 R1", "Page"), ("B", "Close")]
    }

    // MARK: Actions

    private func rebuild() {
        list = library.candidates(in: store)
        if focus >= list.count { focus = max(list.count - 1, 0) }
    }

    private func toggle(_ candidate: SteamLibrary.Candidate) {
        guard !candidate.added else {
            Haptics.bump()
            return
        }
        if unticked.contains(candidate.id) { unticked.remove(candidate.id) } else { unticked.insert(candidate.id) }
        Haptics.tick()
    }

    private func toggleAll() {
        if chosen.count == addable.count {
            unticked = Set(addable.map(\.id))
        } else {
            unticked = []
        }
        Haptics.tick()
    }

    private func addChosen() {
        let picked = chosen
        guard !picked.isEmpty else {
            Haptics.bump()
            return
        }
        let added = library.add(picked, to: store)
        Haptics.select()
        nav.showToast(added.count == 1 ? "Added \(added[0].name) to Cloud." : "Added \(added.count) games to Cloud. Art fills in from SteamGridDB.")
        nav.gamesShelfRequest = .cloud
        withAnimation(.easeInOut(duration: 0.2)) {
            nav.showSteamLibrary = false
            nav.section = .games
        }
    }

    private func retry() {
        Task { @MainActor in
            await library.refresh()
            rebuild()
        }
    }

    private func close() {
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.showSteamLibrary = false }
    }

    private func handle(_ button: PadButton) {
        switch button {
        case .b:
            close()
        case .up, .down:
            guard !list.isEmpty else { return }
            let next = min(max(focus + (button == .up ? -1 : 1), 0), list.count - 1)
            if next != focus { focus = next; Haptics.tick() } else { Haptics.bump() }
        case .l1, .r1:
            guard !list.isEmpty else { return }
            let next = min(max(focus + (button == .l1 ? -8 : 8), 0), list.count - 1)
            if next != focus { focus = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            if list.indices.contains(focus) {
                toggle(list[focus])
            } else if case .failed = library.status {
                retry()
            }
        case .x:
            if !addable.isEmpty { toggleAll() }
        case .y:
            addChosen()
        default:
            break
        }
    }
}
