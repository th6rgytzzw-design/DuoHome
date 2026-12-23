import Combine
import TheaterEngine
import UIKit

/// What the movie player screen talks to. TorBox movies and episodes (streamed or downloaded) play in
/// the Dolby player (TheaterEngine: Dolby Atmos, TrueHD, Dolby Vision), and VLC takes over by itself,
/// at the same spot, when that player can't handle a file. Live TV doesn't use this; it stays on VLC.
@MainActor
final class MoviePlayback: ObservableObject {
    enum Player: Equatable {
        case dolby, vlc

        var title: String { self == .dolby ? "Dolby" : "VLC" }
        var other: Player { self == .dolby ? .vlc : .dolby }
    }

    /// Settings › Watch › Dolby player. On unless it's been turned off.
    static let dolbyKey = "player.dolby"
    static var prefersDolby: Bool { UserDefaults.standard.object(forKey: dolbyKey) as? Bool ?? true }

    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = true
    @Published private(set) var positionMs = 0
    @Published private(set) var lengthMs = 0
    @Published private(set) var ended = false
    @Published private(set) var failed = false
    /// Which player this video is in right now.
    @Published private(set) var player: Player = MoviePlayback.prefersDolby ? .dolby : .vlc
    /// "Dolby Vision", "TrueHD Atmos 7.1"… Empty in VLC.
    @Published private(set) var badges: [String] = []
    /// Something to tell the viewer, like VLC taking over.
    @Published private(set) var notice: String?

    /// Holds whichever player's picture is showing.
    let videoView: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        view.clipsToBounds = true
        return view
    }()

    /// The Dolby player's subtitles, which DuoHome draws. VLC draws its own into the picture.
    var subtitles: TheaterSubtitles? { player == .dolby ? dolby?.subtitles : nil }

    private var dolby: TheaterPlayer?
    private var vlc: VLCPlayback?
    private var bag = Set<AnyCancellable>()
    private var watchdog: Task<Void, Never>?
    private var url: URL?
    private var startedAt: Double = 0
    private var fit: VideoFit = .fit
    private var screen: CGSize = .zero

    // MARK: Starting

    func start(url: URL, startAt seconds: Double) {
        self.url = url
        play(in: player, at: seconds)
    }

    /// The other player, from the same spot.
    func switchPlayer() {
        guard url != nil else { return }
        let spot = spotNow
        play(in: player.other, at: spot)
        notice = player == .dolby ? "Dolby player" : "VLC player"
    }

    private var spotNow: Double { positionMs > 0 ? Double(positionMs) / 1000 : startedAt }

    private func play(in next: Player, at seconds: Double) {
        guard let url else { return }
        tearDown()
        player = next
        startedAt = seconds
        isPlaying = false
        isBuffering = true
        ended = false
        failed = false
        badges = []
        notice = nil
        positionMs = Int(seconds * 1000)
        switch next {
        case .dolby: startDolby(url: url, at: seconds)
        case .vlc: startVLC(url: url, at: seconds)
        }
        apply(fit, screen: screen)
    }

    private func startDolby(url: URL, at seconds: Double) {
        let theater = TheaterPlayer()
        dolby = theater
        show(theater.videoView)

        theater.$isPlaying.removeDuplicates()
            .sink { [weak self] in self?.isPlaying = $0 }.store(in: &bag)
        theater.$isBusy.combineLatest(theater.$hasPicture).map { busy, picture in busy || !picture }
            .removeDuplicates()
            .sink { [weak self] in self?.isBuffering = $0 }.store(in: &bag)
        // The clock reads 0 until the video is up; the spot it's starting from stays until then.
        theater.$position.dropFirst().removeDuplicates()
            .sink { [weak self, weak theater] value in
                guard let self, theater?.hasPicture == true || value > 0 else { return }
                self.positionMs = Int(value * 1000)
            }.store(in: &bag)
        theater.$duration.removeDuplicates()
            .sink { [weak self] value in
                if value > 0 { self?.lengthMs = Int(value * 1000) }
            }.store(in: &bag)
        theater.$badges.removeDuplicates()
            .sink { [weak self] in self?.badges = $0 }.store(in: &bag)
        theater.$hasEnded.filter { $0 }
            .sink { [weak self] _ in self?.ended = true }.store(in: &bag)
        theater.$hasPicture.filter { $0 }.first()
            .sink { [weak self] _ in self?.watchdog?.cancel() }.store(in: &bag)
        // A moment later, so this player isn't taken down in the middle of its own update.
        theater.$failure.compactMap { $0 }.first().receive(on: DispatchQueue.main)
            .sink { [weak self] reason in self?.fallBackToVLC(reason) }.store(in: &bag)

        // The Dolby player takes a login as a header, not inside the link.
        let (plain, headers) = Self.splitLogin(url)
        theater.start(url: plain, headers: headers, startAt: seconds,
                      onPhoneScreen: !ExternalDisplay.shared.isShowingOnDisplay)

        watchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000_000)
            guard !Task.isCancelled, let self, self.dolby === theater, !theater.hasPicture else { return }
            self.fallBackToVLC("It took too long to start.")
        }
    }

    private func startVLC(url: URL, at seconds: Double) {
        let plain = VLCPlayback()
        vlc = plain
        show(plain.videoView)
        plain.$isPlaying.sink { [weak self] in self?.isPlaying = $0 }.store(in: &bag)
        plain.$isBuffering.sink { [weak self] in self?.isBuffering = $0 }.store(in: &bag)
        plain.$positionMs.dropFirst().sink { [weak self] in self?.positionMs = $0 }.store(in: &bag)
        plain.$lengthMs.sink { [weak self] in
            if $0 > 0 { self?.lengthMs = $0 }
        }.store(in: &bag)
        plain.$ended.filter { $0 }.sink { [weak self] _ in self?.ended = true }.store(in: &bag)
        plain.$failed.filter { $0 }.sink { [weak self] _ in self?.failed = true }.store(in: &bag)
        plain.start(url: url, startAt: seconds)
    }

    private func fallBackToVLC(_ reason: String) {
        guard player == .dolby, !ended else { return }
        print("Dolby player gave up: \(reason)")
        play(in: .vlc, at: spotNow)
        notice = "The Dolby player couldn't play this, so VLC is"
    }

    private func show(_ view: UIView) {
        videoView.subviews.forEach { $0.removeFromSuperview() }
        view.frame = videoView.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        videoView.addSubview(view)
    }

    /// `https://user:password@host/file` as a plain link and a Basic login header.
    private static func splitLogin(_ url: URL) -> (URL, [String: String]) {
        guard !url.isFileURL, let user = url.user(percentEncoded: false),
              let password = url.password(percentEncoded: false),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return (url, [:]) }
        parts.user = nil
        parts.password = nil
        guard let plain = parts.url else { return (url, [:]) }
        let login = Data("\(user):\(password)".utf8).base64EncodedString()
        return (plain, ["Authorization": "Basic \(login)"])
    }

    // MARK: Controls

    func togglePause() {
        if let dolby { dolby.togglePause() } else { vlc?.togglePause() }
    }

    func jump(seconds: Int) {
        if let dolby { dolby.jump(seconds: Double(seconds)) } else { vlc?.jump(seconds: seconds) }
    }

    func seek(toFraction fraction: Double) {
        if let dolby {
            dolby.seek(to: min(max(fraction, 0), 0.999) * Double(lengthMs) / 1000)
        } else {
            vlc?.seek(toFraction: fraction)
        }
    }

    func apply(_ fit: VideoFit, screen: CGSize) {
        self.fit = fit
        self.screen = screen
        if let dolby {
            switch fit {
            case .fit: dolby.apply(.fit)
            case .fill: dolby.apply(.fill)
            case .stretch: dolby.apply(.stretch)
            }
        } else {
            vlc?.apply(fit, screen: screen)
        }
    }

    // MARK: Tracks

    var audioTracks: [TrackOption] {
        if let dolby { return dolby.audioTracks.map { TrackOption(id: Int32($0.id), name: $0.name) } }
        return vlc?.audioTracks ?? []
    }

    var subtitleTracks: [TrackOption] {
        if let dolby { return dolby.subtitleTracks.map { TrackOption(id: Int32($0.id), name: $0.name) } }
        return vlc?.subtitleTracks ?? []
    }

    var currentAudio: Int32 {
        if let dolby { return Int32(dolby.currentAudio) }
        return vlc?.currentAudio ?? -1
    }

    var currentSubtitle: Int32 {
        if let dolby { return Int32(dolby.currentSubtitle) }
        return vlc?.currentSubtitle ?? -1
    }

    func setAudio(_ id: Int32) {
        if let dolby { dolby.setAudio(Int(id)) } else { vlc?.setAudio(id) }
    }

    func setSubtitle(_ id: Int32) {
        if let dolby { dolby.setSubtitle(Int(id)) } else { vlc?.setSubtitle(id) }
    }

    // MARK: Stopping

    func stop() {
        guard dolby != nil || vlc != nil else { return }
        tearDown()
        isPlaying = false
        // Back to the mixable session UI sounds and background music use.
        AppAudio.useAmbient()
    }

    private func tearDown() {
        watchdog?.cancel()
        watchdog = nil
        bag.removeAll()
        dolby?.stop()
        dolby = nil
        vlc?.stop()
        vlc = nil
    }
}
