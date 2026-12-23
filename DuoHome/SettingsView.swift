import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var browser: BrowserModel
    @EnvironmentObject private var liveTV: LiveTVStore
    @Environment(\.dismiss) private var dismiss

    @AppStorage("profileName") private var profileName = "Player 1"
    @AppStorage(AppLauncher.rewindBoxReturnKey) private var rewindBoxReturns = true
    @AppStorage(MoviePlayback.dolbyKey) private var dolbyPlayer = true
    @State private var confirmReset = false
    @State private var steamGridKey = SteamGridDB.apiKey
    @ObservedObject private var backup = BackupManager.shared
    @ObservedObject private var voice = VoiceInput.shared
    @State private var fillingArt = false
    @State private var confirmClearBrowser = false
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

    private var liveTVStatus: String {
        guard liveTV.isConfigured else { return "Not set up" }
        guard liveTV.channelsMatchLogin, !liveTV.channels.isEmpty else { return "Not loaded" }
        return "\(liveTV.channels.count) channels"
    }

    private var downloadsStatus: String {
        let downloads = Downloads.shared
        let count = downloads.items.count
        guard count > 0 else { return "None" }
        return "\(count) · " + ByteCountFormatter.string(fromByteCount: downloads.bytesUsed, countStyle: .file)
    }

    private var smartHomeStatus: String {
        let smartHome = SmartHome.shared
        if smartHome.loaded && !smartHome.homes.isEmpty {
            return smartHome.homes.count == 1 ? (smartHome.home?.name ?? "1 home") : "\(smartHome.homes.count) homes"
        }
        if HomeKitCheck.signatureHasHomeKit() == false { return "No HomeKit in this copy" }
        return smartHome.started ? "Connecting…" : "Not connected"
    }

    private var letterboxdStatus: String {
        let letterboxd = Letterboxd.shared
        let rated = letterboxd.ratedCount
        if rated > 0 { return "\(rated) rated" }
        return letterboxd.username.isEmpty ? "Not set up" : letterboxd.username
    }

    private var storeStatus: String {
        let country = Locale.current.localizedString(forRegionCode: StoreSettings.country) ?? StoreSettings.country
        return StoreSettings.controllerOnly ? "\(country) · controller games" : "\(country) · everything"
    }

    private var backupStatus: String {
        if backup.restorePending { return "Restore waiting" }
        if backup.autoEnabled, let last = backup.lastAutoBackup {
            return "Daily · \(last.formatted(.relative(presentation: .named)))"
        }
        return backup.autoEnabled ? "Daily" : "Off"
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
                        Label("Appearance, themes and wallpaper", systemImage: "paintbrush")
                    }
                    NavigationLink {
                        SoundSettingsView()
                    } label: {
                        Label("Sound", systemImage: "speaker.wave.2")
                    }
                    NavigationLink {
                        DisplaySettingsView()
                    } label: {
                        Label("Display, TV and glasses", systemImage: "rectangle.on.rectangle")
                    }
                }

                Section {
                    LabeledContent("Controller", value: controller.controllerName ?? "Not connected")
                    LabeledContent("Library", value: "\(store.items.count) items")
                }

                Section {
                    NavigationLink {
                        BackupSettingsView()
                            .environmentObject(store)
                            .environmentObject(media)
                    } label: {
                        LabeledContent {
                            Text(backupStatus)
                        } label: {
                            Label("Backup and restore", systemImage: "externaldrive")
                        }
                    }
                } footer: {
                    Text("Everything in DuoHome in one file, saved where you choose, plus automatic daily backups to a folder in Files.")
                }

                Section {
                    Toggle("Mic key and L3 on keyboards", isOn: $voice.enabled)
                    LabeledContent("Speech recognition", value: voice.permissionStatus)
                    if voice.needsPermission {
                        Button("Allow speech recognition") { voice.requestPermissions() }
                    }
                } header: {
                    Text("Voice search")
                } footer: {
                    Text("Press L3 (click the left stick) or the mic key on any controller keyboard, then speak: Watch, Music, Store and Add search, and the Browser's address bar and text boxes. It stops after a short pause (or L3 again) and searches; B cancels. Recognition happens on this iPhone, so nothing is sent anywhere.")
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
                    Toggle(isOn: $dolbyPlayer) {
                        Label("Dolby player", systemImage: "hifispeaker.2")
                    }
                    NavigationLink {
                        DownloadsSettingsView()
                            .environmentObject(media)
                    } label: {
                        LabeledContent {
                            Text(downloadsStatus)
                        } label: {
                            Label("Downloads", systemImage: "arrow.down.circle")
                        }
                    }
                    NavigationLink {
                        LetterboxdSettingsView()
                            .environmentObject(media)
                    } label: {
                        LabeledContent {
                            Text(letterboxdStatus)
                        } label: {
                            Label("Letterboxd", systemImage: "star.leadinghalf.filled")
                        }
                    }
                } header: {
                    Text("Watch (TorBox WebDAV)")
                } footer: {
                    Text("For TorBox, keep the server as https://webdav.torbox.app, use the username torbox, and paste your TorBox API key as the password. Get a free TMDB key at themoviedb.org › Settings › API. Your password and keys are stored in the iOS Keychain.\n\nThe Dolby player plays movies and shows with Dolby Atmos, TrueHD and Dolby Vision. If it can't play a file, VLC takes over. Off, everything plays in VLC. Live TV always uses VLC.")
                }

                Section {
                    NavigationLink {
                        LiveTVSettingsView()
                    } label: {
                        LabeledContent {
                            Text(liveTVStatus)
                        } label: {
                            Label("Live TV (Xtream Codes)", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                } header: {
                    Text("Live TV")
                } footer: {
                    Text("Your IPTV provider's login, for Watch › Live TV.")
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
                    Text("Get a free key at steamgriddb.com › Preferences › API. Games, emulators and cloud games then get box art, a banner and a logo by name. To pick different images, edit a tile and tap Find art.")
                }

                Section {
                    NavigationLink {
                        SmartHomeSettingsView()
                    } label: {
                        LabeledContent {
                            Text(smartHomeStatus)
                        } label: {
                            Label("Smart Home", systemImage: "homekit")
                        }
                    }
                } header: {
                    Text("Smart Home")
                } footer: {
                    Text("The HomeKit check (does this copy of DuoHome have HomeKit?), and movie mode: a scene when something starts playing in Watch, another when it stops.")
                }

                Section {
                    NavigationLink {
                        CloudSettingsView()
                    } label: {
                        Label("Cloud and CloudGear", systemImage: "cloud")
                    }
                } header: {
                    Text("Cloud")
                } footer: {
                    Text("How the games on Games › Cloud open in CloudGear, and tools for finding a link that goes straight into a game.")
                }

                Section {
                    NavigationLink {
                        StoreSettingsView()
                    } label: {
                        LabeledContent {
                            Text(storeStatus)
                        } label: {
                            Label("Store", systemImage: "bag")
                        }
                    }
                } header: {
                    Text("Store")
                } footer: {
                    Text("The country for prices, showing only controller games, your Steam account (to mark games you own) and clearing the store caches.")
                }

                Section {
                    LabeledContent("Apple Music access", value: musicStatus)
                    if music.authorization == .notDetermined {
                        Button("Allow access") { music.requestAccess() }
                    }
                } header: {
                    Text("Music")
                }

                Section {
                    TextField("Home page", text: $browser.homePage)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker("Search with", selection: $browser.searchEngine) {
                        ForEach(SearchEngine.allCases) { engine in
                            Text(engine.title).tag(engine)
                        }
                    }
                    Toggle("Open sites as desktop", isOn: $browser.desktopByDefault)
                    Button("Clear history and website data", role: .destructive) { confirmClearBrowser = true }
                } header: {
                    Text("Browser")
                } footer: {
                    Text("The Browser keeps its own sign-ins, separate from the Discord panel. Bookmarks are in the Browser under X › Bookmarks. Desktop sites apply to new tabs (and tabs opened from them); switch one tab with X › Request desktop site.")
                }

                Section("Controls") {
                    LabeledContent("D-pad / left stick", value: "Move")
                    LabeledContent("A", value: "Open / select")
                    LabeledContent("B", value: "Back / close")
                    LabeledContent("X", value: "Details or see all (Home), manage (Games), refresh (Watch)")
                    LabeledContent("Y", value: "Add (Games), play (Home, Watch), favorite (Live TV), pause (Music), subtitles (player)")
                    LabeledContent("L1 / R1", value: "Games shelves (All Games · Native · Cloud · Switch · PS2 · Wii · GameCube, then any other console you've added games for), the Store's two stores, seasons, skip tracks, Smart Home rooms")
                    LabeledContent("L2 / R2", value: "Home · Games · Store · Watch · Music · Smart Home (when HomeKit works) · Browser")
                    LabeledContent("Right stick", value: "Scroll movie, show and Store game pages (and the Browser)")
                    LabeledContent("Right stick click", value: "Search Watch, Music or the Store")
                    LabeledContent("Left stick click (on a keyboard)", value: "Voice search: speak, then it searches")
                    LabeledContent("R3 in Games", value: "Sort: Recently played · Most played")
                    LabeledContent("↑ from the top of Watch", value: "For You · Live TV · TV Guide · All Movies · All Shows · Search")
                    LabeledContent("X / Y in the player", value: "Audio / Subtitles list")
                    LabeledContent("↑ in the player", value: "Fit · Fill · Stretch")
                    LabeledContent("Menu (≡)", value: "Guide, with downloads and Apple Music's Now Playing on top")
                    LabeledContent("→ from Play (movie page)", value: "Open on Letterboxd")
                    LabeledContent("View (⧉)", value: "Settings")
                }

                Section("Store controls") {
                    LabeledContent("L1 / R1", value: "App Store · Steam on GeForce NOW")
                    LabeledContent("A", value: "A game's page, or a row's Show all")
                    LabeledContent("Y", value: "Add to or remove from your Wishlist")
                    LabeledContent("X", value: "Refresh (rows), sort (Show all)")
                    LabeledContent("Show all", value: "L1/R1 category or genre, ≡ filters, L2/R2 jump rows")
                    LabeledContent("Game page", value: "←→ buttons, ↓ screenshots, A press, Y Wishlist, B close")
                    LabeledContent("Get (App Store sheet)", value: "Touch only; B closes it")
                }

                Section("Live TV controls") {
                    LabeledContent("Channel list", value: "↑↓ move, ←→ category, A watch, Y favorite, B categories")
                    LabeledContent("TV Guide", value: "←→ time, ↑↓ channel, L1/R1 category, A watch, B back to now")
                    LabeledContent("↑ / ↓ or L1 / R1", value: "Change channel (full screen)")
                    LabeledContent("A", value: "Banner with now and next; ←→ then A for Channels, Quad box, Favorite, Audio, Subtitles, Fit")
                    LabeledContent("X", value: "Channel list over the video")
                    LabeledContent("Y", value: "Last channel")
                    LabeledContent("B", value: "Back to the corner preview")
                }

                Section("Quad box (Live TV, experimental)") {
                    LabeledContent("D-pad", value: "Move between boxes; the highlighted box has the sound")
                    LabeledContent("A", value: "That box full screen; A again back to the quad box")
                    LabeledContent("X", value: "Channel list for that box")
                    LabeledContent("L1 / R1", value: "Change that box's channel")
                    LabeledContent("Y", value: "Swap it into the big (first) box")
                    LabeledContent("R3", value: "Layout: 2×2 · 1 + 3 · Side by side")
                    LabeledContent("B", value: "Leave for normal full screen on that channel")
                }

                Section("Smart Home controls") {
                    LabeledContent("↑ / ↓", value: "Move between tiles")
                    LabeledContent("A", value: "Turn on or off, run a scene, watch a camera")
                    LabeledContent("← / →", value: "Dim a light (fan speed, blind position, temperature)")
                    LabeledContent("L1 / R1", value: "Scenes · rooms · Cameras")
                    LabeledContent("X / Y", value: "Refresh / next home")
                    LabeledContent("Camera", value: "←→ camera, Y sound, B close")
                }

                Section("Browser controls") {
                    LabeledContent("Left stick", value: "Move the cursor")
                    LabeledContent("Right stick", value: "Scroll")
                    LabeledContent("L2 or A / R2", value: "Click / right-click")
                    LabeledContent("L1 / R1", value: "Back / forward")
                    LabeledContent("B", value: "Back, or leave the Browser")
                    LabeledContent("Hold B", value: "Home")
                    LabeledContent("Y / X", value: "Address bar / menu (and leave full screen)")
                    LabeledContent("D-pad", value: "↑↓ scroll a screen, ←→ switch tabs")
                    LabeledContent("Menu (≡)", value: "Guide (other tabs, Now Playing)")
                }

                Section {
                    Toggle("Back to DuoHome after RewindBox games", isOn: $rewindBoxReturns)
                    Button {
                        if let url = URL(string: "shortcuts://") { UIApplication.shared.open(url) }
                    } label: {
                        Label("Open Shortcuts", systemImage: "square.2.layers.3d")
                    }
                } header: {
                    Text("Come back here after a game")
                } footer: {
                    Text("RewindBox games (with the play-link patch for RewindBox 0.0.12) bring you back here when you quit the game, so they don't need an automation. For other games and apps: in Shortcuts › Automation, add an “App” automation, pick them, choose “Is Closed”, set it to Run Immediately, and give it one action: Open App › DuoHome.")
                }

                Section {
                    Button("Restore sample library", role: .destructive) { confirmReset = true }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Backups, and the older tiles-only library file, are in Backup and restore above.")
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
            .confirmationDialog("Replace your library with the sample tiles?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Replace library", role: .destructive) { store.resetToSamples() }
            }
            .confirmationDialog("Clear the Browser's history, cookies and sign-ins?", isPresented: $confirmClearBrowser, titleVisibility: .visible) {
                Button("Clear", role: .destructive) { browser.clearBrowsingData() }
            }
        }
        // Lets screens deep in Settings (Themes' "Try it on") close the whole sheet.
        .environment(\.closeSettings, { dismiss() })
    }
}
