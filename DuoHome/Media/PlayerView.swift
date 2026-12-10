import AVFoundation
import Combine
import SwiftUI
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

    /// Fit shows the whole picture, Fill crops it to the screen's shape, Stretch squeezes it to the
    /// screen's shape. VLC copies the strings, so temporary C strings are fine here.
    func apply(_ fit: VideoFit, screen: CGSize) {
        guard screen.width > 1, screen.height > 1 else { return }
        let ratio = Self.ratioString(for: screen)
        switch fit {
        case .fit:
            player.videoCropGeometry = nil
            player.videoAspectRatio = nil
        case .fill:
            player.videoAspectRatio = nil
            ratio.withCString { player.videoCropGeometry = UnsafeMutablePointer(mutating: $0) }
        case .stretch:
            player.videoCropGeometry = nil
            ratio.withCString { player.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
        }
        player.scaleFactor = 0   // 0 = scale to the view
    }

    /// The screen's shape as "W:H" in whole points, e.g. "874:402".
    private static func ratioString(for size: CGSize) -> String {
        "\(Int(size.width.rounded())):\(Int(size.height.rounded()))"
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        player.stop()
        // Back to the mixable session UI sounds and background music use.
        AppAudio.useAmbient()
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Full-screen player with glass controls. Controller: A pause, ←/→ 10s, L1/R1 30s,
/// X audio, Y subtitles, ↑ Fit / Fill / Stretch, B close.
struct PlayerView: View {
    let request: PlaybackRequest
    let onClose: () -> Void

    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var controller: ControllerInput
    @StateObject private var playback = VLCPlayback()
    @AppStorage("player.videoFit") private var fitRaw = VideoFit.fit.rawValue

    @State private var surfaceSize: CGSize = .zero
    @State private var showControls = true
    @State private var hideTask: Task<Void, Never>?
    @State private var scrub: Double?
    @State private var preparing = true
    @State private var errorText: String?
    @State private var lastSavedMs = 0
    @State private var banner: String?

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

            if (preparing || playback.isBuffering) && errorText == nil {
                ProgressView()
                    .controlSize(.large)
                    .tint(Theme.text)
                    .padding(22)
                    .glassEffect(.regular, in: .circle)
            }

            if let errorText {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 34))
                    Text(errorText)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                    Button(action: close) {
                        Text("Close").foregroundStyle(Theme.onProminent)
                    }
                    .prominentGlassButton()
                }
                .foregroundStyle(Theme.text)
                .padding(28)
                .frame(maxWidth: 460)
                .glassEffect(.regular, in: .rect(cornerRadius: 28))
            }

            if showControls && errorText == nil {
                controls
                    .transition(.opacity)
            }

            if let banner {
                Text(banner)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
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
        .onAppear { BackgroundMusic.shared.setHush(.video, true) }
        .onReceive(controller.events) { handle($0) }
        .onChange(of: playback.positionMs) { _, newValue in
            if abs(newValue - lastSavedMs) >= 5000 { saveProgress() }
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
        }
    }

    // MARK: Controls

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(request.heading)
                        .font(.system(size: 24, weight: .heavy, design: .rounded))
                    if let sub = request.subheading {
                        Text(sub)
                            .font(.system(size: 15, weight: .medium, design: .rounded))
                            .opacity(0.8)
                    }
                }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }

            Spacer()

            GlassEffectContainer(spacing: 24) {
                HStack(spacing: 28) {
                    Button { playback.jump(seconds: -10); poke() } label: {
                        Image(systemName: "gobackward.10").font(.system(size: 26, weight: .semibold)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button { playback.togglePause(); poke() } label: {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 34, weight: .bold))
                            .frame(width: 64, height: 64)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button { playback.jump(seconds: 10); poke() } label: {
                        Image(systemName: "goforward.10").font(.system(size: 26, weight: .semibold)).frame(width: 44, height: 44)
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
                .font(.system(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                .opacity(0.85)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))

            HStack(spacing: 10) {
                trackMenu(title: "Audio", symbol: "speaker.wave.2.fill", options: playback.audioTracks,
                          current: playback.currentAudio, select: { playback.setAudio($0) })
                trackMenu(title: "Subtitles", symbol: "captions.bubble.fill", options: playback.subtitleTracks,
                          current: playback.currentSubtitle, select: { playback.setSubtitle($0) })
                Button {
                    cycleFit()
                } label: {
                    Label(fit.title, systemImage: fit.symbol)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.glass)
                Spacer()
                if controller.controllerName != nil {
                    HStack(spacing: 14) {
                        Hint(glyph: "A", text: "Pause")
                        Hint(glyph: "X", text: "Audio")
                        Hint(glyph: "Y", text: "Subs")
                        Hint(glyph: "↑", text: fit.title)
                        Hint(glyph: "B", text: "Close")
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .glassEffect(.regular, in: .capsule)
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

    private func trackMenu(title: String, symbol: String, options: [TrackOption], current: Int32,
                           select: @escaping (Int32) -> Void) -> some View {
        Menu {
            ForEach(options) { option in
                Button {
                    select(option.id)
                    poke()
                } label: {
                    if option.id == current {
                        Label(option.name, systemImage: "checkmark")
                    } else {
                        Text(option.name)
                    }
                }
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
        }
        .buttonStyle(.glass)
        .disabled(options.isEmpty)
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
            guard !Task.isCancelled, playback.isPlaying else { return }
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

    private func cycle(_ options: [TrackOption], current: Int32, label: String, apply: (Int32) -> Void) {
        guard !options.isEmpty else {
            flash("No \(label.lowercased()) tracks")
            return
        }
        let index = options.firstIndex { $0.id == current } ?? -1
        let next = options[(index + 1) % options.count]
        apply(next.id)
        flash("\(label): \(next.name)")
    }

    private func handle(_ button: PadButton) {
        if errorText != nil {
            if button == .b || button == .a { close() }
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
            cycle(playback.audioTracks, current: playback.currentAudio, label: "Audio") { playback.setAudio($0) }
        case .y:
            cycle(playback.subtitleTracks, current: playback.currentSubtitle, label: "Subtitles") { playback.setSubtitle($0) }
        case .up:
            cycleFit()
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
