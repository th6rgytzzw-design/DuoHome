import AVFoundation
import Foundation

// Every sound DuoHome makes is synthesized here from sine waves and filtered noise, so nothing is
// borrowed from a console or another app.

// MARK: - Audio session

enum AppAudio {
    /// The session for UI sounds and background music: mixes with Apple Music and other apps, and
    /// goes quiet when the silent switch is on. The video player switches to `.playback` while a
    /// video is up and calls this again when it closes.
    static func useAmbient() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        if session.category != .ambient {
            // Leaving the video session: let an app we interrupted (like Music) resume.
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            try? session.setCategory(.ambient, mode: .default, options: [])
        }
        try? session.setActive(true)
        #endif
    }
}

// MARK: - WAV

enum WAV {
    /// 16-bit PCM WAV data. `samples` are interleaved when there's more than one channel.
    static func encode(_ samples: [Float], sampleRate: Int, channels: Int) -> Data {
        let bytesPerSample = 2
        let dataSize = samples.count * bytesPerSample
        var data = Data()
        data.reserveCapacity(44 + dataSize)

        func append32(_ value: UInt32) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: Array("RIFF".utf8))
        append32(UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append32(16)                                                   // fmt chunk size
        append16(1)                                                    // PCM
        append16(UInt16(channels))
        append32(UInt32(sampleRate))
        append32(UInt32(sampleRate * channels * bytesPerSample))       // byte rate
        append16(UInt16(channels * bytesPerSample))                    // block align
        append16(16)                                                   // bits per sample
        data.append(contentsOf: Array("data".utf8))
        append32(UInt32(dataSize))

        var pcm = [Int16](repeating: 0, count: samples.count)
        for i in samples.indices {
            let clamped = max(-1, min(1, samples[i]))
            pcm[i] = Int16((clamped * 32_767).rounded()).littleEndian
        }
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}

// MARK: - Building blocks

/// A tiny repeatable noise source, so every build sounds exactly the same.
struct NoiseSource {
    private var state: UInt32

    init(seed: UInt32) { state = seed }

    /// White noise in -1...1.
    mutating func next() -> Double {
        state = state &* 1_664_525 &+ 1_013_904_223
        return Double(state >> 8) / 8_388_608.0 - 1   // 2^23
    }
}

/// A state-variable band-pass filter whose center can move every sample.
struct BandPass {
    private var low = 0.0
    private var band = 0.0

    /// `damping` is 1/Q: lower is narrower and more resonant.
    mutating func process(_ input: Double, center: Double, damping: Double, rate: Double) -> Double {
        let f = 2 * sin(Double.pi * min(center, rate / 6) / rate)
        let high = input - low - damping * band
        band += f * high
        low += f * band
        return band
    }
}

// MARK: - UI sounds

enum UISound: CaseIterable {
    case move, bump, select, back, tab, launch

    /// Loudest sample of each sound, before the volume setting. Moving is the quietest because
    /// it repeats the most.
    var peak: Double {
        switch self {
        case .move: return 0.32
        case .bump: return 0.4
        case .select: return 0.5
        case .back: return 0.45
        case .tab: return 0.42
        case .launch: return 0.6
        }
    }

    /// How many can overlap (moving repeats fast while a direction is held).
    var voices: Int {
        switch self {
        case .move, .bump: return 4
        default: return 2
        }
    }
}

enum SoundSynth {
    static let rate = 44_100.0

    static func wav(for sound: UISound) -> Data {
        WAV.encode(samples(for: sound), sampleRate: Int(rate), channels: 1)
    }

    static func samples(for sound: UISound) -> [Float] {
        let raw: [Double]
        switch sound {
        case .move:
            // A soft, short glassy tick.
            raw = tick(frequency: 1_760, length: 0.05, decay: 0.009, grit: 0.25)
        case .bump:
            // A low, dull knock at the end of a row.
            raw = tick(frequency: 196, length: 0.09, decay: 0.024, grit: 0.08)
        case .select:
            // Two quick rising notes.
            raw = notes([(start: 0, frequency: 987.77), (start: 0.055, frequency: 1_479.98)], decay: 0.06, length: 0.2)
        case .back:
            // The same idea, falling.
            raw = notes([(start: 0, frequency: 1_174.66), (start: 0.05, frequency: 783.99)], decay: 0.05, length: 0.17)
        case .tab:
            // A quick airy swish.
            raw = whoosh(length: 0.24, from: 700, to: 4_200, peakAt: 0.4, tone: nil)
        case .launch:
            // A longer rising whoosh with a tone gliding up underneath.
            raw = whoosh(length: 0.6, from: 260, to: 5_500, peakAt: 0.55, tone: (from: 196, to: 784))
        }
        return normalize(raw, peak: sound.peak)
    }

    private static func tick(frequency f: Double, length: Double, decay: Double, grit: Double) -> [Double] {
        let count = Int(length * rate)
        var out = [Double](repeating: 0, count: count)
        var noise = NoiseSource(seed: 7)
        var filter = BandPass()
        for i in 0..<count {
            let t = Double(i) / rate
            let envelope = min(1, t / 0.0012) * exp(-t / decay)
            let tone = sin(2 * Double.pi * f * t) + 0.2 * sin(4 * Double.pi * f * t)
            let click = filter.process(noise.next(), center: f * 2, damping: 0.8, rate: rate) * exp(-t / 0.004)
            out[i] = envelope * tone + grit * click
        }
        return fadeOut(out, seconds: 0.004)
    }

    private static func notes(_ list: [(start: Double, frequency: Double)], decay: Double, length: Double) -> [Double] {
        let count = Int(length * rate)
        var out = [Double](repeating: 0, count: count)
        for note in list {
            let first = Int(note.start * rate)
            guard first < count else { continue }
            for i in first..<count {
                let t = Double(i - first) / rate
                let envelope = min(1, t / 0.003) * exp(-t / decay)
                let w = 2 * Double.pi * note.frequency * t
                out[i] += envelope * (sin(w) + 0.25 * sin(2 * w) + 0.06 * sin(3 * w))
            }
        }
        return fadeOut(out, seconds: 0.01)
    }

    private static func whoosh(length: Double, from low: Double, to high: Double, peakAt: Double,
                               tone: (from: Double, to: Double)?) -> [Double] {
        let count = Int(length * rate)
        var out = [Double](repeating: 0, count: count)
        var noise = NoiseSource(seed: 11)
        var first = BandPass()
        var second = BandPass()
        var phase = 0.0
        for i in 0..<count {
            let x = Double(i) / Double(count)
            let envelope: Double
            if x < peakAt {
                envelope = sin(Double.pi / 2 * x / peakAt)
            } else {
                let fall = cos(Double.pi / 2 * (x - peakAt) / (1 - peakAt))
                envelope = fall * fall
            }
            let center = low * pow(high / low, x)
            let air = second.process(first.process(noise.next(), center: center, damping: 0.7, rate: rate),
                                     center: center, damping: 0.7, rate: rate)
            var sample = air
            if let tone {
                let f = tone.from * pow(tone.to / tone.from, x)
                phase += 2 * Double.pi * f / rate
                sample += 0.35 * sin(phase)
            }
            out[i] = envelope * sample
        }
        return fadeOut(out, seconds: 0.01)
    }

    // MARK: Helpers

    static func normalize(_ samples: [Double], peak: Double) -> [Float] {
        let loudest = samples.reduce(0.0) { max($0, abs($1)) }
        let scale = loudest > 0 ? peak / loudest : 0
        return samples.map { Float($0 * scale) }
    }

    private static func fadeOut(_ samples: [Double], seconds: Double) -> [Double] {
        var out = samples
        let length = min(out.count, Int(seconds * rate))
        guard length > 0 else { return out }
        for j in 0..<length {
            out[out.count - 1 - j] *= Double(j) / Double(length)
        }
        return out
    }
}

// MARK: - Built-in background loop

/// An original 32-second ambient pad: four slow chords with soft bell notes on top. Every
/// frequency is rounded to a whole number of cycles per loop and the bell tails wrap around, so
/// it loops with no seam.
enum AmbientLoop {
    static let seconds = 32.0
    static let rate = 32_000.0

    private static let chords: [[Int]] = [
        [48, 55, 59, 62, 64],   // C  G  B  D  E
        [45, 52, 55, 59, 60],   // A  E  G  B  C
        [41, 48, 52, 57, 60],   // F  C  E  A  C
        [43, 50, 57, 59, 64]    // G  D  A  B  E
    ]

    private static func hz(_ midi: Int) -> Double {
        let f = 440 * pow(2, Double(midi - 69) / 12)
        return (f * seconds).rounded() / seconds
    }

    static func render() -> Data {
        let frames = Int(seconds * rate)
        var left = [Double](repeating: 0, count: frames)
        var right = [Double](repeating: 0, count: frames)

        // Pads: each chord holds for 8 seconds and crossfades over 3.5 into the next, wrapping
        // from the last chord back to the first.
        let slot = seconds / Double(chords.count)
        let fade = 3.5
        let plateau = slot / 2 - fade / 2
        let detune = 5 / seconds          // about 0.16 Hz of slow beating between left and right
        for (index, chord) in chords.enumerated() {
            let center = (Double(index) + 0.5) * slot
            let tones = chord.enumerated().map { position, midi -> (f: Double, gain: Double) in
                let gain = position == 0 ? 0.8 : (position == chord.count - 1 ? 0.28 : 0.42)
                return (hz(midi), gain)
            }
            for i in 0..<frames {
                let t = Double(i) / rate
                var d = (t - center).truncatingRemainder(dividingBy: seconds)
                if d > seconds / 2 { d -= seconds } else if d < -seconds / 2 { d += seconds }
                let distance = abs(d)
                let envelope: Double
                if distance <= plateau {
                    envelope = 1
                } else if distance >= plateau + fade {
                    continue
                } else {
                    envelope = 0.5 * (1 + cos(Double.pi * (distance - plateau) / fade))
                }
                let w = 2 * Double.pi * t
                var l = 0.0, r = 0.0
                for tone in tones {
                    let fl = tone.f - detune, fr = tone.f + detune
                    l += tone.gain * (sin(w * fl) + 0.3 * sin(2 * w * fl) + 0.08 * sin(3 * w * tone.f))
                    r += tone.gain * (sin(w * fr) + 0.3 * sin(2 * w * fr) + 0.08 * sin(3 * w * tone.f))
                }
                left[i] += envelope * l
                right[i] += envelope * r
            }
        }

        // Soft bells an octave up, alternating sides. Three of every four beats.
        let beat = 2.0
        let pattern = [2, 4, 3, 1]
        for k in 0..<Int(seconds / beat) where k % 4 != 3 {
            let start = Double(k) * beat + 0.35
            let chord = chords[Int(start / slot) % chords.count]
            let f = hz(chord[pattern[k % pattern.count] % chord.count] + 12)
            let pan = k % 2 == 0 ? 0.35 : -0.35
            let first = Int(start * rate)
            let length = Int(4.5 * rate)
            for j in 0..<length {
                let t = Double(j) / rate
                let envelope = min(1, t / 0.01) * exp(-t / 1.1)
                let s = 0.13 * envelope * (sin(2 * Double.pi * f * t) + 0.12 * sin(2 * Double.pi * f * 2.01 * t))
                let i = (first + j) % frames
                left[i] += s * (1 - pan)
                right[i] += s * (1 + pan)
            }
        }

        // A slow swell, twice per loop.
        for i in 0..<frames {
            let swell = 0.85 + 0.15 * sin(2 * Double.pi * 2 * Double(i) / Double(frames))
            left[i] *= swell
            right[i] *= swell
        }

        let loudest = max(left.reduce(0.0) { max($0, abs($1)) }, right.reduce(0.0) { max($0, abs($1)) })
        let scale = loudest > 0 ? 0.55 / loudest : 0
        var interleaved = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            interleaved[2 * i] = Float(left[i] * scale)
            interleaved[2 * i + 1] = Float(right[i] * scale)
        }
        return WAV.encode(interleaved, sampleRate: Int(rate), channels: 2)
    }
}
