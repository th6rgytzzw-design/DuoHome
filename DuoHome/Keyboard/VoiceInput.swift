import AVFoundation
import Combine
import MediaPlayer
import Speech

/// Voice search (Phase 16d): the mic key on the controller keyboard, or L3 on any keyboard.
///
/// While it listens the mic glows and the words appear in the box as you say them. It stops
/// after a short pause (or L3 again), then the box's search runs as usual; B cancels. Search boxes
/// search when you stop; the Browser's text boxes just get the words.
///
/// Recognition happens on the phone: iOS 26's SpeechAnalyzer with SpeechTranscriber, or
/// SFSpeechRecognizer set to on-device only when that isn't available. Nothing is sent anywhere.
/// Background music and Apple Music go quiet while it listens.
final class VoiceInput: ObservableObject {
    static let shared = VoiceInput()

    enum Phase: Equatable {
        case idle, preparing, listening, finishing
    }

    enum Failure: LocalizedError {
        case noMicrophone, unavailable, notOnDevice

        var errorDescription: String? {
            switch self {
            case .noMicrophone: return "No microphone is available."
            case .unavailable: return "Speech recognition isn't available right now."
            case .notOnDevice: return "This iPhone can't recognize speech in your language without sending it to Apple."
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    /// How loud the microphone is, 0 to 1, for the mic's glow.
    @Published private(set) var level: Double = 0
    /// Bumped when permissions change, so Settings redraws.
    @Published private(set) var permissionRevision = 0

    /// The mic key and L3 (Settings › Voice search). On to start.
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Keys.enabled) }
    }

    private enum Keys {
        static let enabled = "voice.enabled"
    }

    private weak var target: KeyboardModel?
    private var originalText = ""
    private var prefix = ""
    private var finalized = ""
    private var volatileText = ""
    private var submitWhenDone = true
    private var startedAt = Date()
    private var lastChange = Date()
    private var heardSomething = false
    private var silenceTimer: Timer?
    private var finishTimer: DispatchWorkItem?
    private var musicWasPlaying = false
    /// Bumped on every start and teardown, so late callbacks from an earlier session are ignored.
    private var session = 0

    private let engine = AVAudioEngine()
    private var tapInstalled = false
    // iOS 26: SpeechAnalyzer.
    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    // Fallback: SFSpeechRecognizer, on-device only.
    private var legacyRequest: SFSpeechAudioBufferRecognitionRequest?
    private var legacyTask: SFSpeechRecognitionTask?

    /// Stop this long after the words stop changing.
    private static let pause: TimeInterval = 1.6
    /// Give up if nothing's heard for this long.
    private static let nothingHeard: TimeInterval = 8
    private static let longest: TimeInterval = 30

    private init() {
        enabled = UserDefaults.standard.object(forKey: Keys.enabled) as? Bool ?? true
    }

    // MARK: Permissions

    var permissionStatus: String {
        let speech = SFSpeechRecognizer.authorizationStatus()
        let mic = AVAudioApplication.shared.recordPermission
        if speech == .authorized && mic == .granted { return "Allowed" }
        if speech == .denied || mic == .denied { return "Off (turn on in the Settings app)" }
        if speech == .restricted { return "Restricted" }
        return "Asked the first time you use it"
    }

    var needsPermission: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined || AVAudioApplication.shared.recordPermission == .undetermined
    }

    func requestPermissions() {
        Task { @MainActor in
            _ = await self.permissionsGranted()
            self.permissionRevision += 1
        }
    }

    private func permissionsGranted() async -> Bool {
        let speech: Bool = await withCheckedContinuation { continuation in
            let status = SFSpeechRecognizer.authorizationStatus()
            if status == .notDetermined {
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            } else {
                continuation.resume(returning: status == .authorized)
            }
        }
        guard speech else { return false }
        return await withCheckedContinuation { continuation in
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                continuation.resume(returning: true)
            case .denied:
                continuation.resume(returning: false)
            default:
                AVAudioApplication.requestRecordPermission { continuation.resume(returning: $0) }
            }
        }
    }

    // MARK: Starting and stopping

    func isListening(into model: KeyboardModel) -> Bool {
        phase != .idle && target === model
    }

    /// The mic key: start, or stop and search.
    func toggle(for model: KeyboardModel) {
        if isListening(into: model) {
            stop(submit: true)
        } else {
            start(for: model)
        }
    }

    func start(for model: KeyboardModel) {
        guard enabled else {
            Haptics.bump()
            model.voiceMessage = "Voice search is off (Settings › Voice search)."
            return
        }
        if phase != .idle { cancel() }
        session += 1
        let current = session
        target = model
        originalText = model.text
        submitWhenDone = model.voiceSubmits
        prefix = (submitWhenDone || model.text.isEmpty) ? "" : model.text + " "
        finalized = ""
        volatileText = ""
        heardSomething = false
        phase = .preparing
        model.listening = true
        model.voiceMessage = "Getting ready…"
        Haptics.select()
        Task { @MainActor in
            await self.begin(session: current)
        }
    }

    /// Stops listening: with `submit`, the box searches with what was heard.
    func stop(submit: Bool) {
        switch phase {
        case .idle, .finishing:
            return
        case .preparing:
            cancel()
            return
        case .listening:
            break
        }
        phase = .finishing
        submitWhenDone = submitWhenDone && submit
        target?.voiceMessage = "One moment…"
        silenceTimer?.invalidate()
        silenceTimer = nil
        stopEngine()
        let current = session
        if let analyzer {
            inputContinuation?.finish()
            Task { @MainActor in
                try? await analyzer.finalizeAndFinishThroughEndOfInput()
            }
        } else if let legacyRequest {
            legacyRequest.endAudio()
        }
        // In case the recognizer never says it's done.
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.session == current else { return }
            self.complete()
        }
        finishTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    /// B: back to what the box said before.
    func cancel() {
        guard phase != .idle else { return }
        let model = target
        let original = originalText
        tearDown()
        model?.text = original
        model?.moveCursorToEnd()
        model?.voiceMessage = nil
        Haptics.back()
    }

    // MARK: Session

    @MainActor
    private func begin(session current: Int) async {
        guard await permissionsGranted() else {
            fail("Allow the microphone and speech recognition for DuoHome in the Settings app.", session: current)
            return
        }
        guard current == session else { return }
        quietMusic()
        do {
            try configureAudioSession()
            var started = false
            do {
                started = try await startAnalyzer(session: current)
            } catch {
                cleanUpRecognizers()
                started = false
            }
            guard current == session else { return }
            if !started { try startLegacy(session: current) }
            guard current == session else { return }
            phase = .listening
            target?.voiceMessage = "Listening…"
            startedAt = Date()
            lastChange = Date()
            startSilenceTimer(session: current)
        } catch {
            fail("Voice search couldn't start: \(error.localizedDescription)", session: current)
        }
    }

    /// SpeechAnalyzer and SpeechTranscriber (iOS 26). False when your language isn't supported.
    @MainActor
    private func startAnalyzer(session current: Int) async throws -> Bool {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) else { return false }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            target?.voiceMessage = "Getting voice search ready (the first time only)…"
            try await request.downloadAndInstall()
        }
        guard current == session else { return true }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { return false }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.analyzer = analyzer
        inputContinuation = continuation
        resultsTask = Task { @MainActor [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, self.session == current else { return }
                    let text = String(result.text.characters)
                    if result.isFinal {
                        self.finalized += text
                        self.volatileText = ""
                    } else {
                        self.volatileText = text
                    }
                    self.show()
                }
            } catch {
                // Ends the same way as finishing normally.
            }
            self?.recognizerFinished(session: current)
        }
        try await analyzer.start(inputSequence: stream)
        guard current == session else { return true }
        try startEngine(converting: format) { buffer in
            continuation.yield(AnalyzerInput(buffer: buffer))
        }
        return true
    }

    /// SFSpeechRecognizer, on the phone only.
    private func startLegacy(session current: Int) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(),
              recognizer.isAvailable else { throw Failure.unavailable }
        guard recognizer.supportsOnDeviceRecognition else { throw Failure.notOnDevice }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = true
        legacyRequest = request
        legacyTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.session == current else { return }
                if let result {
                    self.volatileText = result.bestTranscription.formattedString
                    self.show()
                    if result.isFinal { self.recognizerFinished(session: current) }
                } else if error != nil {
                    self.recognizerFinished(session: current)
                }
            }
        }
        try startEngine(converting: nil) { buffer in
            request.append(buffer)
        }
    }

    private func recognizerFinished(session current: Int) {
        guard current == session else { return }
        switch phase {
        case .listening:
            // It stopped by itself (an error, or the end of what it can take).
            phase = .finishing
            stopEngine()
            complete()
        case .finishing:
            complete()
        case .idle, .preparing:
            break
        }
    }

    /// The words so far, into the box.
    private func show() {
        let heard = (finalized + volatileText).trimmingCharacters(in: .whitespaces)
        guard let model = target else { return }
        let text = prefix + heard
        if model.text != text {
            model.text = text
            model.moveCursorToEnd()
            lastChange = Date()
            if !heard.isEmpty { heardSomething = true }
        }
    }

    private func complete() {
        guard phase == .finishing else { return }
        let heard = (finalized + volatileText).trimmingCharacters(in: .whitespacesAndNewlines)
        let model = target
        let submit = submitWhenDone
        let original = originalText
        tearDown()
        guard let model else { return }
        if heard.isEmpty {
            model.text = original
            model.moveCursorToEnd()
            model.voiceMessage = "Didn't catch that. Press L3 to try again."
            Haptics.bump()
            return
        }
        model.text = prefix + heard
        model.moveCursorToEnd()
        model.voiceMessage = nil
        Haptics.tick()
        if submit { model.voiceSubmitted.send() }
    }

    private func fail(_ message: String, session current: Int) {
        guard current == session else { return }
        let model = target
        let original = originalText
        tearDown()
        model?.text = original
        model?.voiceMessage = message
        Haptics.bump()
    }

    private func startSilenceTimer(session current: Int) {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self, self.session == current, self.phase == .listening else { return }
            let now = Date()
            if self.heardSomething && now.timeIntervalSince(self.lastChange) > Self.pause {
                self.stop(submit: true)
            } else if !self.heardSomething && now.timeIntervalSince(self.startedAt) > Self.nothingHeard {
                self.stop(submit: false)
            } else if now.timeIntervalSince(self.startedAt) > Self.longest {
                self.stop(submit: true)
            }
        }
    }

    private func tearDown() {
        session += 1
        silenceTimer?.invalidate()
        silenceTimer = nil
        finishTimer?.cancel()
        finishTimer = nil
        stopEngine()
        cleanUpRecognizers()
        AppAudio.useAmbient()
        restoreMusic()
        target?.listening = false
        target = nil
        phase = .idle
        level = 0
    }

    private func cleanUpRecognizers() {
        inputContinuation?.finish()
        inputContinuation = nil
        if let analyzer {
            Task { await analyzer.cancelAndFinishNow() }
        }
        analyzer = nil
        resultsTask?.cancel()
        resultsTask = nil
        legacyTask?.cancel()
        legacyTask = nil
        legacyRequest = nil
    }

    // MARK: Audio

    private func configureAudioSession() throws {
        // Recording only (other audio stops; Apple Music is paused and picked up again by hand).
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: [])
        try audio.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func quietMusic() {
        BackgroundMusic.shared.setHush(.voice, true)
        let player = MPMusicPlayerController.systemMusicPlayer
        musicWasPlaying = player.playbackState == .playing
        if musicWasPlaying { player.pause() }
    }

    private func restoreMusic() {
        BackgroundMusic.shared.setHush(.voice, false)
        guard musicWasPlaying else { return }
        musicWasPlaying = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            MPMusicPlayerController.systemMusicPlayer.play()
        }
    }

    private func startEngine(converting format: AVAudioFormat?, deliver: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw Failure.noMicrophone }
        let converter: AVAudioConverter? = {
            guard let format, !format.isEqual(inputFormat) else { return nil }
            return AVAudioConverter(from: inputFormat, to: format)
        }()
        if tapInstalled { input.removeTap(onBus: 0) }
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            let loudness = VoiceInput.loudness(of: buffer)
            DispatchQueue.main.async { self?.level = loudness }
            if let converter, let format {
                if let converted = VoiceInput.convert(buffer, with: converter, to: format) { deliver(converted) }
            } else {
                deliver(buffer)
            }
        }
        tapInstalled = true
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        if engine.isRunning { engine.stop() }
        if tapInstalled {
            engine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
    }

    private static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, error == nil, output.frameLength > 0 else { return nil }
        return output
    }

    /// 0 (quiet) to 1 (loud), from the buffer's level in decibels.
    private static func loudness(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count { sum += samples[i] * samples[i] }
        let rms = (sum / Float(count)).squareRoot()
        let decibels = 20 * log10(max(rms, 0.000_01))
        return Double(min(max((decibels + 50) / 45, 0), 1))
    }
}
