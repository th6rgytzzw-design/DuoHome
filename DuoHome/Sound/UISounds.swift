import AVFoundation
import Combine
import Foundation

/// Plays the short interface sounds (moving, selecting, going back, switching tabs, launching).
/// They're built once at launch from `SoundSynth`, mix with whatever else is playing and follow
/// the silent switch. Use them through `Haptics`, which pairs each sound with a tap.
final class UISounds: ObservableObject {
    static let shared = UISounds()

    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: Keys.enabled) }
    }
    /// 0...1
    @Published var volume: Double {
        didSet { UserDefaults.standard.set(volume, forKey: Keys.volume) }
    }

    private enum Keys {
        static let enabled = "sounds.enabled"
        static let volume = "sounds.volume"
    }

    private var pools: [UISound: [AVAudioPlayer]] = [:]
    private var nextVoice: [UISound: Int] = [:]
    private var lastPlayed: [UISound: TimeInterval] = [:]
    private var prepared = false

    private init() {
        let defaults = UserDefaults.standard
        enabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
        volume = defaults.object(forKey: Keys.volume) as? Double ?? 0.6
    }

    /// Builds the sounds. Called at launch; also happens on the first sound if needed.
    func prepare() {
        guard !prepared else { return }
        prepared = true
        AppAudio.useAmbient()
        for sound in UISound.allCases {
            let data = SoundSynth.wav(for: sound)
            pools[sound] = (0..<sound.voices).compactMap { _ in
                guard let player = try? AVAudioPlayer(data: data) else { return nil }
                player.prepareToPlay()
                return player
            }
        }
    }

    func play(_ sound: UISound) {
        guard enabled, volume > 0.001 else { return }
        if !prepared { prepare() }
        guard let pool = pools[sound], !pool.isEmpty else { return }

        // Holding a direction fires about ten moves a second; never stack the same sound closer
        // than this.
        let now = ProcessInfo.processInfo.systemUptime
        if let last = lastPlayed[sound], now - last < 0.03 { return }
        lastPlayed[sound] = now

        let index = (nextVoice[sound] ?? 0) % pool.count
        nextVoice[sound] = index + 1
        let player = pool[index]
        player.volume = Float(min(max(volume, 0), 1))
        player.currentTime = 0
        player.play()
    }
}
