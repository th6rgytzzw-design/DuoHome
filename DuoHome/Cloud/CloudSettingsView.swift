import SwiftUI
import UIKit

/// Settings › Cloud: CloudGear's bundle ID, an optional link pattern for every cloud tile, and
/// tools for finding a link that opens a game straight from DuoHome.
struct CloudSettingsView: View {
    @EnvironmentObject private var store: LibraryStore

    @State private var bundleID = CloudGear.bundleID
    @State private var pattern = CloudGear.linkPattern
    @State private var schemes: [String]?
    @State private var finding = false
    @State private var findMessage: String?
    @State private var tryLink = ""
    @State private var openMessage: String?

    private var cloudGames: [LauncherItem] { store.items(in: .category(.cloud)) }

    /// The first cloud game the pattern can fill in, for "Try the pattern".
    private var sampleGame: LauncherItem? {
        cloudGames.first { CloudGear.patternURL(for: $0) != nil }
    }

    var body: some View {
        Form {
            Section {
                TextField("Bundle ID", text: $bundleID)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onChange(of: bundleID) { _, value in CloudGear.bundleID = value }
                Button {
                    report(CloudGear.openApp(), what: "CloudGear")
                } label: {
                    Label("Open CloudGear", systemImage: "arrow.up.forward.app")
                }
            } header: {
                Text("CloudGear")
            } footer: {
                Text("Cloud games open in CloudGear, which plays GeForce NOW at its top quality. Its App Store bundle ID is \(CloudGear.defaultBundleID); change it only if your copy uses another.")
            }

            Section {
                TextField("e.g. scheme://open?url={gfn}", text: $pattern)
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
            } header: {
                Text("Link pattern")
            } footer: {
                Text("Used by every cloud game that doesn't have its own Quick Launch link. {name} is the game's name, {id} its GeForce NOW ID and {gfn} its GeForce NOW web link (play.geforcenow.com). Leave it empty to just open CloudGear, where you pick the game's Quick Launch bookmark.")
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
                Text("Find a link")
            } footer: {
                Text("CloudGear's Quick Launch bookmarks open from its widgets and Spotlight, but it doesn't document a link other apps can use. This lists the URL schemes iOS has registered for CloudGear (through a private iOS API, so it may come back empty). If one opens CloudGear, try it with a game: scheme://…{gfn}, scheme://…{id} and so on, below or as the pattern above.")
            }

            Section {
                TextField("Any link, e.g. scheme://…", text: $tryLink)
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
                Text("Found one that opens a game? Put it in that game's Quick Launch link (Cloud › X), or make it the pattern above with {gfn}, {id} or {name} where the game goes. You can also ask CloudGear's developer (Bitwise Solutions) for a launch link or a Shortcuts action.")
            }
        }
        .navigationTitle("Cloud")
        .navigationBarTitleDisplayMode(.inline)
    }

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
                findMessage = "iOS wouldn't say which URL schemes CloudGear has."
            }
        }
    }

    private func open(_ url: URL, what: String) {
        UIApplication.shared.open(url, options: [:]) { opened in
            Task { @MainActor in
                openMessage = opened ? "Sent \(what)." : "iOS couldn't open \(what)."
                if !opened { findMessage = openMessage }
            }
        }
    }

    private func report(_ opened: Bool, what: String) {
        openMessage = opened ? "Opened \(what)." : "Couldn't open \(what). Check the bundle ID."
    }
}
