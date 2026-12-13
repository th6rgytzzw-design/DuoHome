import PhotosUI
import SwiftUI
import UIKit

/// Add / edit sheet. Touch-driven; B on the controller closes it.
struct EditorView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool

    @State private var item: LauncherItem
    @State private var art: UIImage?
    @State private var artChanged = false
    @State private var photo: PhotosPickerItem?
    @State private var confirmDelete = false
    @State private var testMessage: String?
    /// Cloud games: the game's GeForce NOW link (or game-id) as typed or pasted.
    @State private var cloudLinkText: String
    @ObservedObject private var fetcher = ArtFetcher.shared
    @ObservedObject private var catalog = GFNCatalog.shared
    @ObservedObject private var playTime = PlayTime.shared
    @State private var confirmResetPlayTime = false

    init(item: LauncherItem, isNew: Bool, initialArt: UIImage?) {
        self.isNew = isNew
        _item = State(initialValue: item)
        _art = State(initialValue: initialArt)
        _cloudLinkText = State(initialValue: CloudGear.isGameLinkID(item.cloudGameID)
                                ? CloudGear.geForceNowLink(gameID: item.cloudGameID) : "")
    }

    private var canSave: Bool {
        !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Tiles that can say which console they're for.
    private var isGameLike: Bool {
        item.category == .game || item.category == .emulator || item.method == .rewindBox
    }

    private var hasLaunchTarget: Bool {
        let target = item.target.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = item.fallbackShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        // Cloud games always have somewhere to go: CloudGear itself.
        return !target.isEmpty || (item.method == .bundleID && !fallback.isEmpty) || item.method == .cloudGear
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TileView(item: item, art: art, size: 132)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Details") {
                    TextField("Name", text: $item.name)
                        .textInputAutocapitalization(.words)
                    Picker("Shelf", selection: $item.category) {
                        ForEach(ItemCategory.allCases) { category in
                            Label(category.singular, systemImage: category.symbol).tag(category)
                        }
                    }
                    if isGameLike {
                        Picker("Console", selection: $item.platform) {
                            Text("None").tag("")
                            ForEach(GameConsole.allCases) { console in
                                Text(console.title).tag(console.rawValue)
                            }
                        }
                    }
                }

                Section {
                    artStrip
                    NavigationLink {
                        ArtworkPickerView(item: $item, tileArt: $art, tileArtChanged: $artChanged)
                    } label: {
                        Label("Find art on SteamGridDB", systemImage: "sparkle.magnifyingglass")
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(art == nil ? "Tile art from Photos" : "Change tile art from Photos", systemImage: "photo.on.rectangle")
                    }
                    if art != nil {
                        Button("Remove tile art", role: .destructive) {
                            art = nil
                            artChanged = true
                        }
                    }
                } header: {
                    Text("Artwork")
                } footer: {
                    Text(SteamGridDB.isConfigured
                         ? "New games get box art, a banner and a logo from SteamGridDB automatically. Tap Find art to pick different images."
                         : "Add a free SteamGridDB API key in Settings › Artwork to fill in box art, banners and logos automatically.")
                }

                Section {
                    Picker("Open with", selection: $item.method) {
                        ForEach(LaunchMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    switch item.method {
                    case .rewindBox:
                        TextField("Game name, as RewindBox shows it", text: $item.target)
                            .autocorrectionDisabled()
                        Picker("Console", selection: $item.platform) {
                            Text("Any").tag("")
                            ForEach(GameConsole.rewindBox) { console in
                                Text(console.title).tag(console.rawValue)
                            }
                        }
                    case .bundleID:
                        TextField("Bundle ID, e.g. com.firecore.infuse", text: $item.target)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Fallback shortcut (optional), e.g. Open Kodi", text: $item.fallbackShortcut)
                            .autocorrectionDisabled()
                    case .shortcut:
                        TextField("Shortcut name, e.g. Open Kodi", text: $item.target)
                            .autocorrectionDisabled()
                        TextField("Text to pass in (optional)", text: $item.shortcutInput)
                            .autocorrectionDisabled()
                    case .url:
                        TextField("e.g. infuse://", text: $item.target)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    case .cloudGear:
                        HStack {
                            TextField("GeForce NOW game link", text: $cloudLinkText)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Paste") {
                                if let text = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string {
                                    cloudLinkText = text
                                }
                            }
                            .buttonStyle(.borderless)
                        }
                        if !cloudLinkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            && CloudGear.gameID(from: cloudLinkText) == nil {
                            Text("No game-id in that link. Copy the address of the game's own GeForce NOW page; it has game-id= in it.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if CloudGear.isGameLinkID(item.cloudGameID) {
                            LabeledContent("game-id", value: item.cloudGameID)
                                .font(.footnote.monospaced())
                        }
                        cloudStorePicker
                        TextField("Quick Launch link (optional)", text: $item.target)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Button {
                        test()
                    } label: {
                        Label("Test it", systemImage: "play.fill")
                    }
                    .disabled(!hasLaunchTarget)
                    if let testMessage {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("How to open it")
                } footer: {
                    Text(item.method.help)
                }

                if !isNew {
                    Section {
                        let total = playTime.total(for: item.id)
                        LabeledContent("Play time", value: total > 0 ? PlayTimeFormat.short(total) : "None yet")
                        LabeledContent("This week", value: PlayTimeFormat.shortOrNone(playTime.thisWeek(for: item.id)))
                        LabeledContent("Sessions", value: "\(playTime.sessionCount(for: item.id))")
                        if let minutes = SteamLibrary.shared.minutes(for: item) {
                            LabeledContent("On Steam", value: PlayTimeFormat.steam(minutes: minutes))
                        }
                        if total > 0 {
                            Button("Reset play time", role: .destructive) { confirmResetPlayTime = true }
                        }
                    } header: {
                        Text("Play time")
                    } footer: {
                        Text("Counted from when DuoHome opens it until you come back to DuoHome. A session over 6 hours counts as 6, and one under a minute doesn't count.")
                    }

                    Section {
                        Button("Remove from library", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "Add to library" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .onChange(of: item.method) { oldMethod, newMethod in
                carryTarget(from: oldMethod, to: newMethod)
            }
            .onChange(of: cloudLinkText) { _, text in
                // A pasted GeForce NOW link keeps just its game-id (and its store copy, if it
                // names one); clearing the field clears the game-id.
                if let store = CloudGear.storeID(from: text) {
                    item.cloudCmsID = store
                    item.cloudStore = storeName(for: store) ?? item.cloudStore
                }
                if let id = CloudGear.gameID(from: text) {
                    item.cloudGameID = id
                } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          CloudGear.isGameLinkID(item.cloudGameID) {
                    item.cloudGameID = ""
                }
            }
            .onChange(of: photo) { _, newValue in
                guard let newValue else { return }
                Task { @MainActor in
                    if let data = try? await newValue.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        art = image.resized(maxSide: 768)
                        artChanged = true
                    }
                }
            }
            .confirmationDialog("Reset \(item.name)'s play time?", isPresented: $confirmResetPlayTime, titleVisibility: .visible) {
                Button("Reset play time", role: .destructive) { playTime.reset(item.id) }
            }
            .confirmationDialog("Remove \(item.name) from DuoHome?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    store.delete(item.id)
                    dismiss()
                }
            } message: {
                Text("This only removes the tile. The app itself stays installed.")
            }
        }
    }

    /// Cloud games: which store's copy you play, from NVIDIA's list (or typed in when the game
    /// isn't in it). Link patterns use its ID as {cms}.
    @ViewBuilder
    private var cloudStorePicker: some View {
        let variants = catalog.game(named: item.name)?.variants ?? []
        if variants.isEmpty {
            TextField("Store copy ID (cmsId), if you know it", text: $item.cloudCmsID)
                .keyboardType(.numberPad)
                .task { await catalog.load() }
        } else {
            Picker("Store", selection: $item.cloudCmsID) {
                if !variants.contains(where: { $0.id == item.cloudCmsID }) {
                    Text(item.cloudCmsID.isEmpty ? "Choose" : item.cloudCmsID).tag(item.cloudCmsID)
                }
                ForEach(variants, id: \.id) { variant in
                    Text(variant.available ? variant.store : "\(variant.store) (maintenance)").tag(variant.id)
                }
            }
            .onChange(of: item.cloudCmsID) { _, id in
                item.cloudStore = storeName(for: id) ?? item.cloudStore
            }
            // A copy the list doesn't have (an Xbox or Game Pass copy, say), by its ID.
            TextField("Or another store copy ID", text: $item.cloudCmsID)
                .keyboardType(.numberPad)
                .font(.footnote)
        }
    }

    private func storeName(for storeID: String) -> String? {
        catalog.game(named: item.name)?.variants.first { $0.id == storeID }?.store
    }

    /// Switching a shortcut tile to Bundle ID keeps its shortcut as the fallback, and back again.
    private func carryTarget(from oldMethod: LaunchMethod, to newMethod: LaunchMethod) {
        switch (oldMethod, newMethod) {
        case (_, .rewindBox):
            item.target = item.name
            item.category = .game
        case (_, .cloudGear):
            item.target = ""
            item.category = .cloud
        case (.rewindBox, _), (.cloudGear, _):
            item.target = ""
        case (.shortcut, .bundleID):
            if item.fallbackShortcut.isEmpty { item.fallbackShortcut = item.target }
            item.target = ""
        case (.bundleID, .shortcut):
            item.target = item.fallbackShortcut
        case (_, .url) where !item.target.contains("://"):
            item.target = ""
        case (.url, _):
            item.target = ""
        default:
            break
        }
        testMessage = nil
    }

    private func save() {
        var saved = item
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.target = saved.target.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.fallbackShortcut = saved.fallbackShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        if artChanged {
            store.setArt(art, for: saved.id)
            saved.hasArt = art != nil
        }
        store.upsert(saved)
        // New games get their box art, banner and logo filled in from SteamGridDB.
        if isNew && saved.category.isPlayable && SteamGridDB.isConfigured {
            let id = saved.id
            let store = self.store
            Task { @MainActor in await ArtFetcher.shared.fillIn(id, store: store) }
        }
        dismiss()
    }

    /// The tile's four kinds of art, side by side.
    private var artStrip: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(ArtKind.allCases) { kind in
                VStack(spacing: 4) {
                    ZStack {
                        RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous)
                            .fill(kind == .logo ? Theme.tileDeep : Theme.tile)
                        if let image = image(for: kind) {
                            Image(uiImage: image)
                                .resizable()
                                .aspectRatio(contentMode: kind == .logo ? .fit : .fill)
                                .padding(kind == .logo ? 4 : 0)
                        } else {
                            Image(systemName: "photo")
                                .foregroundStyle(Theme.text.opacity(0.35))
                        }
                    }
                    .frame(width: kind == .hero ? 96 : 52, height: kind == .box ? 66 : 44)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(8), style: .continuous))
                    Text(kind.title)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if fetcher.working.contains(item.id) {
                ProgressView()
            }
        }
        .padding(.vertical, 4)
    }

    private func image(for kind: ArtKind) -> UIImage? {
        if kind == .tile { return art }
        return item.has(kind) ? store.art(for: item, kind: kind) : nil
    }

    private func test() {
        let probe = item
        Task { @MainActor in
            let opened = await AppLauncher.launch(probe)
            switch (opened, probe.method) {
            case (true, _):
                testMessage = "Sent. If the right app opened, you're set."
            case (false, .url):
                testMessage = "iOS couldn't open that URL. Check the scheme, or use a Shortcut instead."
            case (false, .shortcut):
                testMessage = "Couldn't reach Shortcuts."
            case (false, .bundleID):
                testMessage = "Couldn't open that bundle ID. Check it in your sideloading app, or add a fallback shortcut."
            case (false, .rewindBox):
                testMessage = "Couldn't open RewindBox. Check that it's installed."
            case (false, .cloudGear):
                testMessage = "Couldn't open CloudGear. Check that it's installed, and its bundle ID in Settings › Cloud."
            }
        }
    }
}
