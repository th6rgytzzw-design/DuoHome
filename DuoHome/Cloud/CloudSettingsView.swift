import SwiftUI
import UIKit

/// Settings › Cloud: CloudGear's bundle ID, a link tester for finding the `cloudgear://` form
/// that opens a game, the link pattern every cloud tile uses, and a URL-scheme finder.
struct CloudSettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @ObservedObject private var catalog = GFNCatalog.shared
    @ObservedObject private var steam = SteamLibrary.shared

    @State private var bundleID = CloudGear.bundleID
    @State private var pattern = CloudGear.linkPattern
    @State private var schemes: [String]?
    @State private var finding = false
    @State private var findMessage: String?
    @State private var tryLink = ""
    @State private var openMessage: String?
    /// The link tester's game: its GeForce NOW link (or game-id), name and store copy.
    @State private var testLink = ""
    @State private var testName = ""
    @State private var testStoreID = ""
    @State private var storeOnly = CloudGear.storeOnlyFallback
    @State private var firstStore = CloudGear.firstStore
    @State private var testMessage: String?

    private var cloudGames: [LauncherItem] { store.items(in: .category(.cloud)) }

    private var testGameID: String? { CloudGear.gameID(from: testLink) }

    /// The first cloud game the pattern can fill in, for "Try it with …".
    private var sampleGame: LauncherItem? {
        cloudGames.first { CloudGear.patternURL(for: $0) != nil }
    }

    /// Cloud games the pattern can't fill in yet (no game link, or no store).
    private var gamesNeedingLinks: [LauncherItem] {
        cloudGames.filter { CloudGear.route(for: $0) == .needsGameInfo }
    }

    /// The tester game's store copies, from NVIDIA's list.
    private var testVariants: [GFNVariant] {
        catalog.game(named: testName)?.variants ?? []
    }

    private var steamStatus: String {
        switch steam.status {
        case .notSetUp: return "Add your Steam account in Settings › Store"
        case .loading: return "Looking…"
        case .failed: return "Steam didn't answer"
        case .idle, .ready:
            guard !steam.games.isEmpty else { return "Not looked at yet" }
            let onCloud = steam.candidates(in: store)
            let added = onCloud.filter(\.added).count
            return onCloud.isEmpty ? "\(steam.games.count) games" : "\(onCloud.count) on GeForce NOW · \(added) in Cloud"
        }
    }

    var body: some View {
        Form {
            Section {
                Button {
                    steam.openRequests.send()
                } label: {
                    Label("Add your Steam library…", systemImage: "square.stack.3d.down.right")
                }
                .disabled(!StoreSettings.hasSteamAccount)
                LabeledContent("Your Steam games", value: steamStatus)
                Toggle("Keep it in sync", isOn: $steam.keepInSync)
                    .disabled(!StoreSettings.hasSteamAccount)
                if let fetched = steam.fetchedAt {
                    LabeledContent("Last looked", value: fetched.formatted(.relative(presentation: .named)))
                }
            } header: {
                Text("Your Steam library")
            } footer: {
                Text("Every game you own on Steam that's on GeForce NOW, added to Games › Cloud in one go on its Steam copy, so it starts in one press (art from SteamGridDB fills in afterwards). With Keep it in sync on, games you buy later are added once a day, with a message. Cloud games also show your Steam hours, which count PC play too. Uses the SteamID and key in Settings › Store.")
            }

            Section {
                TextField("Bundle ID", text: $bundleID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: bundleID) { _, value in CloudGear.bundleID = value }
                Button {
                    openMessage = CloudGear.openApp() ? "Opened CloudGear." : "Couldn't open CloudGear. Check the bundle ID."
                } label: {
                    Label("Open CloudGear", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("CloudGear")
            } footer: {
                Text("Cloud games open in CloudGear, which plays GeForce NOW at its top quality. Its App Store bundle ID is \(CloudGear.defaultBundleID); change it only if your copy uses another.")
            }

            Section {
                TextField("e.g. cloudgear://open?url={gfn}", text: $pattern)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: pattern) { _, value in CloudGear.linkPattern = value }
                if let game = sampleGame, let url = CloudGear.patternURL(for: game) {
                    Button {
                        open(url, what: game.name)
                    } label: {
                        Label("Try it with \(game.name)", systemImage: "play.fill")
                    }
                    Text(url.absoluteString)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if pattern != CloudGear.directLaunchPattern {
                    Button {
                        pattern = CloudGear.directLaunchPattern
                        CloudGear.linkPattern = CloudGear.directLaunchPattern
                    } label: {
                        Label("Use the direct-launch link", systemImage: "arrow.uturn.backward")
                    }
                }
                Picker("Store to pick first", selection: Binding(
                    get: { firstStore },
                    set: { value in
                        firstStore = value
                        CloudGear.firstStore = value
                    }
                )) {
                    ForEach(GFNGame.storeOrder, id: \.self) { Text($0).tag($0) }
                }
                Toggle("Games without a game-id: store-only link", isOn: Binding(
                    get: { storeOnly },
                    set: { value in
                        storeOnly = value
                        CloudGear.storeOnlyFallback = value
                    }
                ))
                if !catalog.source.isEmpty {
                    LabeledContent("Game list", value: catalog.source)
                        .font(.footnote)
                }
                if !gamesNeedingLinks.isEmpty {
                    Text("\(gamesNeedingLinks.count) of your cloud games need more before this works for them: \(gamesNeedingLinks.prefix(4).map { "\($0.name) (\(CloudGear.missingInfo(for: $0) ?? "its link"))" }.joined(separator: ", "))\(gamesNeedingLinks.count > 4 ? "…" : ""). In Cloud, press X on a game to add it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Link pattern")
            } footer: {
                Text("Every cloud game without its own Quick Launch link uses this. The default starts the game straight away: GeForce NOW's direct-launch address, opened in CloudGear. It needs the store copy you own: picked from NVIDIA's list when you add a game (\"Store to pick first\" decides which when it's on several stores; change one game in Cloud › X). With the store-only link on, that's all a game needs. A game with its GeForce NOW link pasted in uses the full link. NVIDIA's list has no Xbox or Game Pass copies; for those, see the tester below. {name} is the game's name, {id} its GeForce NOW game-id (from its link), {cms} the ID of the store copy you play (from NVIDIA's list; pick the store in Cloud › X). {gfn} is its GeForce NOW link, encoded to go after ?url=. {enc:…} fills in what's inside and encodes it as a whole, for building an address after ?url=. Leave this empty to just open CloudGear.")
            }

            linkTester

            Section {
                Button {
                    findSchemes()
                } label: {
                    Label(finding ? "Looking…" : "Find CloudGear's URL schemes", systemImage: "magnifyingglass")
                }
                .disabled(finding)
                if let findMessage {
                    Text(findMessage).font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(schemes ?? [], id: \.self) { scheme in
                    Button {
                        if let url = URL(string: "\(scheme)://") { open(url, what: "\(scheme)://") }
                    } label: {
                        LabeledContent {
                            Text("Try").foregroundStyle(.tint)
                        } label: {
                            Text("\(scheme)://").font(.body.monospaced())
                        }
                    }
                    .foregroundStyle(.primary)
                }
            } header: {
                Text("URL schemes")
            } footer: {
                Text("Lists the schemes iOS has registered for CloudGear (through a private iOS API, so it may come back empty). cloudgear:// is known to work.")
            }

            Section {
                TextField("Any link, e.g. cloudgear://…", text: $tryLink)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button {
                    let trimmed = tryLink.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let url = URL(string: trimmed), url.scheme != nil {
                        open(url, what: trimmed)
                    } else {
                        openMessage = "That isn't a link."
                    }
                } label: {
                    Label("Open it", systemImage: "link")
                }
                .disabled(tryLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let openMessage {
                    Text(openMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Try a link")
            } footer: {
                Text("Opens anything you type, for testing. You can also ask CloudGear's developer (Bitwise Solutions) which link opens a game or a Quick Launch bookmark.")
            }
        }
        .navigationTitle("Cloud")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if testName.isEmpty {
                let first = cloudGames.first(where: { CloudGear.isGameLinkID($0.cloudGameID) }) ?? cloudGames.first
                if let first { load(first) }
            }
        }
        .task { await catalog.load() }
    }

    // MARK: Link tester

    private var linkTester: some View {
        Section {
            if !cloudGames.isEmpty {
                Menu {
                    ForEach(cloudGames) { game in
                        Button(game.name) { load(game) }
                    }
                } label: {
                    Label("Use one of your cloud games", systemImage: "cloud")
                }
            }
            TextField("Game name", text: $testName)
                .textInputAutocapitalization(.words)
            if testVariants.isEmpty {
                TextField("Store copy ID (cmsId)", text: $testStoreID)
                    .keyboardType(.numberPad)
            } else {
                Picker("Store you play it on", selection: $testStoreID) {
                    if !testVariants.contains(where: { $0.id == testStoreID }) {
                        Text(testStoreID.isEmpty ? "Choose" : testStoreID).tag(testStoreID)
                    }
                    ForEach(testVariants, id: \.id) { variant in
                        Text("\(variant.store) · \(variant.id)").tag(variant.id)
                    }
                }
                TextField("Or another store copy ID", text: $testStoreID)
                    .keyboardType(.numberPad)
                    .font(.footnote)
            }
            HStack {
                TextField("GeForce NOW game link", text: $testLink)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Paste") {
                    if let text = UIPasteboard.general.url?.absoluteString ?? UIPasteboard.general.string {
                        testLink = text
                    }
                }
                .buttonStyle(.borderless)
            }
            if let id = testGameID {
                LabeledContent("game-id", value: id)
                    .font(.footnote.monospaced())
            } else if !testLink.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("No game-id in that link. Copy the address of the game's own page; it has game-id= in it.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let testMessage {
                Text(testMessage).font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(CloudGear.candidates) { candidate in
                candidateRow(candidate)
            }
        } header: {
            Text("Link tester")
        } footer: {
            Text("The first link (with the game-id) and the second (store copy only) are the ones cloud games use; both start a game when the store copy is one you own. For an Xbox or Game Pass game, which NVIDIA's list has no copy of: paste its GeForce NOW link and Try the two \"just the game-id\" links. The rest are forms tried while finding these, kept for checking if GeForce NOW or CloudGear changes.")
        }
        .onChange(of: testLink) { _, text in
            if let storeID = CloudGear.storeID(from: text) { testStoreID = storeID }
        }
        .onChange(of: testName) { _, _ in
            // A new name: default to the preferred store copy if the current one isn't this game's,
            // and the game's link from the catalog if none is pasted.
            if !testVariants.contains(where: { $0.id == testStoreID }),
               let best = GFNGame.preferred(testVariants) {
                testStoreID = best.id
            }
            if testGameID == nil, let appID = catalog.game(named: testName)?.appID {
                testLink = CloudGear.geForceNowLink(gameID: appID)
            }
        }
    }

    private func load(_ game: LauncherItem) {
        testName = game.name
        testStoreID = game.cloudCmsID
        let appID = CloudGear.isGameLinkID(game.cloudGameID) ? game.cloudGameID : catalog.game(named: game.name)?.appID
        testLink = appID.map { CloudGear.geForceNowLink(gameID: $0) } ?? ""
        if testStoreID.isEmpty, let best = GFNGame.preferred(catalog.game(named: game.name)?.variants ?? []) {
            testStoreID = best.id
        }
    }

    private func candidateRow(_ candidate: CloudGear.Candidate) -> some View {
        let url = CloudGear.fill(candidate.pattern, name: testName, gameID: testGameID ?? "", storeID: testStoreID)
        let inUse = pattern == candidate.pattern
        var needs: [String] = []
        if CloudGear.needsGameID(candidate.pattern) && testGameID == nil { needs.append("the game's link") }
        if CloudGear.needsStoreID(candidate.pattern) && testStoreID.isEmpty { needs.append("a store") }
        return VStack(alignment: .leading, spacing: 6) {
            Text(candidate.note)
                .font(.subheadline.weight(.semibold))
            Text(url?.absoluteString ?? "Needs \(needs.joined(separator: " and "))")
                .font(.caption.monospaced())
                .foregroundStyle(url == nil ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
                .lineLimit(4)
                .textSelection(.enabled)
            HStack(spacing: 18) {
                Button {
                    if let url { open(url, what: "that link") }
                } label: {
                    Label("Try", systemImage: "play.fill")
                }
                .disabled(url == nil)
                Button {
                    use(candidate)
                } label: {
                    Label(inUse ? "In use" : "Use for all games", systemImage: inUse ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .disabled(inUse)
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
        }
        .padding(.vertical, 2)
    }

    /// Makes a tested form the pattern for every cloud game. The tester's game-id and store are
    /// saved to the cloud game of the same name, where it doesn't have them yet.
    private func use(_ candidate: CloudGear.Candidate) {
        pattern = candidate.pattern
        CloudGear.linkPattern = candidate.pattern
        var note = "Every cloud game now opens with this link."
        if let game = cloudGames.first(where: { $0.name.localizedCaseInsensitiveCompare(testName) == .orderedSame }) {
            let id = testGameID
            let storeID = testStoreID
            let storeName = testVariants.first { $0.id == storeID }?.store
            store.modify(game.id) { tile in
                if let id, !CloudGear.isGameLinkID(tile.cloudGameID) { tile.cloudGameID = id }
                if !storeID.isEmpty && tile.cloudCmsID.isEmpty {
                    tile.cloudCmsID = storeID
                    if let storeName { tile.cloudStore = storeName }
                }
            }
            note += " \(game.name) is set up for it."
        }
        if CloudGear.needsGameID(candidate.pattern) {
            note += " Other games need their GeForce NOW link pasted in once (Cloud › X)."
        }
        testMessage = note
    }

    // MARK: Helpers

    private func findSchemes() {
        finding = true
        findMessage = nil
        let target = bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? CloudGear.defaultBundleID : bundleID
        Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) { InstalledApps.urlSchemes(bundleID: target) }.value
            finding = false
            schemes = found
            if let found {
                findMessage = found.isEmpty
                    ? "iOS lists no URL schemes for \(target). Check the bundle ID, or that CloudGear is installed."
                    : "\(found.count) found. Tap one to see if it opens CloudGear."
            } else {
                findMessage = "iOS wouldn't say which URL schemes CloudGear has. cloudgear:// is known to work."
            }
        }
    }

    private func open(_ url: URL, what: String) {
        UIApplication.shared.open(url, options: [:]) { opened in
            Task { @MainActor in
                let message = opened ? "Sent \(what)." : "iOS couldn't open \(what)."
                openMessage = message
                testMessage = opened ? nil : message
            }
        }
    }
}
