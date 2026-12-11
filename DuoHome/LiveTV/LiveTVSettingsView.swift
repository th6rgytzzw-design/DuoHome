import SwiftUI

/// Settings › Live TV: the provider login, playback options and the guide.
struct LiveTVSettingsView: View {
    @EnvironmentObject private var live: LiveTVStore

    @State private var confirmClearFavorites = false
    @State private var confirmClearRecents = false

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    var body: some View {
        Form {
            Section {
                TextField("Server address", text: $live.server)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Username", text: $live.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: Binding(
                    get: { live.password },
                    set: { live.setPassword($0) }
                ))
                Button {
                    Task { await live.refresh() }
                } label: {
                    Label(live.state.isLoading ? "Loading…" : "Sign in and load channels", systemImage: "arrow.clockwise")
                }
                .disabled(live.state.isLoading || !live.isConfigured)
                if let message = live.state.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Your provider (Xtream Codes)")
            } footer: {
                Text("The server address usually looks like http://example.com:8080 (most providers use plain http). You can also paste your M3U link (…/get.php?username=…&password=…) into the server box: DuoHome takes the address, username and password from it. Your password is stored in the iOS Keychain.")
            }
            .onChange(of: live.server) { _, value in
                live.applyPastedLink(value)
            }

            if let account = live.account {
                Section("Account") {
                    LabeledContent("Status", value: account.isTrial ? "\(account.status) (trial)" : account.status)
                    if let expires = account.expires {
                        LabeledContent("Expires", value: Self.dateFormat.string(from: expires))
                    }
                    if let max = account.maxConnections {
                        LabeledContent("Streams at once", value: max == 1 ? "1" : "Up to \(max)")
                    }
                    if !live.channels.isEmpty {
                        LabeledContent("Channels", value: "\(live.channels.count)")
                    }
                    if !account.formats.isEmpty {
                        LabeledContent("Formats", value: account.formats.joined(separator: ", "))
                    }
                }
            }

            Section {
                Stepper(value: $live.streamLimit, in: 1...LiveTVStore.maxStreams) {
                    LabeledContent("Streams at once", value: streamsLabel)
                }
                Picker("Stream format", selection: $live.format) {
                    ForEach(LiveStreamFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
            } header: {
                Text("Playback")
            } footer: {
                Text(playbackFooter)
            }

            Section {
                if let updated = live.guideUpdated {
                    LabeledContent("Downloaded", value: updated.formatted(date: .abbreviated, time: .shortened))
                }
                if let message = live.guideState.message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
                Button {
                    Task { await live.loadGuide(force: true) }
                } label: {
                    Label(live.guideState.isLoading ? "Working…" : "Download the guide again", systemImage: "calendar.badge.clock")
                }
                .disabled(live.guideState.isLoading || live.channels.isEmpty || !live.channelsMatchLogin)
                Stepper(value: $live.guideOffsetHours, in: -12...12) {
                    LabeledContent("Move guide times", value: offsetLabel)
                }
            } header: {
                Text("TV Guide")
            } footer: {
                Text("The guide (your provider's xmltv.php) downloads in the background and refreshes every 8 hours. Channels it misses get now and next from the provider one at a time. If what's on now looks a few hours off, the guide is in another time zone: move it by whole hours until it matches.")
            }

            Section {
                Button("Clear favorite channels", role: .destructive) { confirmClearFavorites = true }
                    .disabled(live.favorites.isEmpty)
                Button("Clear recently watched", role: .destructive) { confirmClearRecents = true }
                    .disabled(live.recents.isEmpty)
            } footer: {
                Text("Add or remove a favorite with Y on a channel, or from the banner while you watch.")
            }
        }
        .navigationTitle("Live TV")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove all your favorite channels?", isPresented: $confirmClearFavorites, titleVisibility: .visible) {
            Button("Clear favorites", role: .destructive) { live.clearFavorites() }
        }
        .confirmationDialog("Clear the channels you watched recently?", isPresented: $confirmClearRecents, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { live.clearRecents() }
        }
    }

    private var streamsLabel: String {
        let limit = "\(live.streamLimit)"
        guard let max = live.account?.maxConnections else { return limit }
        return "\(limit) · your plan: \(max)"
    }

    private var playbackFooter: String {
        var text: String
        switch live.streamLimit {
        case 1:
            text = "1: DuoHome only ever opens one stream. The corner preview and full screen share it, and changing channel closes the old stream before the new one opens. There's no quad box. "
        case 2:
            text = "2: the next channel starts behind the one you're watching and swaps in when it plays, the channel list over full-screen video previews the highlighted channel, and the quad box shows two channels. "
        default:
            text = "\(live.streamLimit): changing channel and the full-screen preview work as with 2, and the quad box (full screen › A › Quad box) shows up to \(live.streamLimit) channels at once. Each extra box is another stream: more data, more heat and more battery. "
        }
        if let max = live.account?.maxConnections {
            if max < live.streamLimit {
                text += "Your plan allows \(max) at once, so set this to \(max) or fewer: anything past it won't play."
            } else {
                text += "Your plan allows \(max) at once."
            }
        } else {
            text += "Set it to 1 if your plan allows only one."
        }
        text += " Automatic format uses MPEG-TS unless your plan only allows HLS."
        return text
    }

    private var offsetLabel: String {
        let hours = live.guideOffsetHours
        if hours == 0 { return "No change" }
        return hours > 0 ? "+\(hours) h" : "\(hours) h"
    }
}
