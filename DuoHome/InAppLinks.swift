import Combine
import Foundation
import WebKit

/// Links stay inside DuoHome: web links open in DuoHome's Browser, and App Store links in
/// Apple's App Store sheet inside DuoHome, never in another app (Safari, Letterboxd, Steam…).
/// Things you launch on purpose still open their apps: tiles, CloudGear, the Discord app button,
/// and the Browser's "Open in Safari".
enum InAppLinks {
    /// Web links from places that can't reach the Browser themselves (the Discord panel). The root
    /// closes what's on top and opens them in a new Browser tab.
    static let browserRequests = PassthroughSubject<URL, Never>()

    /// Schemes a page uses for itself; anything else is a link to another app.
    static let pageSchemes: Set<String> = ["http", "https", "about", "blob", "data", "file", "javascript"]

    static func isPageScheme(_ url: URL) -> Bool {
        pageSchemes.contains(url.scheme?.lowercased() ?? "")
    }

    /// An App Store link's app ID: itms-apps://apps.apple.com/app/id123,
    /// https://apps.apple.com/us/app/balatro/id123, or ?id=123.
    static func appStoreID(_ url: URL) -> Int? {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        guard scheme.hasPrefix("itms") || host == "apps.apple.com" || host == "itunes.apple.com" else { return nil }
        if let range = url.path.range(of: "/id", options: .backwards) {
            let digits = url.path[range.upperBound...].prefix { $0.isNumber }
            if !digits.isEmpty, let id = Int(digits) { return id }
        }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        return query?.first { $0.name == "id" }?.value.flatMap { Int($0) }
    }

    /// Lets a page load without handing its address to an app that claims it. Without this,
    /// WebKit opens letterboxd.com in the Letterboxd app and store.steampowered.com in Steam
    /// when they're installed. It's WebKit's own `_WKNavigationActionPolicyAllowWithoutTryingAppLink`
    /// (Allow + 2), which isn't in the public headers.
    static let allowWithoutAppLink: WKNavigationActionPolicy =
        WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2) ?? .allow
}
