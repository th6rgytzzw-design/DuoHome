import Combine
import GameController
import SwiftUI
import UIKit

// MARK: - The theme in use

/// What every view draws with, worked out once per theme. Readable from anywhere: colors
/// resolve inside UIKit, sometimes off the main thread.
struct ResolvedTheme {
    let spec: ThemeSpec
    let text: Color
    let inverseText: Color
    let background: Color
    let raised: Color
    let tile: Color
    let tileDeep: Color
    let focus: Color
    let prominent: Color
    let onProminent: Color
    let accent: Color
    let scrim: Color
    let veil: Color
    let glass: Glass

    init(_ spec: ThemeSpec) {
        self.spec = spec
        func dynamic(_ key: KeyPath<ThemeColors, String>) -> Color {
            let light = ThemeHex.uiColor(spec.light[keyPath: key], fallback: ThemeColors.defaultLight[keyPath: key])
            let dark = ThemeHex.uiColor(spec.dark[keyPath: key], fallback: ThemeColors.defaultDark[keyPath: key])
            return Color(uiColor: UIColor { traits in
                traits.userInterfaceStyle == .light ? light : dark
            })
        }
        text = dynamic(\.text)
        inverseText = dynamic(\.inverseText)
        background = dynamic(\.background)
        raised = dynamic(\.raised)
        tile = dynamic(\.tile)
        tileDeep = dynamic(\.tileDeep)
        focus = dynamic(\.focus)
        prominent = dynamic(\.prominent)
        onProminent = dynamic(\.onProminent)
        accent = dynamic(\.accent)
        scrim = dynamic(\.scrim)
        veil = dynamic(\.veil)
        switch spec.glass {
        case .regular: glass = .regular
        case .clear: glass = .clear
        case .tinted: glass = Glass.regular.tint(accent.opacity(0.28))
        }
    }
}

enum ActiveTheme {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var stored: ResolvedTheme?

    static var current: ResolvedTheme {
        lock.lock()
        defer { lock.unlock() }
        if let stored { return stored }
        let first = ResolvedTheme(ThemeStore.loadActiveSpec())
        stored = first
        return first
    }

    static func set(_ spec: ThemeSpec) {
        let resolved = ResolvedTheme(spec)
        lock.lock()
        stored = resolved
        lock.unlock()
    }
}

// MARK: - Saved themes

/// The saved themes, which one is on, trying one out (Keep or go back in 15 seconds), and the
/// hold-B safe start.
@MainActor
final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()

    /// Saved themes, newest first. The Default theme isn't in here; it's always there.
    @Published private(set) var saved: [ThemeSpec] = []
    @Published private(set) var activeID: UUID = ThemeSpec.defaultID
    /// Bumped whenever the look changes, so the whole app draws again.
    @Published private(set) var revision = 0
    /// The countdown while a theme is being tried. Kept apart so its ticks don't redraw the app.
    let trial = ThemeTrialClock()

    private var trialPrevious: UUID?
    private var trialTimer: Timer?

    static let trialLength = 15
    nonisolated private static let activeKey = "theme.active"
    /// Set while a theme is being tried, so a crash mid-try comes back on the theme before it.
    nonisolated private static let trialKey = "theme.trialPrevious"

    nonisolated static var folder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("DuoHome/Themes", isDirectory: true)
    }

    nonisolated private static var listFile: URL { folder.appendingPathComponent("themes.json") }

    nonisolated static func pictureFile(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString).jpg")
    }

    private init() {
        saved = Self.loadSaved()
        if let previous = UserDefaults.standard.string(forKey: Self.trialKey).flatMap(UUID.init(uuidString:)) {
            // The app closed while a theme was being tried: it wasn't kept.
            UserDefaults.standard.removeObject(forKey: Self.trialKey)
            UserDefaults.standard.set(previous.uuidString, forKey: Self.activeKey)
        }
        let stored = UserDefaults.standard.string(forKey: Self.activeKey).flatMap(UUID.init(uuidString:))
        activeID = stored.flatMap { id in
            (saved.contains { $0.id == id } || ThemeSpec.builtIn.contains { $0.id == id }) ? id : nil
        } ?? ThemeSpec.defaultID
        ActiveTheme.set(active)
    }

    var active: ThemeSpec { theme(activeID) }

    var all: [ThemeSpec] { ThemeSpec.builtIn + saved }

    func theme(_ id: UUID) -> ThemeSpec {
        ThemeSpec.builtIn.first { $0.id == id } ?? saved.first { $0.id == id } ?? .standard
    }

    var isTrying: Bool { trial.secondsLeft != nil }

    // MARK: Using a theme

    /// Puts a saved theme on right away (no trial): the Default theme, or one picked from the list.
    func use(_ id: UUID) {
        endTrial()
        setActive(id)
    }

    /// Puts a theme on for 15 seconds. It stays only if `keep()` is called.
    func tryOut(_ spec: ThemeSpec) {
        let checked = spec.checked()
        let previous = trialPrevious ?? activeID
        endTrial()
        save(checked)
        trialPrevious = previous
        UserDefaults.standard.set(previous.uuidString, forKey: Self.trialKey)
        setActive(checked.id)
        trial.secondsLeft = Self.trialLength
        trialTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func keep() {
        guard isTrying else { return }
        endTrial()
        Haptics.select()
    }

    /// Back to the theme from before the try.
    func revert() {
        guard isTrying else { return }
        let previous = trialPrevious ?? ThemeSpec.defaultID
        endTrial()
        setActive(previous)
        Haptics.back()
    }

    private func tick() {
        guard let left = trial.secondsLeft else { return }
        if left <= 1 {
            revert()
        } else {
            trial.secondsLeft = left - 1
        }
    }

    private func endTrial() {
        trialTimer?.invalidate()
        trialTimer = nil
        trial.secondsLeft = nil
        trialPrevious = nil
        UserDefaults.standard.removeObject(forKey: Self.trialKey)
    }

    private func setActive(_ id: UUID) {
        activeID = id
        UserDefaults.standard.set(id.uuidString, forKey: Self.activeKey)
        refreshLook()
    }

    /// Hands the active theme to the views and the window, and redraws everything.
    private func refreshLook() {
        ActiveTheme.set(active)
        AppearanceApplier.applyStored()
        revision += 1
    }

    // MARK: Saving

    /// Adds or replaces a saved theme. If it's the one on, the app redraws.
    func save(_ spec: ThemeSpec) {
        guard !spec.isBuiltIn else { return }
        let checked = spec.checked()
        if let index = saved.firstIndex(where: { $0.id == checked.id }) {
            saved[index] = checked
        } else {
            saved.insert(checked, at: 0)
        }
        SyncLedger.shared.touch(.theme, checked.id.uuidString)
        persist()
        if checked.id == activeID { refreshLook() }
    }

    func rename(_ id: UUID, to name: String) {
        guard var spec = saved.first(where: { $0.id == id }) else { return }
        spec.name = name
        save(spec)
    }

    func delete(_ id: UUID) {
        guard saved.contains(where: { $0.id == id }) else { return }
        if isTrying && activeID == id { revert() }
        saved.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: Self.pictureFile(for: id))
        SyncLedger.shared.remove(.theme, id.uuidString)
        persist()
        if activeID == id { setActive(ThemeSpec.defaultID) }
    }

    func duplicate(_ id: UUID) -> ThemeSpec {
        var copy = theme(id)
        let oldID = copy.id
        copy.id = UUID()
        copy.name = String((copy.isBuiltIn ? "My theme" : "\(copy.name) copy").prefix(40))
        copy.createdAt = Date()
        if copy.hasPicture, let data = try? Data(contentsOf: Self.pictureFile(for: oldID)) {
            Self.writePicture(data, for: copy.id)
        }
        save(copy)
        return theme(copy.id)
    }

    // MARK: Pictures

    /// Saves a theme's wallpaper picture (made with Image Playground, or from a shared theme).
    @discardableResult
    nonisolated static func writePicture(_ data: Data, for id: UUID) -> Bool {
        guard let image = UIImage(data: data) else { return false }
        let longest = max(image.size.width, image.size.height)
        let scale = longest > 2048 ? 2048 / longest : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.86) else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try jpeg.write(to: pictureFile(for: id), options: .atomic)
            ThemePictureCache.shared.forget(id)
            return true
        } catch {
            return false
        }
    }

    // MARK: Safe start

    /// Holding B while DuoHome opens starts it on the Default theme. Watches for about three seconds.
    func watchForSafeStart(onUsed: @escaping () -> Void) {
        guard activeID != ThemeSpec.defaultID else { return }
        Task { @MainActor in
            for _ in 0..<30 {
                let held = GCController.controllers().contains { controller in
                    controller.extendedGamepad?.buttonB.isPressed == true
                        || controller.microGamepad?.buttonX.isPressed == true
                }
                if held {
                    use(ThemeSpec.defaultID)
                    onUsed()
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // MARK: Disk

    private func persist() {
        let list = saved
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(list) {
            try? data.write(to: Self.listFile, options: .atomic)
        }
    }

    nonisolated private static func loadSaved() -> [ThemeSpec] {
        guard let data = try? Data(contentsOf: listFile) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        // One bad entry doesn't take the rest with it.
        guard let raw = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return raw.compactMap { entry in
            guard let entryData = try? JSONSerialization.data(withJSONObject: entry) else { return nil }
            return (try? decoder.decode(ThemeSpec.self, from: entryData))?.checked()
        }
        .filter { !$0.isBuiltIn }
    }

    /// The active theme straight from disk, for the very first frame.
    nonisolated static func loadActiveSpec() -> ThemeSpec {
        var id = UserDefaults.standard.string(forKey: activeKey).flatMap(UUID.init(uuidString:))
        if let previous = UserDefaults.standard.string(forKey: trialKey).flatMap(UUID.init(uuidString:)) {
            id = previous
        }
        guard let id, id != ThemeSpec.defaultID else { return .standard }
        if let builtIn = ThemeSpec.builtIn.first(where: { $0.id == id }) { return builtIn }
        return loadSaved().first { $0.id == id } ?? .standard
    }
}

/// Seconds left before a theme being tried goes back, or nil when nothing is being tried.
@MainActor
final class ThemeTrialClock: ObservableObject {
    @Published var secondsLeft: Int?
}

// MARK: - Theme pictures

/// Decoded theme pictures, so the wallpaper doesn't decode a JPEG on every redraw.
final class ThemePictureCache: @unchecked Sendable {
    static let shared = ThemePictureCache()
    private let lock = NSLock()
    private var images: [UUID: UIImage] = [:]

    func image(for id: UUID) -> UIImage? {
        lock.lock()
        defer { lock.unlock() }
        if let image = images[id] { return image }
        guard let image = UIImage(contentsOfFile: ThemeStore.pictureFile(for: id).path) else { return nil }
        images[id] = image
        return image
    }

    func forget(_ id: UUID) {
        lock.lock()
        images[id] = nil
        lock.unlock()
    }
}
