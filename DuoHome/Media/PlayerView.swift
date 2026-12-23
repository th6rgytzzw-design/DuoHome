import AVFoundation
import Combine
import SwiftUI
import TheaterEngine
import UIKit
import VLCKitSPM

struct TrackOption: Identifiable, Hashable {
    let id: Int32
    let name: String
}

/// How the picture fills the screen.
enum VideoFit: String, CaseIterable {
    case fit, fill, stretch

    var title: String {
        switch self {
        case .fit: return "Fit"
        case .fill: return "Fill"
        case .stretch: return "Stretch"
        }
    }

    var symbol: String {
        switch self {
        case .fit: return "rectangle.arrowtriangle.2.inward"
        case .fill: return "rectangle.arrowtriangle.2.outward"
        case .stretch: return "arrow.left.and.right.square"
        }
    }

    var detail: String {
        switch self {
        case .fit: return "Whole picture"
        case .fill: return "Crop to the screen"
        case .stretch: return "Stretch to the screen"
        }
    }

    var next: VideoFit {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

/// Wraps VLC's player (MKV, HEVC, DTS, TrueHD, embedded subtitles all work) and polls its state.
/// Movies and shows use it when the Dolby player is off or can't play a file (see MoviePlayback).
final class VLCPlayback: ObservableObject {
    let player = VLCMediaPlayer()
    let videoView: UIView = {
        let view = UIView()
        view.backgroundColor = .black
        return view
    }()

    @Published private(set) var isPlaying = false
    @Published private(set) var isBuffering = true
    @Published private(set) var positionMs: Int = 0
    @Published private(set) var lengthMs: Int = 0
    @Published private(set) var ended = false
    @Published private(set) var failed = false

    private var timer: Timer?

    init() {
        player.drawable = videoView
    }

    deinit {
        timer?.invalidate()
    }

    func start(url: URL, startAt seconds: Double) {
        // Play sound even with the silent switch on, like other video apps.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=3000")
        if seconds > 1 {
            media.addOption(":start-time=\(Int(seconds))")
        }
        player.media = media
        player.play()
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let playing = player.isPlaying
        if isPlaying != playing { isPlaying = playing }
        let time = Int(player.time.intValue)
        if time != positionMs { positionMs = time }
        if let media = player.media {
            let length = Int(media.length.intValue)
            if length > 0, length != lengthMs { lengthMs = length }
        }
        switch player.state {
        case .opening, .buffering:
            isBuffering = !playing || positionMs == 0
        case .ended:
            isBuffering = false
            if !ended { ended = true }
        case .error:
            isBuffering = false
            if !failed { failed = true }
        default:
            isBuffering = false
        }
    }

    func togglePause() {
        if player.isPlaying { player.pause() } else { player.play() }
    }

    func jump(seconds: Int) {
        if seconds >= 0 { player.jumpForward(Int32(seconds)) } else { player.jumpBackward(Int32(-seconds)) }
    }

    func seek(toFraction fraction: Double) {
        player.position = Float(min(max(fraction, 0), 0.999))
    }

    var audioTracks: [TrackOption] {
        let ids = (player.audioTrackIndexes as? [NSNumber]) ?? []
        let names = (player.audioTrackNames as? [String]) ?? []
        return zip(ids, names).map { TrackOption(id: $0.int32Value, name: $1) }.filter { $0.id >= 0 }
    }

    var subtitleTracks: [TrackOption] {
        let ids = (player.videoSubTitlesIndexes as? [NSNumber]) ?? []
        let names = (player.videoSubTitlesNames as? [String]) ?? []
        return zip(ids, names).map { TrackOption(id: $0.int32Value, name: $1) }
    }

    var currentAudio: Int32 { player.currentAudioTrackIndex }
    var currentSubtitle: Int32 { player.currentVideoSubTitleIndex }

    func setAudio(_ id: Int32) { player.currentAudioTrackIndex = id }
    func setSubtitle(_ id: Int32) { player.currentVideoSubTitleIndex = id }

    func apply(_ fit: VideoFit, screen: CGSize) {
        player.apply(fit, screen: screen)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
        // Back to the mixable session UI sounds and background music use.
        AppAudio.useAmbient()
    }
}

extension VLCMediaPlayer {
    /// Fit shows the whole picture, Fill crops it to the screen's shape, Stretch squeezes it to the
    /// screen's shape. VLC copies the strings, so temporary C strings are fine here. (Shared by
    /// the video player and Live TV.)
    func apply(_ fit: VideoFit, screen: CGSize) {
        guard screen.width > 1, screen.height > 1 else { return }
        let ratio = "\(Int(screen.width.rounded())):\(Int(screen.height.rounded()))"
        switch fit {
        case .fit:
            videoCropGeometry = nil
            videoAspectRatio = nil
        case .fill:
            videoAspectRatio = nil
            ratio.withCString { videoCropGeometry = UnsafeMutablePointer(mutating: $0) }
        case .stretch:
            videoCropGeometry = nil
            ratio.withCString { videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
        }
        scaleFactor = 0   // 0 = scale to the view
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Full-screen player with glass controls. Controller: A pause, ←/→ 10s, L1/R1 30s,
/// X audio, Y subtitles, ↑ Fit / Fill / Stretch, R3 Dolby or VLC player, B close.
struct PlayerView: View {
    let request: PlaybackRequest
    let onClose: () -> Void

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var controller: ControllerInput
    @StateObject private var playback = MoviePlayback()
    @AppStorage("player.videoFit") private var fitRaw = VideoFit.fit.rawValue

    @State private var surfaceSize: CGSize = .zero
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrub: Double?
    @State private var preparing = true
    @State private var errorText: String?
    @State private var lastSavedMs = 0
    @State private var banner: String?
    /// The Audio or Subtitles list, when it's open. Its tracks are read once when it opens, so
    /// the list holds still while the video keeps updating.
    @State private var trackPanel: TrackKind?
    @State private var panelOptions: [TrackOption] = []
    @State private var panelCurrent: Int32 = -1
    @State private var panelFocus = 0

    private var fraction: Double {
        playback.lengthMs > 0 ? Double(playback.positionMs) / Double(playback.lengthMs) : 0
    }

    private var fit: VideoFit { VideoFit(rawValue: fitRaw) ?? .fit }

    var body: some View {
        ZStack {
            Theme.imageShade.ignoresSafeArea()
            VLCVideoSurface(view: playback.videoView)
                .ignoresSafeArea()
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { newSize in
                    surfaceSize = newSize
                }

            if let subtitles = playback.subtitles, errorText == nil {
                TheaterSubtitleView(subtitles, bottomInset: showControls ? 170 : 0)
                    .ignoresSafeArea()
            }

            if (preparing || playback.isBuffering) && errorText == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.text)
                    .padding(22)
                    .glassEffect(Theme.glass, in: .circle)
            }

            if let errorText {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.themed(size: 34))
                    Text(errorText)
                        .font(.themed(size: 16, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                    Button(action: close) {
                        Text("Close").foregroundStyle(Theme.onProminent)
                    }
                    .prominentGlassButton()
                }
                .foregroundStyle(Theme.text)
                .padding(28)
                .frame(maxWidth: 460)
                .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
            }

            if showControls && errorText == nil {
                controls
                    .transition(.opacity)
            }

            if let kind = trackPanel, errorText == nil {
                TrackPanel(
                    kind: kind,
                    options: panelOptions,
                    current: panelCurrent,
                    focus: panelFocus,
                    controllerConnected: controller.controllerName != nil,
                    onSelect: { selectTrack(at: $0) },
                    onSwitch: { openPanel($0) },
                    onClose: { closePanel() }
                )
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .zIndex(2)
            }

            if let banner {
                Text(banner)
                    .font(.themed(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(Theme.glass, in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, 24)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleControls() }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .task { await begin() }
        .onAppear {
            BackgroundMusic.shared.setHush(.video, true)
            MovieMode.shared.started(.video)
        }
        .onReceive(controller.events) { handle($0) }
        .onChange(of: playback.positionMs) { _, newValue in
            if abs(newValue - lastSavedMs) >= 5000 { saveProgress() }
        }
        .onChange(of: playback.notice) { _, notice in
            if let notice { flash(notice) }
        }
        .onChange(of: playback.ended) { _, ended in
            if ended { finished() }
        }
        .onChange(of: playback.failed) { _, failed in
            if failed { errorText = "This video couldn't be played. Check your TorBox login in Settings, or try another version." }
        }
        // Re-apply the picture mode once video is up, and whenever the screen changes shape
        // (rotating, or moving between the Duo's displays).
        .onChange(of: playback.isBuffering) { _, buffering in
            if !buffering { applyFit() }
        }
        .onChange(of: surfaceSize) { _, _ in applyFit() }
        .onDisappear {
            saveProgress()
            playback.stop()
            hideTask?.cancel()
            BackgroundMusic.shared.setHush(.video, false)
            MovieMode.shared.stopped(.video)
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.heading)
                        .font(.themed(size: 24, weight: .heavy, design: .rounded))
                    if let sub = request.subheading {
                        Text(sub)
                            .font(.themed(size: 15, weight: .medium, design: .rounded))
                            .opacity(0.8)
                    }
                    if !playback.badges.isEmpty {
                        Text(playback.badges.joined(separator: "  ·  "))
                            .font(.themed(size: 13, weight: .semibold, design: .rounded))
                            .opacity(0.85)
                    }
                }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.themed(size: 17, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }

            Spacer()

            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 28) {
                    Button { playback.jump(seconds: -10); poke() } label: {
                        Image(systemName: "gobackward.10").font(.themed(size: 26, weight: .semibold)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button { playback.togglePause(); poke() } label: {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.themed(size: 34, weight: .bold))
                            .frame(width: 64, height: 64)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button { playback.jump(seconds: 10); poke() } label: {
                        Image(systemName: "goforward.10").font(.themed(size: 26, weight: .semibold)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }

            Spacer()

            VStack(spacing: 8) {
                Slider(
                    value: Binding(
                        get: { scrub ?? fraction },
                        set: { scrub = $0; poke() }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let target = scrub {
                            playback.seek(toFraction: target)
                            scrub = nil
                        }
                    }
                )
                .tint(Theme.text)
                HStack {
                    Text(Self.format(ms: Int((scrub ?? fraction) * Double(playback.lengthMs))))
                    Spacer()
                    Text("-" + Self.format(ms: max(0, playback.lengthMs - Int((scrub ?? fraction) * Double(playback.lengthMs)))))
                }
                .font(.themed(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .opacity(0.85)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(22)))

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    controlButton(TrackKind.audio.title, TrackKind.audio.symbol) { openPanel(.audio) }
                    controlButton(TrackKind.subtitles.title, TrackKind.subtitles.symbol) { openPanel(.subtitles) }
                    controlButton(fit.title, fit.symbol) { cycleFit() }
                    controlButton(playback.player.title, "play.rectangle.on.rectangle") { switchPlayer() }
                }
                .fixedSize()
                Spacer(minLength: 0)
                if controller.controllerName != nil {
                    // The narrower outer display has room for fewer of them.
                    ViewThatFits(in: .horizontal) {
                        hints([("A", "Pause"), ("X", "Audio"), ("Y", "Subs"), ("↑", fit.title),
                               ("R3", playback.player.other.title), ("B", "Close")])
                        hints([("X", "Audio"), ("Y", "Subs"), ("R3", playback.player.other.title), ("B", "Close")])
                        hints([("B", "Close")])
                    }
                }
            }
            .padding(.top, 10)
        }
        .foregroundStyle(Theme.text)
        .padding(28)
        .background {
            LinearGradient(colors: [Theme.imageShade.opacity(0.6), .clear, .clear, Theme.imageShade.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private func controlButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.themed(size: 14, weight: .semibold, design: .rounded))
        }
        .buttonStyle(.glass)
    }

    private func hints(_ items: [(glyph: String, text: String)]) -> some View {
        HStack(spacing: 14) {
            ForEach(items, id: \.glyph) { Hint(glyph: $0.glyph, text: $0.text) }
        }
        .lineLimit(1)
        .font(.themed(size: 12, weight: .semibold, design: .rounded))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(Theme.glass, in: .capsule)
        .fixedSize()
    }

    // MARK: Track list

    private func openPanel(_ kind: TrackKind) {
        let options = kind == .audio ? playback.audioTracks : playback.subtitleTracks
        let current = kind == .audio ? playback.currentAudio : playback.currentSubtitle
        panelOptions = options
        panelCurrent = current
        panelFocus = options.firstIndex { $0.id == current } ?? 0
        if trackPanel == nil { Haptics.select() } else { Haptics.tick() }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.88)) { trackPanel = kind }
        poke()
    }

    private func closePanel() {
        Haptics.back()
        withAnimation(.easeOut(duration: 0.2)) { trackPanel = nil }
        poke()
    }

    private func selectTrack(at index: Int) {
        guard let kind = trackPanel, panelOptions.indices.contains(index) else { return }
        let option = panelOptions[index]
        if kind == .audio { playback.setAudio(option.id) } else { playback.setSubtitle(option.id) }
        panelCurrent = option.id
        panelFocus = index
        Haptics.select()
        flash("\(kind.title): \(option.name)")
        withAnimation(.easeOut(duration: 0.2)) { trackPanel = nil }
        poke()
    }

    private func handlePanel(_ button: PadButton) {
        switch button {
        case .up, .down:
            let next = min(max(panelFocus + (button == .up ? -1 : 1), 0), max(panelOptions.count - 1, 0))
            if next != panelFocus { panelFocus = next; Haptics.tick() } else { Haptics.bump() }
        case .a:
            selectTrack(at: panelFocus)
        case .x:
            if trackPanel != .audio { openPanel(.audio) }
        case .y:
            if trackPanel != .subtitles { openPanel(.subtitles) }
        case .b:
            closePanel()
        default:
            break
        }
    }

    // MARK: Behaviour

    private func begin() async {
        guard let url = await media.playableURL(for: request.file) else {
            errorText = "Couldn't build a link to this file. Check your TorBox settings."
            return
        }
        playback.start(url: url, startAt: request.startAt)
        applyFit()
        lastSavedMs = Int(request.startAt * 1000)
        preparing = false
        poke()
    }

    private func applyFit() {
        let size = surfaceSize == .zero ? playback.videoView.bounds.size : surfaceSize
        playback.apply(fit, screen: size)
    }

    private func cycleFit() {
        let next = fit.next
        fitRaw = next.rawValue
        playback.apply(next, screen: surfaceSize == .zero ? playback.videoView.bounds.size : surfaceSize)
        flash("\(next.title): \(next.detail)")
        poke()
    }

    /// Dolby or VLC, from the same spot. For this video only; Settings › Watch has the usual one.
    private func switchPlayer() {
        guard !preparing else { return }
        Haptics.select()
        withAnimation(.easeOut(duration: 0.2)) { trackPanel = nil }
        playback.switchPlayer()
        poke()
    }

    private func toggleControls() {
        withAnimation(.easeInOut(duration: 0.2)) { showControls.toggle() }
        if showControls { poke() }
    }

    /// Shows the controls and hides them again after a few seconds of no input.
    private func poke() {
        if !showControls { withAnimation(.easeInOut(duration: 0.2)) { showControls = true } }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, playback.isPlaying, trackPanel == nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { showControls = false }
        }
    }

    private func flash(_ text: String) {
        withAnimation { banner = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if banner == text { withAnimation { banner = nil } }
        }
    }

    private func handle(_ button: PadButton) {
        if errorText != nil {
            if button == .b || button == .a { close() }
            return
        }
        if trackPanel != nil {
            handlePanel(button)
            return
        }
        switch button {
        case .a:
            playback.togglePause()
            poke()
        case .left:
            playback.jump(seconds: -10)
            poke()
        case .right:
            playback.jump(seconds: 10)
            poke()
        case .l1:
            playback.jump(seconds: -30)
            poke()
        case .r1:
            playback.jump(seconds: 30)
            poke()
        case .x:
            openPanel(.audio)
        case .y:
            openPanel(.subtitles)
        case .up:
            cycleFit()
        case .r3:
            switchPlayer()
        case .b:
            close()
        default:
            poke()
        }
    }

    private func saveProgress() {
        guard playback.lengthMs > 0 else { return }
        lastSavedMs = playback.positionMs
        media.saveProgress(file: request.file,
                           position: Double(playback.positionMs) / 1000,
                           duration: Double(playback.lengthMs) / 1000)
    }

    private func finished() {
        if playback.lengthMs > 0 {
            media.saveProgress(file: request.file, position: Double(playback.lengthMs) / 1000,
                               duration: Double(playback.lengthMs) / 1000)
        }
        close()
    }

    private func close() {
        Haptics.back()
        saveProgress()
        playback.stop()
        onClose()
    }

    static func format(ms: Int) -> String {
        let total = max(0, ms / 1000)
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

// MARK: - Track list panel

enum TrackKind: Equatable {
    case audio, subtitles

    var title: String {
        switch self {
        case .audio: return "Audio"
        case .subtitles: return "Subtitles"
        }
    }

    var symbol: String {
        switch self {
        case .audio: return "speaker.wave.2.fill"
        case .subtitles: return "captions.bubble.fill"
        }
    }
}

/// A glass list of audio or subtitle tracks on the right of the player. Scroll and tap, or use
/// ↑/↓ and A; X and Y switch between Audio and Subtitles; B closes. (Live TV uses it too.)
struct TrackPanel: View {
    let kind: TrackKind
    let options: [TrackOption]
    let current: Int32
    let focus: Int
    let controllerConnected: Bool
    let onSelect: (Int) -> Void
    let onSwitch: (TrackKind) -> Void
    let onClose: () -> Void

    var body: some View {
        GeometryReader { geo in
            HStack {
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ForEach([TrackKind.audio, TrackKind.subtitles], id: \.title) { tab in
                            Button { onSwitch(tab) } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: tab.symbol)
                                    Text(tab.title)
                                    if controllerConnected { ButtonGlyph(tab == .audio ? "X" : "Y") }
                                }
                                .font(.themed(size: 14, weight: .semibold, design: .rounded))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .pill(active: tab == kind)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.themed(size: 14, weight: .bold))
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                    }

                    if options.isEmpty {
                        Text(kind == .audio ? "This video has no other audio tracks." : "This video has no subtitles.")
                            .font(.themed(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.7))
                            .padding(.vertical, 12)
                        Spacer(minLength: 0)
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: true) {
                                LazyVStack(alignment: .leading, spacing: 2) {
                                    ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                                        row(option, focused: index == focus)
                                            .id(index)
                                            .contentShape(Rectangle())
                                            .onTapGesture { onSelect(index) }
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            .onAppear { proxy.scrollTo(focus, anchor: .center) }
                            .onChange(of: focus) { _, newValue in
                                withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(newValue, anchor: .center) }
                            }
                        }
                    }

                    if controllerConnected {
                        HStack(spacing: 14) {
                            Hint(glyph: "A", text: "Choose")
                            Hint(glyph: "B", text: "Close")
                        }
                        .font(.themed(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                    }
                }
                .foregroundStyle(Theme.text)
                .padding(16)
                .frame(width: min(380, geo.size.width - 40))
                .frame(maxHeight: geo.size.height - 40)
                .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
                .padding(.trailing, 20)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    private func row(_ option: TrackOption, focused: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.themed(size: 13, weight: .bold))
                .opacity(option.id == current ? 1 : 0)
                .frame(width: 16)
            Text(option.name)
                .font(.themed(size: 15, weight: option.id == current ? .bold : .medium, design: .rounded))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                .fill(Theme.text.opacity(focused ? 0.18 : 0))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                .strokeBorder(Theme.focus.opacity(focused && controllerConnected ? 0.7 : 0), lineWidth: 1.5)
        }
    }
}
