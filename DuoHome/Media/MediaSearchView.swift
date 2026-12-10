import SwiftUI

/// Full-screen Movies & TV search. Type with the controller keyboard (or tap the field for the
/// iOS keyboard) and results update live in a poster grid.
///
/// Controller on the keyboard: see `KeyboardModel.handle`. Y jumps to the results.
/// Controller on the results: d-pad moves, A details, Y play, X or ↑ from the top row back to
/// the keyboard, B close.
struct MediaSearchView: View {
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @StateObject private var keyboard = KeyboardModel(submitLabel: "Search")
    @State private var keyboardOpen: Bool
    @State private var systemEditing: Bool
    @State private var results: [MediaSearchResult] = []
    @State private var focusIndex = 0
    @State private var gridColumns = 4

    private static let gridSpacing: CGFloat = 14
    private static let side: CGFloat = 28

    /// With a controller, start on the glass keyboard; touch-only starts with the iOS keyboard.
    init(startsWithControllerKeyboard: Bool) {
        _keyboardOpen = State(initialValue: startsWithControllerKeyboard)
        _systemEditing = State(initialValue: !startsWithControllerKeyboard)
    }

    private var query: String { keyboard.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var keyboardVisible: Bool { keyboardOpen && !systemEditing }
    private var controllerOnResults: Bool { !keyboardVisible && !systemEditing && controller.controllerName != nil }

    private var focusedResult: MediaSearchResult? {
        results.indices.contains(focusIndex) ? results[focusIndex] : nil
    }

    private var backdrop: Backdrop {
        guard let title = (focusedResult ?? results.first)?.title else {
            return Backdrop(id: "search-empty", image: nil, url: nil, accentHex: "#1C2440", symbol: "magnifyingglass")
        }
        return Backdrop(
            id: "search-\(title.id)",
            image: nil,
            url: TMDBImage.url(title.backdropPath, size: "w1280"),
            accentHex: "#1C2440",
            symbol: title.kind == .show ? "tv.fill" : "film.fill"
        )
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let landscape = size.width > size.height
            let contentWidth = max(size.width - Self.side * 2, 200)
            let keyboardWidth = landscape ? min(560, contentWidth * 0.5) : contentWidth
            let keyHeight = Self.keyHeight(keyboardWidth: keyboardWidth, screen: size, landscape: landscape)
            let gridWidth = (landscape && keyboardVisible) ? contentWidth - keyboardWidth - 24 : contentWidth
            let columns = Self.columns(for: gridWidth, landscape: landscape)

            ZStack {
                HeroBackdrop(backdrop: backdrop)

                VStack(alignment: .leading, spacing: 14) {
                    topBar
                    if landscape {
                        HStack(alignment: .top, spacing: 24) {
                            if keyboardVisible {
                                keyboardPanel(width: keyboardWidth, keyHeight: keyHeight)
                            }
                            resultsGrid(width: gridWidth, columns: columns)
                        }
                    } else {
                        resultsGrid(width: gridWidth, columns: columns)
                        if keyboardVisible {
                            keyboardPanel(width: keyboardWidth, keyHeight: keyHeight)
                        }
                    }
                    hints
                }
                .padding(.horizontal, Self.side)
                .padding(.vertical, 16)
                .frame(width: size.width, height: size.height, alignment: .topLeading)
            }
            .onChange(of: columns, initial: true) { _, newValue in gridColumns = newValue }
        }
        .foregroundStyle(.white)
        .onReceive(nav.overlayEvents) { handle($0) }
        .onChange(of: keyboard.text, initial: true) { _, _ in refreshResults() }
        .onChange(of: media.titles.count) { _, _ in refreshResults() }
    }

    // MARK: Layout

    private static func keyHeight(keyboardWidth: CGFloat, screen: CGSize, landscape: Bool) -> CGFloat {
        let unit = (keyboardWidth - ControllerKeyboard.padding * 2 - ControllerKeyboard.gap * 9) / 10
        // Leave room for the search bar, hints and (in portrait) at least a row of posters.
        let available = landscape ? screen.height - 150 : screen.height * 0.4
        let fromHeight = (available - ControllerKeyboard.gap * 4 - ControllerKeyboard.padding * 2) / 5
        return max(30, min(unit * 1.05, 50, fromHeight))
    }

    private static func columns(for width: CGFloat, landscape: Bool) -> Int {
        let target: CGFloat = landscape ? 118 : 112
        let fit = Int((width - 12 + gridSpacing) / (target + gridSpacing))
        return max(landscape ? 2 : 3, fit)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            KeyboardTextField(
                model: keyboard,
                placeholder: "Titles, actors, directors, genres, years",
                active: keyboardVisible,
                systemEditing: $systemEditing,
                onSubmit: { showResults() }
            )
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button {
                        if keyboardVisible { closeKeyboard() } else { openKeyboard() }
                    } label: {
                        Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                            .font(.system(size: 16, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button(action: close) {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }
        }
    }

    private func keyboardPanel(width: CGFloat, keyHeight: CGFloat) -> some View {
        ControllerKeyboard(model: keyboard, width: width, keyHeight: keyHeight,
                           showsFocus: controller.controllerName != nil,
                           onSubmit: { showResults() })
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private var resultsHeading: String {
        if query.isEmpty { return results.isEmpty ? "Type to search your library" : "Recently added" }
        switch results.count {
        case 0: return "No matches for “\(query)”"
        case 1: return "1 result"
        default: return "\(results.count) results"
        }
    }

    private func resultsGrid(width: CGFloat, columns: Int) -> some View {
        let inner = width - 12
        let posterWidth = max((inner - CGFloat(columns - 1) * Self.gridSpacing) / CGFloat(columns), 60)
        let items = Array(repeating: GridItem(.fixed(posterWidth), spacing: Self.gridSpacing, alignment: .top), count: columns)

        return VStack(alignment: .leading, spacing: 8) {
            Text(resultsHeading)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .lineLimit(1)
                .padding(.horizontal, 6)
            if !query.isEmpty && results.isEmpty {
                Text("Try a title, an actor or director, a genre like “comedy”, or a year like 1999 or “90s”.")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.75))
                    .padding(.horizontal, 6)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: items, alignment: .leading, spacing: 18) {
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, result in
                            SearchResultCard(result: result, width: posterWidth,
                                             focused: controllerOnResults && index == focusIndex)
                                .id(result.id)
                                .onTapGesture { open(result) }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 12)
                }
                .onChange(of: focusIndex) { _, newValue in
                    guard results.indices.contains(newValue) else { return }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        proxy.scrollTo(results[newValue].id, anchor: .center)
                    }
                }
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var hints: some View {
        if controller.controllerName != nil {
            Group {
                if keyboardVisible {
                    ControllerKeyboardHints(submitLabel: "Search")
                } else if systemEditing {
                    Hint(glyph: "B", text: "Hide keyboard")
                } else {
                    HStack(spacing: 14) {
                        Hint(glyph: "A", text: "Details")
                        Hint(glyph: "Y", text: "Play")
                        Hint(glyph: "X", text: "Keyboard")
                        Hint(glyph: "B", text: "Close")
                    }
                }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.white.opacity(0.85))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
        }
    }

    // MARK: Actions

    private func refreshResults() {
        results = query.isEmpty ? media.searchSuggestions() : media.search(query)
        focusIndex = 0
    }

    /// Y on the keyboard, the Search key, or Return on the iOS keyboard: go to the results.
    private func showResults() {
        guard !results.isEmpty else {
            Haptics.bump()
            return
        }
        focusIndex = 0
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = false }
        Haptics.tick()
    }

    private func openKeyboard() {
        systemEditing = false
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = true }
        Haptics.tick()
    }

    private func closeKeyboard() {
        withAnimation(.easeInOut(duration: 0.2)) { keyboardOpen = false }
        focusIndex = 0
    }

    private func close() {
        systemEditing = false
        withAnimation(.easeInOut(duration: 0.2)) { nav.showMediaSearch = false }
    }

    private func open(_ result: MediaSearchResult) {
        nav.mediaRoute = MediaRoute(titleID: result.title.id, autoplay: nil)
    }

    private func play(_ result: MediaSearchResult) {
        guard let target = media.resumeTarget(for: result.title) else {
            open(result)
            return
        }
        nav.mediaRoute = MediaRoute(titleID: result.title.id, autoplay: media.request(for: target, in: result.title))
    }

    private func move(by delta: Int) {
        guard !results.isEmpty else { return }
        let next = min(max(focusIndex + delta, 0), results.count - 1)
        if next != focusIndex { focusIndex = next; Haptics.tick() } else { Haptics.bump() }
    }

    private func moveDown() {
        let columns = max(gridColumns, 1)
        let row = focusIndex / columns
        let lastRow = (results.count - 1) / columns
        if row < lastRow {
            focusIndex = min(focusIndex + columns, results.count - 1)
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        // The iOS keyboard is up: B or Y puts it away.
        if systemEditing {
            if button == .b || button == .y { systemEditing = false }
            return
        }

        if keyboardVisible {
            switch keyboard.handle(button) {
            case .submit: showResults()
            case .close: closeKeyboard()
            case .ignored where button == .r3: closeKeyboard()
            default: break
            }
            return
        }

        guard !results.isEmpty else {
            switch button {
            case .b: close()
            case .x, .y, .up, .a, .r3: openKeyboard()
            default: break
            }
            return
        }

        let columns = max(gridColumns, 1)
        switch button {
        case .left: move(by: -1)
        case .right: move(by: 1)
        case .up:
            if focusIndex < columns { openKeyboard() } else { move(by: -columns) }
        case .down: moveDown()
        case .l1: move(by: -columns * 2)
        case .r1: move(by: columns * 2)
        case .a:
            if let result = focusedResult { open(result) }
        case .y:
            if let result = focusedResult { play(result) }
        case .x, .r3: openKeyboard()
        case .b: close()
        default: break
        }
    }
}

private struct SearchResultCard: View {
    let result: MediaSearchResult
    let width: CGFloat
    let focused: Bool

    private var subtitle: String {
        if let reason = result.reason { return reason }
        var parts: [String] = []
        if let year = result.title.year { parts.append(String(year)) }
        switch result.title.kind {
        case .movie: parts.append("Movie")
        case .show: parts.append("TV Show")
        case .other: parts.append("Video")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack {
                Color.white.opacity(0.08)
                if let url = TMDBImage.url(result.title.posterPath, size: "w342") {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: focused ? 3 : 0)
            }
            .shadow(color: .black.opacity(focused ? 0.6 : 0.3), radius: focused ? 14 : 5, y: 4)
            .scaleEffect(focused ? 1.06 : 1)

            Text(result.title.title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.7))
                .lineLimit(1)
        }
        .frame(width: width, alignment: .leading)
        .zIndex(focused ? 1 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
        .contentShape(Rectangle())
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "#2B3558"), Color(hex: "#11152A")], startPoint: .top, endPoint: .bottom)
            Text(result.title.title)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .padding(8)
        }
    }
}
