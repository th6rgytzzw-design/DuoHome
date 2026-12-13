import SwiftUI
import UIKit
import WebKit

/// The Browser tab. The left stick moves a cursor, L2 (or A) clicks and R2 right-clicks, the
/// right stick scrolls, L1/R1 go back and forward, Y opens the address bar and X the menu
/// (tabs, bookmarks, desktop site, full screen). Holding B goes Home and Menu opens the Guide,
/// since L2/R2 are clicks here. Touch works as normal.
///
/// The root hides its header and tab pills while the Browser shows, so the page runs nearly
/// edge to edge; the toolbar carries a small clock and battery instead.
struct BrowserView: View {
    @EnvironmentObject private var browser: BrowserModel
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.scenePhase) private var scenePhase

    @StateObject private var addressKeyboard = KeyboardModel(submitLabel: "Go", submitSymbol: "arrow.right")
    /// Voice search here just types the words (Enter would submit the page's form).
    @StateObject private var textKeyboard = KeyboardModel(submitLabel: "Enter", submitSymbol: "return", voiceSubmits: false)
    @State private var systemEditing = false
    @State private var visible = false
    /// The highlighted row in whichever list is open.
    @State private var focus = 0
    /// Where the next list opens (going back from Tabs to the menu lands on "Tabs").
    @State private var pendingFocus: Int?
    /// A bookmark chip in the address bar has focus (↑ from the top row of keys).
    @State private var chipFocus: Int?
    /// X › Full screen: no toolbar or hints until Y or X.
    @State private var fullScreen = false
    /// The hint bar shows for a few seconds when the Browser opens, then hides.
    @State private var hintsShowing = false
    /// X › Show controls keeps the hint bar up until X › Hide controls.
    @State private var hintsPinned = false
    @State private var hintsTask: Task<Void, Never>?
    @State private var width: CGFloat = 800

    /// Narrow screens (the outer display) drop the battery from the toolbar.
    private var compact: Bool { width < 620 }

    private var controllerConnected: Bool { controller.controllerName != nil }

    /// The cursor has the left stick only while nothing else needs it.
    private var wantsCursor: Bool {
        visible && scenePhase == .active && controllerConnected && browser.overlay == nil
            && browser.currentTab != nil && !nav.showGuide && !nav.isSheetOpen && !nav.isOverlayOpen
            && nav.mediaRoute == nil
    }

    /// B waits for release (a short press goes back a page) so holding it can go Home instead.
    private var wantsHoldB: Bool {
        visible && scenePhase == .active && browser.overlay == nil && !nav.showGuide
            && !nav.isSheetOpen && !nav.isOverlayOpen && nav.mediaRoute == nil
    }

    private var showHints: Bool {
        controllerConnected && !fullScreen && (hintsShowing || hintsPinned)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let tab = browser.currentTab, !fullScreen {
                BrowserToolbar(
                    tab: tab,
                    tabCount: browser.tabs.count,
                    bookmarked: browser.isBookmarked(tab.url),
                    controllerConnected: controllerConnected,
                    controllerName: controller.controllerName,
                    compact: compact,
                    onBack: { _ = browser.goBack() },
                    onForward: { _ = browser.goForward() },
                    onReload: { browser.reload() },
                    onAddress: { browser.overlay = .address },
                    onBookmark: { toggleBookmark() },
                    onTabs: { openTabs() },
                    onMenu: { browser.overlay = .menu(.main) },
                    onGuide: { nav.openGuide() }
                )
                .padding(.horizontal, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            BrowserCanvasView(canvas: browser.canvas)
                .clipShape(RoundedRectangle(cornerRadius: fullScreen ? 8 : 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: fullScreen ? 8 : 12, style: .continuous)
                        .strokeBorder(Theme.text.opacity(fullScreen ? 0 : 0.1), lineWidth: 1)
                }
                .overlay { contextLayer }
                .overlay(alignment: .topTrailing) {
                    // Without a controller there's no Y or X, so full screen gets a way out.
                    if fullScreen && !controllerConnected {
                        Button { setFullScreen(false) } label: {
                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                .font(.themed(size: 14, weight: .bold))
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .padding(8)
                    }
                }
                .padding(.horizontal, fullScreen ? 2 : 6)
                // The page runs to the bottom edge of the screen, under the home indicator.
                // (The canvas gives the page a matching bottom inset, so its last line can
                // still scroll clear of it.)
                .ignoresSafeArea(.container, edges: .bottom)
        }
        // The hint bar floats over the bottom of the page instead of taking room under it, and
        // sits just above the home indicator (this stack stops at the safe area).
        .overlay(alignment: .bottom) {
            if showHints {
                BrowserHints()
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.22), value: fullScreen)
        .animation(.easeInOut(duration: 0.22), value: showHints)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .overlay { panelLayer }
        .animation(.easeInOut(duration: 0.18), value: browser.overlay)
        .onReceive(nav.sectionEvents) { handle($0) }
        .onReceive(controller.analog) { browser.handle($0) }
        .onReceive(controller.holds) { button in
            if button == .b && wantsHoldB { leaveToHome() }
        }
        .onReceive(browser.messages) { nav.showToast($0) }
        .onAppear {
            visible = true
            browser.start()
            browser.didShow()
            nav.backdrop = .empty
            flashHints()
        }
        .onDisappear {
            visible = false
            controller.setAnalogCapture(false)
            controller.holdButtons.remove(.b)
            hintsTask?.cancel()
            browser.didHide()
            nav.sectionTakesAllInput = false
        }
        .onChange(of: wantsCursor, initial: true) { _, on in controller.setAnalogCapture(on) }
        .onChange(of: wantsHoldB, initial: true) { _, on in
            if on { controller.holdButtons.insert(.b) } else { controller.holdButtons.remove(.b) }
        }
        .onChange(of: browser.overlay != nil, initial: true) { _, open in
            nav.sectionTakesAllInput = open && visible
        }
        .onChange(of: browser.overlay) { _, overlay in prepare(for: overlay) }
        .onChange(of: controller.controllerName, initial: true) { _, name in
            browser.canvas.controllerConnected = name != nil
            if name != nil && visible { flashHints() }
        }
    }

    // MARK: Layers

    @ViewBuilder
    private var panelLayer: some View {
        if let overlay = browser.overlay, !overlay.isContextMenu {
            GeometryReader { geo in
                ZStack(alignment: overlay.isList ? .center : .top) {
                    Theme.veil.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { closeOverlay() }
                    panel(for: overlay, size: geo.size)
                        .padding(.top, overlay.isList ? 0 : 6)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .transition(.opacity)
        }
    }

    @ViewBuilder
    private func panel(for overlay: BrowserOverlay, size: CGSize) -> some View {
        switch overlay {
        case .address:
            BrowserKeyboardPanel(
                keyboard: addressKeyboard,
                title: "Go to a website or search",
                placeholder: browser.currentTab?.url?.absoluteString ?? "Search or type a web address",
                symbol: "globe",
                keyboardType: .webSearch,
                showKeyboard: controllerConnected,
                systemEditing: $systemEditing,
                chips: browser.bookmarks.map(\.title),
                chipFocus: chipFocus,
                hints: [("Y", "Go"), ("L2", "Cancel")],
                available: size,
                onChip: { openBookmark(at: $0) },
                onSubmit: { submitAddress() },
                onClose: { closeOverlay() }
            )
        case .text(let request):
            BrowserKeyboardPanel(
                keyboard: textKeyboard,
                title: request.label.isEmpty ? "Type into the page" : request.label,
                placeholder: request.secure ? "Password" : "Type here",
                symbol: request.secure ? "lock.fill" : "character.cursor.ibeam",
                secure: request.secure,
                keyboardType: Self.keyboardType(for: request.inputType),
                showKeyboard: controllerConnected,
                systemEditing: $systemEditing,
                hints: [("Y", "Enter"), ("R2", "Done"), ("L2", "Cancel")],
                available: size,
                onDone: { submitText(pressEnter: false) },
                onSubmit: { submitText(pressEnter: true) },
                onClose: { closeOverlay() }
            )
        case .select(let request):
            listPanel(title: request.label.isEmpty ? "Choose" : request.label,
                      rows: selectRows(request), hints: [("A", "Choose"), ("B", "Cancel")], size: size)
        case .menu(let page):
            listPanel(title: menuTitle(page), rows: menuRows(page), hints: menuHints(page), size: size)
        case .context:
            EmptyView()
        }
    }

    private func listPanel(title: String, rows: [BrowserMenuRow], hints: [(glyph: String, text: String)],
                           size: CGSize) -> some View {
        let height = BrowserListPanel.idealHeight(rows: rows.count, hasHints: controllerConnected)
        return BrowserListPanel(
            title: title, rows: rows, focus: focus, hints: hints, controllerConnected: controllerConnected,
            onTap: { index in
                focus = index
                activate(rows, at: index)
            },
            onSecondary: { index in rows[index].secondary?() },
            onClose: { closeOverlay() }
        )
        .frame(width: min(460, size.width - 32), height: min(height, size.height - 24))
    }

    /// DuoHome's right-click menu, next to the cursor.
    @ViewBuilder
    private var contextLayer: some View {
        if case .context(let request)? = browser.overlay {
            GeometryReader { geo in
                let rows = contextRows(request)
                let width = min(300, geo.size.width - 24)
                let height = min(BrowserListPanel.idealHeight(rows: rows.count, hasHints: controllerConnected),
                                 geo.size.height - 24)
                let x = min(max(request.point.x + 16 + width / 2, width / 2 + 12), geo.size.width - width / 2 - 12)
                let y = min(max(request.point.y + height / 2 - 20, height / 2 + 12), geo.size.height - height / 2 - 12)
                ZStack {
                    Color.black.opacity(0.001)
                        .onTapGesture { closeOverlay() }
                    BrowserListPanel(
                        title: request.linkText.flatMap { $0.isEmpty ? nil : $0 } ?? request.link?.host ?? "Page",
                        rows: rows, focus: focus, hints: [("A", "Choose"), ("B", "Close")],
                        controllerConnected: controllerConnected,
                        onTap: { index in
                            focus = index
                            activate(rows, at: index)
                        },
                        onSecondary: { _ in },
                        onClose: { closeOverlay() }
                    )
                    .frame(width: width, height: height)
                    .position(x: x, y: y)
                }
            }
            .transition(.opacity)
        }
    }

    // MARK: Menus

    private func menuTitle(_ page: BrowserMenuPage) -> String {
        switch page {
        case .main: return browser.currentTab?.displayTitle ?? "Browser"
        case .tabs: return "Tabs"
        case .bookmarks: return "Bookmarks"
        }
    }

    private func menuHints(_ page: BrowserMenuPage) -> [(glyph: String, text: String)] {
        switch page {
        case .main: return [("A", "Choose"), ("B", "Close")]
        case .tabs: return [("A", "Switch"), ("X", "Close tab"), ("B", "Back")]
        case .bookmarks: return [("A", "Open"), ("X", "Remove"), ("B", "Back")]
        }
    }

    private func menuRows(_ page: BrowserMenuPage) -> [BrowserMenuRow] {
        let tab = browser.currentTab
        let url = tab?.url
        switch page {
        case .main:
            let bookmarked = browser.isBookmarked(url)
            let desktop = tab?.desktop ?? false
            return [
                BrowserMenuRow("new", "New tab", symbol: "plus.square.on.square") {
                    browser.overlay = nil
                    browser.newTab(url: browser.homeURL)
                },
                BrowserMenuRow("tabs", "Tabs", symbol: "square.on.square", detail: "\(browser.tabs.count)") {
                    openTabs()
                },
                BrowserMenuRow("bookmarks", "Bookmarks", symbol: "book", detail: "\(browser.bookmarks.count)") {
                    browser.overlay = .menu(.bookmarks)
                },
                BrowserMenuRow("bookmark", bookmarked ? "Remove bookmark" : "Bookmark this page",
                               symbol: bookmarked ? "star.slash" : "star", enabled: url != nil) {
                    toggleBookmark()
                },
                BrowserMenuRow("home", "Home page", symbol: "house") {
                    browser.overlay = nil
                    browser.goHome()
                },
                BrowserMenuRow("reload", "Reload", symbol: "arrow.clockwise") {
                    browser.overlay = nil
                    browser.reload()
                },
                BrowserMenuRow("desktop", desktop ? "Request mobile site" : "Request desktop site",
                               symbol: desktop ? "iphone" : "desktopcomputer") {
                    browser.overlay = nil
                    browser.toggleDesktop()
                },
                BrowserMenuRow("fullScreen", "Full screen", symbol: "arrow.up.left.and.arrow.down.right",
                               detail: controllerConnected ? "Y or X to exit" : nil) {
                    browser.overlay = nil
                    setFullScreen(true)
                },
                BrowserMenuRow("controls", hintsPinned ? "Hide controls" : "Show controls",
                               symbol: hintsPinned ? "eye.slash" : "gamecontroller", enabled: controllerConnected) {
                    browser.overlay = nil
                    hintsPinned.toggle()
                    hintsShowing = false
                },
                BrowserMenuRow("makeHome", "Make this my home page", symbol: "house.circle", enabled: url != nil) {
                    browser.overlay = nil
                    browser.makeCurrentPageHome()
                    nav.showToast("This page is now your home page.")
                },
                BrowserMenuRow("safari", "Open in Safari", symbol: "safari", enabled: url != nil) {
                    browser.overlay = nil
                    if let url { UIApplication.shared.open(url) }
                },
                BrowserMenuRow("close", "Close tab", symbol: "xmark.square") {
                    browser.overlay = nil
                    if let tab { browser.close(tab) }
                }
            ]
        case .tabs:
            var rows = [BrowserMenuRow("new", "New tab", symbol: "plus") {
                browser.overlay = nil
                browser.newTab(url: browser.homeURL)
            }]
            for (index, item) in browser.tabs.enumerated() {
                rows.append(BrowserMenuRow(item.id.uuidString, item.displayTitle, symbol: "globe",
                                           detail: item.address?.host, checked: index == browser.currentIndex,
                                           secondary: { closeTab(item) }) {
                    browser.overlay = nil
                    browser.select(item)
                })
            }
            return rows
        case .bookmarks:
            if browser.bookmarks.isEmpty {
                return [BrowserMenuRow("none", "No bookmarks yet", symbol: "star", enabled: false) {}]
            }
            return browser.bookmarks.map { bookmark in
                BrowserMenuRow(bookmark.id.uuidString, bookmark.title, symbol: "star.fill",
                               detail: URL(string: bookmark.url)?.host,
                               secondary: { removeBookmark(bookmark) }) {
                    browser.overlay = nil
                    if let url = URL(string: bookmark.url) { browser.open(url) }
                }
            }
        }
    }

    private func selectRows(_ request: BrowserSelectRequest) -> [BrowserMenuRow] {
        request.options.enumerated().map { index, option in
            BrowserMenuRow("option-\(index)", option.isEmpty ? " " : option, symbol: "circle",
                           checked: index == request.selected,
                           enabled: !(request.disabled.indices.contains(index) && request.disabled[index])) {
                browser.chooseOption(index)
            }
        }
    }

    private func contextRows(_ request: BrowserContextRequest) -> [BrowserMenuRow] {
        var rows: [BrowserMenuRow] = []
        if let link = request.link {
            rows.append(BrowserMenuRow("open", "Open link", symbol: "arrow.up.right.square") {
                browser.overlay = nil
                browser.open(link)
            })
            rows.append(BrowserMenuRow("newTab", "Open in new tab", symbol: "plus.square.on.square") {
                browser.overlay = nil
                browser.newTab(url: link, opener: browser.currentTab)
            })
            rows.append(BrowserMenuRow("copy", "Copy link", symbol: "doc.on.doc") {
                browser.overlay = nil
                UIPasteboard.general.url = link
                nav.showToast("Link copied")
            })
        }
        if let image = request.image {
            rows.append(BrowserMenuRow("image", "Open image in new tab", symbol: "photo") {
                browser.overlay = nil
                browser.newTab(url: image, opener: browser.currentTab)
            })
            rows.append(BrowserMenuRow("copyImage", "Copy image address", symbol: "doc.on.doc") {
                browser.overlay = nil
                UIPasteboard.general.url = image
                nav.showToast("Image address copied")
            })
        }
        let tab = browser.currentTab
        rows.append(BrowserMenuRow("back", "Back", symbol: "chevron.left", enabled: tab?.canGoBack ?? false) {
            browser.overlay = nil
            browser.goBack()
        })
        rows.append(BrowserMenuRow("forward", "Forward", symbol: "chevron.right", enabled: tab?.canGoForward ?? false) {
            browser.overlay = nil
            browser.goForward()
        })
        rows.append(BrowserMenuRow("reload", "Reload", symbol: "arrow.clockwise") {
            browser.overlay = nil
            browser.reload()
        })
        return rows
    }

    // MARK: Input

    private func handle(_ button: PadButton) {
        guard let overlay = browser.overlay else {
            handlePage(button)
            return
        }
        switch overlay {
        case .address:
            handleAddress(button)
        case .text:
            handleText(button)
        case .select(let request):
            handleList(button, rows: selectRows(request), back: { closeOverlay() })
        case .menu(let page):
            handleList(button, rows: menuRows(page), back: {
                switch page {
                case .main:
                    closeOverlay()
                case .tabs:
                    Haptics.back()
                    pendingFocus = 1
                    browser.overlay = .menu(.main)
                case .bookmarks:
                    Haptics.back()
                    pendingFocus = 2
                    browser.overlay = .menu(.main)
                }
            })
        case .context(let request):
            handleList(button, rows: contextRows(request), back: { closeOverlay() })
        }
    }

    private func handlePage(_ button: PadButton) {
        // Full screen lasts until Y (address bar) or X (menu).
        if fullScreen && (button == .x || button == .y) {
            setFullScreen(false)
        }
        switch button {
        case .a, .l2:
            Haptics.select()
            browser.leftClick()
        case .r2:
            Haptics.select()
            browser.rightClick()
        case .l1:
            if browser.goBack() { Haptics.back() } else { Haptics.bump() }
        case .r1:
            if browser.goForward() { Haptics.tick() } else { Haptics.bump() }
        case .b:
            goBackOrLeave()
        case .y:
            browser.overlay = .address
        case .x:
            browser.overlay = .menu(.main)
        case .up:
            browser.scrollPage(-1)
        case .down:
            browser.scrollPage(1)
        case .left, .right:
            if browser.switchTab(by: button == .left ? -1 : 1) { Haptics.tick() } else { Haptics.bump() }
        case .r3:
            browser.reload()
            Haptics.tick()
        case .l3:
            browser.goHome()
            Haptics.select()
        default:
            break
        }
    }

    /// B (a short press, acting on release): back a page; with no history, a tab a link opened
    /// closes back to its opener, and otherwise you leave the Browser for the tab you came from.
    private func goBackOrLeave() {
        if browser.goBack() || browser.closeIfOpenedByAnotherTab() {
            Haptics.back()
            return
        }
        Haptics.back()
        let target: AppSection = nav.previousSection == .browser ? .home : nav.previousSection
        withAnimation(.easeInOut(duration: 0.25)) { nav.section = target }
    }

    /// Holding B: straight to Home, whatever the page history.
    private func leaveToHome() {
        Haptics.tab()
        withAnimation(.easeInOut(duration: 0.25)) { nav.section = .home }
    }

    private func setFullScreen(_ on: Bool) {
        guard on != fullScreen else { return }
        if on { Haptics.select() } else { Haptics.back() }
        fullScreen = on
    }

    /// Shows the hint bar for a few seconds (when the Browser opens or a controller connects).
    private func flashHints() {
        guard controllerConnected else { return }
        hintsTask?.cancel()
        hintsShowing = true
        hintsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled else { return }
            hintsShowing = false
        }
    }

    private func handleAddress(_ button: PadButton) {
        if let chip = chipFocus {
            let count = browser.bookmarks.count
            switch button {
            case .left, .right:
                let next = min(max(chip + (button == .left ? -1 : 1), 0), max(count - 1, 0))
                if next != chip { chipFocus = next; Haptics.tick() } else { Haptics.bump() }
            case .down:
                chipFocus = nil
                Haptics.tick()
            case .a:
                openBookmark(at: chip)
            case .y:
                submitAddress()
            case .b, .l2:
                closeOverlay()
            default:
                break
            }
            return
        }
        if button == .up, addressKeyboard.row == 0, !browser.bookmarks.isEmpty {
            chipFocus = 0
            Haptics.tick()
            return
        }
        if button == .l2 {
            closeOverlay()
            return
        }
        switch addressKeyboard.handle(button) {
        case .submit: submitAddress()
        case .close: closeOverlay()
        case .handled, .ignored: break
        }
    }

    private func handleText(_ button: PadButton) {
        switch button {
        case .l2:
            closeOverlay()
        case .r2:
            submitText(pressEnter: false)
        default:
            switch textKeyboard.handle(button) {
            case .submit: submitText(pressEnter: true)
            case .close: closeOverlay()
            case .handled, .ignored: break
            }
        }
    }

    private func handleList(_ button: PadButton, rows: [BrowserMenuRow], back: () -> Void) {
        guard !rows.isEmpty else {
            if button == .b || button == .menu { back() }
            return
        }
        let current = min(max(focus, 0), rows.count - 1)
        switch button {
        case .up, .down:
            let next = min(max(current + (button == .up ? -1 : 1), 0), rows.count - 1)
            if next != current { focus = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            activate(rows, at: current)
        case .x:
            if let secondary = rows[current].secondary {
                secondary()
            } else {
                Haptics.bump()
            }
        case .b, .menu:
            back()
        default:
            break
        }
    }

    private func activate(_ rows: [BrowserMenuRow], at index: Int) {
        guard rows.indices.contains(index) else { return }
        let row = rows[index]
        guard row.enabled else {
            Haptics.bump()
            return
        }
        Haptics.select()
        row.action()
    }

    // MARK: Actions

    /// Gets the keyboard or list ready whenever something opens over the page.
    private func prepare(for overlay: BrowserOverlay?) {
        chipFocus = nil
        guard let overlay else {
            systemEditing = false
            pendingFocus = nil
            return
        }
        switch overlay {
        case .address:
            addressKeyboard.clear()
            systemEditing = !controllerConnected
        case .text(let request):
            textKeyboard.text = request.value
            textKeyboard.moveCursorToEnd()
            systemEditing = !controllerConnected
        case .select(let request):
            focus = max(request.selected, 0)
        case .menu, .context:
            focus = pendingFocus ?? 0
        }
        pendingFocus = nil
    }

    private func closeOverlay() {
        Haptics.back()
        systemEditing = false
        browser.overlay = nil
    }

    private func openTabs() {
        pendingFocus = browser.currentIndex + 1
        browser.overlay = .menu(.tabs)
    }

    private func closeTab(_ tab: BrowserTab) {
        Haptics.back()
        browser.close(tab)
        // Stay on the same row, or the last one if the closed tab was at the end.
        focus = min(focus, browser.tabs.count)
    }

    private func removeBookmark(_ bookmark: BrowserBookmark) {
        Haptics.back()
        browser.removeBookmark(bookmark)
        focus = min(focus, max(browser.bookmarks.count - 1, 0))
    }

    private func toggleBookmark() {
        guard browser.currentTab?.url != nil else { return }
        let added = browser.toggleBookmark()
        Haptics.select()
        nav.showToast(added ? "Bookmarked" : "Bookmark removed")
    }

    private func openBookmark(at index: Int) {
        guard browser.bookmarks.indices.contains(index),
              let url = URL(string: browser.bookmarks[index].url) else { return }
        Haptics.select()
        systemEditing = false
        browser.overlay = nil
        browser.open(url)
    }

    private func submitAddress() {
        let text = addressKeyboard.text
        systemEditing = false
        browser.overlay = nil
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        Haptics.select()
        browser.open(text)
    }

    private func submitText(pressEnter: Bool) {
        Haptics.select()
        systemEditing = false
        browser.submitText(textKeyboard.text, pressEnter: pressEnter)
    }

    private static func keyboardType(for inputType: String) -> UIKeyboardType {
        switch inputType {
        case "email": return .emailAddress
        case "url": return .URL
        case "tel": return .phonePad
        case "number": return .decimalPad
        case "search": return .webSearch
        default: return .default
        }
    }
}

private extension BrowserOverlay {
    var isContextMenu: Bool {
        if case .context = self { return true }
        return false
    }

    /// Lists sit in the middle; keyboards sit at the top, clear of the iOS keyboard.
    var isList: Bool {
        switch self {
        case .select, .menu, .context: return true
        case .address, .text: return false
        }
    }
}

// MARK: - Toolbar

private struct BrowserToolbar: View {
    @ObservedObject var tab: BrowserTab
    let tabCount: Int
    let bookmarked: Bool
    let controllerConnected: Bool
    let controllerName: String?
    let compact: Bool
    let onBack: () -> Void
    let onForward: () -> Void
    let onReload: () -> Void
    let onAddress: () -> Void
    let onBookmark: () -> Void
    let onTabs: () -> Void
    let onMenu: () -> Void
    let onGuide: () -> Void

    private var addressText: String {
        guard let url = tab.address else { return "Search or type a web address" }
        var host = url.host ?? url.absoluteString
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    var body: some View {
        HStack(spacing: 10) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    circle("chevron.left", enabled: tab.canGoBack, action: onBack)
                    // Narrow screens keep forward and the star in the X menu (and R1).
                    if !compact {
                        circle("chevron.right", enabled: tab.canGoForward, action: onForward)
                    }
                    circle(tab.isLoading ? "xmark" : "arrow.clockwise", action: onReload)
                }
            }

            Button(action: onAddress) {
                HStack(spacing: 8) {
                    Image(systemName: tab.url?.scheme == "https" ? "lock.fill" : "globe")
                        .font(.themed(size: 13, weight: .semibold))
                        .opacity(0.7)
                    Text(addressText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if controllerConnected { ButtonGlyph("Y") }
                }
                .font(.themed(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .glassEffect(Theme.glass.interactive(), in: .capsule)
                .overlay(alignment: .bottom) {
                    if tab.isLoading {
                        GeometryReader { g in
                            Capsule()
                                .fill(Theme.text.opacity(0.65))
                                .frame(width: max(g.size.width * tab.progress, 8), height: 2.5)
                        }
                        .frame(height: 2.5)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 2)
                        .transition(.opacity)
                    }
                }
            }
            .buttonStyle(.plain)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if !compact {
                        circle(bookmarked ? "star.fill" : "star", action: onBookmark)
                    }
                    Button(action: onTabs) {
                        Text("\(tabCount)")
                            .font(.themed(size: 13, weight: .heavy, design: .rounded))
                            .frame(minWidth: 18, minHeight: 18)
                            .padding(1)
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.radius(5), style: .continuous)
                                    .strokeBorder(Theme.text, lineWidth: 1.8)
                            }
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button(action: onMenu) {
                        HStack(spacing: 6) {
                            Image(systemName: "ellipsis")
                                .font(.themed(size: 15, weight: .bold))
                            if controllerConnected { ButtonGlyph("X") }
                        }
                        .frame(height: 22)
                    }
                    .buttonStyle(.glass)
                    // The header (and its Guide button) is hidden in the Browser.
                    circle("line.3.horizontal", action: onGuide)
                }
            }

            // The header's clock and battery, which hide with it in the Browser.
            TimelineView(.everyMinute) { context in
                HStack(spacing: 8) {
                    if !compact {
                        Image(systemName: controllerName == nil ? "gamecontroller" : "gamecontroller.fill")
                            .foregroundStyle(Theme.text.opacity(controllerName == nil ? 0.4 : 0.85))
                        BatteryLabel(tick: context.date)
                    }
                    Text(context.date, style: .time)
                        .monospacedDigit()
                }
            }
            .font(.themed(size: 13, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .glassEffect(Theme.glass, in: .capsule)
        }
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.2), value: tab.isLoading)
    }

    private func circle(_ symbol: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.themed(size: 15, weight: .bold))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.45)
    }
}

// MARK: - Hints

private struct BrowserHints: View {
    var body: some View {
        HStack(spacing: 14) {
            Hint(glyph: "L2", text: "Click")
            Hint(glyph: "R2", text: "Right-click")
            Hint(glyph: "RS", text: "Scroll")
            Hint(glyph: "L1 R1", text: "Back / Forward")
            Hint(glyph: "Y", text: "Address")
            Hint(glyph: "X", text: "Menu")
            Hint(glyph: "Hold B", text: "Home")
            Hint(glyph: "≡", text: "Guide")
        }
        .font(.themed(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.8))
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .glassEffect(Theme.glass, in: .capsule)
        .padding(.horizontal, 16)
    }
}
