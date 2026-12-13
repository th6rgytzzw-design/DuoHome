import Foundation
import ObjectiveC
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// An app from the App Store, via Apple's public iTunes Search API. Its bundle ID is what lets
/// DuoHome open it instantly.
struct StoreApp: Identifiable, Hashable {
    let trackID: Int
    let name: String
    let bundleID: String
    let iconURL: URL?
    let genre: String?
    let seller: String?

    var id: Int { trackID }

    /// Which shelf it belongs on.
    var suggestedCategory: ItemCategory { AppCatalog.category(forGenre: genre) }
}

enum AppCatalog {
    private struct Response: Decodable {
        struct Result: Decodable {
            let trackId: Int?
            let trackName: String?
            let bundleId: String?
            let artworkUrl512: String?
            let artworkUrl100: String?
            let primaryGenreName: String?
            let sellerName: String?
        }
        let results: [Result]
    }

    #if os(macOS)
    private static let softwareEntity = "macSoftware"
    #else
    private static let softwareEntity = "software"
    #endif

    private static var country: String {
        (Locale.current.region?.identifier ?? "US").lowercased()
    }

    static func search(_ term: String) async -> [StoreApp] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            // Mac apps in the Mac app, iPhone apps on the iPhone.
            URLQueryItem(name: "entity", value: Self.softwareEntity),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: "30")
        ]
        return await fetch(components?.url)
    }

    /// The App Store listing for an installed app, if it came from the App Store.
    static func lookup(bundleID: String) async -> StoreApp? {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleID),
            URLQueryItem(name: "country", value: country)
        ]
        return await fetch(components?.url).first
    }

    static func icon(for app: StoreApp) async -> UIImage? {
        guard let url = app.iconURL,
              let result = try? await URLSession.shared.data(from: url) else { return nil }
        return UIImage(data: result.0)
    }

    static func category(forGenre genre: String?) -> ItemCategory {
        switch genre?.lowercased() ?? "" {
        case "games": return .game
        case "entertainment", "music", "photo & video": return .media
        default: return .app
        }
    }

    private static func fetch(_ url: URL?) async -> [StoreApp] {
        guard let url,
              let result = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(Response.self, from: result.0) else { return [] }
        return decoded.results.compactMap { r in
            guard let id = r.trackId, let name = r.trackName, let bundle = r.bundleId else { return nil }
            let icon = (r.artworkUrl512 ?? r.artworkUrl100).flatMap { URL(string: $0) }
            return StoreApp(trackID: id, name: name, bundleID: bundle, iconURL: icon,
                            genre: r.primaryGenreName, seller: r.sellerName)
        }
    }
}

// MARK: - Installed apps

/// An app installed on this iPhone, App Store or sideloaded.
struct InstalledApp: Identifiable, Hashable {
    let bundleID: String
    let name: String

    var id: String { bundleID }

    /// A first guess at the shelf. Apps that aren't on the App Store are usually your own builds:
    /// known media and emulator apps are recognized, and the rest (like nx2apple Switch games)
    /// go to Games.
    var suggestedCategory: ItemCategory {
        let text = (bundleID + " " + name).lowercased()
        let media = ["kodi", "infuse", "vlc", "plex", "jellyfin", "emby", "youtube", "netflix", "music", "spotify"]
        let emulators = ["rewindbox", "neostation", "retroarch", "delta", "ppsspp", "dolphin", "melonx", "provenance",
                         "manic", "folium", "pojav", "flycast", "play!", "armsx2", "gamma", "nx2apple.launcher"]
        if emulators.contains(where: { text.contains($0) }) { return .emulator }
        if media.contains(where: { text.contains($0) }) { return .media }
        if text.hasPrefix("com.apple.") { return .app }
        return .game
    }
}

#if os(iOS)
/// Lists installed apps and their icons through private iOS APIs. Fine for a sideloaded app;
/// every call is guarded, so if iOS blocks it you just get an empty list.
enum InstalledApps {
    private typealias DefaultWorkspaceFn = @convention(c) (AnyObject, Selector) -> UnsafeRawPointer?
    private typealias IconFn = @convention(c) (AnyObject, Selector, NSString, Int32, CGFloat) -> UnsafeRawPointer?

    /// Your apps (not Apple's built-in ones), A to Z. Nil if iOS wouldn't say.
    static func list() -> [InstalledApp]? {
        guard let cls: AnyClass = NSClassFromString("LSApplicationWorkspace") else { return nil }
        let defaultSel = NSSelectorFromString("defaultWorkspace")
        guard let defaultMethod = class_getClassMethod(cls, defaultSel) else { return nil }
        let getDefault = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultWorkspaceFn.self)
        guard let raw = getDefault(cls as AnyObject, defaultSel) else { return nil }
        guard let workspace = Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue() as? NSObject else { return nil }

        let listSel = NSSelectorFromString("allInstalledApplications")
        guard workspace.responds(to: listSel),
              let proxies = workspace.perform(listSel)?.takeUnretainedValue() as? [NSObject] else { return nil }

        let ownID = Bundle.main.bundleIdentifier ?? ""
        var apps: [InstalledApp] = []
        for proxy in proxies {
            guard let bundleID = string(proxy, "applicationIdentifier") ?? string(proxy, "bundleIdentifier"),
                  bundleID != ownID else { continue }
            let type = string(proxy, "applicationType") ?? "User"
            guard type == "User" else { continue }
            let name = string(proxy, "localizedName") ?? string(proxy, "itemName") ?? bundleID
            apps.append(InstalledApp(bundleID: bundleID, name: name))
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The app's Home Screen icon.
    static func icon(bundleID: String) -> UIImage? {
        let sel = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
        guard let method = class_getClassMethod(UIImage.self, sel) else { return nil }
        let getIcon = unsafeBitCast(method_getImplementation(method), to: IconFn.self)
        guard let raw = getIcon(UIImage.self as AnyObject, sel, bundleID as NSString, 2, 3) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue() as? UIImage
    }

    // MARK: URL schemes

    private typealias ProxyForIDFn = @convention(c) (AnyObject, Selector, NSString) -> UnsafeRawPointer?

    /// The URL schemes an installed app registers (its Info.plist `CFBundleURLTypes`), found
    /// through private iOS APIs, several ways in turn. Nil if iOS wouldn't say; slow-ish (it can
    /// ask about every scheme on the phone), so call it off the main thread.
    static func urlSchemes(bundleID: String) -> [String]? {
        var schemes: [String] = []
        var answered = false

        if let proxy = applicationProxy(bundleID: bundleID) {
            // 1. Its Info.plist, if the sandbox lets us read the app's bundle.
            if let url = object(proxy, "bundleURL") as? URL,
               let types = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
                answered = true
                schemes += types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
            }
            // 2. The same key through Launch Services.
            if schemes.isEmpty, let types = infoValue(proxy, key: "CFBundleURLTypes") as? [[String: Any]] {
                answered = true
                schemes += types.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }
            }
            // 3. Older iOS versions list them directly.
            if schemes.isEmpty, let claimed = object(proxy, "claimedURLSchemes") as? [String] {
                answered = true
                schemes += claimed
            }
        }

        // 4. Ask which apps handle each scheme iOS knows about.
        if schemes.isEmpty, let workspace = defaultWorkspace() {
            let known = ((object(workspace, "publicURLSchemes") as? [String]) ?? [])
                + ((object(workspace, "privateURLSchemes") as? [String]) ?? [])
            let handlersSel = NSSelectorFromString("applicationsAvailableForHandlingURLScheme:")
            if !known.isEmpty && workspace.responds(to: handlersSel) {
                answered = true
                for scheme in Set(known) {
                    guard let handlers = workspace.perform(handlersSel, with: scheme)?.takeUnretainedValue() as? [NSObject]
                    else { continue }
                    let matches = handlers.contains {
                        (string($0, "applicationIdentifier") ?? string($0, "bundleIdentifier")) == bundleID
                    }
                    if matches { schemes.append(scheme) }
                }
            }
        }

        guard answered else { return nil }
        var seen = Set<String>()
        return schemes.filter { seen.insert($0.lowercased()).inserted }.sorted()
    }

    private static func defaultWorkspace() -> NSObject? {
        guard let cls: AnyClass = NSClassFromString("LSApplicationWorkspace") else { return nil }
        let defaultSel = NSSelectorFromString("defaultWorkspace")
        guard let defaultMethod = class_getClassMethod(cls, defaultSel) else { return nil }
        let getDefault = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultWorkspaceFn.self)
        guard let raw = getDefault(cls as AnyObject, defaultSel) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue() as? NSObject
    }

    private static func applicationProxy(bundleID: String) -> NSObject? {
        guard let cls: AnyClass = NSClassFromString("LSApplicationProxy") else { return nil }
        let sel = NSSelectorFromString("applicationProxyForIdentifier:")
        guard let method = class_getClassMethod(cls, sel) else { return nil }
        let getProxy = unsafeBitCast(method_getImplementation(method), to: ProxyForIDFn.self)
        guard let raw = getProxy(cls as AnyObject, sel, bundleID as NSString) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue() as? NSObject
    }

    /// `-[LSBundleProxy objectForInfoDictionaryKey:ofClass:]`, if this iOS has it.
    private static func infoValue(_ proxy: NSObject, key: String) -> Any? {
        let sel = NSSelectorFromString("objectForInfoDictionaryKey:ofClass:")
        guard proxy.responds(to: sel) else { return nil }
        return proxy.perform(sel, with: key as NSString, with: NSArray.self)?.takeUnretainedValue()
    }

    private static func object(_ target: NSObject, _ selectorName: String) -> Any? {
        let sel = NSSelectorFromString(selectorName)
        guard target.responds(to: sel) else { return nil }
        return target.perform(sel)?.takeUnretainedValue()
    }

    private static func string(_ object: NSObject, _ selectorName: String) -> String? {
        let sel = NSSelectorFromString(selectorName)
        guard object.responds(to: sel) else { return nil }
        return object.perform(sel)?.takeUnretainedValue() as? String
    }
}
#endif
