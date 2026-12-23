import Combine
import SwiftUI
import UIKit

/// The state behind the on-screen controller keyboard: the text, where the cursor is, which key
/// is highlighted and which layer (lowercase, caps, symbols) is showing.
///
/// Reusable anywhere you need text from a controller: create one with `@StateObject`, route
/// controller presses to `handle(_:)`, and draw it with `ControllerKeyboard` and
/// `KeyboardTextField`. Touch and the regular iOS keyboard keep working alongside it.
final class KeyboardModel: ObservableObject {
    enum Layer: Equatable { case lower, upper, symbols }

    enum Key: Hashable {
        case character(String)
        case shift
        case space
        case delete
        case submit
        /// Voice search (Phase 16d).
        case mic
    }

    /// One key on the board. `span` is how many of the 10 columns it covers.
    struct Cap: Hashable {
        let key: Key
        let span: Int
    }

    /// What a press meant for whoever owns the keyboard.
    enum Outcome { case handled, submit, close, ignored }

    static let columns = 10

    @Published var text: String = "" {
        didSet { if cursor > text.count { cursor = text.count } }
    }
    @Published private(set) var cursor: Int = 0
    @Published private(set) var row: Int = 1
    @Published private(set) var unit: Int = 0
    @Published private(set) var layer: Layer = .lower

    let submitLabel: String
    let submitSymbol: String

    /// Voice search is listening into this keyboard (Phase 16d).
    @Published var listening = false
    /// A short line about voice search ("Listening…", "Didn't catch that").
    @Published var voiceMessage: String?
    /// Voice search finished: the keyboard's owner submits, as if its Search key were pressed.
    let voiceSubmitted = PassthroughSubject<Void, Never>()
    /// Search boxes search when you stop talking; the Browser's text boxes just get the words.
    let voiceSubmits: Bool

    init(submitLabel: String = "Search", submitSymbol: String = "magnifyingglass", voiceSubmits: Bool = true) {
        self.submitLabel = submitLabel
        self.submitSymbol = submitSymbol
        self.voiceSubmits = voiceSubmits
    }

    // MARK: Layout

    var rows: [[Cap]] { Self.layout(for: layer, mic: VoiceInput.shared.enabled) }

    static func layout(for layer: Layer, mic: Bool = false) -> [[Cap]] {
        let lines: [String]
        switch layer {
        case .lower:
            lines = ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.-"]
        case .upper:
            lines = ["1234567890", "QWERTYUIOP", "ASDFGHJKL'", "ZXCVBNM,.-"]
        case .symbols:
            lines = ["1234567890", "!@#$%&*()?", "-_=+;:'\"/\\", "[]{}<>~`^|"]
        }
        var rows: [[Cap]] = lines.map { line in
            line.map { Cap(key: .character(String($0)), span: 1) }
        }
        if mic {
            rows.append([
                Cap(key: .shift, span: 2),
                Cap(key: .mic, span: 1),
                Cap(key: .space, span: 3),
                Cap(key: .delete, span: 2),
                Cap(key: .submit, span: 2)
            ])
        } else {
            rows.append([
                Cap(key: .shift, span: 2),
                Cap(key: .space, span: 4),
                Cap(key: .delete, span: 2),
                Cap(key: .submit, span: 2)
            ])
        }
        return rows
    }

    /// The key covering column `unit` in `row`.
    private func capIndex(row: Int, unit: Int) -> Int {
        let caps = rows[row]
        var start = 0
        for (index, cap) in caps.enumerated() {
            if unit < start + cap.span { return index }
            start += cap.span
        }
        return max(caps.count - 1, 0)
    }

    private func startUnit(row: Int, index: Int) -> Int {
        rows[row].prefix(index).reduce(0) { $0 + $1.span }
    }

    var focusedIndex: Int { capIndex(row: row, unit: unit) }

    func isFocused(row: Int, index: Int) -> Bool {
        self.row == row && focusedIndex == index
    }

    var textBeforeCursor: String { String(text.prefix(min(cursor, text.count))) }
    var textAfterCursor: String { String(text.dropFirst(min(cursor, text.count))) }

    // MARK: Controller

    /// A: type the highlighted key · B: delete (or close when empty) · X: space · Y: submit ·
    /// L1/R1: move the cursor · Menu: caps, then symbols · d-pad / stick: move between keys ·
    /// L3: voice search (while it listens, L3, A or Y stop and search, B cancels).
    @discardableResult
    func handle(_ button: PadButton) -> Outcome {
        if listening {
            switch button {
            case .b: VoiceInput.shared.cancel()
            case .l3, .a, .y: VoiceInput.shared.stop(submit: true)
            default: break
            }
            return .handled
        }
        if voiceMessage != nil { voiceMessage = nil }
        switch button {
        case .l3:
            guard VoiceInput.shared.enabled else { return .ignored }
            VoiceInput.shared.start(for: self)
        case .up: moveRow(by: -1)
        case .down: moveRow(by: 1)
        case .left: moveKey(by: -1)
        case .right: moveKey(by: 1)
        case .a:
            let caps = rows[row]
            guard caps.indices.contains(focusedIndex) else { return .handled }
            return press(caps[focusedIndex].key)
        case .b:
            if text.isEmpty { return .close }
            backspace()
        case .x: insert(" ")
        case .y: return .submit
        case .l1: moveCursor(by: -1)
        case .r1: moveCursor(by: 1)
        case .menu: cycleLayer()
        default: return .ignored
        }
        return .handled
    }

    /// A touch on a key: highlight it and press it.
    func tap(row: Int, index: Int) -> Outcome {
        guard rows.indices.contains(row), rows[row].indices.contains(index) else { return .ignored }
        self.row = row
        unit = startUnit(row: row, index: index)
        return press(rows[row][index].key)
    }

    private func press(_ key: Key) -> Outcome {
        switch key {
        case .character(let character): insert(character)
        case .shift: cycleLayer()
        case .space: insert(" ")
        case .delete: backspace()
        case .submit: return .submit
        case .mic: VoiceInput.shared.toggle(for: self)
        }
        return .handled
    }

    private func moveRow(by delta: Int) {
        let next = min(max(row + delta, 0), rows.count - 1)
        if next != row { row = next; Haptics.tick() } else { Haptics.bump() }
    }

    private func moveKey(by delta: Int) {
        let caps = rows[row]
        let current = focusedIndex
        let next = min(max(current + delta, 0), caps.count - 1)
        if next != current {
            unit = startUnit(row: row, index: next)
            Haptics.tick()
        } else {
            Haptics.bump()
        }
    }

    // MARK: Editing

    func insert(_ string: String) {
        let position = min(cursor, text.count)
        let index = text.index(text.startIndex, offsetBy: position)
        text.insert(contentsOf: string, at: index)
        cursor = position + string.count
        Haptics.tick()
    }

    func backspace() {
        let position = min(cursor, text.count)
        guard position > 0 else { Haptics.bump(); return }
        cursor = position - 1
        text.remove(at: text.index(text.startIndex, offsetBy: position - 1))
        Haptics.tick()
    }

    func moveCursor(by delta: Int) {
        let next = min(max(cursor + delta, 0), text.count)
        if next != cursor { cursor = next; Haptics.tick() } else { Haptics.bump() }
    }

    func moveCursorToEnd() { cursor = text.count }

    func clear() {
        text = ""
        cursor = 0
    }

    func cycleLayer() {
        switch layer {
        case .lower: layer = .upper
        case .upper: layer = .symbols
        case .symbols: layer = .lower
        }
        Haptics.tick()
    }
}

// MARK: - Keyboard

/// The glass on-screen keyboard. Give it the width to fill; it works out its own height.
struct ControllerKeyboard: View {
    @ObservedObject var model: KeyboardModel
    let width: CGFloat
    var keyHeight: CGFloat = 46
    /// Hide the highlight when the controller is working somewhere else on screen.
    var showsFocus: Bool = true
    let onSubmit: () -> Void

    static let gap: CGFloat = 6
    static let padding: CGFloat = 12

    static func height(keyHeight: CGFloat) -> CGFloat {
        keyHeight * 5 + gap * 4 + padding * 2
    }

    private var unitWidth: CGFloat {
        let inner = width - Self.padding * 2 - Self.gap * CGFloat(KeyboardModel.columns - 1)
        return max(inner / CGFloat(KeyboardModel.columns), 10)
    }

    private func capWidth(_ span: Int) -> CGFloat {
        unitWidth * CGFloat(span) + Self.gap * CGFloat(span - 1)
    }

    var body: some View {
        let rows = model.rows
        VStack(spacing: Self.gap) {
            ForEach(rows.indices, id: \.self) { r in
                HStack(spacing: Self.gap) {
                    ForEach(rows[r].indices, id: \.self) { i in
                        let cap = rows[r][i]
                        let focused = showsFocus && model.isFocused(row: r, index: i)
                        KeyCapView(cap: cap, layer: model.layer, submitLabel: model.submitLabel,
                                   submitSymbol: model.submitSymbol, compact: unitWidth < 34, focused: focused,
                                   listening: model.listening)
                            .frame(width: capWidth(cap.span), height: keyHeight)
                            .zIndex(focused ? 1 : 0)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if model.tap(row: r, index: i) == .submit { onSubmit() }
                            }
                    }
                }
            }
        }
        .padding(Self.padding)
        .frame(width: width, height: Self.height(keyHeight: keyHeight))
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
        .foregroundStyle(Theme.text)
        .overlay(alignment: .top) {
            // Voice search's line, just above the keys.
            if let message = model.voiceMessage ?? (model.listening ? "Listening…" : nil) {
                VoiceStatusPill(text: message, listening: model.listening)
                    .offset(y: -22)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.voiceMessage)
        .animation(.easeInOut(duration: 0.2), value: model.listening)
        // Voice search finished: search as if the Search key were pressed.
        .onReceive(model.voiceSubmitted) { _ in onSubmit() }
        .onDisappear {
            if model.listening { VoiceInput.shared.cancel() }
        }
    }
}

/// "Listening…" with a glowing mic, over the keyboard.
private struct VoiceStatusPill: View {
    let text: String
    let listening: Bool
    @ObservedObject private var voice = VoiceInput.shared

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: listening ? "mic.fill" : "mic")
                .foregroundStyle(listening ? Color.red : Theme.text)
                .shadow(color: .red.opacity(listening ? 0.4 + voice.level * 0.6 : 0), radius: 4 + voice.level * 10)
                .scaleEffect(listening ? 1 + voice.level * 0.25 : 1)
                .animation(.easeOut(duration: 0.1), value: voice.level)
            Text(text)
                .lineLimit(1)
        }
        .font(.themed(size: 14, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glassEffect(Theme.glass, in: .capsule)
    }
}

private struct KeyCapView: View {
    let cap: KeyboardModel.Cap
    let layer: KeyboardModel.Layer
    let submitLabel: String
    let submitSymbol: String
    let compact: Bool
    let focused: Bool
    var listening = false

    private var fill: Color {
        if cap.key == .mic && listening { return Color.red.opacity(0.85) }
        if focused { return Theme.text }
        switch cap.key {
        case .character, .space: return Theme.text.opacity(0.12)
        case .submit: return Theme.text.opacity(0.3)
        case .shift: return Theme.text.opacity(layer == .lower ? 0.2 : 0.38)
        case .delete, .mic: return Theme.text.opacity(0.2)
        }
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                .fill(fill)
            label
                .foregroundStyle(cap.key == .mic && listening ? Color.white : (focused ? Theme.inverseText : Theme.text))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 4)
        }
        .shadow(color: Theme.shadow.opacity(focused ? 0.3 : 0), radius: 6, y: 2)
        .scaleEffect(focused ? Theme.zoom(1.1) : 1)
        .animation(.easeOut(duration: 0.1), value: focused)
    }

    @ViewBuilder
    private var label: some View {
        switch cap.key {
        case .character(let character):
            Text(character)
                .font(.themed(size: compact ? 17 : 20, weight: .semibold, design: .rounded))
        case .shift:
            switch layer {
            case .lower:
                Image(systemName: "shift").font(.themed(size: 17, weight: .semibold))
            case .upper:
                Image(systemName: "shift.fill").font(.themed(size: 17, weight: .semibold))
            case .symbols:
                Text("#+=").font(.themed(size: 15, weight: .bold, design: .rounded))
            }
        case .space:
            Text("space").font(.themed(size: 15, weight: .semibold, design: .rounded))
        case .delete:
            Image(systemName: "delete.left").font(.themed(size: 17, weight: .semibold))
        case .mic:
            Image(systemName: listening ? "mic.fill" : "mic").font(.themed(size: 17, weight: .semibold))
        case .submit:
            HStack(spacing: 5) {
                Image(systemName: submitSymbol)
                if !compact { Text(submitLabel) }
            }
            .font(.themed(size: 15, weight: .bold, design: .rounded))
        }
    }
}

// MARK: - Text field

/// A glass search field that pairs with the controller keyboard. It shows the text with a
/// blinking cursor while the controller is typing, and turns into a normal text field with the
/// iOS keyboard when tapped.
struct KeyboardTextField: View {
    @ObservedObject var model: KeyboardModel
    let placeholder: String
    /// Show the blinking cursor (the controller keyboard is in charge).
    let active: Bool
    /// True while the regular iOS keyboard is up.
    @Binding var systemEditing: Bool
    var highlighted: Bool = false
    /// The icon at the start of the field.
    var symbol: String = "magnifyingglass"
    /// Shows dots instead of the text (password fields in the Browser).
    var secure: Bool = false
    var submitLabel: SubmitLabel = .search
    var keyboardType: UIKeyboardType = .default
    let onSubmit: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: model.listening ? "mic.fill" : symbol)
                .font(.themed(size: 17, weight: .semibold))
                .foregroundStyle(model.listening ? Color.red : Theme.text)
                .opacity(model.listening ? 1 : 0.8)
            ZStack(alignment: .leading) {
                systemField
                    .focused($focused)
                    .submitLabel(submitLabel)
                    .keyboardType(keyboardType)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit {
                        focused = false
                        onSubmit()
                    }
                    .opacity(focused ? 1 : 0)
                    .allowsHitTesting(focused)
                if !focused {
                    caretText
                        .contentShape(Rectangle())
                        .onTapGesture { focused = true }
                }
            }
            if !model.text.isEmpty {
                Button {
                    model.clear()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.themed(size: 17, weight: .semibold))
                        .opacity(0.7)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.themed(size: 18, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(Theme.glass, in: .capsule)
        .overlay {
            Capsule().strokeBorder(Theme.text.opacity(highlighted ? 0.8 : 0), lineWidth: 2)
        }
        .onChange(of: focused) { _, isFocused in
            if systemEditing != isFocused { systemEditing = isFocused }
            if !isFocused { model.moveCursorToEnd() }
        }
        .onChange(of: systemEditing) { _, editing in
            if focused != editing { focused = editing }
        }
        .task {
            // Opening straight into the iOS keyboard (no controller connected).
            if systemEditing {
                try? await Task.sleep(nanoseconds: 150_000_000)
                focused = true
            }
        }
    }

    @ViewBuilder
    private var systemField: some View {
        if secure {
            SecureField(placeholder, text: $model.text)
        } else {
            TextField(placeholder, text: $model.text)
        }
    }

    private func shown(_ text: String) -> String {
        secure ? String(repeating: "•", count: text.count) : text
    }

    private var caretText: some View {
        HStack(spacing: 0) {
            if model.text.isEmpty {
                if active { BlinkingCaret() }
                Text(model.listening ? "Listening…" : placeholder)
                    .foregroundStyle(Theme.text.opacity(0.5))
            } else {
                Text(shown(model.textBeforeCursor))
                if active { BlinkingCaret() }
                Text(shown(model.textAfterCursor))
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

private struct BlinkingCaret: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Theme.text)
            .frame(width: 2, height: 22)
            .padding(.horizontal, 1)
            .phaseAnimator([1.0, 0.15]) { content, phase in
                content.opacity(phase)
            } animation: { _ in
                .easeInOut(duration: 0.5)
            }
    }
}

/// Button hints for the keyboard.
struct ControllerKeyboardHints: View {
    var submitLabel: String = "Search"
    @ObservedObject private var voice = VoiceInput.shared

    var body: some View {
        HStack(spacing: 14) {
            Hint(glyph: "A", text: "Type")
            Hint(glyph: "B", text: "Delete")
            Hint(glyph: "X", text: "Space")
            Hint(glyph: "Y", text: submitLabel)
            Hint(glyph: "L1", text: "◀︎")
            Hint(glyph: "R1", text: "▶︎")
            Hint(glyph: "≡", text: "Caps / #+=")
            if voice.enabled { Hint(glyph: "L3", text: "Voice") }
        }
        .font(.themed(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.85))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
