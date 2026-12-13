import AppKit
import Combine
import SwiftUI

/// Mac-only settings.
enum MacPrefs {
    static let opensFullScreen = "mac.opensFullScreen"
    static let returnsOnQuit = "mac.returnsOnQuit"

    static func flag(_ key: String, default value: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }
}

// MARK: - Opening apps

/// Opens Mac apps and links, and brings DuoHome back to the front when the app it opened quits
/// (the iPhone needs a Shortcuts automation for that; the Mac can watch for it).
final class MacLaunchWatcher {
    static let shared = MacLaunchWatcher()

    /// The app DuoHome opened last, by bundle ID.
    private var launchedBundleID: String?
    private var observer: NSObjectProtocol?

    private init() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.appQuit(app)
        }
    }

    /// Opens a link (an app's URL scheme, a web address, a Shortcut). If it opens an app, that app
    /// is remembered so DuoHome comes back when it quits.
    @discardableResult
    static func open(_ url: URL) -> Bool {
        if url.scheme != "http", url.scheme != "https",
           let app = NSWorkspace.shared.urlForApplication(toOpen: url),
           let bundleID = Bundle(url: app)?.bundleIdentifier {
            shared.launchedBundleID = bundleID
        }
        return NSWorkspace.shared.open(url)
    }

    /// Opens an app by bundle ID. Returns false if no app on this Mac has it.
    static func openApp(bundleID: String) -> Bool {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed) else {
            return false
        }
        shared.launchedBundleID = trimmed
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, _ in }
        return true
    }

    private func appQuit(_ app: NSRunningApplication) {
        guard let launched = launchedBundleID, app.bundleIdentifier == launched else { return }
        launchedBundleID = nil
        guard MacPrefs.flag(MacPrefs.returnsOnQuit) else { return }
        NSApp.activate()
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
    }
}

/// The iPhone opens apps by bundle ID through a private API; the Mac does it in the open.
enum PrivateWorkspace {
    static func open(bundleID: String) -> Bool {
        MacLaunchWatcher.openApp(bundleID: bundleID)
    }
}

// MARK: - Apps on this Mac

/// The Add screen's Installed tab: the apps in Applications (yours and the system's), with their
/// icons.
enum InstalledApps {
    private static var folders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications"),
            home.appendingPathComponent("Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities")
        ]
    }

    /// Every app found, A to Z. Apps in folders (like CrossOver's) are found one level down.
    static func list() -> [InstalledApp]? {
        var seen = Set<String>()
        var apps: [InstalledApp] = []
        let ownID = Bundle.main.bundleIdentifier
        for folder in folders {
            for url in appBundles(in: folder, depth: 2) {
                guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier,
                      bundleID != ownID, seen.insert(bundleID).inserted else { continue }
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                apps.append(InstalledApp(bundleID: bundleID, name: name))
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func appBundles(in folder: URL, depth: Int) -> [URL] {
        guard depth > 0, let items = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        var found: [URL] = []
        for item in items {
            if item.pathExtension == "app" {
                found.append(item)
            } else if (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                found += appBundles(in: item, depth: depth - 1)
            }
        }
        return found
    }

    /// The app's icon, drawn at 512 × 512.
    static func icon(bundleID: String) -> NSImage? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        let size = CGSize(width: 512, height: 512)
        return UIGraphicsImageRenderer(size: size).image { _ in
            icon.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// The URL schemes the app says it opens (its Info.plist's CFBundleURLTypes).
    static func urlSchemes(bundleID: String) -> [String]? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url) else { return nil }
        let types = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        let schemes = types.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        return Array(Set(schemes)).sorted()
    }
}

// MARK: - The App Store

/// A Store game's Get: on the iPhone Apple's App Store sheet opens inside DuoHome; the Mac opens
/// the App Store app on the game's page instead.
@MainActor
final class StoreProductSheet: ObservableObject {
    static let shared = StoreProductSheet()

    var isShowing: Bool { false }

    @discardableResult
    func present(trackID: Int) -> Bool {
        guard let url = URL(string: "macappstore://apps.apple.com/app/id\(trackID)") else { return false }
        return NSWorkspace.shared.open(url)
    }

    func dismiss() {}
}

// MARK: - Smart Home (not on the Mac)

// HomeKit isn't available to Mac apps, so the Smart Home tab and movie mode stay on the iPhone.
// These stand-ins keep the shared code's calls compiling; the tab never shows on the Mac.

final class SmartHome: ObservableObject {
    static let shared = SmartHome()
    func startForMovieModeIfNeeded() {}
}

enum HomeKitCheck {
    static func signatureHasHomeKit() -> Bool? { false }
    static let inThisCopy: Bool? = false
}

final class MovieMode: ObservableObject {
    static let shared = MovieMode()

    enum Source: String {
        case video, liveTV
    }

    func started(_ source: Source) {}
    func stopped(_ source: Source) {}
}

struct SmartHomeView: View {
    var body: some View { EmptyView() }
}

struct CameraViewerView: View {
    let startID: UUID
    var body: some View { EmptyView() }
}
