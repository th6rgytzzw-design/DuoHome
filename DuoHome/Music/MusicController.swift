import Combine
import MediaPlayer
import SwiftUI
import UIKit

struct NowPlayingInfo: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var artwork: UIImage?

    static func == (lhs: NowPlayingInfo, rhs: NowPlayingInfo) -> Bool {
        lhs.id == rhs.id && lhs.artwork === rhs.artwork
    }
}

struct MusicShelfItem: Identifiable {
    enum Kind { case playlist, album }

    let id: String
    let kind: Kind
    let name: String
    let subtitle: String
    let artwork: UIImage?
    let collection: MPMediaItemCollection
}

/// Controls the system Music app (Apple Music): what's playing, artwork, play/pause/skip,
/// and your playlists and recently added albums.
final class MusicController: ObservableObject {
    private let player = MPMusicPlayerController.systemMusicPlayer

    @Published private(set) var authorization: MPMediaLibraryAuthorizationStatus = MPMediaLibrary.authorizationStatus()
    @Published private(set) var nowPlaying: NowPlayingInfo?
    /// The library ID of the song that's playing, to mark it in track lists.
    @Published private(set) var nowPlayingItemID: MPMediaEntityPersistentID?
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var playlists: [MusicShelfItem] = []
    @Published private(set) var albums: [MusicShelfItem] = []

    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var artworkTask: Task<Void, Never>?
    private var started = false

    init() {
        if authorization == .authorized { start() }
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        timer?.invalidate()
        player.endGeneratingPlaybackNotifications()
    }

    var isAuthorized: Bool { authorization == .authorized }

    func requestAccess() {
        MPMediaLibrary.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                self?.authorization = status
                if status == .authorized { self?.start() }
            }
        }
    }

    private func start() {
        guard !started else { return }
        started = true
        player.beginGeneratingPlaybackNotifications()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .MPMusicPlayerControllerNowPlayingItemDidChange, object: player, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(center.addObserver(forName: .MPMusicPlayerControllerPlaybackStateDidChange, object: player, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        observers.append(center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
        loadLibrary()
    }

    private func tick() {
        guard isPlaying else { return }
        elapsed = player.currentPlaybackTime.isFinite ? player.currentPlaybackTime : 0
    }

    func refresh() {
        isPlaying = player.playbackState == .playing
        elapsed = player.currentPlaybackTime.isFinite ? player.currentPlaybackTime : 0
        guard let item = player.nowPlayingItem else {
            nowPlaying = nil
            nowPlayingItemID = nil
            return
        }
        if nowPlayingItemID != item.persistentID { nowPlayingItemID = item.persistentID }
        let title = item.title ?? "Unknown song"
        let artist = item.artist ?? ""
        let id = "\(item.persistentID)|\(title)|\(artist)"
        if nowPlaying?.id == id { return }

        let artwork = item.artwork?.image(at: CGSize(width: 600, height: 600))
        let info = NowPlayingInfo(id: id, title: title, artist: artist, album: item.albumTitle ?? "",
                                  duration: item.playbackDuration, artwork: artwork)
        nowPlaying = info
        if artwork == nil { fetchArtwork(for: info) }
    }

    /// Apple Music streams that aren't in your library often come without artwork, so look it up.
    private func fetchArtwork(for info: NowPlayingInfo) {
        artworkTask?.cancel()
        artworkTask = Task { [weak self] in
            guard let image = await ITunesArtwork.find(title: info.title, artist: info.artist),
                  !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.nowPlaying?.id == info.id else { return }
                self.nowPlaying?.artwork = image
            }
        }
    }

    // MARK: Controls

    func togglePlayPause() {
        if player.playbackState == .playing { player.pause() } else { player.play() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refresh() }
    }

    func next() { player.skipToNextItem() }

    func previous() {
        if player.currentPlaybackTime > 4 { player.skipToBeginning() } else { player.skipToPreviousItem() }
    }

    /// Plays a playlist or album from the top, from a chosen song, or shuffled.
    func play(_ item: MusicShelfItem, from track: MPMediaItem? = nil, shuffled: Bool = false) {
        player.shuffleMode = shuffled ? .songs : .off
        let descriptor = MPMusicPlayerMediaItemQueueDescriptor(itemCollection: item.collection)
        if let track, !shuffled { descriptor.startItem = track }
        player.setQueue(with: descriptor)
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
    }

    /// Plays songs from Apple Music's catalog by their IDs (needs an Apple Music subscription).
    func play(storeIDs: [String]) {
        guard !storeIDs.isEmpty else { return }
        player.shuffleMode = .off
        player.setQueue(with: storeIDs)
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.refresh() }
    }

    /// Plays songs from your library, in order.
    func play(collection: MPMediaItemCollection) {
        player.shuffleMode = .off
        player.setQueue(with: collection)
        player.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.refresh() }
    }

    // MARK: Library

    func loadLibrary() {
        guard isAuthorized else { return }
        let size = CGSize(width: 300, height: 300)

        let lists = (MPMediaQuery.playlists().collections ?? []).compactMap { $0 as? MPMediaPlaylist }
        playlists = lists.filter { $0.count > 0 }.prefix(40).map { list in
            MusicShelfItem(
                id: "playlist-\(list.persistentID)",
                kind: .playlist,
                name: list.name ?? "Playlist",
                subtitle: "\(list.count) songs",
                artwork: list.representativeItem?.artwork?.image(at: size),
                collection: list
            )
        }

        let albumCollections = MPMediaQuery.albums().collections ?? []
        let sorted = albumCollections.sorted {
            ($0.representativeItem?.dateAdded ?? .distantPast) > ($1.representativeItem?.dateAdded ?? .distantPast)
        }
        albums = sorted.prefix(40).map { album in
            let item = album.representativeItem
            return MusicShelfItem(
                id: "album-\(item?.albumPersistentID ?? 0)-\(item?.albumTitle ?? "")",
                kind: .album,
                name: item?.albumTitle ?? "Album",
                subtitle: item?.albumArtist ?? item?.artist ?? "",
                artwork: item?.artwork?.image(at: size),
                collection: album
            )
        }
    }
}

/// Looks up album art in Apple's public iTunes Search API.
enum ITunesArtwork {
    private struct Response: Decodable {
        struct Result: Decodable { let artworkUrl100: String? }
        let results: [Result]
    }

    static func find(title: String, artist: String) async -> UIImage? {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = comps?.url,
              let response = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(Response.self, from: response.0),
              let small = decoded.results.first?.artworkUrl100,
              let bigURL = URL(string: small.replacingOccurrences(of: "100x100bb", with: "600x600bb")),
              let image = try? await URLSession.shared.data(from: bigURL) else { return nil }
        return UIImage(data: image.0)
    }
}
