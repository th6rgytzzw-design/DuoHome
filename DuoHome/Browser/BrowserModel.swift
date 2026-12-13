import Combine
import QuartzCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import WebKit

// MARK: - Settings and bookmarks

struct BrowserBookmark: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var url: String
}

enum SearchEngine: String, CaseIterable, Identifiable {
    case google, duckDuckGo, bing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .google: return "Google"
        case .duckDuckGo: return "DuckDuckGo"
        case .bing: return "Bing"
        }
    }

    func url(for query: String) -> URL? {
        let base: String
        switch self {
        case .google: base = "https://www.google.com/search"
        case .duckDuckGo: base = "https://duckduckgo.com/"
        case .bing: base = "https://www.bing.com/search"
        }
        var comps = URLComponents(string: base)
        comps?.queryItems = [URLQueryItem(name: "q", value: query)]
        return comps?.url
    }
}

// MARK: - What the Browser is showing on top of the page

/// A text box on the page that was clicked with the controller.
struct BrowserTextRequest: Equatable {
    var value: String
    var label: String
    var secure: Bool
    var multiline: Bool
    var inputType: String
}

/// A drop-down (`<select>`) on the page.
struct BrowserSelectRequest: Equatable {
    var label: String
    var options: [String]
    var disabled: [Bool]
    var selected: Int
}

/// DuoHome's own right-click menu.
struct BrowserContextRequest: Equatable {
    var link: URL?
    var linkText: String?
    var image: URL?
    /// Where the cursor was, in the page view's coordinates.
    var point: CGPoint
}

enum BrowserMenuPage: Equatable {
    case main, tabs, bookmarks
}

enum BrowserOverlay: Equatable {
    case address
    case text(BrowserTextRequest)
    case select(BrowserSelectRequest)
    case menu(BrowserMenuPage)
    case context(BrowserContextRequest)
}

// MARK: - Tab

/// One open page. Its web view stays alive while the tab is open, so switching tabs or leaving
/// the Browser and coming back never reloads it.
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    let id = UUID()
    let webView: WKWebView
    /// The tab that opened this one (a link that opens a new window). B closes back to it.
    weak var opener: BrowserTab?
    /// Restored tabs load the first time they're shown.
    var pendingURL: URL?

    @Published private(set) var title = ""
    @Published private(set) var url: URL?
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published var desktop: Bool

    private var observations: [NSKeyValueObservation] = []

    init(webView: WKWebView, desktop: Bool) {
        self.webView = webView
        self.desktop = desktop
        super.init()
        observations = [
            webView.observe(\.title, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.title ?? ""
                DispatchQueue.main.async { self?.title = value }
            },
            webView.observe(\.url, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.url
                DispatchQueue.main.async { self?.url = value }
            },
            webView.observe(\.isLoading, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.isLoading
                DispatchQueue.main.async { self?.isLoading = value }
            },
            webView.observe(\.estimatedProgress, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.estimatedProgress
                DispatchQueue.main.async { self?.progress = value }
            },
            webView.observe(\.canGoBack, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.canGoBack
                DispatchQueue.main.async { self?.canGoBack = value }
            },
            webView.observe(\.canGoForward, options: [.initial, .new]) { [weak self] view, _ in
                let value = view.canGoForward
                DispatchQueue.main.async { self?.canGoForward = value }
            }
        ]
    }

    /// The address to show and save: the loaded page, or the one waiting to load.
    var address: URL? { url ?? pendingURL }

    var displayTitle: String {
        if !title.isEmpty { return title }
        if let host = address?.host { return host }
        return "New tab"
    }
}

// MARK: - Model

/// The Browser tab: its tabs, the controller cursor, scrolling, clicks, bookmarks and settings.
///
/// The cursor and the page live in `canvas`, a UIKit view, so moving the cursor every frame
/// never redraws any SwiftUI. Clicks, hover and typing go through `BrowserScript`.
final class BrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published private(set) var tabs: [BrowserTab] = []
    @Published private(set) var currentIndex = 0
    @Published var overlay: BrowserOverlay?

    @Published var bookmarks: [BrowserBookmark] { didSet { saveBookmarks() } }
    @Published var homePage: String { didSet { UserDefaults.standard.set(homePage, forKey: Keys.home) } }
    @Published var searchEngine: SearchEngine { didSet { UserDefaults.standard.set(searchEngine.rawValue, forKey: Keys.search) } }
    @Published var desktopByDefault: Bool { didSet { UserDefaults.standard.set(desktopByDefault, forKey: Keys.desktop) } }

    /// Short messages for a toast (a page's alert, a failed load).
    let messages = PassthroughSubject<String, Never>()

    let canvas = BrowserCanvas()

    private enum Keys {
        static let home = "browser.home"
        static let search = "browser.search"
        static let desktop = "browser.desktop"
        static let bookmarks = "browser.bookmarks"
        static let tabs = "browser.tabs"
        static let tabIndex = "browser.tabIndex"
    }

    /// The Browser keeps its own cookies and sign-ins, apart from the Discord panel's.
    private static let storeID = UUID(uuidString: "4D7A1C2E-6B3F-4E8A-9C1D-2F5B7A9E0C31")!
    private let dataStore = WKWebsiteDataStore(forIdentifier: BrowserModel.storeID)

    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    private var started = false
    private var visible = false
    private var mediaTimer: Timer?

    // Cursor state
    private var hoverKind: BrowserHoverKind = .arrow
    private var hoverInner = false
    private var hoverInFlight = false
    private var hoverDirty = true
    private var lastHoverAt: CFTimeInterval = 0
    private var pendingScroll = CGVector.zero
    private var scrollInFlight = false

    override init() {
        let defaults = UserDefaults.standard
        homePage = defaults.string(forKey: Keys.home) ?? "https://www.google.com"
        searchEngine = SearchEngine(rawValue: defaults.string(forKey: Keys.search) ?? "") ?? .google
        desktopByDefault = defaults.bool(forKey: Keys.desktop)
        if let data = defaults.data(forKey: Keys.bookmarks),
           let saved = try? JSONDecoder().decode([BrowserBookmark].self, from: data) {
            bookmarks = saved
        } else {
            bookmarks = [
                BrowserBookmark(title: "Google", url: "https://www.google.com"),
                BrowserBookmark(title: "YouTube", url: "https://m.youtube.com"),
                BrowserBookmark(title: "Wikipedia", url: "https://en.wikipedia.org"),
                BrowserBookmark(title: "Reddit", url: "https://www.reddit.com")
            ]
        }
        super.init()
    }

    var currentTab: BrowserTab? {
        tabs.indices.contains(currentIndex) ? tabs[currentIndex] : nil
    }

    var homeURL: URL? { Self.url(from: homePage, engine: searchEngine) }

    // MARK: Showing and hiding

    /// Creates the tabs the first time the Browser opens (restoring the last session's).
    func start() {
        guard !started else { return }
        started = true
        let defaults = UserDefaults.standard
        let saved = (defaults.stringArray(forKey: Keys.tabs) ?? []).compactMap { URL(string: $0) }
        if saved.isEmpty {
            newTab(url: homeURL)
        } else {
            for url in saved {
                let tab = makeTab(desktop: desktopByDefault)
                tab.pendingURL = desktopByDefault ? Self.desktopAddress(for: url) : url
                tabs.append(tab)
            }
            let index = min(max(defaults.integer(forKey: Keys.tabIndex), 0), tabs.count - 1)
            select(tabs[index])
        }
    }

    func didShow() {
        visible = true
        if let tab = currentTab { canvas.show(tab.webView) }
        hoverDirty = true
        mediaTimer?.invalidate()
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.checkMedia() }
        RunLoop.main.add(timer, forMode: .common)
        mediaTimer = timer
    }

    /// Leaving the Browser pauses anything playing, like switching away from a browser window.
    func didHide() {
        visible = false
        overlay = nil
        mediaTimer?.invalidate()
        mediaTimer = nil
        for tab in tabs { tab.webView.pauseAllMediaPlayback(completionHandler: nil) }
        BackgroundMusic.shared.setHush(.web, false)
    }

    private func checkMedia() {
        guard visible, !tabs.isEmpty else { return }
        let webViews = tabs.map(\.webView)
        Task { @MainActor [weak self] in
            var playing = false
            for webView in webViews {
                if await webView.requestMediaPlaybackState() == .playing {
                    playing = true
                    break
                }
            }
            guard let self, self.visible else { return }
            BackgroundMusic.shared.setHush(.web, playing)
        }
    }

    // MARK: Tabs

    private func makeConfiguration(desktop: Bool) -> WKWebViewConfiguration {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.isElementFullscreenEnabled = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        // Each navigation sets this again for the tab's current mode (see decidePolicyFor).
        config.defaultWebpagePreferences.preferredContentMode = desktop ? .desktop : .mobile
        let scripts = config.userContentController
        scripts.addUserScript(BrowserScript.userScript)
        // Both only act in desktop mode; they check the tab's user agent.
        scripts.addUserScript(BrowserScript.desktopViewportScript)
        scripts.addUserScript(BrowserScript.desktopPlatformScript)
        return config
    }

    /// `configuration` is WebKit's own for a page that opens a new window; it already carries
    /// the opener's scripts.
    private func makeTab(configuration: WKWebViewConfiguration? = nil, desktop: Bool) -> BrowserTab {
        let webView = WKWebView(frame: .zero, configuration: configuration ?? makeConfiguration(desktop: desktop))
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        // The page fills the view exactly, so cursor points map straight onto it.
        #if os(iOS)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #endif
        webView.customUserAgent = desktop ? Self.desktopUserAgent : nil
        return BrowserTab(webView: webView, desktop: desktop)
    }

    /// New tabs follow Settings › "Open sites as desktop"; a tab opened from another tab
    /// (a link that opens a new window, "Open in new tab") keeps that tab's mode.
    @discardableResult
    func newTab(url: URL?, opener: BrowserTab? = nil) -> BrowserTab {
        let desktop = opener?.desktop ?? desktopByDefault
        let tab = makeTab(desktop: desktop)
        insert(tab, after: opener)
        if let url { tab.webView.load(URLRequest(url: desktop ? Self.desktopAddress(for: url) : url)) }
        select(tab)
        return tab
    }

    private func insert(_ tab: BrowserTab, after opener: BrowserTab?) {
        tab.opener = opener
        if let opener, let index = tabs.firstIndex(where: { $0 === opener }) {
            tabs.insert(tab, at: index + 1)
        } else {
            tabs.append(tab)
        }
    }

    func select(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        currentIndex = index
        if let pending = tab.pendingURL, tab.webView.url == nil {
            tab.pendingURL = nil
            tab.webView.load(URLRequest(url: pending))
        }
        canvas.show(tab.webView)
        hoverDirty = true
        saveTabs()
    }

    func switchTab(by delta: Int) -> Bool {
        guard tabs.count > 1 else { return false }
        let next = (currentIndex + delta + tabs.count) % tabs.count
        select(tabs[next])
        return true
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        let current = currentTab
        tab.webView.stopLoading()
        tab.webView.pauseAllMediaPlayback(completionHandler: nil)
        tabs.remove(at: index)
        if tabs.isEmpty {
            newTab(url: homeURL)
            return
        }
        if current === tab {
            let opener = tab.opener.flatMap { o in tabs.contains { $0 === o } ? o : nil }
            select(opener ?? tabs[min(index, tabs.count - 1)])
        } else if let current, let newIndex = tabs.firstIndex(where: { $0 === current }) {
            currentIndex = newIndex
            saveTabs()
        }
    }

    private func saveTabs() {
        let urls = tabs.compactMap { $0.address?.absoluteString }
        UserDefaults.standard.set(urls, forKey: Keys.tabs)
        UserDefaults.standard.set(currentIndex, forKey: Keys.tabIndex)
    }

    private func tab(for webView: WKWebView) -> BrowserTab? {
        tabs.first { $0.webView === webView }
    }

    // MARK: Navigation

    /// A web address, or a search when it doesn't look like one.
    static func url(from text: String, engine: SearchEngine) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains(" ") {
            if let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
               ["http", "https"].contains(scheme), url.host != nil {
                return url
            }
            if trimmed.lowercased().hasPrefix("about:"), let url = URL(string: trimmed) { return url }
            let looksLikeHost = trimmed.contains(".") && !trimmed.hasPrefix(".") && !trimmed.hasSuffix(".")
            if looksLikeHost || trimmed.lowercased().hasPrefix("localhost") {
                let scheme = trimmed.lowercased().hasPrefix("localhost") ? "http://" : "https://"
                if let url = URL(string: scheme + trimmed), url.host != nil { return url }
            }
        }
        return engine.url(for: trimmed)
    }

    func open(_ text: String) {
        guard let url = Self.url(from: text, engine: searchEngine) else { return }
        open(url)
    }

    func open(_ url: URL) {
        guard let tab = currentTab else {
            newTab(url: url)
            return
        }
        tab.pendingURL = nil
        tab.webView.load(URLRequest(url: tab.desktop ? Self.desktopAddress(for: url) : url))
    }

    func goHome() {
        if let url = homeURL { open(url) }
    }

    @discardableResult
    func goBack() -> Bool {
        guard let webView = currentTab?.webView, webView.canGoBack else { return false }
        webView.goBack()
        return true
    }

    @discardableResult
    func goForward() -> Bool {
        guard let webView = currentTab?.webView, webView.canGoForward else { return false }
        webView.goForward()
        return true
    }

    func reload() {
        guard let tab = currentTab else { return }
        if tab.isLoading {
            tab.webView.stopLoading()
        } else if tab.webView.url == nil, let pending = tab.pendingURL ?? homeURL {
            tab.webView.load(URLRequest(url: pending))
        } else {
            tab.webView.reload()
        }
    }

    /// B with no history: a tab that a link opened closes and returns to the tab that opened it.
    func closeIfOpenedByAnotherTab() -> Bool {
        guard let tab = currentTab, let opener = tab.opener, tabs.contains(where: { $0 === opener }) else { return false }
        close(tab)
        return true
    }

    /// Switches the current tab between mobile and desktop sites and loads the page again.
    ///
    /// A fresh load (rather than `reloadFromOrigin`) makes the server see the new user agent,
    /// and the viewport script then gives the page a desktop-width layout. Mobile-only hosts
    /// (`m.youtube.com`, `en.m.wikipedia.org`) switch to their desktop addresses.
    func toggleDesktop() {
        guard let tab = currentTab else { return }
        tab.desktop.toggle()
        tab.webView.customUserAgent = tab.desktop ? Self.desktopUserAgent : nil
        guard let current = tab.webView.url ?? tab.pendingURL else { return }
        tab.pendingURL = nil
        tab.webView.stopLoading()
        var request = URLRequest(url: tab.desktop ? Self.desktopAddress(for: current) : current)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        tab.webView.load(request)
    }

    /// The desktop address for a mobile-only host: `m.` and `mobile.` become `www.`, and a
    /// `.m.` inside the host is dropped (`en.m.wikipedia.org` → `en.wikipedia.org`).
    static func desktopAddress(for url: URL) -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = comps.host?.lowercased() else { return url }
        var desktopHost = host
        if host.hasPrefix("m.") {
            desktopHost = "www." + host.dropFirst(2)
        } else if host.hasPrefix("mobile.") {
            desktopHost = "www." + host.dropFirst(7)
        } else if let range = host.range(of: ".m.") {
            desktopHost.replaceSubrange(range, with: ".")
        }
        guard desktopHost != host else { return url }
        comps.host = desktopHost
        return comps.url ?? url
    }

    func makeCurrentPageHome() {
        guard let url = currentTab?.url else { return }
        homePage = url.absoluteString
    }

    func clearBrowsingData() {
        dataStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
        URLCache.shared.removeAllCachedResponses()
        guard started else {
            UserDefaults.standard.removeObject(forKey: Keys.tabs)
            return
        }
        // Fresh tabs also forget each page's back and forward history.
        let old = tabs
        tabs = []
        for tab in old { tab.webView.stopLoading() }
        newTab(url: homeURL)
    }

    // MARK: Bookmarks

    func isBookmarked(_ url: URL?) -> Bool {
        guard let url else { return false }
        return bookmarks.contains { Self.sameAddress($0.url, url.absoluteString) }
    }

    /// Adds or removes the current page. Returns true if it's now bookmarked.
    @discardableResult
    func toggleBookmark() -> Bool {
        guard let tab = currentTab, let url = tab.url else { return false }
        if isBookmarked(url) {
            bookmarks.removeAll { Self.sameAddress($0.url, url.absoluteString) }
            return false
        }
        let title = tab.title.isEmpty ? (url.host ?? url.absoluteString) : tab.title
        bookmarks.append(BrowserBookmark(title: title, url: url.absoluteString))
        return true
    }

    func removeBookmark(_ bookmark: BrowserBookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
    }

    private static func sameAddress(_ a: String, _ b: String) -> Bool {
        func trim(_ s: String) -> String { s.hasSuffix("/") ? String(s.dropLast()) : s }
        return trim(a) == trim(b)
    }

    private func saveBookmarks() {
        if let data = try? JSONEncoder().encode(bookmarks) {
            UserDefaults.standard.set(data, forKey: Keys.bookmarks)
        }
    }

    // MARK: Cursor and scrolling

    /// Called every frame with both sticks while the cursor has the controller.
    func handle(_ frame: AnalogFrame) {
        guard visible, overlay == nil, let webView = currentTab?.webView else { return }
        let left = Self.shaped(frame.left, deadzone: 0.14, exponent: 1.9)
        let right = Self.shaped(frame.right, deadzone: 0.14, exponent: 1.6)
        let size = canvas.bounds.size
        guard size.width > 0, size.height > 0 else { return }

        if left != .zero {
            canvas.revealCursor()
            // A full push crosses most of the screen in a second; it slows over links so
            // they're easier to land on.
            let speed = max(size.width, size.height) * 0.85 * (hoverKind == .arrow ? 1 : 0.6)
            let delta = CGVector(dx: left.dx * speed * frame.dt, dy: left.dy * speed * frame.dt)
            let overflow = canvas.moveCursor(by: delta)
            // Pushing past the top or bottom edge scrolls the page.
            if overflow.dx != 0 || overflow.dy != 0 {
                scroll(by: CGVector(dx: overflow.dx * 1.5, dy: overflow.dy * 1.5), in: webView)
            }
            hoverDirty = true
        }

        if right != .zero {
            let speed = max(size.height, 300) * 2.4
            scroll(by: CGVector(dx: right.dx * speed * frame.dt, dy: right.dy * speed * frame.dt), in: webView)
            hoverDirty = true
        }

        flushScroll(in: webView)
        if hoverDirty { queryHover(in: webView) }
    }

    /// Dead zone, then a curve: small pushes move finely, full pushes move fast.
    static func shaped(_ v: CGVector, deadzone: CGFloat, exponent: CGFloat) -> CGVector {
        let raw = hypot(v.dx, v.dy)
        guard raw > deadzone else { return .zero }
        let t = (min(raw, 1) - deadzone) / (1 - deadzone)
        let magnitude = pow(t, exponent)
        return CGVector(dx: v.dx / raw * magnitude, dy: v.dy / raw * magnitude)
    }

    /// Scrolls the page natively when it can, or through the page's own scrolling box (pages
    /// like web apps whose content scrolls inside a box rather than the page itself).
    private func scroll(by delta: CGVector, in webView: WKWebView) {
        #if os(macOS)
        // The Mac's web view has no scroll view to drive, so the page script scrolls it.
        pendingScroll.dx += delta.dx
        pendingScroll.dy += delta.dy
        return
        #else
        if hoverInner {
            pendingScroll.dx += delta.dx
            pendingScroll.dy += delta.dy
            return
        }
        let scrollView = webView.scrollView
        let leftover = Self.scrollNatively(scrollView, by: delta)
        let tallEnough = scrollView.contentSize.height > scrollView.bounds.height + 1
        let wideEnough = scrollView.contentSize.width > scrollView.bounds.width + 1
        if !tallEnough { pendingScroll.dy += leftover.dy }
        if !wideEnough { pendingScroll.dx += leftover.dx }
        #endif
    }

    #if os(iOS)
    /// Moves the scroll view and returns whatever didn't fit before an edge.
    private static func scrollNatively(_ scrollView: UIScrollView, by delta: CGVector) -> CGVector {
        let inset = scrollView.adjustedContentInset
        let minX = -inset.left, minY = -inset.top
        let maxX = max(minX, scrollView.contentSize.width + inset.right - scrollView.bounds.width)
        let maxY = max(minY, scrollView.contentSize.height + inset.bottom - scrollView.bounds.height)
        let offset = scrollView.contentOffset
        let x = min(max(offset.x + delta.dx, minX), maxX)
        let y = min(max(offset.y + delta.dy, minY), maxY)
        if x != offset.x || y != offset.y {
            scrollView.setContentOffset(CGPoint(x: x, y: y), animated: false)
        }
        return CGVector(dx: delta.dx - (x - offset.x), dy: delta.dy - (y - offset.y))
    }
    #endif

    private func flushScroll(in webView: WKWebView) {
        guard !scrollInFlight, abs(pendingScroll.dx) + abs(pendingScroll.dy) >= 1 else { return }
        let delta = pendingScroll
        pendingScroll = .zero
        scrollInFlight = true
        callScript("return window.__duo ? __duo.scrollAt(x, y, w, h, dx, dy, false) : false",
                   arguments: cursorArguments(in: webView).merging(["dx": delta.dx, "dy": delta.dy]) { $1 },
                   in: webView) { [weak self] _ in
            self?.scrollInFlight = false
        }
    }

    /// D-pad ↑/↓: about a screen at a time.
    func scrollPage(_ direction: CGFloat) {
        guard let webView = currentTab?.webView else { return }
        let amount = webView.bounds.height * 0.85 * direction
        #if os(macOS)
        callScript("return window.__duo ? __duo.scrollAt(x, y, w, h, 0, dy, true) : false",
                   arguments: cursorArguments(in: webView).merging(["dy": amount]) { $1 },
                   in: webView, completion: nil)
        #else
        let scrollView = webView.scrollView
        if hoverInner || scrollView.contentSize.height <= scrollView.bounds.height + 1 {
            callScript("return window.__duo ? __duo.scrollAt(x, y, w, h, 0, dy, true) : false",
                       arguments: cursorArguments(in: webView).merging(["dy": amount]) { $1 },
                       in: webView, completion: nil)
        } else {
            let inset = scrollView.adjustedContentInset
            let maxY = max(-inset.top, scrollView.contentSize.height + inset.bottom - scrollView.bounds.height)
            let y = min(max(scrollView.contentOffset.y + amount, -inset.top), maxY)
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: true)
        }
        #endif
        hoverDirty = true
    }

    private func queryHover(in webView: WKWebView) {
        let now = CACurrentMediaTime()
        guard !hoverInFlight, now - lastHoverAt > 0.07 else { return }
        hoverInFlight = true
        hoverDirty = false
        lastHoverAt = now
        callScript("return window.__duo ? __duo.hover(x, y, w, h) : ''",
                   arguments: cursorArguments(in: webView), in: webView) { [weak self] result in
            guard let self else { return }
            self.hoverInFlight = false
            let text = (result as? String) ?? ""
            let parts = text.split(separator: ":").map(String.init)
            self.hoverKind = BrowserHoverKind(rawValue: parts.first ?? "") ?? .arrow
            self.hoverInner = parts.contains("inner")
            self.canvas.setStyle(self.hoverKind)
        }
    }

    private func cursorArguments(in webView: WKWebView) -> [String: Any] {
        let point = canvas.cursorPoint
        return ["x": point.x, "y": point.y, "w": webView.bounds.width, "h": webView.bounds.height]
    }

    private func callScript(_ body: String, arguments: [String: Any], in webView: WKWebView,
                            completion: ((Any?) -> Void)?) {
        webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: BrowserScript.world) { result in
            switch result {
            case .success(let value): completion?(value)
            case .failure: completion?(nil)
            }
        }
    }

    // MARK: Clicks and typing

    /// L2 (or A): a left click where the cursor is.
    func leftClick() {
        guard let tab = currentTab else { return }
        canvas.revealCursor()
        canvas.pulse()
        callScript("return window.__duo ? __duo.click(x, y, w, h) : ''",
                   arguments: cursorArguments(in: tab.webView), in: tab.webView) { [weak self] result in
            guard let self, let info = Self.decode(result) else { return }
            self.hoverDirty = true
            switch info["kind"] as? String {
            case "text":
                self.overlay = .text(BrowserTextRequest(
                    value: info["value"] as? String ?? "",
                    label: info["label"] as? String ?? "",
                    secure: info["secure"] as? Bool ?? false,
                    multiline: info["multiline"] as? Bool ?? false,
                    inputType: info["inputType"] as? String ?? "text"
                ))
            case "select":
                let options = info["options"] as? [[String: Any]] ?? []
                guard !options.isEmpty else { return }
                self.overlay = .select(BrowserSelectRequest(
                    label: info["label"] as? String ?? "",
                    options: options.map { $0["text"] as? String ?? "" },
                    disabled: options.map { $0["disabled"] as? Bool ?? false },
                    selected: info["selected"] as? Int ?? 0
                ))
            case "newTab":
                if let text = info["url"] as? String, let url = URL(string: text) {
                    self.newTab(url: url, opener: tab)
                }
            default:
                break
            }
        }
    }

    /// R2: a right click. The page gets a `contextmenu` event; if it doesn't show its own menu,
    /// DuoHome shows one (open in new tab, copy link…).
    func rightClick() {
        guard let tab = currentTab else { return }
        canvas.revealCursor()
        canvas.pulse()
        let point = canvas.cursorPoint
        callScript("return window.__duo ? __duo.context(x, y, w, h) : ''",
                   arguments: cursorArguments(in: tab.webView), in: tab.webView) { [weak self] result in
            guard let self else { return }
            let info = Self.decode(result) ?? [:]
            if info["handled"] as? Bool == true { return }
            self.overlay = .context(BrowserContextRequest(
                link: (info["link"] as? String).flatMap { URL(string: $0) },
                linkText: info["linkText"] as? String,
                image: (info["image"] as? String).flatMap { URL(string: $0) },
                point: point
            ))
        }
    }

    /// Puts text into the box that was clicked, optionally pressing Enter after it.
    func submitText(_ value: String, pressEnter: Bool) {
        overlay = nil
        guard let webView = currentTab?.webView else { return }
        callScript("return window.__duo ? __duo.setText(v, e) : false",
                   arguments: ["v": value, "e": pressEnter], in: webView, completion: nil)
    }

    func chooseOption(_ index: Int) {
        overlay = nil
        guard let webView = currentTab?.webView else { return }
        callScript("return window.__duo ? __duo.choose(i) : false", arguments: ["i": index], in: webView, completion: nil)
    }

    private static func decode(_ result: Any?) -> [String: Any]? {
        guard let text = result as? String, let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 preferences: WKWebpagePreferences,
                 decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
        // Links stay in DuoHome: App Store links open Apple's App Store sheet here, and links to
        // other apps (steam://, letterboxd://, mailto:…) don't open them.
        if let url = navigationAction.request.url, !InAppLinks.isPageScheme(url) {
            decisionHandler(.cancel, preferences)
            if let id = InAppLinks.appStoreID(url) {
                Task { @MainActor in StoreProductSheet.shared.present(trackID: id) }
            } else {
                let scheme = url.scheme?.lowercased() ?? "another app"
                messages.send("That link opens another app (\(scheme)), so it stays here.")
            }
            return
        }
        if let tab = self.tab(for: webView) {
            preferences.preferredContentMode = tab.desktop ? .desktop : .mobile
        }
        // Pages load here even when an app claims their address (Letterboxd, Steam…).
        decisionHandler(InAppLinks.allowWithoutAppLink, preferences)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hoverDirty = true
        saveTabs()
        // In case the page replaced its document before the script ran.
        webView.evaluateJavaScript(BrowserScript.source, in: nil, in: BrowserScript.world) { _ in }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        report(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        report(error, in: webView)
    }

    private func report(_ error: Error, in webView: WKWebView) {
        let nsError = error as NSError
        // Cancelled loads (a new address typed mid-load) and "frame load interrupted" aren't errors.
        if nsError.code == NSURLErrorCancelled || (nsError.domain == "WebKitErrorDomain" && nsError.code == 102) { return }
        guard webView === currentTab?.webView else { return }
        messages.send("Couldn't load the page: \(nsError.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    // MARK: WKUIDelegate

    /// A page asking for a new window (a tap on a link that opens one) gets a new tab.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let opener = self.tab(for: webView)
        let tab = makeTab(configuration: configuration, desktop: opener?.desktop ?? desktopByDefault)
        insert(tab, after: opener)
        select(tab)
        return tab.webView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let tab = self.tab(for: webView) { close(tab) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        if !message.isEmpty { messages.send(message) }
        completionHandler()
    }
}
