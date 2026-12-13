import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import WebKit

/// Discord's own web client, kept alive for the whole session so it stays signed in and
/// doesn't reload every time the panel opens. Discord only serves its full web client to
/// desktop browsers, so the web view identifies itself as desktop Safari.
final class DiscordWeb: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    static let home = URL(string: "https://discord.com/app")!
    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

    let webView: WKWebView
    @Published private(set) var isLoading = false
    private var hasLoaded = false

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()          // keeps the Discord login between launches
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        #endif
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        webView.customUserAgent = Self.desktopUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        #if os(iOS)
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        #endif
    }

    func loadIfNeeded() {
        guard !hasLoaded else { return }
        hasLoaded = true
        webView.load(URLRequest(url: Self.home))
    }

    func goHome() { webView.load(URLRequest(url: Self.home)) }
    func reload() { webView.reload() }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Links stay in DuoHome: App Store links open Apple's App Store sheet here; links to other
        // apps (discord://, mailto:…) don't open them.
        if let url = navigationAction.request.url, !InAppLinks.isPageScheme(url) {
            decisionHandler(.cancel)
            if let id = InAppLinks.appStoreID(url) {
                Task { @MainActor in StoreProductSheet.shared.present(trackID: id) }
            }
            return
        }
        decisionHandler(InAppLinks.allowWithoutAppLink)
    }

    // MARK: WKUIDelegate

    /// Links that want a new window (outside sites) open in DuoHome's Browser.
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if let host = url.host, host.hasSuffix("discord.com") {
                webView.load(URLRequest(url: url))
            } else if let id = InAppLinks.appStoreID(url) {
                Task { @MainActor in StoreProductSheet.shared.present(trackID: id) }
            } else if InAppLinks.isPageScheme(url) {
                InAppLinks.browserRequests.send(url)
            }
        }
        return nil
    }

    /// Lets Discord use the mic and camera for calls (iOS still asks once).
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host.hasSuffix("discord.com") ? .grant : .prompt)
    }
}

struct DiscordWebView: UIViewRepresentable {
    let web: DiscordWeb

    func makeUIView(context: Context) -> WKWebView { web.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Full-screen Discord panel. B (or Done) closes it; the session stays signed in.
struct DiscordPanel: View {
    @EnvironmentObject private var discord: DiscordWeb
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DiscordWebView(web: discord)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .top) {
                    if discord.isLoading {
                        ProgressView()
                            .padding(12)
                            .glassEffect(Theme.glass, in: .circle)
                            .padding(.top, 12)
                    }
                }
                .navigationTitle("Discord")
                .inlineNavigationTitle()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button { discord.goHome() } label: { Image(systemName: "house") }
                        Button { discord.reload() } label: { Image(systemName: "arrow.clockwise") }
                        Button {
                            if let url = URL(string: "discord://") { UIApplication.shared.open(url) }
                        } label: {
                            Image(systemName: "arrow.up.forward.app")
                        }
                    }
                }
        }
        .onAppear { discord.loadIfNeeded() }
    }
}
