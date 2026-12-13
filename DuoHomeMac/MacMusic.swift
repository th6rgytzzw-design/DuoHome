import AppKit
import Combine
import SwiftUI

// Music on the Mac comes in its own phase (Mac 7), driving the Mac's Music app. Until then these
// stand-ins have the same shape as the iPhone's MusicController, so Home, the Guide and Settings
// compile and simply show no music.

enum MusicAccess {
    case notDetermined, denied, restricted, authorized
}

struct NowPlayingInfo: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artwork: NSImage?

    static func == (lhs: NowPlayingInfo, rhs: NowPlayingInfo) -> Bool {
        lhs.id == rhs.id && (lhs.artwork == nil) == (rhs.artwork == nil)
    }
}

struct MusicShelfItem: Identifiable {
    enum Kind { case playlist, album }

    let id: String
    let kind: Kind
    let name: String
    let subtitle: String
    let artwork: NSImage?
    var lastPlayed: Date? = nil
}

final class MusicController: ObservableObject {
    @Published private(set) var authorization: MusicAccess = .notDetermined
    @Published private(set) var nowPlaying: NowPlayingInfo?
    @Published private(set) var nowPlayingItemID: UInt64?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var playlists: [MusicShelfItem] = []
    @Published private(set) var albums: [MusicShelfItem] = []
    @Published private(set) var recent: [MusicShelfItem] = []

    var isAuthorized: Bool { authorization == .authorized }

    func requestAccess() {}
    func refresh() {}
    func togglePlayPause() {}
    func next() {}
    func previous() {}
    func play(_ item: MusicShelfItem, shuffled: Bool = false) {}
    func loadLibrary() {}
    func loadRecent(limit: Int = 16) {}
}

struct MusicView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "music.note")
                .font(.system(size: 44, weight: .semibold))
            Text("Music comes to the Mac in Mac 7")
                .font(.title2.weight(.semibold))
            Text("It will show and control what's playing in the Music app, with your playlists and albums.")
                .font(.body)
                .opacity(0.7)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 520)
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct MusicSearchView: View {
    let startsWithControllerKeyboard: Bool
    @EnvironmentObject private var nav: NavState

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            VStack(spacing: 16) {
                Text("Music search comes in Mac 7")
                    .font(.title2.weight(.semibold))
                Button("Close") { close() }
                    .buttonStyle(.glass)
            }
            .foregroundStyle(Theme.text)
        }
        .onReceive(nav.overlayEvents) { button in
            if button == .b || button == .a { close() }
        }
    }

    private func close() {
        Haptics.back()
        nav.showMusicSearch = false
    }
}

/// The header's mini player (Music) shows nothing until Mac 7.
struct MiniPlayer: View {
    var body: some View { EmptyView() }
}
