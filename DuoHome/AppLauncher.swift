import Foundation
import ObjectiveC
import UIKit

/// Opens another app. iOS has no public "open app by ID" call, so there are several routes.
enum AppLauncher {
    /// Returns true if iOS accepted the request. (For Shortcuts this means Shortcuts opened;
    /// a misspelled shortcut name shows its own error there.)
    @MainActor
    static func launch(_ item: LauncherItem) async -> Bool {
        // Background music fades out as the game opens and back in when you return.
        BackgroundMusic.shared.willLaunchApp()
        let opened = await open(item)
        BackgroundMusic.shared.didLaunchApp(opened: opened)
        return opened
    }

    @MainActor
    private static func open(_ item: LauncherItem) async -> Bool {
        let target = item.target.trimmingCharacters(in: .whitespacesAndNewlines)
        switch item.method {
        case .url:
            guard let url = URL(string: target), url.scheme != nil else { return false }
            return await UIApplication.shared.open(url, options: [:])

        case .shortcut:
            return await runShortcut(named: target, input: item.shortcutInput)

        case .bundleID:
            // Instant, no Shortcuts flash. The fallback shortcut covers a wrong or changed bundle ID.
            if PrivateWorkspace.open(bundleID: target) { return true }
            return await runShortcut(named: item.fallbackShortcut, input: item.shortcutInput)

        case .rewindBox:
            guard let url = rewindBoxURL(title: target, console: item.platform) else { return false }
            return await UIApplication.shared.open(url, options: [:])

        case .cloudGear:
            // Its Quick Launch link, the Settings link pattern, or CloudGear itself.
            return await CloudGear.open(item)
        }
    }

    /// RewindBox's scheme is still `neostation` (its bundle ID is com.neogamelab.neostation).
    /// With the DuoHome play-link patch it opens the game; without it, RewindBox just opens.
    static let rewindBoxBundleID = "com.neogamelab.neostation"

    /// Settings › Come back here after a game › Back to DuoHome after RewindBox games (Phase 18),
    /// on to start.
    static let rewindBoxReturnKey = "rewindbox.returnToDuoHome"

    static var rewindBoxReturns: Bool {
        UserDefaults.standard.object(forKey: rewindBoxReturnKey) as? Bool ?? true
    }

    /// `neostation://play?title=…&system=…&return=duohome://`. With the 0.0.12 patch, RewindBox
    /// opens `return` when the game closes (only a `duohome://` link), so you land back here.
    static func rewindBoxURL(title: String, console: String, returns: Bool = rewindBoxReturns) -> URL? {
        var components = URLComponents()
        components.scheme = "neostation"
        components.host = "play"
        var query = [URLQueryItem(name: "title", value: title)]
        if !console.isEmpty { query.append(URLQueryItem(name: "system", value: console)) }
        if returns { query.append(URLQueryItem(name: "return", value: "duohome://")) }
        components.queryItems = query
        return components.url
    }

    @MainActor
    private static func runShortcut(named name: String, input: String) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = shortcutURL(name: trimmed, input: input) else { return false }
        return await UIApplication.shared.open(url, options: [:])
    }

    /// shortcuts://run-shortcut?name=Open%20Kodi[&input=text&text=...]
    static func shortcutURL(name: String, input: String) -> URL? {
        var string = "shortcuts://run-shortcut?name=\(encode(name))"
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedInput.isEmpty {
            string += "&input=text&text=\(encode(trimmedInput))"
        }
        return URL(string: string)
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

/// LSApplicationWorkspace is private. Fine for a sideloaded app, never for the App Store.
/// Called through raw method implementations so nothing crashes if Apple removes it.
enum PrivateWorkspace {
    private typealias DefaultWorkspaceFn = @convention(c) (AnyObject, Selector) -> UnsafeRawPointer?
    private typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> Bool

    static func open(bundleID: String) -> Bool {
        guard !bundleID.isEmpty, let cls: AnyClass = NSClassFromString("LSApplicationWorkspace") else { return false }

        let defaultSel = NSSelectorFromString("defaultWorkspace")
        guard let defaultMethod = class_getClassMethod(cls, defaultSel) else { return false }
        let getDefault = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultWorkspaceFn.self)
        guard let raw = getDefault(cls as AnyObject, defaultSel) else { return false }
        let workspace = Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()

        let openSel = NSSelectorFromString("openApplicationWithBundleID:")
        guard let openMethod = class_getInstanceMethod(cls, openSel) else { return false }
        let openApp = unsafeBitCast(method_getImplementation(openMethod), to: OpenFn.self)
        return openApp(workspace, openSel, bundleID as NSString)
    }
}
