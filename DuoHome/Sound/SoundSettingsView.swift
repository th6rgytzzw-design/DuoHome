import SwiftUI
import UniformTypeIdentifiers

/// Settings › Sound: UI sounds and background music.
struct SoundSettingsView: View {
    @ObservedObject private var sounds = UISounds.shared
    @ObservedObject private var music = BackgroundMusic.shared
    @State private var importing = false

    var body: some View {
        Form {
            Section {
                Toggle("UI sounds", isOn: $sounds.enabled)
                if sounds.enabled {
                    LabeledContent("Volume") {
                        Slider(value: $sounds.volume, in: 0...1, onEditingChanged: { editing in
                            if !editing { UISounds.shared.play(.select) }
                        })
                    }
                    Button {
                        playSamples()
                    } label: {
                        Label("Play the sounds", systemImage: "speaker.wave.2")
                    }
                }
            } header: {
                Text("Interface")
            } footer: {
                Text("Short original clicks and whooshes for moving, selecting, going back, switching tabs and launching. They mix with your music and stay quiet when the silent switch is on.")
            }

            Section {
                Toggle("Background music", isOn: $music.enabled)
                if music.enabled {
                    LabeledContent("Now", value: music.status.text)
                    Picker("Play", selection: $music.source) {
                        ForEach(BackgroundMusic.Source.allCases) { source in
                            Text(source.title).tag(source)
                        }
                    }
                    if music.source == .custom || music.customTrackName != nil {
                        LabeledContent("Your track", value: music.customTrackName ?? "None yet")
                    }
                    Button {
                        importing = true
                    } label: {
                        Label(music.customTrackName == nil ? "Choose a track from Files" : "Choose a different track",
                              systemImage: "folder")
                    }
                    LabeledContent("Volume") {
                        Slider(value: $music.volume, in: 0...1)
                    }
                    if let problem = music.problem {
                        Text(problem)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Background music")
            } footer: {
                Text("Plays while Apple Music is idle. It fades out when Apple Music or another app starts playing, when a video plays or when you launch a game, and fades back in when you return. It follows the silent switch. Console menu music can't be included, but you can import your own copy of any track (MP3, M4A, WAV or AIFF).")
            }
        }
        .navigationTitle("Sound")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result {
                music.importTrack(from: url)
            }
        }
    }

    /// Each UI sound in turn, so you can hear the volume.
    private func playSamples() {
        let sequence: [(delay: Double, sound: UISound)] = [
            (0, .move), (0.16, .move), (0.32, .bump), (0.6, .select), (0.95, .back), (1.3, .tab), (1.75, .launch)
        ]
        for step in sequence {
            DispatchQueue.main.asyncAfter(deadline: .now() + step.delay) {
                UISounds.shared.play(step.sound)
            }
        }
    }
}
