import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// Wallpapers show behind a tab whenever there's no art to show: a Games tile without cover art,
// Music with nothing playing, Watch before a backdrop loads. One wallpaper can cover every
// tab, or each tab can have its own.

// MARK: - Model

enum WallpaperSlot: String, CaseIterable, Identifiable {
    // "media" is the Watch tab; the raw value stays so saved wallpapers keep working.
    case all, home, games, cloud, media, music, browser, smartHome, store

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "Everywhere"
        case .home: return "Home"
        case .games: return "Games"
        case .cloud: return "Cloud"
        case .media: return "Watch"
        case .music: return "Music"
        case .browser: return "Browser"
        case .smartHome: return "Smart Home"
        case .store: return "Store"
        }
    }

    /// (`cloud` is left over from Phase 8's Cloud tab, now a Games shelf; it's kept so saved
    /// settings still load.)
    static let tabs: [WallpaperSlot] = [.home, .games, .store, .media, .music, .smartHome, .browser]

    static func forSection(_ section: AppSection) -> WallpaperSlot {
        switch section {
        case .home: return .home
        case .games: return .games
        case .watch: return .media
        case .music: return .music
        case .smartHome: return .smartHome
        case .browser: return .browser
        case .store: return .store
        }
    }
}

/// The built-in abstract set. Each is drawn in code, in theme colors, so it suits Light and Dark.
enum BuiltInWallpaper: String, CaseIterable, Identifiable {
    case graphite, silk, contours, dunes, dots, rays

    var id: String { rawValue }

    var title: String {
        switch self {
        case .graphite: return "Graphite"
        case .silk: return "Silk"
        case .contours: return "Contours"
        case .dunes: return "Dunes"
        case .dots: return "Dots"
        case .rays: return "Rays"
        }
    }
}

struct WallpaperConfig: Codable, Equatable {
    enum Kind: String, Codable { case none, builtIn, photo }

    var kind: Kind = .builtIn
    var builtIn: BuiltInWallpaper = .graphite
    /// Blur radius in points.
    var blur: Double = 0
    /// 0 = untouched, 1 = fully faded into the background color.
    var dim: Double = 0
    /// Bumped when the photo changes so views redraw.
    var photoVersion: Int = 0

    init() {}

    enum CodingKeys: String, CodingKey { case kind, builtIn, blur, dim, photoVersion }

    // Tolerant decoding so new fields or styles never wipe saved wallpapers.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? .builtIn
        let style = (try? c.decodeIfPresent(String.self, forKey: .builtIn)) ?? ""
        builtIn = BuiltInWallpaper(rawValue: style) ?? .graphite
        blur = (try? c.decodeIfPresent(Double.self, forKey: .blur)) ?? 0
        dim = (try? c.decodeIfPresent(Double.self, forKey: .dim)) ?? 0
        photoVersion = (try? c.decodeIfPresent(Int.self, forKey: .photoVersion)) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encode(builtIn.rawValue, forKey: .builtIn)
        try c.encode(blur, forKey: .blur)
        try c.encode(dim, forKey: .dim)
        try c.encode(photoVersion, forKey: .photoVersion)
    }
}

/// Saved wallpaper choices plus the photos picked for them (Application Support/DuoHome/Wallpapers).
final class WallpaperSettings: ObservableObject {
    static let shared = WallpaperSettings()

    /// Each tab has its own wallpaper instead of one for everything.
    @Published var perTab: Bool {
        didSet {
            if perTab && !oldValue { seedTabsFromShared() }
            save()
        }
    }
    @Published private(set) var configs: [WallpaperSlot: WallpaperConfig]

    private let directory: URL
    private var photoCache: [WallpaperSlot: UIImage] = [:]
    private static let storageKey = "wallpapers.v1"

    private struct Stored: Codable {
        var perTab: Bool
        var configs: [String: WallpaperConfig]
    }

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
            .appendingPathComponent("Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        directory = support

        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode(Stored.self, from: data) {
            var map: [WallpaperSlot: WallpaperConfig] = [:]
            for (key, value) in stored.configs {
                if let slot = WallpaperSlot(rawValue: key) { map[slot] = value }
            }
            perTab = stored.perTab
            configs = map
        } else {
            perTab = false
            configs = [:]
        }
        seedNewTabs()
    }

    /// Games and Browser became tabs in Phase 6, Cloud in Phase 8, Smart Home in Phase 11 and
    /// Store in Phase 13.
    /// Until they have their own wallpaper they start from Home's, which is what the launcher
    /// (now Games) used to show.
    private func seedNewTabs() {
        guard perTab, let home = configs[.home] else { return }
        let homePhoto = photoURL(for: .home)
        var changed = false
        for slot in [WallpaperSlot.games, .cloud, .browser, .smartHome, .store] where configs[slot] == nil {
            configs[slot] = home
            changed = true
            if home.kind == .photo, FileManager.default.fileExists(atPath: homePhoto.path) {
                let target = photoURL(for: slot)
                try? FileManager.default.removeItem(at: target)
                try? FileManager.default.copyItem(at: homePhoto, to: target)
            }
        }
        if changed { save() }
    }

    private func save() {
        var map: [String: WallpaperConfig] = [:]
        for (slot, config) in configs { map[slot.rawValue] = config }
        guard let data = try? JSONEncoder().encode(Stored(perTab: perTab, configs: map)) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }

    // MARK: Queries

    /// The slot that decides what a tab shows.
    func slot(for section: AppSection) -> WallpaperSlot {
        perTab ? .forSection(section) : .all
    }

    func config(for slot: WallpaperSlot) -> WallpaperConfig {
        configs[slot] ?? WallpaperConfig()
    }

    func photo(for slot: WallpaperSlot) -> UIImage? {
        if let cached = photoCache[slot] { return cached }
        guard let image = UIImage(contentsOfFile: photoURL(for: slot).path) else { return nil }
        photoCache[slot] = image
        return image
    }

    func hasPhoto(for slot: WallpaperSlot) -> Bool {
        photoCache[slot] != nil || FileManager.default.fileExists(atPath: photoURL(for: slot).path)
    }

    // MARK: Changes

    func update(_ slot: WallpaperSlot, _ change: (inout WallpaperConfig) -> Void) {
        var config = self.config(for: slot)
        change(&config)
        guard config != configs[slot] else { return }
        configs[slot] = config
        save()
    }

    func setPhoto(_ image: UIImage, for slot: WallpaperSlot) {
        let scaled = image.resized(maxSide: 2400)
        guard let data = scaled.jpegData(compressionQuality: 0.88) else { return }
        try? data.write(to: photoURL(for: slot), options: .atomic)
        photoCache[slot] = scaled
        update(slot) {
            $0.kind = .photo
            $0.photoVersion += 1
        }
    }

    func removePhoto(for slot: WallpaperSlot) {
        try? FileManager.default.removeItem(at: photoURL(for: slot))
        photoCache[slot] = nil
        update(slot) {
            if $0.kind == .photo { $0.kind = .builtIn }
            $0.photoVersion += 1
        }
    }

    private func photoURL(for slot: WallpaperSlot) -> URL {
        directory.appendingPathComponent("\(slot.rawValue).jpg")
    }

    /// Turning on "one per tab" starts every tab from the shared wallpaper, photo included.
    private func seedTabsFromShared() {
        let shared = config(for: .all)
        let sharedPhoto = photoURL(for: .all)
        for slot in WallpaperSlot.tabs where configs[slot] == nil {
            configs[slot] = shared
            if shared.kind == .photo, FileManager.default.fileExists(atPath: sharedPhoto.path) {
                let target = photoURL(for: slot)
                try? FileManager.default.removeItem(at: target)
                try? FileManager.default.copyItem(at: sharedPhoto, to: target)
                photoCache[slot] = nil
            }
        }
    }
}

// MARK: - Drawing

/// The wallpaper a tab is set to, with its blur and dim.
struct WallpaperView: View {
    let section: AppSection
    @ObservedObject private var settings = WallpaperSettings.shared

    var body: some View {
        let theme = ActiveTheme.current.spec
        if theme.wallpaper != .yours {
            // The theme brings its own wallpaper; the ones in Settings are kept for later.
            ThemeWallpaperView(spec: theme)
        } else {
            let slot = settings.slot(for: section)
            let config = settings.config(for: slot)
            WallpaperCanvas(config: config, photo: config.kind == .photo ? settings.photo(for: slot) : nil)
        }
    }
}

/// Draws one wallpaper config: the picture, then blur, then dim.
struct WallpaperCanvas: View {
    let config: WallpaperConfig
    let photo: UIImage?
    /// Smaller previews blur less, so they look like the full-size result.
    var blurScale: CGFloat = 1

    var body: some View {
        ZStack {
            Theme.background
            picture
                .blur(radius: CGFloat(config.blur) * blurScale, opaque: true)
            Theme.background.opacity(min(max(config.dim, 0), 1))
        }
        .clipped()
    }

    @ViewBuilder
    private var picture: some View {
        switch config.kind {
        case .none:
            Theme.background
        case .builtIn:
            BuiltInWallpaperView(style: config.builtIn)
        case .photo:
            if let photo {
                Color.clear
                    .overlay {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
            } else {
                BuiltInWallpaperView(style: config.builtIn)
            }
        }
    }
}

/// The built-in abstract wallpapers. All original, drawn from the theme colors at any size.
struct BuiltInWallpaperView: View {
    let style: BuiltInWallpaper

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                LinearGradient(colors: [Theme.raised, Theme.background],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                pattern(size: size)
            }
            .frame(width: size.width, height: size.height)
        }
    }

    @ViewBuilder
    private func pattern(size: CGSize) -> some View {
        let longest = max(size.width, size.height, 1)
        switch style {
        case .graphite:
            ZStack {
                RadialGradient(colors: [Theme.text.opacity(0.10), Theme.text.opacity(0)],
                               center: UnitPoint(x: 0.82, y: 0.12), startRadius: 0, endRadius: longest * 0.75)
                RadialGradient(colors: [Theme.text.opacity(0.05), Theme.text.opacity(0)],
                               center: UnitPoint(x: 0.1, y: 0.95), startRadius: 0, endRadius: longest * 0.55)
            }

        case .silk:
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.55, 0], [1, 0],
                    [0, 0.45], [0.62, 0.38], [1, 0.58],
                    [0, 1], [0.4, 1], [1, 1]
                ],
                colors: [
                    Theme.raised, Theme.background, Theme.tile,
                    Theme.background, Theme.tile, Theme.raised,
                    Theme.tileDeep, Theme.raised, Theme.background
                ]
            )
            .opacity(0.9)

        case .contours:
            Canvas { context, canvasSize in
                let step = max(canvasSize.width, canvasSize.height) / 30
                let rings: [(center: CGPoint, count: Int, alpha: Double)] = [
                    (CGPoint(x: canvasSize.width * 0.82, y: canvasSize.height * 0.22), 34, 0.07),
                    (CGPoint(x: canvasSize.width * 0.08, y: canvasSize.height * 1.05), 26, 0.05)
                ]
                for ring in rings {
                    for i in 1...ring.count {
                        let r = step * CGFloat(i)
                        let rect = CGRect(x: ring.center.x - r, y: ring.center.y - r * 0.82, width: r * 2, height: r * 1.64)
                        context.stroke(Path(ellipseIn: rect), with: .color(Theme.text.opacity(ring.alpha)), lineWidth: 1)
                    }
                }
            }

        case .dunes:
            Canvas { context, canvasSize in
                let w = canvasSize.width, h = canvasSize.height
                for layer in 0..<6 {
                    let base = h * (0.42 + CGFloat(layer) * 0.1)
                    let amplitude = h * (0.045 + CGFloat(layer % 3) * 0.012)
                    let wavelength = w * (0.75 + CGFloat(layer) * 0.17)
                    let phase = Double(layer) * 0.9
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: h))
                    let steps = 72
                    for s in 0...steps {
                        let x = w * CGFloat(s) / CGFloat(steps)
                        let angle = Double(x / wavelength) * 2 * Double.pi + phase
                        path.addLine(to: CGPoint(x: x, y: base + amplitude * CGFloat(sin(angle))))
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                    context.fill(path, with: .color(Theme.text.opacity(0.03 + Double(layer) * 0.012)))
                }
            }

        case .dots:
            Canvas { context, canvasSize in
                let spacing = max(canvasSize.width, canvasSize.height) / 46
                let radius = max(spacing * 0.09, 0.8)
                let focus = CGPoint(x: canvasSize.width * 0.78, y: canvasSize.height * 0.3)
                let reach = Double(max(canvasSize.width, canvasSize.height)) * 0.85
                var y = spacing / 2
                while y < canvasSize.height {
                    var x = spacing / 2
                    while x < canvasSize.width {
                        let distance = hypot(Double(x - focus.x), Double(y - focus.y))
                        let alpha = 0.2 * max(0, 1 - distance / reach)
                        if alpha > 0.01 {
                            let rect = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                            context.fill(Path(ellipseIn: rect), with: .color(Theme.text.opacity(alpha)))
                        }
                        x += spacing
                    }
                    y += spacing
                }
            }

        case .rays:
            Canvas { context, canvasSize in
                let origin = CGPoint(x: -canvasSize.width * 0.05, y: canvasSize.height * 1.08)
                let reach = CGFloat(hypot(Double(canvasSize.width), Double(canvasSize.height)) * 1.4)
                let count = 28
                for i in 0..<count where i % 2 == 0 {
                    let a0 = -Double.pi / 2 + Double.pi / 2 * Double(i) / Double(count)
                    let a1 = -Double.pi / 2 + Double.pi / 2 * Double(i + 1) / Double(count)
                    var wedge = Path()
                    wedge.move(to: origin)
                    wedge.addLine(to: CGPoint(x: origin.x + reach * CGFloat(cos(a0)), y: origin.y + reach * CGFloat(sin(a0))))
                    wedge.addLine(to: CGPoint(x: origin.x + reach * CGFloat(cos(a1)), y: origin.y + reach * CGFloat(sin(a1))))
                    wedge.closeSubpath()
                    context.fill(wedge, with: .color(Theme.text.opacity(0.035)))
                }
            }
        }
    }
}
