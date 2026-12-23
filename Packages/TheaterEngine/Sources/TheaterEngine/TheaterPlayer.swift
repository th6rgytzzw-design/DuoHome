import AetherEngine
import AVFoundation
import Combine
import UIKit

/// Plays one movie or episode through Apple's own video and audio path, so Dolby Vision, Dolby
/// Digital Plus Atmos and TrueHD (Atmos included) reach the screen and the AirPods as intended.
@MainActor
public final class TheaterPlayer: ObservableObject {
    public struct Track: Identifiable, Hashable, Sendable {
        public let id: Int
        public let name: String
    }

    public enum Fit: Sendable { case fit, fill, stretch }

    /// The Subtitles list's "Off".
    public static let subtitlesOff = -1

    /// The picture. Add it to any view; the engine swaps what's inside it.
    public var videoView: UIView { surface }

    @Published public private(set) var isPlaying = false
    @Published public private(set) var isBusy = true
    @Published public private(set) var hasPicture = false
    /// Seconds.
    @Published public private(set) var position: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public private(set) var hasEnded = false
    /// Why this video can't go on here. DuoHome then hands it to VLC.
    @Published public private(set) var failure: String?
    /// What's on the screen and in the speakers, like "Dolby Vision" and "TrueHD Atmos (7.1.4)".
    @Published public private(set) var badges: [String] = []

    public let subtitles = TheaterSubtitles()

    private let surface = AetherPlayerView(frame: .zero)
    private var bag = Set<AnyCancellable>()
    private var loadTask: Task<Void, Never>?
    private var restoring = false

    /// AetherEngine wants one engine for the app's lifetime, reused for every title.
    private static let engine: AetherEngine? = {
        guard let engine = try? AetherEngine() else { return nil }
        // DuoHome shows the bare player layer, so nothing else activates the audio session.
        engine.nativeAudioSessionActivationEnabled = true
        // There's no subtitle timing control, so no second read of the file for early cues.
        engine.maximumSubtitleOffsetSeconds = 0
        return engine
    }()
    /// Which player the shared engine is playing for, so one that closes late can't stop the next.
    private static var owner: ObjectIdentifier?

    public init() {
        surface.backgroundColor = .black
    }

    // MARK: Starting and stopping

    /// - Parameter onPhoneScreen: false while DuoHome is on a TV or glasses, where only the system
    ///   knows what the display can show.
    public func start(url: URL, headers: [String: String] = [:], startAt seconds: Double, onPhoneScreen: Bool) {
        guard let engine = Self.engine else {
            failure = "The Dolby player couldn't start."
            return
        }
        loadTask?.cancel()
        Self.owner = ObjectIdentifier(self)
        isBusy = true
        hasPicture = false
        hasEnded = false
        failure = nil
        observe(engine)
        engine.bind(view: surface)

        // The engine only sets the audio session up once, and DuoHome's UI sounds change it between
        // videos, so it's set again for every video.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setSupportsMultichannelContent(true)

        var options = LoadOptions()
        options.httpHeaders = headers
        options.confirmAtmos = true
        // TrueHD Atmos as a 7.1.4 speaker layout, which iOS plays as Spatial Audio.
        options.objectAudioRendering = .render(.l714)
        if onPhoneScreen {
            options.panelPresentsDolbyVision = AVPlayer.availableHDRModes.contains(.dolbyVision)
            options.panelIsInHDRMode = AVPlayer.eligibleForHDRPlayback
        }

        loadTask = Task { @MainActor [weak self] in
            do {
                _ = try await engine.load(url: url, startPosition: seconds > 1 ? seconds : nil, options: options)
                guard let self, Self.owner == ObjectIdentifier(self) else { return }
                self.showForcedSubtitles(engine)
                self.refreshBadges(engine)
            } catch is CancellationError {
                // Closed, or replaced by another video.
            } catch {
                self?.fail(error.localizedDescription)
            }
        }
    }

    public func stop() {
        loadTask?.cancel()
        loadTask = nil
        bag.removeAll()
        subtitles.clear()
        guard Self.owner == ObjectIdentifier(self), let engine = Self.engine else { return }
        Self.owner = nil
        engine.stop()
        engine.unbind(view: surface)
        isPlaying = false
    }

    private func fail(_ message: String) {
        guard failure == nil, !hasEnded else { return }
        failure = message
    }

    /// The engine, while it's playing for this player.
    private var active: AetherEngine? {
        Self.owner == ObjectIdentifier(self) ? Self.engine : nil
    }

    // MARK: Watching the engine

    private func observe(_ engine: AetherEngine) {
        bag.removeAll()
        subtitles.attach(to: engine)

        // Everything here skips the value left over from the last video.
        engine.$state.dropFirst()
            .sink { [weak self] state in
                guard let self else { return }
                self.isPlaying = state == .playing
                switch state {
                case .ended: self.hasEnded = true
                case .error(let message): self.fail(message)
                default: break
                }
            }
            .store(in: &bag)
        engine.$playbackPhase.dropFirst()
            .sink { [weak self] phase in
                guard let self else { return }
                switch phase {
                case .loading, .rebuffering, .stalled, .seeking: self.isBusy = true
                default: self.isBusy = false
                }
            }
            .store(in: &bag)
        engine.$hasFirstFrameReadyForDisplay.dropFirst().removeDuplicates()
            .sink { [weak self] ready in self?.hasPicture = ready }
            .store(in: &bag)
        engine.$duration.dropFirst()
            .sink { [weak self] value in
                if value.isFinite, value > 0 { self?.duration = value }
            }
            .store(in: &bag)
        // The clock ticks ten times a second; twice is plenty for the scrubber.
        engine.clock.$currentTime.dropFirst()
            .throttle(for: .milliseconds(500), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] value in
                guard let self, self.active != nil, value.isFinite else { return }
                self.position = max(0, value)
            }
            .store(in: &bag)
        // The source has sound but none of it can be played: better VLC than a silent movie.
        engine.$audioDelivery.dropFirst()
            .sink { [weak self] delivery in
                if delivery == .droppedNoPipeline { self?.fail("None of its audio can be played here.") }
            }
            .store(in: &bag)

        // Published values change just before they're readable on the engine, so the badges are read a
        // moment later.
        Publishers.MergeMany(
            engine.$videoFormat.map { _ in () }.eraseToAnyPublisher(),
            engine.$audioTracks.map { _ in () }.eraseToAnyPublisher(),
            engine.$activeAudioTrackIndex.map { _ in () }.eraseToAnyPublisher(),
            engine.$audioDelivery.map { _ in () }.eraseToAnyPublisher(),
            engine.diagnostics.$liveTelemetry.map { $0?.objectAudio?.layout }.removeDuplicates()
                .map { _ in () }.eraseToAnyPublisher()
        )
        .debounce(for: .milliseconds(150), scheduler: DispatchQueue.main)
        .sink { [weak self] in
            guard let self, let engine = self.active else { return }
            self.refreshBadges(engine)
        }
        .store(in: &bag)

        // After a while in the background the engine lets go of the video; bring it back, paused.
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.restoreIfNeeded(playing: false) }
            .store(in: &bag)
    }

    @discardableResult
    private func restoreIfNeeded(playing: Bool) -> Bool {
        guard let engine = active, engine.needsForegroundVideoRestore, !restoring else { return false }
        restoring = true
        Task { @MainActor [weak self] in
            do {
                try await engine.reloadAtCurrentPosition { $0.autoplay = playing }
            } catch is CancellationError {
            } catch {
                self?.fail(error.localizedDescription)
            }
            self?.restoring = false
        }
        return true
    }

    // MARK: Transport

    public func togglePause() {
        if restoreIfNeeded(playing: true) { return }
        active?.togglePlayPause()
    }

    public func jump(seconds: Double) {
        guard let engine = active else { return }
        // While a seek is on its way the clock already stands at its target, so presses add up.
        seek(to: engine.clock.currentTime + seconds)
    }

    public func seek(to seconds: Double) {
        guard let engine = active else { return }
        let end = duration > 0 ? duration - 1 : .greatestFiniteMagnitude
        let target = min(max(0, seconds), max(0, end))
        position = target
        Task { @MainActor in await engine.seek(to: target) }
    }

    public func apply(_ fit: Fit) {
        guard let engine = active else { return }
        switch fit {
        case .fit: engine.videoGravity = .resizeAspect
        case .fill: engine.videoGravity = .resizeAspectFill
        case .stretch: engine.videoGravity = .resize
        }
        subtitles.fit = fit
    }

    // MARK: Tracks

    public var audioTracks: [Track] {
        (active?.audioTracks ?? []).map { Track(id: $0.id, name: TrackNames.audio($0)) }
    }

    /// "Off" first, then every subtitle track. Empty when the video has none.
    public var subtitleTracks: [Track] {
        let tracks = active?.subtitleTracks ?? []
        guard !tracks.isEmpty else { return [] }
        return [Track(id: Self.subtitlesOff, name: "Off")]
            + tracks.map { Track(id: $0.id, name: TrackNames.subtitle($0)) }
    }

    public var currentAudio: Int { active?.activeAudioTrackIndex ?? Self.subtitlesOff }

    public var currentSubtitle: Int {
        guard let engine = active, engine.isSubtitleActive else { return Self.subtitlesOff }
        return engine.activeSubtitleTrackIndex ?? Self.subtitlesOff
    }

    public func setAudio(_ id: Int) { active?.selectAudioTrack(index: id) }

    public func setSubtitle(_ id: Int) {
        if id == Self.subtitlesOff { active?.clearSubtitle() } else { active?.selectSubtitleTrack(index: id) }
    }

    /// Signs and foreign dialogue: the forced track in the language that's playing, if there is one.
    private func showForcedSubtitles(_ engine: AetherEngine) {
        guard !engine.isSubtitleActive,
              let audio = engine.audioTracks.first(where: { $0.id == engine.activeAudioTrackIndex }),
              let language = audio.language, !language.isEmpty,
              let forced = engine.subtitleTracks.first(where: { $0.isForced && $0.language == language })
        else { return }
        engine.selectSubtitleTrack(index: forced.id)
    }

    // MARK: Badges

    private func refreshBadges(_ engine: AetherEngine) {
        var list: [String] = []
        switch engine.videoFormat {
        case .dolbyVision: list.append("Dolby Vision")
        case .hdr10Plus: list.append("HDR10+")
        case .hdr10: list.append("HDR10")
        case .hlg: list.append("HLG")
        case .sdr:
            // An HDR video the screen isn't showing in HDR (Low Power Mode, or an SDR display).
            if engine.sourceVideoFormat != .sdr { list.append("SDR") }
        }
        if let track = engine.audioTracks.first(where: { $0.id == engine.activeAudioTrackIndex }) {
            var name = TrackNames.format(track)
            if let layout = engine.diagnostics.liveTelemetry?.objectAudio?.layout {
                name += " (\(layout.rawValue))"
            }
            list.append(name)
        }
        if list != badges { badges = list }
    }
}

// MARK: - Track names

enum TrackNames {
    static func audio(_ track: TrackInfo) -> String {
        var parts = [language(track), format(track)]
        if track.isCommentary { parts.append("Commentary") }
        if track.isVisualImpaired { parts.append("Audio description") }
        return parts.joined(separator: " · ")
    }

    static func subtitle(_ track: TrackInfo) -> String {
        let language = language(track)
        var parts = [language]
        // The engine names an untitled track "ENG (subrip)"; a real title is worth showing.
        let title = track.name.trimmingCharacters(in: .whitespaces)
        if !title.isEmpty, !title.hasSuffix("(\(track.codec))"), title.lowercased() != language.lowercased() {
            parts.append(title)
        }
        let shown = parts.joined(separator: " ").lowercased()
        if track.isForced, !shown.contains("forced") { parts.append("Forced") }
        if track.isHearingImpaired, !shown.contains("sdh") { parts.append("SDH") }
        return parts.joined(separator: " · ")
    }

    /// "TrueHD Atmos 7.1", "Dolby Digital Plus Atmos", "DTS-HD MA 5.1".
    static func format(_ track: TrackInfo) -> String {
        let profile = track.profile ?? ""
        let atmos = track.isAtmos || profile.contains("Atmos")
        var name: String
        switch track.codec.lowercased() {
        case "truehd": name = "TrueHD"
        case "mlp": name = "MLP"
        case "eac3": name = "Dolby Digital Plus"
        case "ac3": name = "Dolby Digital"
        case "dts", "dca": name = profile.contains("MA") ? "DTS-HD MA" : "DTS"
        case "aac": name = "AAC"
        case "flac": name = "FLAC"
        case "opus": name = "Opus"
        case "mp3": name = "MP3"
        case let other: name = other.hasPrefix("pcm") ? "PCM" : other.uppercased()
        }
        if atmos { name += " Atmos" }
        switch track.channels {
        case 1: name += " Mono"
        case 2: name += " Stereo"
        case 6: name += " 5.1"
        case 7: name += " 6.1"
        case 8: name += " 7.1"
        default: break
        }
        return name
    }

    private static func language(_ track: TrackInfo) -> String {
        guard let code = track.language, !code.isEmpty, code != "und" else { return "Unknown language" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code.uppercased()
    }
}
