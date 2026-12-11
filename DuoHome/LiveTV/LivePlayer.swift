import AVFoundation
import Combine
import SwiftUI
import UIKit
import VLCKitSPM

/// One VLC player with its own video view. Live TV keeps two of them: with two streams allowed,
/// the next channel starts behind the one on screen and takes over once it plays, and the
/// full-screen channel list can preview the highlighted channel.
final class LiveStream {
    let slot: Int
    let player = VLCMediaPlayer()
    let view: UIView
    private(set) var channelID: Int?
    private(set) var startedAt: Date?

    init(slot: Int) {
        self.slot = slot
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        self.view = view
        player.drawable = view
    }

    func start(_ url: URL, channelID: Int, muted: Bool) {
        let media = VLCMedia(url: url)
        // Live streams start faster with a shorter buffer than films; reconnect if the provider
        // drops the connection.
        media.addOption(":network-caching=1500")
        media.addOption(":http-reconnect")
        player.media = media
        setMuted(muted)
        player.play()
        self.channelID = channelID
        startedAt = Date()
    }

    func stop() {
        guard channelID != nil else { return }
        player.stop()
        channelID = nil
        startedAt = nil
    }

    func setMuted(_ muted: Bool) {
        if let audio = player.audio as VLCAudio? {
            audio.volume = muted ? 0 : 100
        }
    }

    /// Seconds since it was asked to start.
    var age: TimeInterval { startedAt.map { Date().timeIntervalSince($0) } ?? 0 }

    /// Playing, with the clock moving (or playing for a few seconds).
    var isUp: Bool {
        guard channelID != nil, player.isPlaying else { return false }
        return player.time.intValue > 0 || age > 6
    }

    var hasFailed: Bool {
        guard channelID != nil else { return false }
        switch player.state {
        case .error, .ended: return true
        case .stopped: return age > 3
        default: return false
        }
    }
}

/// Live TV playback, shared by the corner preview and full screen: full screen just enlarges the
/// preview, on the same player and connection.
///
/// With two streams allowed (Settings › Live TV), changing channel starts the new one behind the
/// picture and swaps when it plays, and the full-screen channel list previews the highlighted
/// channel in a second window (A then switches to it at once). With one stream, the old channel
/// stops before the new one starts, and nothing else ever opens a second connection.
final class LivePlayer: ObservableObject {
    enum Mode: Equatable { case off, preview, fullScreen }

    @Published private(set) var mode: Mode = .off
    /// The channel on screen, or about to be.
    @Published private(set) var channel: LiveChannel?
    @Published private(set) var isBuffering = false
    @Published private(set) var failed = false
    /// Which of the two streams is the picture.
    @Published private(set) var mainIndex = 0
    /// A channel starting behind the picture (two streams).
    @Published private(set) var pending: LiveChannel?
    /// The full-screen channel list's preview of the highlighted channel (two streams).
    @Published private(set) var peek: LiveChannel?
    @Published private(set) var peekReady = false
    /// Goes up on every channel change, so the full-screen banner can show itself.
    @Published private(set) var changeCount = 0
    /// Where the corner preview sits, in the root view's coordinates. Zero when no list with a
    /// preview is showing.
    @Published private(set) var previewSlot: CGRect = .zero {
        didSet {
            if mode == .preview && previewSlot.size != oldValue.size { applyFit() }
        }
    }
    /// Where the full-screen channel list's preview sits.
    @Published var peekSlot: CGRect = .zero

    /// The channels ↑/↓ step through in full screen, and the group they came from.
    private(set) var list: [LiveChannel] = []
    private(set) var group: LiveGroup = .all
    /// The channel before this one (Y in full screen).
    private(set) var previous: LiveChannel?
    private var lastFullScreen: LiveChannel?

    let streams = [LiveStream(slot: 0), LiveStream(slot: 1)]
    weak var store: LiveTVStore?

    private var timer: Timer?
    private var previewTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var recentTask: Task<Void, Never>?
    private var retried = false
    private var fallbackTried = false
    private var suspended: (mode: Mode, channel: LiveChannel)?
    /// The view the corner preview belongs to (the Live TV list or the TV Guide), and the view
    /// that reported the slot. Switching between them can deliver the new view's appear before
    /// the old one's disappear, so each only clears what's still its own.
    private var previewOwner: String?
    private var slotOwner: String?
    private var fullSize: CGSize = .zero

    var main: LiveStream { streams[mainIndex] }
    var standby: LiveStream { streams[1 - mainIndex] }
    var isActive: Bool { mode != .off }
    private var twoStreams: Bool { store?.allowsTwoStreams ?? false }

    // MARK: Lists

    func setList(_ channels: [LiveChannel], group: LiveGroup) {
        list = channels
        self.group = group
    }

    // MARK: Preview and full screen

    func setPreviewSlot(_ rect: CGRect, owner: String) {
        slotOwner = owner
        if previewSlot != rect { previewSlot = rect }
    }

    func clearPreviewSlot(owner: String) {
        guard slotOwner == owner else { return }
        slotOwner = nil
        previewSlot = .zero
    }

    /// Plays a channel in the corner after a short pause, so moving quickly through a list
    /// doesn't start every channel on the way.
    func preview(_ channel: LiveChannel?, owner: String) {
        previewOwner = owner
        previewTask?.cancel()
        guard mode != .fullScreen, let channel else { return }
        if mode == .preview, self.channel?.id == channel.id, !failed { return }
        previewTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self, self.mode != .fullScreen, self.previewSlot.width > 1 else { return }
            self.mode = .preview
            self.change(to: channel)
        }
    }

    /// Full screen. If the corner is already showing this channel, it just grows.
    func watch(_ channel: LiveChannel) {
        previewTask?.cancel()
        let showing = self.channel?.id == channel.id && !failed && (main.channelID != nil || pending != nil)
        if !showing { change(to: channel) }
        enterFullScreen()
    }

    private func enterFullScreen() {
        guard let channel else { return }
        if mode != .fullScreen {
            if let last = lastFullScreen, last.id != channel.id { previous = last }
            mode = .fullScreen
            applyFit()
        }
        lastFullScreen = channel
        scheduleRecent(channel)
    }

    /// B in full screen: back to the corner if a list is showing it, otherwise off.
    func exitFullScreen() {
        endPeek()
        guard mode == .fullScreen else { return }
        recentTask?.cancel()
        if previewSlot.width > 1 {
            mode = .preview
            applyFit()
        } else {
            stop()
        }
    }

    /// The list with the corner preview went away (if the preview is still its own).
    func stopPreview(owner: String) {
        guard previewOwner == owner else { return }
        previewTask?.cancel()
        if mode == .preview { stop() }
    }

    func stop() {
        previewTask?.cancel()
        peekTask?.cancel()
        recentTask?.cancel()
        timer?.invalidate()
        timer = nil
        let wasOn = mode != .off || main.channelID != nil || standby.channelID != nil
        streams.forEach { $0.stop() }
        pending = nil
        peek = nil
        peekReady = false
        channel = nil
        failed = false
        isBuffering = false
        mode = .off
        if wasOn {
            BackgroundMusic.shared.setHush(.video, false)
            AppAudio.useAmbient()
        }
    }

    /// The app went to the background: let go of the stream, and remember what was on.
    func suspend() {
        guard mode != .off, let channel else { return }
        suspended = (mode, channel)
        stop()
    }

    func resume() {
        guard let saved = suspended else { return }
        suspended = nil
        if saved.mode == .preview && previewSlot.width <= 1 { return }
        mode = saved.mode
        change(to: saved.channel)
        if mode == .fullScreen { scheduleRecent(saved.channel) }
    }

    // MARK: Changing channel

    /// ↑/↓ or L1/R1 in full screen: the next or previous channel in the list, wrapping around.
    func step(_ delta: Int) {
        guard !list.isEmpty else { return }
        let count = list.count
        let next: Int
        if let current = channel, let index = list.firstIndex(where: { $0.id == current.id }) {
            next = ((index + delta) % count + count) % count
        } else {
            next = delta > 0 ? 0 : count - 1
        }
        change(to: list[next])
    }

    /// Y in full screen: back to the channel before.
    @discardableResult
    func lastChannel() -> Bool {
        guard let previous, previous.id != channel?.id else { return false }
        change(to: previous)
        return true
    }

    /// A on a channel in the full-screen list. If it's the one being previewed, it takes over
    /// straight away.
    func choose(_ channel: LiveChannel) {
        if peek?.id == channel.id, standby.channelID == channel.id, standby.isUp {
            if let old = self.channel, old.id != channel.id { previous = old }
            peekTask?.cancel()
            peek = nil
            peekReady = false
            self.channel = channel
            changeCount += 1
            lastFullScreen = channel
            scheduleRecent(channel)
            swapToStandby()
        } else if channel.id != self.channel?.id || failed {
            change(to: channel)
        }
    }

    /// Try the same channel again after it failed.
    func retry() {
        guard let channel else { return }
        tune(channel)
    }

    private func change(to channel: LiveChannel) {
        if mode == .fullScreen, let old = self.channel, old.id != channel.id {
            previous = old
            lastFullScreen = channel
            scheduleRecent(channel)
        }
        self.channel = channel
        changeCount += 1
        tune(channel)
    }

    private func tune(_ channel: LiveChannel) {
        endPeek()
        retried = false
        fallbackTried = false
        guard let url = store?.streamURL(for: channel) else {
            streams.forEach { $0.stop() }
            pending = nil
            failed = true
            isBuffering = false
            return
        }
        failed = false
        isBuffering = true
        startSession()
        if twoStreams, main.isUp {
            // The new channel starts behind the picture; the old one goes quiet and stays up
            // until the new one plays.
            main.setMuted(true)
            standby.stop()
            standby.start(url, channelID: channel.id, muted: false)
            pending = channel
        } else {
            pending = nil
            standby.stop()
            main.stop()
            main.start(url, channelID: channel.id, muted: false)
        }
    }

    private func swapToStandby() {
        let old = main
        mainIndex = 1 - mainIndex
        main.setMuted(false)
        old.stop()
        pending = nil
        failed = false
        isBuffering = !main.isUp
        applyFit()
    }

    private func startSession() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        // Sound even with the silent switch on, like the video player.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        BackgroundMusic.shared.setHush(.video, true)
    }

    private func tick() {
        if let pending {
            if standby.isUp {
                swapToStandby()
            } else if standby.hasFailed || standby.age > 20 {
                // The provider may not allow a second stream after all: try once with one.
                standby.stop()
                self.pending = nil
                if !fallbackTried, let url = store?.streamURL(for: pending) {
                    fallbackTried = true
                    main.stop()
                    main.start(url, channelID: pending.id, muted: false)
                } else {
                    main.stop()
                    failed = true
                    isBuffering = false
                }
            }
        } else if main.channelID != nil {
            let up = main.isUp
            if isBuffering == up {
                isBuffering = !up
                if up { applyFit() }
            }
            if up && main.age > 20 { retried = false }
            if main.hasFailed || (!up && main.age > 25) {
                if !retried, let channel, let url = store?.streamURL(for: channel) {
                    // One quiet retry (a dropped connection, a slow start).
                    retried = true
                    main.stop()
                    main.start(url, channelID: channel.id, muted: false)
                } else if !failed {
                    main.stop()
                    failed = true
                    isBuffering = false
                }
            }
        }
        if peek != nil {
            let ready = standby.isUp
            if peekReady != ready { peekReady = ready }
            if standby.hasFailed {
                standby.stop()
                peek = nil
                peekReady = false
            }
        }
    }

    // MARK: Preview in the full-screen list (two streams)

    /// Starts previewing the highlighted channel after a short pause. Nothing happens with one
    /// stream, or for the channel already on screen.
    func showPeek(_ channel: LiveChannel?) {
        peekTask?.cancel()
        guard twoStreams, mode == .fullScreen, pending == nil,
              let channel, channel.id != self.channel?.id else {
            endPeek()
            return
        }
        if peek?.id == channel.id { return }
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled, let self else { return }
            self.beginPeek(channel)
        }
    }

    private func beginPeek(_ channel: LiveChannel) {
        guard mode == .fullScreen, pending == nil, let url = store?.streamURL(for: channel) else { return }
        standby.stop()
        standby.start(url, channelID: channel.id, muted: true)
        peek = channel
        peekReady = false
        startSession()
    }

    func endPeek() {
        peekTask?.cancel()
        peekTask = nil
        guard peek != nil else { return }
        standby.stop()
        peek = nil
        peekReady = false
    }

    // MARK: Recently watched

    /// A channel counts as watched after ten seconds in full screen.
    private func scheduleRecent(_ channel: LiveChannel) {
        recentTask?.cancel()
        recentTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, self.mode == .fullScreen, self.channel?.id == channel.id else { return }
            self.store?.addRecent(channel)
        }
    }

    // MARK: Picture and tracks

    var fit: VideoFit {
        VideoFit(rawValue: UserDefaults.standard.string(forKey: "player.videoFit") ?? "") ?? .fit
    }

    /// The full-screen size, for Fill and Stretch.
    func setFullSize(_ size: CGSize) {
        guard size != fullSize else { return }
        fullSize = size
        if mode == .fullScreen { applyFit() }
    }

    func applyFit() {
        if mode == .fullScreen {
            main.player.apply(fit, screen: fullSize)
        } else {
            main.player.apply(.fit, screen: previewSlot.size)
        }
    }

    /// Fit → Fill → Stretch, shared with the video player.
    @discardableResult
    func cycleFit() -> VideoFit {
        let next = fit.next
        UserDefaults.standard.set(next.rawValue, forKey: "player.videoFit")
        applyFit()
        return next
    }

    var audioTracks: [TrackOption] {
        let ids = (main.player.audioTrackIndexes as? [NSNumber]) ?? []
        let names = (main.player.audioTrackNames as? [String]) ?? []
        return zip(ids, names).map { TrackOption(id: $0.int32Value, name: $1) }.filter { $0.id >= 0 }
    }

    var subtitleTracks: [TrackOption] {
        let ids = (main.player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        let names = (main.player.videoSubTitlesNames as? [String]) ?? []
        return zip(ids, names).map { TrackOption(id: $0.int32Value, name: $1) }
    }

    var currentAudio: Int32 { main.player.currentAudioTrackIndex }
    var currentSubtitle: Int32 { main.player.currentVideoSubTitleIndex }

    func setAudio(_ id: Int32) { main.player.currentAudioTrackIndex = id }
    func setSubtitle(_ id: Int32) { main.player.currentVideoSubTitleIndex = id }
}
