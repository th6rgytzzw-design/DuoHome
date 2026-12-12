import SwiftUI

/// The layout shared by the full-screen search screens (Add apps, Apple Music search): a search
/// field, optional tabs, the controller keyboard and a grid of result cards. Each screen keeps
/// its own results and controller handling; `GridFocus` does the d-pad math.
struct SearchScreen<Card: View>: View {
    @ObservedObject var keyboard: KeyboardModel
    let placeholder: String
    let tabs: [String]
    let selectedTab: Int
    let heading: String
    let note: String?
    let resultCount: Int
    /// The highlighted result while the controller is on the results.
    let focus: Int?
    let keyboardVisible: Bool
    @Binding var systemEditing: Bool
    @Binding var gridColumns: Int
    let cardTargetWidth: CGFloat
    let controllerConnected: Bool
    let resultHints: [(glyph: String, text: String)]
    /// An extra round button next to the keyboard toggle (like "add manually").
    var extraButton: (symbol: String, action: () -> Void)? = nil
    let onSelectTab: (Int) -> Void
    let onToggleKeyboard: () -> Void
    let onSubmit: () -> Void
    let onClose: () -> Void
    let onTapResult: (Int) -> Void
    @ViewBuilder let card: (_ index: Int, _ width: CGFloat, _ focused: Bool) -> Card

    // Computed, since generic types can't have static stored properties.
    private static var gridSpacing: CGFloat { 14 }
    private static var side: CGFloat { 28 }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let landscape = size.width > size.height
            let contentWidth = max(size.width - Self.side * 2, 200)
            let keyboardWidth = landscape ? min(560, contentWidth * 0.5) : contentWidth
            let keyHeight = Self.keyHeight(keyboardWidth: keyboardWidth, screen: size, landscape: landscape)
            let gridWidth = (landscape && keyboardVisible) ? contentWidth - keyboardWidth - 24 : contentWidth
            let columns = Self.columns(for: gridWidth, target: cardTargetWidth, landscape: landscape)

            VStack(alignment: .leading, spacing: 12) {
                topBar
                if tabs.count > 1 { tabBar }
                if landscape {
                    HStack(alignment: .top, spacing: 24) {
                        if keyboardVisible { keyboardPanel(width: keyboardWidth, keyHeight: keyHeight) }
                        resultsGrid(width: gridWidth, columns: columns)
                    }
                } else {
                    resultsGrid(width: gridWidth, columns: columns)
                    if keyboardVisible { keyboardPanel(width: keyboardWidth, keyHeight: keyHeight) }
                }
                hints
            }
            .padding(.horizontal, Self.side)
            .padding(.vertical, 16)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .background {
                // A plain veil over whatever is behind, so results always read clearly.
                Theme.background.opacity(0.88).ignoresSafeArea()
            }
            .onChange(of: columns, initial: true) { _, newValue in gridColumns = newValue }
        }
        .foregroundStyle(Theme.text)
    }

    // MARK: Layout

    private static func keyHeight(keyboardWidth: CGFloat, screen: CGSize, landscape: Bool) -> CGFloat {
        let unit = (keyboardWidth - ControllerKeyboard.padding * 2 - ControllerKeyboard.gap * 9) / 10
        let available = landscape ? screen.height - 190 : screen.height * 0.4
        let fromHeight = (available - ControllerKeyboard.gap * 4 - ControllerKeyboard.padding * 2) / 5
        return max(30, min(unit * 1.05, 50, fromHeight))
    }

    private static func columns(for width: CGFloat, target: CGFloat, landscape: Bool) -> Int {
        let fit = Int((width - 12 + gridSpacing) / (target + gridSpacing))
        return max(landscape ? 2 : 3, fit)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            KeyboardTextField(
                model: keyboard,
                placeholder: placeholder,
                active: keyboardVisible,
                systemEditing: $systemEditing,
                onSubmit: onSubmit
            )
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    if let extraButton {
                        Button(action: extraButton.action) {
                            Image(systemName: extraButton.symbol)
                                .font(.themed(size: 16, weight: .bold))
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    }
                    Button(action: onToggleKeyboard) {
                        Image(systemName: keyboardVisible ? "keyboard.chevron.compact.down" : "keyboard")
                            .font(.themed(size: 16, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.themed(size: 17, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }
        }
    }

    private var tabBar: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if controllerConnected { ButtonGlyph("L2").foregroundStyle(Theme.text.opacity(0.6)) }
                ForEach(tabs.indices, id: \.self) { index in
                    Button { onSelectTab(index) } label: {
                        Text(tabs[index])
                            .font(.themed(size: 15, weight: index == selectedTab ? .bold : .medium, design: .rounded))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .pill(active: index == selectedTab)
                    }
                    .buttonStyle(.plain)
                }
                if controllerConnected { ButtonGlyph("R2").foregroundStyle(Theme.text.opacity(0.6)) }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: selectedTab)
    }

    private func keyboardPanel(width: CGFloat, keyHeight: CGFloat) -> some View {
        ControllerKeyboard(model: keyboard, width: width, keyHeight: keyHeight,
                           showsFocus: controllerConnected, onSubmit: onSubmit)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    private func resultsGrid(width: CGFloat, columns: Int) -> some View {
        let inner = width - 12
        let cardWidth = max((inner - CGFloat(columns - 1) * Self.gridSpacing) / CGFloat(columns), 60)
        let items = Array(repeating: GridItem(.fixed(cardWidth), spacing: Self.gridSpacing, alignment: .top), count: columns)

        return VStack(alignment: .leading, spacing: 8) {
            Text(heading)
                .font(.themed(size: 18, weight: .bold, design: .rounded))
                .lineLimit(1)
                .padding(.horizontal, 6)
            if let note {
                Text(note)
                    .font(.themed(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.75))
                    .padding(.horizontal, 6)
            }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: items, alignment: .leading, spacing: 18) {
                        ForEach(0..<resultCount, id: \.self) { index in
                            card(index, cardWidth, focus == index)
                                .id(index)
                                .contentShape(Rectangle())
                                .onTapGesture { onTapResult(index) }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 12)
                }
                .onChange(of: focus) { _, newValue in
                    guard let newValue, newValue < resultCount else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { proxy.scrollTo(newValue, anchor: .center) }
                }
            }
        }
        .frame(width: width)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var hints: some View {
        if controllerConnected {
            Group {
                if keyboardVisible {
                    ControllerKeyboardHints(submitLabel: keyboard.submitLabel)
                } else if systemEditing {
                    Hint(glyph: "B", text: "Hide keyboard")
                } else {
                    HStack(spacing: 14) {
                        ForEach(resultHints.indices, id: \.self) { index in
                            Hint(glyph: resultHints[index].glyph, text: resultHints[index].text)
                        }
                    }
                }
            }
            .font(.themed(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(Theme.glass, in: .capsule)
        }
    }
}

/// D-pad movement over a grid of results.
enum GridFocus {
    enum Move { case moved(Int), edge, leaveTop }

    static func move(_ focus: Int, by button: PadButton, count: Int, columns: Int) -> Move {
        guard count > 0 else { return .edge }
        let cols = max(columns, 1)
        switch button {
        case .left:
            return focus > 0 ? .moved(focus - 1) : .edge
        case .right:
            return focus + 1 < count ? .moved(focus + 1) : .edge
        case .up:
            return focus >= cols ? .moved(focus - cols) : .leaveTop
        case .down:
            let row = focus / cols
            let lastRow = (count - 1) / cols
            return row < lastRow ? .moved(min(focus + cols, count - 1)) : .edge
        default:
            return .edge
        }
    }
}

/// A result card for the search screens: square art, a title, a subtitle and an optional chip.
struct SearchResultTile<Art: View>: View {
    let title: String
    let subtitle: String
    var chip: String? = nil
    var badge: String? = nil
    let width: CGFloat
    let focused: Bool
    var cornerRadius: CGFloat = 0.22
    @ViewBuilder let art: () -> Art

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    Theme.tile
                    art()
                }
                .frame(width: width, height: width)
                .clipShape(RoundedRectangle(cornerRadius: width * cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: width * cornerRadius, style: .continuous)
                        .strokeBorder(Theme.focus, lineWidth: focused ? 3 : 0)
                }
                if let badge {
                    Text(badge)
                        .font(.themed(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.inverseText)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Theme.text))
                        .padding(6)
                }
            }
            .shadow(color: Theme.shadow.opacity(focused ? 0.4 : 0.18), radius: focused ? 12 : 4, y: 3)
            .scaleEffect(focused ? Theme.zoom(1.06) : 1)

            Text(title)
                .font(.themed(size: 13, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(subtitle)
                .font(.themed(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.65))
                .lineLimit(1)
            if let chip {
                Text(chip)
                    .font(.themed(size: 11, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .glassEffect(Theme.glass, in: .capsule)
            }
        }
        .frame(width: width, alignment: .leading)
        .zIndex(focused ? 1 : 0)
        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: focused)
    }
}
