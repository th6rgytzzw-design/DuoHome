import HomeKit
import SwiftUI
import UIKit

/// One HomeKit camera's snapshot and live stream (Scrypted/Blink cameras in Apple Home).
/// One feed per camera, kept for the session, since each camera control has a single delegate.
final class CameraFeed: NSObject, ObservableObject {
    private static var feeds: [UUID: CameraFeed] = [:]

    static func feed(for profile: HMCameraProfile, accessoryID: UUID) -> CameraFeed {
        if let feed = feeds[accessoryID], feed.profile === profile { return feed }
        let feed = CameraFeed(profile: profile)
        feeds[accessoryID] = feed
        return feed
    }

    let profile: HMCameraProfile
    @Published private(set) var snapshot: HMCameraSnapshot?
    @Published private(set) var stream: HMCameraStream?
    /// Starting or running.
    @Published private(set) var isStreaming = false
    @Published private(set) var message: String?
    @Published private(set) var soundOn = false
    private var lastSnapshotRequest: Date?

    private init(profile: HMCameraProfile) {
        self.profile = profile
        super.init()
        profile.streamControl?.delegate = self
        profile.snapshotControl?.delegate = self
        snapshot = profile.snapshotControl?.mostRecentSnapshot
    }

    /// A fresh snapshot, at most every 20 seconds.
    func refreshSnapshot() {
        if let last = lastSnapshotRequest, Date().timeIntervalSince(last) < 20 { return }
        lastSnapshotRequest = Date()
        profile.snapshotControl?.takeSnapshot()
    }

    func startStream() {
        guard let control = profile.streamControl else {
            message = "This camera doesn't offer a live stream to other apps."
            return
        }
        message = nil
        isStreaming = true
        control.startStream()
    }

    func stopStream() {
        profile.streamControl?.stopStream()
        stream = nil
        isStreaming = false
        soundOn = false
    }

    func toggleSound() {
        guard let stream else { return }
        let next = !soundOn
        stream.updateAudioStreamSetting(next ? .incomingAudioAllowed : .muted) { [weak self] error in
            DispatchQueue.main.async {
                if error == nil { self?.soundOn = next } else { self?.message = "This camera's sound can't be turned on." }
            }
        }
    }
}

extension CameraFeed: HMCameraStreamControlDelegate, HMCameraSnapshotControlDelegate {
    func cameraStreamControlDidStartStream(_ cameraStreamControl: HMCameraStreamControl) {
        DispatchQueue.main.async {
            self.stream = cameraStreamControl.cameraStream
            self.soundOn = false
            self.stream?.updateAudioStreamSetting(.muted) { _ in }
        }
    }

    func cameraStreamControl(_ cameraStreamControl: HMCameraStreamControl, didStopStreamWithError error: Error?) {
        DispatchQueue.main.async {
            self.stream = nil
            self.isStreaming = false
            if let error { self.message = "The stream stopped: \(error.localizedDescription)" }
        }
    }

    func cameraSnapshotControl(_ cameraSnapshotControl: HMCameraSnapshotControl, didTake snapshot: HMCameraSnapshot?, error: Error?) {
        DispatchQueue.main.async {
            if let snapshot { self.snapshot = snapshot }
        }
    }

    func cameraSnapshotControlDidUpdateMostRecentSnapshot(_ cameraSnapshotControl: HMCameraSnapshotControl) {
        DispatchQueue.main.async {
            if let latest = cameraSnapshotControl.mostRecentSnapshot { self.snapshot = latest }
        }
    }
}

/// HomeKit's own camera view, showing a snapshot or a live stream.
struct HomeCameraView: UIViewRepresentable {
    let source: HMCameraSource?

    func makeUIView(context: Context) -> HMCameraView {
        let view = HMCameraView()
        view.backgroundColor = .black
        view.cameraSource = source
        return view
    }

    func updateUIView(_ view: HMCameraView, context: Context) {
        if view.cameraSource !== source { view.cameraSource = source }
    }
}

/// A camera's latest snapshot (a new one is asked for when it shows), for the Smart Home panel.
struct CameraSnapshotView: View {
    @ObservedObject private var feed: CameraFeed

    init(profile: HMCameraProfile, accessoryID: UUID) {
        feed = CameraFeed.feed(for: profile, accessoryID: accessoryID)
    }

    var body: some View {
        ZStack {
            Color.black
            if let snapshot = feed.snapshot {
                HomeCameraView(source: snapshot)
            } else {
                VStack(spacing: 8) {
                    ProgressView().tint(.white)
                    Text("Getting a snapshot…")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.8))
                }
            }
            if let date = feed.snapshot?.captureDate {
                Text(date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.5), in: Capsule())
                    .padding(8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .onAppear { feed.refreshSnapshot() }
    }
}

/// A camera live and full screen (A on a camera tile). ←/→ switch cameras, Y turns the sound on
/// or off, B closes. Touch: the buttons along the top.
struct CameraViewerView: View {
    let startID: UUID
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var smartHome = SmartHome.shared
    @State private var currentID: UUID?

    private var cameras: [SmartTile] {
        smartHome.groups().first { $0.id == "cameras" }?.tiles ?? []
    }

    var body: some View {
        let cameras = self.cameras
        let tile = cameras.first { $0.id == (currentID ?? startID) } ?? cameras.first
        ZStack {
            Color.black.ignoresSafeArea()
            if let tile, let profile = tile.camera {
                CameraLiveView(feed: CameraFeed.feed(for: profile, accessoryID: tile.id))
                    .id(tile.id)
                    .ignoresSafeArea()
            } else {
                Text("That camera isn't available.")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
            }
            VStack {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tile?.name ?? "Camera")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                        if let room = tile?.roomName, !room.isEmpty {
                            Text(room)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .opacity(0.8)
                        }
                    }
                    Spacer()
                    if let tile, let profile = tile.camera {
                        SoundButton(feed: CameraFeed.feed(for: profile, accessoryID: tile.id))
                    }
                    Button { close() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.5), radius: 6)
                Spacer()
                if controller.controllerName != nil {
                    HStack(spacing: 16) {
                        if cameras.count > 1 { Hint(glyph: "← →", text: "Camera") }
                        Hint(glyph: "Y", text: "Sound")
                        Hint(glyph: "B", text: "Close")
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .shadow(color: .black.opacity(0.5), radius: 4)
                }
            }
            .padding(20)
        }
        .environment(\.colorScheme, .dark)
        .onReceive(nav.overlayEvents) { handle($0, cameras: cameras) }
    }

    private func handle(_ button: PadButton, cameras: [SmartTile]) {
        switch button {
        case .b, .menu:
            close()
        case .left, .right:
            guard cameras.count > 1 else { Haptics.bump(); return }
            let current = cameras.firstIndex { $0.id == (currentID ?? startID) } ?? 0
            let next = (current + (button == .left ? -1 : 1) + cameras.count) % cameras.count
            currentID = cameras[next].id
            Haptics.tick()
        case .y:
            let tile = cameras.first { $0.id == (currentID ?? startID) }
            if let tile, let profile = tile.camera {
                CameraFeed.feed(for: profile, accessoryID: tile.id).toggleSound()
                Haptics.select()
            }
        default:
            break
        }
    }

    private func close() {
        Haptics.back()
        withAnimation(.easeInOut(duration: 0.2)) { nav.cameraViewer = nil }
    }
}

/// The live stream, started when it shows and stopped when it goes.
private struct CameraLiveView: View {
    @ObservedObject var feed: CameraFeed

    var body: some View {
        ZStack {
            if let stream = feed.stream {
                HomeCameraView(source: stream)
            } else if let snapshot = feed.snapshot {
                HomeCameraView(source: snapshot)
                    .opacity(0.6)
            }
            if feed.stream == nil {
                VStack(spacing: 10) {
                    if feed.isStreaming { ProgressView().tint(.white) }
                    Text(feed.message ?? (feed.isStreaming ? "Starting the live view…" : "Live view stopped"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                    if !feed.isStreaming {
                        Button("Try again") { feed.startStream() }
                            .buttonStyle(.glass)
                    }
                }
                .padding(20)
            }
        }
        .onAppear {
            BackgroundMusic.shared.setHush(.video, true)
            feed.startStream()
        }
        .onDisappear {
            feed.stopStream()
            BackgroundMusic.shared.setHush(.video, false)
        }
    }
}

private struct SoundButton: View {
    @ObservedObject var feed: CameraFeed

    var body: some View {
        Button { feed.toggleSound() } label: {
            Image(systemName: feed.soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.system(size: 16, weight: .bold))
                .frame(width: 26, height: 26)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .disabled(feed.stream == nil)
    }
}
