import AVFoundation
import Combine
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Menu music for while Apple Music is idle: the built-in ambient loop, or your own track from
/// Files. It fades out when Apple Music (or another app) starts playing, a video plays or a game
/// launches, and fades back in when you return. Like the UI sounds, it follows the silent switch.
final class BackgroundMusic: ObservableObject {
    static let shared = BackgroundMusic()

    enum Source: String, CaseIterable, Identifiable {
        case builtIn, custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .builtIn: return "Built-in ambient loop"
            case .custom: return "Your own track"
            }
        }
    }

    /// Reasons to stay quiet. The music plays only while there are none. Apple Music is detected
    /// through iOS's "other audio is playing" signal, which is more reliable than the Music
    /// app's own play state.
    enum Hush: Hashable {
        case otherAudio, video, launch, web
    }

    /// What the music is doing, for Settings › Sound.
    enum Status: Equatable {
        case off, preparing, playing, otherAudio, video, web, game, away, muted
        case failed(String)

        var text: String {
            switch self {
            case .off: return "Off"
            case .preparing: return "Getting the music ready…"
            case .playing: return "Playing"
            case .otherAudio: return "Paused while Apple Music or another app plays"
            case .video: return "Paused while a video plays"
            case .web: return "Paused while a web page plays sound"
            case .game: return "Paused while a game is open"
            case .away: return "Paused while DuoHome is in the background"
            case .muted: return "Volume is at zero"
            case .failed(let message): return message
            }
        }
    }

    @Published var enabled: Bool {
        didSet {
            UserDefaults.standard.set(enabled, forKey: Keys.enabled)
            reload()
        }
    }
    @Published var source: Source {
        didSet {
            UserDefaults.standard.set(source.rawValue, forKey: Keys.source)
            reload()
        }
    }
    /// 0...1
    @Published var volume: Double {
        didSet {
            UserDefaults.standard.set(volume, forKey: Keys.volume)
            applyVolume()
        }
    }
    /// The file name of your imported track, if there is one.
    @Published private(set) var customTrackName: String? = nil
    /// Something for the settings screen to explain, like a track that won't play.
    @Published private(set) var problem: String? = nil
    @Published private(set) var isAudible = false
    @Published private(set) var status: Status = .preparing

    private enum Keys {
        static let enabled = "bgm.enabled"
        static let source = "bgm.source"
        static let volume = "bgm.volume"
        static let custom = "bgm.customFile"
    }

    private let folder: URL
    private let ambientURL: URL

    private var player: AVAudioPlayer?
    private var hushes: Set<Hush> = []
    private var appActive = true
    /// True once we've asked the player to be heard (it may still be fading in).
    private var running = false
    private var started = false
    private var generating = false
    private var fadeTimer: Timer?
    private var launchWork: DispatchWorkItem?
    private var pollTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    private init() {
        let defaults = UserDefaults.standard
        enabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        source = Source(rawValue: defaults.string(forKey: Keys.source) ?? "") ?? .builtIn
        volume = defaults.object(forKey: Keys.volume) as? Double ?? 0.35

        let fm = FileManager.default
        folder = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
            .appendingPathComponent("BackgroundMusic", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        ambientURL = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("duohome-ambient-loop-v1.wav")
        customTrackName = defaults.string(forKey: Keys.custom)
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        pollTimer?.invalidate()
    }

    // MARK: Lifecycle

    /// Call once at launch.
    func start() {
        guard !started else { return }
        started = true
        #if os(iOS)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            self?.handleInterruption(note)
        })
        observers.append(center.addObserver(forName: AVAudioSession.silenceSecondaryAudioHintNotification, object: nil, queue: .main) { [weak self] _ in
            self?.checkOtherAudio()
        })
        #endif
        // The hint notification only arrives while we're playing, so also look now and then.
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in self?.checkOtherAudio() }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
        refreshOtherAudio()
        reload()
    }

    func setAppActive(_ active: Bool) {
        guard active != appActive else { return }
        appActive = active
        if active {
            // Back from a game or another app.
            launchWork?.cancel()
            hushes.remove(.launch)
            refreshOtherAudio()
        }
        evaluate()
    }

    func setHush(_ reason: Hush, _ on: Bool) {
        let changed = on ? hushes.insert(reason).inserted : (hushes.remove(reason) != nil)
        if changed { evaluate() }
    }

    /// A game or app is about to open.
    func willLaunchApp() {
        launchWork?.cancel()
        setHush(.launch, true)
    }

    func didLaunchApp(opened: Bool) {
        guard opened else {
            setHush(.launch, false)
            return
        }
        // If we're still in front a few seconds later, the other app never took over.
        let work = DispatchWorkItem { [weak self] in
            if UIApplication.shared.applicationState == .active { self?.setHush(.launch, false) }
        }
        launchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    // MARK: Your own track

    /// Copies an audio file picked in Files and switches to it.
    @discardableResult
    func importTrack(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard (try? AVAudioPlayer(contentsOf: url)) != nil else {
            problem = "That file can't be played. Try an MP3, M4A, WAV or AIFF file you own."
            return false
        }
        let fm = FileManager.default
        let name = url.lastPathComponent
        let destination = folder.appendingPathComponent(name)
        if let old = customTrackName {
            try? fm.removeItem(at: folder.appendingPathComponent(old))
        }
        try? fm.removeItem(at: destination)
        do {
            try fm.copyItem(at: url, to: destination)
        } catch {
            problem = "Couldn't copy that file. If it's in iCloud Drive, download it first."
            return false
        }
        customTrackName = name
        UserDefaults.standard.set(name, forKey: Keys.custom)
        if source == .custom { reload() } else { source = .custom }
        return true
    }

    private var customTrackURL: URL? {
        guard let name = customTrackName else { return nil }
        let url = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Player

    private func reload() {
        guard started else { return }
        fadeTimer?.invalidate()
        fadeTimer = nil
        player?.stop()
        player = nil
        running = false
        isAudible = false
        problem = nil
        guard enabled else {
            status = .off
            return
        }
        status = .preparing

        if source == .custom {
            if let url = customTrackURL {
                if let custom = try? AVAudioPlayer(contentsOf: url) {
                    attach(custom)
                    return
                }
                problem = "Your track can't be played, so the built-in loop is on instead."
            } else {
                problem = "Choose a track from Files. Until then the built-in loop plays."
            }
        }
        loadBuiltIn()
    }

    /// The built-in loop is generated the first time (about a second, in the background) and
    /// cached after that.
    private func loadBuiltIn() {
        if FileManager.default.fileExists(atPath: ambientURL.path),
           let cached = try? AVAudioPlayer(contentsOf: ambientURL) {
            attach(cached)
            return
        }
        guard !generating else { return }
        generating = true
        let url = ambientURL
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let data = AmbientLoop.render()
            try? data.write(to: url, options: .atomic)
            DispatchQueue.main.async {
                guard let self else { return }
                self.generating = false
                guard self.enabled, self.player == nil else { return }
                self.attach(try? AVAudioPlayer(data: data))
            }
        }
    }

    private func attach(_ newPlayer: AVAudioPlayer?) {
        guard let newPlayer else { return }
        newPlayer.numberOfLoops = -1
        newPlayer.volume = 0
        newPlayer.prepareToPlay()
        player = newPlayer
        running = false
        evaluate()
    }

    private var targetVolume: Float {
        Float(min(max(volume, 0), 1)) * 0.8
    }

    private func applyVolume() {
        guard running else {
            evaluate()
            return
        }
        fade(to: targetVolume, over: 0.2)
        if targetVolume <= 0.001 { evaluate() }
    }

    /// Why the music should be quiet right now, or nil if it should play.
    private var quietReason: Status? {
        if !enabled { return .off }
        if hushes.contains(.launch) { return .game }
        if !appActive { return .away }
        if hushes.contains(.video) { return .video }
        if hushes.contains(.web) { return .web }
        if hushes.contains(.otherAudio) { return .otherAudio }
        if targetVolume <= 0.001 { return .muted }
        return nil
    }

    /// Fades in or out to match what the app is doing.
    private func evaluate() {
        guard let player else {
            isAudible = false
            status = enabled ? .preparing : .off
            return
        }
        if let reason = quietReason {
            status = reason
            guard running else { return }
            running = false
            isAudible = false
            // Quick when leaving the app, gentler otherwise.
            let duration: TimeInterval = (reason == .game || reason == .away) ? 0.35 : 0.9
            fade(to: 0, over: duration) { [weak self] in
                guard let self, !self.running else { return }
                self.player?.pause()
            }
            return
        }

        guard !running else {
            status = .playing
            return
        }
        AppAudio.useAmbient()
        if !player.isPlaying { player.volume = 0 }
        guard player.play() else {
            status = .failed("iOS didn't start the music. It tries again when you come back to DuoHome.")
            return
        }
        running = true
        isAudible = true
        status = .playing
        fade(to: targetVolume, over: 1.6)
    }

    /// Steps the volume on a timer. (AVAudioPlayer's own fade can leave a just-started player
    /// silent.)
    private func fade(to target: Float, over seconds: TimeInterval, then completion: (() -> Void)? = nil) {
        fadeTimer?.invalidate()
        fadeTimer = nil
        guard let player else { return }
        let start = player.volume
        let steps = max(Int(seconds * 30), 1)
        var step = 0
        let timer = Timer(timeInterval: seconds / Double(steps), repeats: true) { [weak self] timer in
            guard let self, let player = self.player else {
                timer.invalidate()
                return
            }
            step += 1
            let progress = Float(step) / Float(steps)
            player.volume = start + (target - start) * progress
            if step >= steps {
                timer.invalidate()
                if self.fadeTimer === timer { self.fadeTimer = nil }
                completion?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    // MARK: Other audio

    /// Something else that isn't mixable is playing (iOS's hint). The Mac has no such signal;
    /// the Mac app's Music phase watches the Music app instead.
    private var otherAudioPlaying: Bool {
        #if os(iOS)
        AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
        #else
        false
        #endif
    }

    private func refreshOtherAudio() {
        if otherAudioPlaying {
            hushes.insert(.otherAudio)
        } else {
            hushes.remove(.otherAudio)
        }
    }

    /// Looks now and again a moment later, since iOS updates the signal with a short delay.
    func recheckOtherAudio() {
        checkOtherAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.checkOtherAudio() }
    }

    /// Apple Music, a podcast app or anything else that isn't mixable is playing.
    private func checkOtherAudio() {
        guard appActive else { return }
        setHush(.otherAudio, otherAudioPlaying)
    }

    #if os(iOS)
    private func handleInterruption(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        switch type {
        case .began:
            fadeTimer?.invalidate()
            fadeTimer = nil
            running = false
            isAudible = false
        case .ended:
            evaluate()
        @unknown default:
            break
        }
    }
    #endif
}
