import SwiftUI
import UIKit

/// One row in a Browser menu (the X menu, tabs, bookmarks, a drop-down or the right-click menu).
struct BrowserMenuRow: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var detail: String?
    var checked: Bool
    var enabled: Bool
    /// X on this row (close a tab, remove a bookmark).
    var secondary: (() -> Void)?
    let action: () -> Void

    init(_ id: String, _ title: String, symbol: String, detail: String? = nil, checked: Bool = false,
         enabled: Bool = true, secondary: (() -> Void)? = nil, action: @escaping () -> Void) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.detail = detail
        self.checked = checked
        self.enabled = enabled
        self.secondary = secondary
        self.action = action
    }

    static let height: CGFloat = 46
}

/// A glass list driven by ↑/↓ and A, like the Guide.
struct BrowserListPanel: View {
    let title: String
    let rows: [BrowserMenuRow]
    let focus: Int
    let hints: [(glyph: String, text: String)]
    let controllerConnected: Bool
    let onTap: (Int) -> Void
    let onSecondary: (Int) -> Void
    let onClose: () -> Void

    /// Height that fits every row (the caller caps it to the screen).
    static func idealHeight(rows: Int, hasHints: Bool) -> CGFloat {
        CGFloat(rows) * (BrowserMenuRow.height + 4) + 70 + (hasHints ? 34 : 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.themed(size: 19, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.themed(size: 14, weight: .bold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            rowView(row, index: index)
                                .id(row.id)
                        }
                    }
                }
                .onAppear { scroll(proxy, animated: false) }
                .onChange(of: focus) { _, _ in scroll(proxy, animated: true) }
            }
            if controllerConnected && !hints.isEmpty {
                HStack(spacing: 14) {
                    ForEach(hints.indices, id: \.self) { i in
                        Hint(glyph: hints[i].glyph, text: hints[i].text)
                    }
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.leading, 4)
            }
        }
        .padding(18)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
        .animation(.easeInOut(duration: 0.12), value: focus)
    }

    private func rowView(_ row: BrowserMenuRow, index: Int) -> some View {
        let highlighted = index == focus
        return HStack(spacing: 12) {
            Image(systemName: row.symbol)
                .font(.themed(size: 16, weight: .semibold))
                .frame(width: 26)
            Text(row.title)
                .font(.themed(size: 16, weight: .semibold, design: .rounded))
                .lineLimit(1)
            Spacer(minLength: 6)
            if let detail = row.detail, !detail.isEmpty {
                Text(detail)
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.6))
                    .lineLimit(1)
            }
            if row.checked {
                Image(systemName: "checkmark")
                    .font(.themed(size: 14, weight: .bold))
            }
            if row.secondary != nil {
                Button { onSecondary(index) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.themed(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: BrowserMenuRow.height)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius(13), style: .continuous)
                .fill(Theme.text.opacity(highlighted ? 0.2 : 0))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius(13), style: .continuous)
                .strokeBorder(Theme.text.opacity(highlighted ? 0.6 : 0), lineWidth: 1.5)
        )
        .opacity(row.enabled ? 1 : 0.45)
        .contentShape(Rectangle())
        .onTapGesture { onTap(index) }
    }

    private func scroll(_ proxy: ScrollViewProxy, animated: Bool) {
        guard rows.indices.contains(focus) else { return }
        let id = rows[focus].id
        if animated {
            withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) }
        } else {
            proxy.scrollTo(id, anchor: .center)
        }
    }
}

/// The address bar, or typing into a text box on the page: a field, the controller keyboard,
/// and (for the address bar) your bookmarks as a row of chips above the keys.
struct BrowserKeyboardPanel: View {
    @ObservedObject var keyboard: KeyboardModel
    let title: String
    let placeholder: String
    let symbol: String
    var secure: Bool = false
    var keyboardType: UIKeyboardType = .default
    let showKeyboard: Bool
    @Binding var systemEditing: Bool
    var chips: [String] = []
    var chipFocus: Int? = nil
    let hints: [(glyph: String, text: String)]
    let available: CGSize
    var onChip: (Int) -> Void = { _ in }
    /// A "Done" button (touch) that keeps the text without pressing Enter.
    var onDone: (() -> Void)? = nil
    let onSubmit: () -> Void
    let onClose: () -> Void

    private var panelWidth: CGFloat { min(780, max(available.width - 32, 280)) }
    private var keyboardWidth: CGFloat { panelWidth - 36 }

    private var keyHeight: CGFloat {
        let unit = (keyboardWidth - ControllerKeyboard.padding * 2 - ControllerKeyboard.gap * 9) / 10
        let room = available.height - (chips.isEmpty ? 190 : 240)
        let fromHeight = (room - ControllerKeyboard.gap * 4 - ControllerKeyboard.padding * 2) / 5
        return max(28, min(unit * 1.0, 46, fromHeight))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.themed(size: 19, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let onDone {
                    Button(action: onDone) {
                        Text("Done")
                            .font(.themed(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.text)
                    }
                    .buttonStyle(.glass)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.themed(size: 14, weight: .bold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }

            KeyboardTextField(
                model: keyboard,
                placeholder: placeholder,
                active: showKeyboard && chipFocus == nil,
                systemEditing: $systemEditing,
                symbol: symbol,
                secure: secure,
                submitLabel: .go,
                keyboardType: keyboardType,
                onSubmit: onSubmit
            )

            if !chips.isEmpty {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(chips.indices, id: \.self) { i in
                                Button { onChip(i) } label: {
                                    Label(chips[i], systemImage: "star.fill")
                                        .font(.themed(size: 14, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .pill(active: chipFocus == i)
                                }
                                .buttonStyle(.plain)
                                .id(i)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollClipDisabled()
                    .onChange(of: chipFocus) { _, value in
                        guard let value else { return }
                        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(value, anchor: .center) }
                    }
                }
            }

            if showKeyboard {
                ControllerKeyboard(model: keyboard, width: keyboardWidth, keyHeight: keyHeight,
                                   showsFocus: chipFocus == nil, onSubmit: onSubmit)
                HStack(spacing: 14) {
                    ForEach(hints.indices, id: \.self) { i in
                        Hint(glyph: hints[i].glyph, text: hints[i].text)
                    }
                    Hint(glyph: "B", text: "Delete")
                    Hint(glyph: "X", text: "Space")
                    Hint(glyph: "≡", text: "Caps / #+=")
                    if VoiceInput.shared.enabled { Hint(glyph: "L3", text: "Voice") }
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.leading, 4)
            }
        }
        .padding(18)
        .frame(width: panelWidth)
        .foregroundStyle(Theme.text)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
    }
}
