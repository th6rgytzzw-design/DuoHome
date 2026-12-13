import AVFoundation
import Combine
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import VLCKitSPM

/// How a stream is keeping up, from VLC's counters (read every 2 seconds).
enum StreamHealth: Equatable {
    case ok
    /// Pictures are being dropped: the phone can't decode them in time.
    case droppingFrames
    /// Nothing new on screen for a while: the stream isn't arriving fast enough.
    case stalled

    var label: String? {
        switch self {
        case .ok: return nil
        case .droppingFrames: return "Dropping frames"
        case .stalled: return "Stalled"
        }
    }
}

/// One VLC player with its own video view. Live TV keeps a pool of four: with more than one
/// stream allowed, the next channel starts behind the one on screen and takes over once it
/// plays, the full-screen channel list can preview the highlighted channel, and the quad box
/// plays up to four channels at once.
final class LiveStream {
    let slot: Int
    let player = VLCMediaPlayer()
    let view: UIView
    private(set) var channelID: Int?
    private(set) var startedAt: Date?

    /// Dropped frames or stalls over the last few seconds.
    private(set) var health: StreamHealth = .ok
    /// Megabits a second arriving, over the last couple of seconds.
    private(set) var mbps: Double = 0
    private var sample: (at: Date, displayed: Int32, lost: Int32, bytes: Int32)?
    private var problemUntil: Date?
    /// When the picture stopped moving, while it hasn't moved since.
    private var frozenSince: Date?

    init(slot: Int) {
        self.slot = slot
        #if os(iOS)
        let view = UIView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        #else
        let view = VideoSurfaceView.make()
        #endif
        self.view = view
        player.drawable = view
    }

    /// `caching` is VLC's network buffer in milliseconds: live streams start faster with a
    /// shorter buffer than films, and the quad box's small boxes use a shorter one still.
    func start(_ url: URL, channelID: Int, muted: Bool, caching: Int = 1500) {
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(caching)")
        // Reconnect if the provider drops the connection.
        media.addOption(":http-reconnect")
        player.media = media
        setMuted(muted)
        player.play()
        self.channelID = channelID
        startedAt = Date()
        resetHealth()
    }

    func stop() {
        guard channelID != nil else { return }
        player.stop()
        channelID = nil
        startedAt = nil
        resetHealth()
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

    private func resetHealth() {
        health = .ok
        mbps = 0
        sample = nil
        problemUntil = nil
        frozenSince = nil
    }

    /// Seconds the picture has stood still (0 while it moves).
    var frozenFor: TimeInterval { frozenSince.map { Date().timeIntervalSince($0) } ?? 0 }

    /// Reads VLC's counters every 2 seconds (call it as often as you like): data rate, pictures
    /// shown and pictures lost. A problem stays up for 6 seconds so the warning doesn't flicker.
    func sampleHealth(now: Date) {
        guard channelID != nil, let media = player.media else { return }
        if let last = sample, now.timeIntervalSince(last.at) < 2 { return }
        let stats = media.statistics
        let current = (at: now, displayed: stats.displayedPictures, lost: stats.lostPictures, bytes: stats.readBytes)
        defer { sample = current }
        guard let last = sample else { return }

        let seconds = now.timeIntervalSince(last.at)
        // The byte counter is 32-bit and wraps on long streams; skip that sample.
        let bytes = Int64(current.bytes) - Int64(last.bytes)
        if bytes >= 0, seconds > 0 { mbps = Double(bytes) * 8 / seconds / 1_000_000 }

        let shown = Int(current.displayed) - Int(last.displayed)
        let lost = Int(current.lost) - Int(last.lost)
        var problem = StreamHealth.ok
        // Only once it's been up a while (starting is always a bit rough), and only for streams
        // that have shown pictures (radio has none).
        if isUp, age > 6, current.displayed > 0 {
            if shown <= 0 && lost <= 0 {
                problem = .stalled
                if frozenSince == nil { frozenSince = last.at }
            } else if lost >= 4, lost * 20 > shown + lost {
                problem = .droppingFrames
            }
        }
        if shown > 0 { frozenSince = nil }
        if problem != .ok {
            health = problem
            problemUntil = now.addingTimeInterval(6)
        } else if let until = problemUntil, now < until {
            // Keep showing the last problem for a few seconds.
        } else {
            health = .ok
            problemUntil = nil
        }
    }
}

/// The quad box's layouts.
enum QuadLayout: String, CaseIterable, Identifiable {
    /// Equal boxes: 2×2 with four, a column in portrait.
    case grid
    /// One big box and the rest small down the side (or underneath, in portrait).
    case oneAndThree
    /// Two equal boxes.
    case sideBySide

    var id: String { rawValue }

    /// How many boxes the layout has with this many streams allowed.
    func boxCount(limit: Int) -> Int {
        switch self {
        case .sideBySide: return 2
        case .grid, .oneAndThree: return min(max(limit, 2), LiveTVStore.maxStreams)
        }
    }

    func title(count: Int) -> String {
        switch self {
        case .grid: return count == 4 ? "2×2" : "Grid of \(count)"
        case .oneAndThree: return "1 + \(count - 1)"
        case .sideBySide: return "Side by side"
        }
    }

    var symbol: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .oneAndThree: return "rectangle.leadinghalf.inset.filled"
        case .sideBySide: return "rectangle.split.2x1"
        }
    }

    /// The layouts R3 moves through. With two streams, 1 + 3 is one big box and one small.
    static func available(limit: Int) -> [QuadLayout] {
        limit >= 3 ? [.grid, .oneAndThree, .sideBySide] : [.sideBySide, .oneAndThree]
    }
}

/// One box in the quad box.
struct QuadBox: Identifiable, Equatable {
    /// Stays with the box when it moves (Y swaps it into the big box).
    let id: Int
    var channel: LiveChannel?
    /// The stream this box owns.
    var stream: Int
    /// A spare stream starting the box's new channel behind the old picture.
    var pending: Int?
    /// L1/R1 pick a channel here first; it starts once you stop pressing.
    var upcoming: LiveChannel?
    var buffering = false
    var failed = false
    var health: StreamHealth = .ok
    var retries = 0
    var retryAt: Date?
    /// Restarted with the longer buffer after its picture froze.
    var longBuffer = false
    /// A short note on the box ("Restarted with a longer buffer"), and until when.
    var note: String?
    var noteUntil: Date?
}

/// Live TV playback, shared by the corner preview, full screen and the quad box: full screen
/// just enlarges the preview, on the same player and connection.
///
/// With more than one stream allowed (Settings › Live TV › Streams at once), changing channel
/// starts the new one behind the picture and swaps when it plays, and the full-screen channel
/// list previews the highlighted channel in a second window (A then switches to it at once).
/// With one stream, the old channel stops before the new one starts, and nothing else ever opens
/// a second connection. The quad box plays as many channels as the setting allows, up to four.
final class LivePlayer: ObservableObject {
    enum Mode: Equatable { case off, preview, fullScreen, quad }

    @Published private(set) var mode: Mode = .off
    /// The channel on screen, or about to be. In the quad box, the highlighted box's channel.
    @Published private(set) var channel: LiveChannel?
    @Published private(set) var isBuffering = false
    @Published private(set) var failed = false
    /// Which stream is the picture.
    @Published private(set) var mainIndex = 0
    /// The stream that starts the next channel behind the picture, or previews in the
    /// full-screen channel list.
    @Published private(set) var standbyIndex = 1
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

    // MARK: Quad box state

    /// The boxes on screen, in layout order (the first is the big one in 1 + 3).
    @Published private(set) var quadBoxes: [QuadBox] = []
    @Published private(set) var quadLayout: QuadLayout = .grid
    /// The highlighted box: it has the sound.
    @Published private(set) var quadFocus = 0
    /// The highlighted box is full screen (A); the others keep playing, hidden.
    @Published private(set) var quadZoomed = false
    /// Megabits a second for all the boxes together.
    @Published private(set) var quadMbps: Double = 0
    /// How warm the phone is.
    @Published private(set) var thermal: ProcessInfo.ThermalState = .nominal
    /// Channels from boxes a smaller layout put away, for when a bigger one comes back.
    private var quadSpare: [LiveChannel] = []
    private var nextBoxID = 0
    private var quadStepTask: Task<Void, Never>?
    private var quadStepBox: Int?

    /// The channels ↑/↓ step through in full screen, and the group they came from.
    private(set) var list: [LiveChannel] = []
    private(set) var group: LiveGroup = .all
    /// The channel before this one (Y in full screen).
    private(set) var previous: LiveChannel?
    private var lastFullScreen: LiveChannel?

    let streams = (0..<LiveTVStore.maxStreams).map { LiveStream(slot: $0) }
    weak var store: LiveTVStore?

    private var timer: Timer?
    private var previewTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var recentTask: Task<Void, Never>?
    private var retried = false
    private var fallbackTried = false
    private var suspended: (mode: Mode, channel: LiveChannel?)?
    /// The view the corner preview belongs to (the Live TV list or the TV Guide), and the view
    /// that reported the slot. Switching between them can deliver the new view's appear before
    /// the old one's disappear, so each only clears what's still its own.
    private var previewOwner: String?
    private var slotOwner: String?
    private var fullSize: CGSize = .zero

    var main: LiveStream { streams[mainIndex] }
    var standby: LiveStream { streams[standbyIndex] }
    var isActive: Bool { mode != .off }
    /// Full screen or the quad box: every controller press goes to the player.
    var coversScreen: Bool { mode == .fullScreen || mode == .quad }
    private var streamLimit: Int { store?.streamLimit ?? 1 }
    private var twoStreams: Bool { streamLimit >= 2 }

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
        guard !coversScreen, let channel else { return }
        if mode == .preview, self.channel?.id == channel.id, !failed { return }
        previewTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled, let self, !self.coversScreen, self.previewSlot.width > 1 else { return }
            self.mode = .preview
            self.change(to: channel)
        }
    }

    /// Full screen. If the corner is already showing this channel, it just grows.
    func watch(_ channel: LiveChannel) {
        guard mode != .quad else { return }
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
        quadStepTask?.cancel()
        timer?.invalidate()
        timer = nil
        let wasOn = mode != .off || streams.contains { $0.channelID != nil }
        streams.forEach { $0.stop() }
        pending = nil
        peek = nil
        peekReady = false
        channel = nil
        failed = false
        isBuffering = false
        quadBoxes = []
        quadSpare = []
        quadZoomed = false
        quadMbps = 0
        mode = .off
        if wasOn {
            BackgroundMusic.shared.setHush(.video, false)
            AppAudio.useAmbient()
        }
    }

    /// The app went to the background: let go of the streams, and remember what was on.
    func suspend() {
        guard mode != .off else { return }
        if mode == .quad {
            commitUpcoming()
            saveQuad()
            suspended = (mode: .quad, channel: channel)
        } else if let channel {
            suspended = (mode: mode, channel: Optional(channel))
        } else {
            return
        }
        stop()
    }

    func resume() {
        guard let saved = suspended else { return }
        suspended = nil
        if saved.mode == .quad {
            _ = restoreQuad()
            return
        }
        guard let channel = saved.channel else { return }
        if saved.mode == .preview && previewSlot.width <= 1 { return }
        mode = saved.mode
        change(to: channel)
        if mode == .fullScreen { scheduleRecent(channel) }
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
        let oldIndex = mainIndex
        mainIndex = standbyIndex
        standbyIndex = oldIndex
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
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        BackgroundMusic.shared.setHush(.video, true)
    }

    private func tick() {
        if mode == .quad {
            tickQuad()
            return
        }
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

    /// A channel counts as watched after ten seconds in full screen (or with the sound in the
    /// quad box).
    private func scheduleRecent(_ channel: LiveChannel) {
        recentTask?.cancel()
        recentTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            guard !Task.isCancelled, let self, self.coversScreen, self.channel?.id == channel.id else { return }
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
        if mode == .fullScreen || (mode == .quad && quadZoomed) { applyFit() }
    }

    func applyFit() {
        switch mode {
        case .fullScreen:
            main.player.apply(fit, screen: fullSize)
        case .quad:
            // Boxes always Fit; a box made full screen with A follows the Fit setting.
            for (index, box) in quadBoxes.enumerated() {
                let big = quadZoomed && index == quadFocus
                for slot in [box.stream] + (box.pending.map { [$0] } ?? []) {
                    streams[slot].player.apply(big ? fit : .fit, screen: big ? fullSize : Self.boxShape)
                }
            }
        case .preview, .off:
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

// MARK: - Quad box

extension LivePlayer {
    /// VLC's buffer for a box, in milliseconds. The first build's 1 second froze some channels
    /// (Dec 11, 2026 test), so boxes buffer 3 seconds, and a box whose picture freezes for 8
    /// seconds starts again with 6.
    private static let boxCaching = 3000
    private static let longBoxCaching = 6000

    private func caching(for box: QuadBox) -> Int {
        box.longBuffer ? Self.longBoxCaching : Self.boxCaching
    }
    /// Boxes are 16:9.
    fileprivate static let boxShape = CGSize(width: 16, height: 9)

    private enum QuadKeys {
        static let channels = "live.quad.channels"
        static let layout = "live.quad.layout"
        static let focus = "live.quad.focus"
    }

    var quadLayouts: [QuadLayout] { QuadLayout.available(limit: streamLimit) }

    /// Opens the quad box from full screen. The channel on screen goes in the first box (and
    /// keeps playing), and the other boxes get the channels from your last quad box. Returns
    /// false with only one stream allowed.
    @discardableResult
    func enterQuad() -> Bool {
        guard mode == .fullScreen, streamLimit >= 2, let current = channel else { return false }
        let saved = Self.savedQuad()
        var channels: [LiveChannel?] = [current]
        for id in saved.ids where id != 0 && id != current.id {
            if let found = store?.channel(withID: id), !channels.contains(where: { $0?.id == found.id }) {
                channels.append(found)
            }
        }
        openQuad(channels: channels, layout: saved.layout, focus: 0)
        return true
    }

    /// The quad box as it was before the app went to the background.
    private func restoreQuad() -> Bool {
        guard streamLimit >= 2 else { return false }
        let saved = Self.savedQuad()
        let channels = saved.ids.map { id in id == 0 ? nil : store?.channel(withID: id) }
        guard channels.contains(where: { $0 != nil }) else { return false }
        openQuad(channels: channels, layout: saved.layout, focus: saved.focus)
        return true
    }

    private func openQuad(channels: [LiveChannel?], layout: QuadLayout?, focus: Int) {
        previewTask?.cancel()
        endPeek()
        recentTask?.cancel()
        let layouts = quadLayouts
        let layout = layout.flatMap { layouts.contains($0) ? $0 : nil } ?? layouts[0]
        let count = layout.boxCount(limit: streamLimit)

        // The stream already showing the first channel keeps it, so it doesn't restart.
        var keep: Int?
        if let first = channels.first ?? nil {
            if pending?.id == first.id, standby.channelID == first.id {
                keep = standbyIndex
            } else if main.channelID == first.id {
                keep = mainIndex
            }
        }
        pending = nil
        for stream in streams where stream.slot != keep { stream.stop() }
        var free = streams.indices.filter { $0 != keep }

        var boxes: [QuadBox] = []
        for position in 0..<count {
            let channel = position < channels.count ? channels[position] : nil
            let slot: Int
            if position == 0, let keep {
                slot = keep
            } else {
                slot = free.removeFirst()
            }
            boxes.append(makeBox(channel: channel, stream: slot))
        }
        quadSpare = channels.dropFirst(count).compactMap { $0 }
        quadBoxes = boxes
        quadLayout = layout
        quadFocus = min(max(focus, 0), count - 1)
        quadZoomed = false
        quadMbps = 0
        failed = false
        isBuffering = false
        mode = .quad
        startSession()
        for (position, box) in boxes.enumerated() {
            guard let channel = box.channel else { continue }
            if streams[box.stream].channelID != channel.id {
                startBox(at: position)
            } else {
                quadBoxes[position].buffering = !streams[box.stream].isUp
            }
        }
        applyQuadAudio()
        applyFit()
        syncQuadChannel()
        saveQuad()
    }

    private func makeBox(channel: LiveChannel?, stream: Int) -> QuadBox {
        nextBoxID += 1
        return QuadBox(id: nextBoxID, channel: channel, stream: stream)
    }

    /// B in the quad box: normal full screen on the highlighted box's channel. The other boxes
    /// stop.
    func exitQuad() {
        guard mode == .quad else { return }
        commitUpcoming()
        saveQuad()
        let position: Int?
        if quadBoxes.indices.contains(quadFocus), quadBoxes[quadFocus].channel != nil {
            position = quadFocus
        } else {
            position = quadBoxes.firstIndex(where: { $0.channel != nil })
        }
        guard let position, let channel = quadBoxes[position].channel else {
            stop()
            return
        }
        let box = quadBoxes[position]
        for stream in streams where stream.slot != box.stream && stream.slot != box.pending {
            stream.stop()
        }
        quadBoxes = []
        quadSpare = []
        quadZoomed = false
        quadMbps = 0
        mainIndex = box.stream
        standbyIndex = box.pending ?? (box.stream + 1) % streams.count
        mode = .fullScreen
        if let last = lastFullScreen, last.id != channel.id { previous = last }
        self.channel = channel
        lastFullScreen = channel
        changeCount += 1
        retried = false
        fallbackTried = false
        if box.pending != nil {
            // Its new channel is still starting behind the old picture: full screen takes over
            // and swaps when it plays.
            pending = channel
            failed = false
            isBuffering = true
            main.setMuted(true)
            standby.setMuted(false)
        } else if box.failed || main.channelID != channel.id {
            tune(channel)
        } else {
            pending = nil
            failed = false
            isBuffering = !main.isUp
            main.setMuted(false)
        }
        applyFit()
        scheduleRecent(channel)
    }

    // MARK: Boxes

    /// Moves the highlight (and the sound) to another box.
    func quadSetFocus(_ position: Int) {
        guard mode == .quad, quadBoxes.indices.contains(position), position != quadFocus else { return }
        commitUpcoming()
        quadFocus = position
        if quadZoomed { applyFit() }
        applyQuadAudio()
        syncQuadChannel()
        saveQuad()
    }

    /// A: the highlighted box full screen, and back.
    func quadToggleZoom() {
        guard mode == .quad, quadBoxes.indices.contains(quadFocus) else { return }
        if !quadZoomed && quadBoxes[quadFocus].channel == nil { return }
        quadZoomed.toggle()
        applyFit()
    }

    /// Puts a channel in a box. If it's already in another box, the two boxes trade places
    /// instead, so no channel uses two streams.
    func quadSetChannel(_ channel: LiveChannel, at position: Int) {
        guard mode == .quad, quadBoxes.indices.contains(position) else { return }
        quadBoxes[position].upcoming = nil
        if let other = quadBoxes.firstIndex(where: { $0.channel?.id == channel.id }), other != position {
            quadBoxes.swapAt(other, position)
            if quadFocus == other { quadFocus = position } else if quadFocus == position { quadFocus = other }
            applyQuadAudio()
            syncQuadChannel()
            saveQuad()
            return
        }
        var box = quadBoxes[position]
        let current = streams[box.stream]
        if box.channel?.id == channel.id, !box.failed, box.retryAt == nil, box.pending == nil,
           current.channelID == channel.id {
            return
        }
        box.channel = channel
        box.failed = false
        box.retries = 0
        box.retryAt = nil
        box.health = .ok
        box.longBuffer = false
        box.note = nil
        box.noteUntil = nil
        if let pending = box.pending {
            streams[pending].stop()
            box.pending = nil
        }
        quadBoxes[position] = box
        if current.isUp, let spare = spareStream(), let url = store?.streamURL(for: channel) {
            // A connection to spare: the new channel starts behind the old picture.
            current.setMuted(true)
            streams[spare].start(url, channelID: channel.id, muted: position != quadFocus, caching: caching(for: quadBoxes[position]))
            quadBoxes[position].pending = spare
            quadBoxes[position].buffering = true
        } else {
            startBox(at: position)
        }
        if position == quadFocus { syncQuadChannel() }
        saveQuad()
    }

    /// L1/R1: the highlighted box's next or previous channel, skipping channels already in other
    /// boxes. It steps through the list you came from; when that has nothing else left (a short
    /// Favorites list that's all on screen), through the box channel's own category, then All
    /// Channels. The channel starts once you stop pressing, so stepping doesn't open a stream for
    /// every channel on the way. Returns false when there's no other channel at all.
    @discardableResult
    func quadStep(_ delta: Int) -> Bool {
        guard mode == .quad, quadBoxes.indices.contains(quadFocus) else { return false }
        // Another box still waiting for its channel starts first.
        if let waiting = quadStepBox, waiting != quadBoxes[quadFocus].id { commitUpcoming() }
        let box = quadBoxes[quadFocus]
        let base = box.upcoming ?? box.channel
        let others = Set(quadBoxes.enumerated().compactMap { $0.offset == quadFocus ? nil : $0.element.channel?.id })

        var lists: [[LiveChannel]] = [list.isEmpty ? (store?.channels(in: group) ?? []) : list]
        if let base, let store {
            for id in base.categoryIDs {
                if let category = store.categories.first(where: { $0.id == id }) {
                    lists.append(store.channels(in: .category(category)))
                }
            }
            lists.append(store.channels)
        }
        var source: [LiveChannel] = []
        for candidate in lists {
            let usable = candidate.filter { !others.contains($0.id) }
            if usable.contains(where: { $0.id != base?.id }) {
                source = usable
                break
            }
        }
        guard !source.isEmpty else { return false }

        let count = source.count
        let next: Int
        if let base, let index = source.firstIndex(where: { $0.id == base.id }) {
            next = ((index + delta) % count + count) % count
        } else {
            next = delta > 0 ? 0 : count - 1
        }
        quadBoxes[quadFocus].upcoming = source[next]
        quadStepBox = box.id
        quadStepTask?.cancel()
        quadStepTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self else { return }
            self.commitUpcoming()
        }
        return true
    }

    /// Starts any channel L1/R1 picked and is still waiting.
    private func commitUpcoming() {
        quadStepTask?.cancel()
        quadStepTask = nil
        quadStepBox = nil
        guard mode == .quad else { return }
        for position in quadBoxes.indices {
            if let upcoming = quadBoxes[position].upcoming {
                quadSetChannel(upcoming, at: position)
            }
        }
    }

    /// Y: the highlighted box trades places with the first (the big one in 1 + 3).
    func quadSwapToFirst() {
        guard mode == .quad, quadFocus > 0, quadBoxes.indices.contains(quadFocus) else { return }
        quadBoxes.swapAt(0, quadFocus)
        quadFocus = 0
        saveQuad()
    }

    /// A on a box that couldn't play.
    func quadRetry(at position: Int) {
        guard mode == .quad, quadBoxes.indices.contains(position), quadBoxes[position].channel != nil else { return }
        quadBoxes[position].retries = 0
        startBox(at: position)
    }

    /// R3: the next layout.
    @discardableResult
    func quadCycleLayout() -> QuadLayout {
        let layouts = quadLayouts
        let index = layouts.firstIndex(of: quadLayout) ?? -1
        let next = layouts[(index + 1) % layouts.count]
        setQuadLayout(next)
        return next
    }

    func setQuadLayout(_ layout: QuadLayout) {
        guard mode == .quad, layout != quadLayout else { return }
        commitUpcoming()
        let count = layout.boxCount(limit: streamLimit)
        if count < quadBoxes.count {
            // The highlighted box stays: if it's past the end, it trades places with the last
            // box that does.
            if quadFocus >= count {
                quadBoxes.swapAt(quadFocus, count - 1)
                quadFocus = count - 1
            }
            let removed = quadBoxes[count...]
            for box in removed {
                streams[box.stream].stop()
                if let pending = box.pending { streams[pending].stop() }
            }
            quadSpare = removed.compactMap(\.channel) + quadSpare
            quadBoxes.removeLast(quadBoxes.count - count)
        } else if count > quadBoxes.count {
            // Channels still starting behind a picture start over on their own box's stream, so
            // every new box gets one.
            for position in quadBoxes.indices where quadBoxes[position].pending != nil {
                startBox(at: position)
            }
            let owned = Set(quadBoxes.map(\.stream))
            var free = streams.indices.filter { !owned.contains($0) }
            while quadBoxes.count < count, !free.isEmpty {
                let channel = quadSpare.isEmpty ? nil : quadSpare.removeFirst()
                quadBoxes.append(makeBox(channel: channel, stream: free.removeFirst()))
                if channel != nil { startBox(at: quadBoxes.count - 1) }
            }
        }
        quadLayout = layout
        quadZoomed = false
        applyQuadAudio()
        applyFit()
        syncQuadChannel()
        saveQuad()
    }

    // MARK: Streams

    /// Starts (or restarts) a box's channel on its own stream.
    private func startBox(at position: Int) {
        guard quadBoxes.indices.contains(position) else { return }
        var box = quadBoxes[position]
        if let pending = box.pending {
            streams[pending].stop()
            box.pending = nil
        }
        let stream = streams[box.stream]
        stream.stop()
        box.retryAt = nil
        box.health = .ok
        if let channel = box.channel, let url = store?.streamURL(for: channel) {
            stream.start(url, channelID: channel.id, muted: position != quadFocus, caching: caching(for: box))
            box.failed = false
            box.buffering = true
        } else {
            box.failed = box.channel != nil
            box.buffering = false
        }
        quadBoxes[position] = box
    }

    /// A stream no box owns, if the plan has a connection to spare.
    private func spareStream() -> Int? {
        let running = streams.filter { $0.channelID != nil }.count
        guard running < streamLimit else { return nil }
        let owned = Set(quadBoxes.map(\.stream) + quadBoxes.compactMap(\.pending))
        return streams.indices.first { !owned.contains($0) && streams[$0].channelID == nil }
    }

    /// Only the highlighted box has sound.
    private func applyQuadAudio() {
        for (position, box) in quadBoxes.enumerated() {
            let heard = position == quadFocus
            if let pending = box.pending {
                streams[box.stream].setMuted(true)
                streams[pending].setMuted(!heard)
            } else {
                streams[box.stream].setMuted(!heard)
            }
        }
    }

    /// `channel` follows the highlighted box, for the lists behind and Recently Watched.
    private func syncQuadChannel() {
        let current = quadBoxes.indices.contains(quadFocus) ? quadBoxes[quadFocus].channel : nil
        if current?.id != channel?.id {
            channel = current
            if let current { scheduleRecent(current) }
        }
    }

    private func tickQuad() {
        let now = Date()
        var boxes = quadBoxes
        var refit = false
        for position in boxes.indices {
            var box = boxes[position]
            guard let channel = box.channel else {
                box.buffering = false
                boxes[position] = box
                continue
            }
            let stream = streams[box.stream]
            if let pendingSlot = box.pending {
                let next = streams[pendingSlot]
                if next.isUp {
                    stream.stop()
                    box.stream = pendingSlot
                    box.pending = nil
                    box.buffering = false
                    next.setMuted(position != quadFocus)
                    refit = true
                } else if next.hasFailed || next.age > 20 {
                    // No second connection after all: start it in place of the old picture.
                    next.stop()
                    box.pending = nil
                    stream.stop()
                    if let url = store?.streamURL(for: channel) {
                        stream.start(url, channelID: channel.id, muted: position != quadFocus, caching: caching(for: box))
                        box.buffering = true
                    } else {
                        box.failed = true
                        box.buffering = false
                    }
                }
            } else if let retryAt = box.retryAt {
                if now >= retryAt {
                    box.retryAt = nil
                    if let url = store?.streamURL(for: channel) {
                        stream.start(url, channelID: channel.id, muted: position != quadFocus, caching: caching(for: box))
                        box.buffering = true
                    } else {
                        box.failed = true
                        box.buffering = false
                    }
                }
            } else if !box.failed, stream.channelID != nil {
                let up = stream.isUp
                if box.buffering && up { refit = true }
                box.buffering = !up
                if up && stream.age > 20 { box.retries = 0 }
                if up, stream.frozenFor > 8, let url = store?.streamURL(for: channel) {
                    // The picture has stood still for 8 seconds: start it again with the longer
                    // buffer, which rides out a channel that arrives in fits and starts.
                    box.longBuffer = true
                    stream.stop()
                    stream.start(url, channelID: channel.id, muted: position != quadFocus, caching: caching(for: box))
                    box.buffering = true
                    box.note = "Froze: restarted with a longer buffer"
                    box.noteUntil = now.addingTimeInterval(8)
                } else if stream.hasFailed || (!up && stream.age > 25) {
                    stream.stop()
                    if box.retries < 2 {
                        // A quiet retry or two, a few seconds apart: at the plan's limit the
                        // provider can take a moment to let go of the stream before.
                        box.retries += 1
                        box.retryAt = now.addingTimeInterval(Double(box.retries) * 3)
                        box.buffering = true
                    } else {
                        box.failed = true
                        box.buffering = false
                    }
                }
            }
            if let until = box.noteUntil, now >= until {
                box.note = nil
                box.noteUntil = nil
            }
            let current = streams[box.stream]
            current.sampleHealth(now: now)
            box.health = current.channelID != nil && !box.buffering ? current.health : .ok
            boxes[position] = box
        }
        if boxes != quadBoxes { quadBoxes = boxes }
        if refit { applyFit() }

        let mbps = boxes.reduce(0.0) { total, box in
            total + streams[box.stream].mbps + (box.pending.map { streams[$0].mbps } ?? 0)
        }
        if abs(mbps - quadMbps) > 0.2 { quadMbps = mbps }
        let heat = ProcessInfo.processInfo.thermalState
        if heat != thermal { thermal = heat }
    }

    // MARK: Remembering the last quad box

    private func saveQuad() {
        guard mode == .quad else { return }
        let ids = quadBoxes.map { $0.channel?.id ?? 0 } + quadSpare.map(\.id)
        let defaults = UserDefaults.standard
        defaults.set(Array(ids.prefix(LiveTVStore.maxStreams)), forKey: QuadKeys.channels)
        defaults.set(quadLayout.rawValue, forKey: QuadKeys.layout)
        defaults.set(quadFocus, forKey: QuadKeys.focus)
    }

    private static func savedQuad() -> (ids: [Int], layout: QuadLayout?, focus: Int) {
        let defaults = UserDefaults.standard
        let ids = (defaults.array(forKey: QuadKeys.channels) as? [Int]) ?? []
        let layout = QuadLayout(rawValue: defaults.string(forKey: QuadKeys.layout) ?? "")
        return (ids, layout, defaults.integer(forKey: QuadKeys.focus))
    }
}

// MARK: - Quad box geometry

/// Where the quad box's boxes go. Each box is 16:9; the whole arrangement is centered, so
/// screens of other shapes get thin bars around it.
enum QuadGeometry {
    static let gap: CGFloat = 6
    /// Space kept clear around the boxes.
    static let margin: CGFloat = 4

    static func rects(layout: QuadLayout, count: Int, in bounds: CGRect) -> [CGRect] {
        guard count > 0 else { return [] }
        let area = bounds.insetBy(dx: margin, dy: margin)
        guard area.width > 20, area.height > 20 else { return Array(repeating: .zero, count: count) }
        switch layout {
        case .grid, .sideBySide:
            return grid(count, in: area)
        case .oneAndThree:
            return count < 2 ? grid(count, in: area) : bigAndSmall(count, in: area)
        }
    }

    /// Equal boxes in whichever arrangement (2×2, a column, a row…) makes them biggest.
    private static func grid(_ count: Int, in area: CGRect) -> [CGRect] {
        var best: (width: CGFloat, columns: Int, rows: Int) = (0, 1, count)
        for columns in 1...count {
            let rows = Int((Double(count) / Double(columns)).rounded(.up))
            let byWidth = (area.width - CGFloat(columns - 1) * gap) / CGFloat(columns)
            let byHeight = (area.height - CGFloat(rows - 1) * gap) / CGFloat(rows) * 16 / 9
            let width = min(byWidth, byHeight)
            if width > best.width + 0.5 { best = (width, columns, rows) }
        }
        let width = best.width.rounded(.down)
        let height = (width * 9 / 16).rounded(.down)
        let blockHeight = CGFloat(best.rows) * height + CGFloat(best.rows - 1) * gap
        let top = area.minY + (area.height - blockHeight) / 2
        return (0..<count).map { index in
            let row = index / best.columns
            let inRow = min(best.columns, count - row * best.columns)
            let column = index % best.columns
            let rowWidth = CGFloat(inRow) * width + CGFloat(inRow - 1) * gap
            let left = area.minX + (area.width - rowWidth) / 2
            return CGRect(x: left + CGFloat(column) * (width + gap),
                          y: top + CGFloat(row) * (height + gap),
                          width: width, height: height)
        }
    }

    /// One big box with the others small beside it (down the side, or underneath when that
    /// makes the big box bigger, as in portrait). Small boxes are a third of the big one's
    /// side, however many there are.
    private static func bigAndSmall(_ count: Int, in area: CGRect) -> [CGRect] {
        let small = count - 1
        // Down the side: bigH·16/9 + gap + smallW = width, with smallH = (bigH − 2·gap) / 3.
        let sideBigHeight = min(area.height, ((area.width - gap) * 9 / 16 + 2 * gap / 3) * 3 / 4)
        // Underneath: bigW·9/16 + gap + smallH = height, with smallW = (bigW − 2·gap) / 3.
        let belowBigWidth = min(area.width, ((area.height - gap) * 16 / 9 + 2 * gap / 3) * 3 / 4)
        var rects: [CGRect] = []
        if sideBigHeight * 16 / 9 >= belowBigWidth {
            let bigHeight = sideBigHeight.rounded(.down)
            let bigWidth = (bigHeight * 16 / 9).rounded(.down)
            let smallHeight = ((bigHeight - 2 * gap) / 3).rounded(.down)
            let smallWidth = (smallHeight * 16 / 9).rounded(.down)
            let left = area.minX + (area.width - (bigWidth + gap + smallWidth)) / 2
            let top = area.minY + (area.height - bigHeight) / 2
            rects.append(CGRect(x: left, y: top, width: bigWidth, height: bigHeight))
            let stack = CGFloat(small) * smallHeight + CGFloat(small - 1) * gap
            let stackTop = top + (bigHeight - stack) / 2
            for index in 0..<small {
                rects.append(CGRect(x: left + bigWidth + gap, y: stackTop + CGFloat(index) * (smallHeight + gap),
                                    width: smallWidth, height: smallHeight))
            }
        } else {
            let bigWidth = belowBigWidth.rounded(.down)
            let bigHeight = (bigWidth * 9 / 16).rounded(.down)
            let smallWidth = ((bigWidth - 2 * gap) / 3).rounded(.down)
            let smallHeight = (smallWidth * 9 / 16).rounded(.down)
            let top = area.minY + (area.height - (bigHeight + gap + smallHeight)) / 2
            let left = area.minX + (area.width - bigWidth) / 2
            rects.append(CGRect(x: left, y: top, width: bigWidth, height: bigHeight))
            let row = CGFloat(small) * smallWidth + CGFloat(small - 1) * gap
            let rowLeft = left + (bigWidth - row) / 2
            for index in 0..<small {
                rects.append(CGRect(x: rowLeft + CGFloat(index) * (smallWidth + gap), y: top + bigHeight + gap,
                                    width: smallWidth, height: smallHeight))
            }
        }
        return rects
    }
}
