import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// A few SwiftUI modifiers only exist on iPhone. These wrappers call them there and do the Mac's
// nearest equivalent (or nothing) in the Mac app, so the shared screens compile for both. On the
// iPhone each one is exactly the modifier it replaces.

extension View {
    /// `.navigationBarTitleDisplayMode(.inline)` on iPhone; the Mac has no title display modes.
    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// `.textInputAutocapitalization(.never)` on iPhone; the Mac doesn't capitalize as you type.
    @ViewBuilder
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    /// `.textInputAutocapitalization(.words)` on iPhone.
    @ViewBuilder
    func wordAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words)
        #else
        self
        #endif
    }

    /// Hides the status bar and home indicator on iPhone (the video player).
    @ViewBuilder
    func hidesSystemOverlays() -> some View {
        #if os(iOS)
        statusBarHidden(true)
            .persistentSystemOverlays(.hidden)
        #else
        self
        #endif
    }

    /// A Mac sheet (Settings, the tile editor) sizes itself to its content, which for a form is
    /// small; this gives it room. Nothing on the iPhone, where sheets fill the screen.
    @ViewBuilder
    func macSheetSize() -> some View {
        #if os(macOS)
        frame(minWidth: 720, idealWidth: 820, minHeight: 620, idealHeight: 760)
        #else
        self
        #endif
    }

    /// `.fullScreenCover` on iPhone. The Mac has no full-screen covers, so it lays the content over
    /// the whole window instead.
    @ViewBuilder
    func coversFullScreen<Content: View>(isPresented: Binding<Bool>,
                                         @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        overlay {
            if isPresented.wrappedValue {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        #endif
    }

    /// `.fullScreenCover(item:)` on iPhone; over the whole window on the Mac.
    @ViewBuilder
    func coversFullScreen<Item: Identifiable, Content: View>(item: Binding<Item?>,
                                                             @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(item: item, content: content)
        #else
        overlay {
            if let value = item.wrappedValue {
                content(value)
                    .id(value.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.opacity)
            }
        }
        #endif
    }
}

/// The view VLC draws video into: black, ignores touches and clips to its bounds.
enum VideoSurfaceView {
    #if os(iOS)
    static func make() -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }
    #else
    static func make() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.masksToBounds = true
        return view
    }
    #endif
}

/// Where DuoHome keeps its files. On the iPhone these are the app's own Documents and Caches, as
/// always. A Mac app outside the sandbox shares the user's Documents and Caches folders, so the
/// Mac app keeps everything in folders of its own.
enum AppFolders {
    /// The library (`library.json`) and its art.
    static var library: URL {
        #if os(macOS)
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #endif
    }

    /// Caches.
    static var caches: URL {
        #if os(macOS)
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.duohome.mac", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
        #else
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #endif
    }
}
