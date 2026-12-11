import SwiftUI
import UIKit

/// Settings › Cloud: CloudGear's bundle ID, a link tester for finding the `cloudgear://` form
/// that opens a game, the link pattern every cloud tile uses, and a URL-scheme finder.
struct CloudSettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    @State private var bundleID = CloudGear.bundleID
    @State private var pattern = CloudGear.linkPattern
    @State private var schemes: [String]?
    @State private var finding = false
    @State private var findMessage: String?
    @State private var tryLink = ""
    @State private var openMessage: String?
    /// The link tester's game: its GeForce NOW link (or game-id) and name.
    @State private var testLink = ""
    @State private var testName = ""
    @State private var testMessage: String?

    private var cloudGames: [LauncherItem] { store.items(in: .category(.cloud)) }

    private var testGameID: String? { CloudGear.gameID(from: testLink) }

    /// The first cloud game the pattern can fill in, for "Try it with …".
    private var sampleGame: LauncherItem? {
        cloudGames.first { CloudGear.patternURL(for: $0) != nil }
    }

    /// Cloud games the pattern can't fill in yet because they have no game link.
    private var gamesNeedingLinks: [LauncherItem] {
        cloudGames.filter { CloudGear.route(for: $0) == .needsGameLink }
    }

    var body: some View {
        Form {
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

            linkTester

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
                if !gamesNeedingLinks.isEmpty {
                    Text("\(gamesNeedingLinks.count) of your cloud games need their GeForce NOW link before this works for them: \(gamesNeedingLinks.prefix(4).map(\.name).joined(separator: ", "))\(gamesNeedingLinks.count > 4 ? "…" : ""). In Cloud, press X on a game and paste it.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Link pattern")
            } footer: {
                Text("Every cloud game without its own Quick Launch link uses this. {name} is the game's name and {id} its saved GeForce NOW ID. {gfn} is its GeForce NOW link (play.geforcenow.com/games?game-id=…), encoded to go after ?url=; {gfn-raw} is the same link as is, {gfn-path} without https://, and {gfn-old} the older /mall/#/deeplink form. The {gfn} ones need the game's link, so a game added from the list needs it pasted in once (Cloud › X). Leave this empty to just open CloudGear.")
            }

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
                Text("Lists the schemes iOS has registered for CloudGear (through a private iOS API, so it may come back empty). Any extra ones it finds are added to the link tester above.")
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
            if testName.isEmpty, let first = cloudGames.first { testName = first.name }
            if testLink.isEmpty, let linked = cloudGames.first(where: { CloudGear.isGameLinkID($0.cloudGameID) }) {
                testLink = linked.cloudGameID
                testName = linked.name
            }
        }
    }

    // MARK: Link tester

    private var linkTester: some View {
        Section {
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
            TextField("Game name", text: $testName)
                .textInputAutocapitalization(.words)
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
            ForEach(CloudGear.candidates(extraSchemes: schemes ?? [])) { candidate in
                candidateRow(candidate)
            }
        } header: {
            Text("Find the link that opens a game")
        } footer: {
            Text("1. Copy a game's GeForce NOW link: in CloudGear (or play.geforcenow.com in Safari), open the game's page and copy its address or share link. It has game-id= in it. 2. Paste it here. 3. Tap Try on each link below; each one opens CloudGear. 4. When one goes straight to that game, come back and tap Use for all games. Links that only need the name work without step 1.")
        }
    }

    private func candidateRow(_ candidate: CloudGear.Candidate) -> some View {
        let url = CloudGear.fill(candidate.pattern, name: testName, gameID: testGameID ?? "")
        let inUse = pattern == candidate.pattern
        return VStack(alignment: .leading, spacing: 6) {
            Text(candidate.note)
                .font(.subheadline.weight(.semibold))
            Text(url?.absoluteString ?? candidate.pattern)
                .font(.caption.monospaced())
                .foregroundStyle(url == nil ? HierarchicalShapeStyle.tertiary : HierarchicalShapeStyle.secondary)
                .lineLimit(3)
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

    /// Makes a tested form the pattern for every cloud game. The tester's game-id is saved to
    /// the cloud game of the same name, if it doesn't have one yet.
    private func use(_ candidate: CloudGear.Candidate) {
        pattern = candidate.pattern
        CloudGear.linkPattern = candidate.pattern
        var note = "Every cloud game now opens with this link."
        if let id = testGameID,
           let game = cloudGames.first(where: { $0.name.localizedCaseInsensitiveCompare(testName) == .orderedSame }),
           !CloudGear.isGameLinkID(game.cloudGameID) {
            store.modify(game.id) { $0.cloudGameID = id }
            note += " \(game.name) has its game link now."
        }
        let needLinks = CloudGear.Placeholder.needGameLink.contains { candidate.pattern.contains($0) }
        if needLinks {
            note += " Games without their GeForce NOW link still just open CloudGear: in Cloud, press X on one and paste its link."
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
