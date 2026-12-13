import AppKit
import SwiftUI
import WebKit

// The shared DuoHome code was written for iPhone and uses a handful of UIKit names. The Mac
// app gets the same names here, each one standing in for its AppKit counterpart, so the shared
// files compile unchanged. Only the Mac target has this file.

typealias UIImage = NSImage
typealias UIColor = NSColor
typealias UIView = NSView

// MARK: - Images

extension Image {
    init(uiImage: NSImage) { self.init(nsImage: uiImage) }
}

extension Color {
    init(uiColor: NSColor) { self.init(nsColor: uiColor) }
}

extension NSImage {
    func jpegData(compressionQuality: CGFloat) -> Data? {
        bitmapRepresentation()?.representation(using: .jpeg, properties: [.compressionFactor: compressionQuality])
    }

    func pngData() -> Data? {
        bitmapRepresentation()?.representation(using: .png, properties: [:])
    }

    private func bitmapRepresentation() -> NSBitmapImageRep? {
        if let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return NSBitmapImageRep(cgImage: cgImage)
        }
        guard let tiff = tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)
    }
}

final class UIGraphicsImageRendererFormat {
    var scale: CGFloat = 1
    var opaque = false
    init() {}
}

final class UIGraphicsImageRendererContext {}

/// Draws into a bitmap exactly `size` pixels big (DuoHome always renders at scale 1).
final class UIGraphicsImageRenderer {
    private let size: CGSize

    init(size: CGSize, format: UIGraphicsImageRendererFormat = UIGraphicsImageRendererFormat()) {
        self.size = size
    }

    func image(actions: (UIGraphicsImageRendererContext) -> Void) -> NSImage {
        let width = max(Int(size.width.rounded()), 1)
        let height = max(Int(size.height.rounded()), 1)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return NSImage(size: size)
        }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        actions(UIGraphicsImageRendererContext())
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}

// MARK: - Colors and appearance

enum UIUserInterfaceStyle: Int {
    case unspecified, light, dark
}

struct UITraitCollection {
    let userInterfaceStyle: UIUserInterfaceStyle
}

extension NSColor {
    /// `UIColor { traits in … }`: a color that follows Light and Dark.
    convenience init(dynamicProvider: @escaping (UITraitCollection) -> NSColor) {
        self.init(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return dynamicProvider(UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
        }
    }
}

// MARK: - Opening things

/// `UIApplication.shared.open(url)` and the few other app-wide calls the shared code makes.
final class UIApplication {
    static let shared = UIApplication()

    struct OpenExternalURLOptionsKey: Hashable {
        let rawValue: String
    }

    enum State {
        case active, inactive, background
    }

    /// System Settings.
    static let openSettingsURLString = "x-apple.systempreferences:"

    var applicationState: State {
        NSApp.isActive ? .active : .background
    }

    @discardableResult
    func open(_ url: URL, options: [OpenExternalURLOptionsKey: Any] = [:]) async -> Bool {
        MacLaunchWatcher.open(url)
    }

    func open(_ url: URL, options: [OpenExternalURLOptionsKey: Any] = [:],
              completionHandler: ((Bool) -> Void)? = nil) {
        let opened = MacLaunchWatcher.open(url)
        completionHandler?(opened)
    }
}

/// The clipboard, with UIPasteboard's two properties DuoHome uses.
final class UIPasteboard {
    static let general = UIPasteboard()

    var string: String? {
        get { NSPasteboard.general.string(forType: .string) }
        set {
            NSPasteboard.general.clearContents()
            if let newValue { NSPasteboard.general.setString(newValue, forType: .string) }
        }
    }

    var url: URL? {
        get {
            if let text = NSPasteboard.general.string(forType: .URL), let url = URL(string: text) { return url }
            guard let text = string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  let url = URL(string: text), url.scheme != nil else { return nil }
            return url
        }
        set {
            NSPasteboard.general.clearContents()
            if let newValue {
                NSPasteboard.general.setString(newValue.absoluteString, forType: .URL)
                NSPasteboard.general.setString(newValue.absoluteString, forType: .string)
            }
        }
    }
}

// MARK: - Haptics (the Mac has none to give)

final class UIImpactFeedbackGenerator {
    enum FeedbackStyle { case light, medium, heavy, soft, rigid }
    init(style: FeedbackStyle = .medium) {}
    func prepare() {}
    func impactOccurred() {}
    func impactOccurred(intensity: CGFloat) {}
}

final class UISelectionFeedbackGenerator {
    init() {}
    func prepare() {}
    func selectionChanged() {}
}

// MARK: - Text input

/// The iPhone keyboard kinds. The Mac always types with its own keyboard, so these do nothing.
enum UIKeyboardType {
    case `default`, asciiCapable, numbersAndPunctuation, URL, numberPad, phonePad, namePhonePad
    case emailAddress, decimalPad, twitter, webSearch, asciiCapableNumberPad
}

extension View {
    func keyboardType(_ type: UIKeyboardType) -> some View { self }
}

// MARK: - Hosting AppKit views

/// `UIViewRepresentable` on the Mac: the shared code's `makeUIView` / `updateUIView` become
/// `makeNSView` / `updateNSView`.
protocol UIViewRepresentable: NSViewRepresentable where NSViewType == UIViewType {
    associatedtype UIViewType: NSView
    func makeUIView(context: Context) -> UIViewType
    func updateUIView(_ uiView: UIViewType, context: Context)
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator)
}

extension UIViewRepresentable {
    func makeNSView(context: Context) -> UIViewType { makeUIView(context: context) }
    func updateNSView(_ nsView: UIViewType, context: Context) { updateUIView(nsView, context: context) }
    static func dismantleNSView(_ nsView: UIViewType, coordinator: Coordinator) {
        dismantleUIView(nsView, coordinator: coordinator)
    }
    static func dismantleUIView(_ uiView: UIViewType, coordinator: Coordinator) {}
}

// Swift can't work out NSViewType through the protocol above on its own, so each shared
// UIViewRepresentable names it here.

extension DiscordWebView {
    typealias NSViewType = WKWebView
}

extension VLCVideoSurface {
    typealias NSViewType = NSView
}
