import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @Environment(\.dismiss) private var dismiss

    @AppStorage("profileName") private var profileName = "Player 1"
    @State private var confirmReset = false
    @State private var importing = false
    @State private var importMessage: String?
    @State private var steamGridKey = SteamGridDB.apiKey
    @State private var fillingArt = false
    @ObservedObject private var fetcher = ArtFetcher.shared

    private var musicStatus: String {
        switch music.authorization {
        case .authorized: return "Allowed"
        case .denied: return "Off (turn on in the Settings app)"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not set up"
        @unknown default: return "Unknown"
        }
    }

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Profile") {
                    TextField("Your name", text: $profileName)
                        .textInputAutocapitalization(.words)
                }

                Section("Look and sound") {
                    NavigationLink {
                        AppearanceSettingsView()
                    } label: {
                        Label("Appearance and wallpaper", systemImage: "paintbrush")
                    }
                    NavigationLink {
                        SoundSettingsView()
                    } label: {
                        Label("Sound", systemImage: "speaker.wave.2")
                    }
                }

                Section {
                    LabeledContent("Controller", value: controller.controllerName ?? "Not connected")
                    LabeledContent("Library", value: "\(store.items.count) items")
                }

                Section {
                    TextField("Server", text: $media.server)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Username", text: $media.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password or TorBox API key", text: Binding(
                        get: { media.password },
                        set: { media.setPassword($0) }
                    ))
                    SecureField("TMDB API key or read access token", text: Binding(
                        get: { media.tmdbKey },
                        set: { media.setTMDBKey($0) }
                    ))
                    Button {
                        Task { await media.scan() }
                    } label: {
                        Label(media.scanState.isWorking ? "Scanning…" : "Scan library now", systemImage: "arrow.clockwise")
                    }
                    .disabled(media.scanState.isWorking || !media.isConfigured)
                    switch media.scanState {
                    case .working(let message), .done(let message), .failed(let message):
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    case .idle:
                        EmptyView()
                    }
                } header: {
                    Text("Movies & TV (TorBox WebDAV)")
                } footer: {
                    Text("For TorBox, keep the server as https://webdav.torbox.app, use the username torbox, and paste your TorBox API key as the password. Get a free TMDB key at themoviedb.org › Settings › API. Your password and keys are stored in the iOS Keychain.")
                }

                Section {
                    SecureField("SteamGridDB API key", text: Binding(
                        get: { steamGridKey },
                        set: { value in
                            steamGridKey = value
                            SteamGridDB.setAPIKey(value)
                        }
                    ))
                    Button {
                        fillingArt = true
                        Task { @MainActor in
                            _ = await ArtFetcher.shared.fillInAllGames(store: store)
                            fillingArt = false
                        }
                    } label: {
                        Label(fillingArt ? "Filling in…" : "Fill in missing art for games", systemImage: "sparkles")
                    }
                    .disabled(steamGridKey.isEmpty || fillingArt)
                    if let message = fetcher.lastMessage {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Artwork")
                } footer: {
                    Text("Get a free key at steamgriddb.com › Preferences › API. Games and emulators then get box art, a banner and a logo by name. To pick different images, edit a tile and tap Find art.")
                }

                Section {
                    LabeledContent("Apple Music access", value: musicStatus)
                    if music.authorization == .notDetermined {
                        Button("Allow access") { music.requestAccess() }
                    }
                } header: {
                    Text("Music")
                }

                Section("Controls") {
                    LabeledContent("D-pad / left stick", value: "Move")
                    LabeledContent("A", value: "Open / select")
                    LabeledContent("B", value: "Back / close")
                    LabeledContent("X", value: "Manage (Home), refresh (Movies & TV)")
                    LabeledContent("Y", value: "Add (Home), play (Movies & TV), pause (Music), subtitles (player)")
                    LabeledContent("L1 / R1", value: "Shelves, seasons, skip tracks")
                    LabeledContent("L2 / R2", value: "Home · Movies & TV · Music")
                    LabeledContent("Right stick click", value: "Search Movies & TV or Music")
                    LabeledContent("X / Y in the player", value: "Audio / Subtitles list")
                    LabeledContent("↑ in the player", value: "Fit · Fill · Stretch")
                    LabeledContent("Menu (≡)", value: "Guide")
                    LabeledContent("View (⧉)", value: "Settings")
                }

                Section {
                    Button {
                        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "square.2.layers.3d")
                    }
                } header: {
                    Text("Come back here after a game")
                } footer: {
                    Text("In Shortcuts › Automation, add an “App” automation, pick your games and media apps, choose “Is Closed”, set it to Run Immediately, and give it one action: Open App › DuoHome.")
                }

                Section {
                    ShareLink(item: store.fileURL) {
                        Label("Export library backup", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        importing = true
                    } label: {
                        Label("Import library backup", systemImage: "square.and.arrow.down")
                    }
                    if let importMessage {
                        Text(importMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("Restore sample library", role: .destructive) { confirmReset = true }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Backups hold your tiles and how they open. Cover art isn't included.")
                }

                Section {
                    LabeledContent("Version", value: version)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    importMessage = store.importLibrary(from: url)
                        ? "Library imported."
                        : "That file isn't a DuoHome backup."
                case .failure:
                    importMessage = "Couldn't open that file."
                }
            }
            .confirmationDialog("Replace your library with the sample tiles?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Replace library", role: .destructive) { store.resetToSamples() }
            }
        }
    }
}
