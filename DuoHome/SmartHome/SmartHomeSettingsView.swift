import HomeKit
import SwiftUI

/// Settings › Smart Home: the HomeKit check (Phase 11's quick test), which home the tab shows,
/// and movie mode.
struct SmartHomeSettingsView: View {
    @ObservedObject private var smartHome = SmartHome.shared
    @ObservedObject private var movieMode = MovieMode.shared
    @State private var checkedAt = Date()

    private var authorizationText: String {
        guard smartHome.started else { return "Not asked yet" }
        let status = smartHome.authorization
        if status.contains(.authorized) { return "Allowed" }
        if status.contains(.restricted) { return "Restricted on this iPhone" }
        if status.contains(.determined) { return "Not allowed (Settings › Privacy & Security › HomeKit)" }
        return "Waiting for your answer"
    }

    var body: some View {
        Form {
            check
            if smartHome.homes.count > 1 {
                Section("Home") {
                    Picker("Show", selection: Binding(
                        get: { smartHome.home?.uniqueIdentifier.uuidString ?? "" },
                        set: { smartHome.selectedHomeID = $0 }
                    )) {
                        ForEach(smartHome.homes, id: \.uniqueIdentifier) { home in
                            Text(home.name).tag(home.uniqueIdentifier.uuidString)
                        }
                    }
                }
            }
            movie
        }
        .navigationTitle("Smart Home")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: The check

    private var check: some View {
        let signature = HomeKitCheck.signatureHasHomeKit()
        let profile = HomeKitCheck.profile()
        return Section {
            row("Signed with HomeKit", signature.map { $0 ? "Yes" : "No" } ?? "Can't tell", ok: signature)
            if let profile {
                row("Profile allows HomeKit", profile.allowsHomeKit ? "Yes" : "No", ok: profile.allowsHomeKit)
                if let name = profile.name { LabeledContent("Profile", value: name) }
                if let team = profile.team { LabeledContent("Team", value: team) }
                if let expires = profile.expires {
                    LabeledContent("Profile expires", value: expires.formatted(date: .abbreviated, time: .omitted))
                }
            } else {
                row("Profile allows HomeKit", "No profile found", ok: nil)
            }
            row("HomeKit access", authorizationText, ok: smartHome.started ? smartHome.isAuthorized : nil)
            VStack(alignment: .leading, spacing: 4) {
                Text("Homes").font(.subheadline.weight(.semibold))
                Text(smartHome.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if let error = smartHome.lastError {
                Text(error).font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                smartHome.start(force: true)
                smartHome.refresh()
                checkedAt = Date()
            } label: {
                Label(smartHome.started ? "Run the check again" : "Connect to Apple Home", systemImage: "homekit")
            }
            Text(verdict(signature: signature, profile: profile))
                .font(.footnote.weight(.semibold))
        } header: {
            Text("HomeKit check")
        } footer: {
            Text("HomeKit needs the HomeKit entitlement in DuoHome's signature. DuoHome.ipa asks for it, but the tool you sideload with has to ask Apple for it too: Impactor (from a computer) does, SideStore and Sideloadly don't. A free Apple ID can have HomeKit. Until it's there, the Smart Home tab stays hidden. If DuoHome.ipa won't install, use DuoHome-without-HomeKit.ipa from the same release: everything but Smart Home works the same.")
        }
        .id(checkedAt)
    }

    private func verdict(signature: Bool?, profile: HomeKitCheck.Profile?) -> String {
        if smartHome.loaded && !smartHome.homes.isEmpty {
            let accessories = smartHome.homes.reduce(0) { $0 + $1.accessories.count }
            return "HomeKit works: \(smartHome.homes.count == 1 ? "1 home" : "\(smartHome.homes.count) homes"), \(accessories) accessories."
        }
        if signature == false || profile?.allowsHomeKit == false {
            return "Sideloading dropped the HomeKit entitlement, so the Smart Home tab is hidden in this copy. Installing DuoHome.ipa with Impactor (from a computer) asks Apple for HomeKit, even on a free Apple ID."
        }
        if smartHome.started && smartHome.authorization.contains(.determined) && !smartHome.isAuthorized {
            return "The entitlement is there; allow DuoHome in Settings › Privacy & Security › HomeKit."
        }
        if smartHome.loaded {
            return "HomeKit answered with no homes. If the Home app has yours, the entitlement may still be missing."
        }
        return smartHome.started ? "Waiting for HomeKit…" : "Tap Connect to Apple Home to run the check."
    }

    private func row(_ label: String, _ value: String, ok: Bool?) -> some View {
        LabeledContent {
            HStack(spacing: 6) {
                Text(value)
                Image(systemName: ok == true ? "checkmark.circle.fill" : ok == false ? "xmark.circle.fill" : "questionmark.circle")
                    .foregroundStyle(ok == true ? Color.green : ok == false ? Color.red : Color.secondary)
            }
        } label: {
            Text(label)
        }
    }

    // MARK: Movie mode

    private var movie: some View {
        Section {
            Toggle("Movie mode", isOn: $movieMode.enabled)
            Picker("When something starts playing", selection: $movieMode.startScene) {
                Text("Nothing").tag("")
                ForEach(smartHome.allScenes) { scene in
                    Text(scene.name).tag(scene.id)
                }
            }
            .disabled(!movieMode.enabled)
            Picker("When it stops", selection: $movieMode.stopScene) {
                Text("Nothing").tag("")
                ForEach(smartHome.allScenes) { scene in
                    Text(scene.name).tag(scene.id)
                }
            }
            .disabled(!movieMode.enabled)
            Toggle("Live TV full screen counts too", isOn: $movieMode.includesLiveTV)
                .disabled(!movieMode.enabled)
            if let last = movieMode.lastRun {
                Text(last).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Movie mode")
        } footer: {
            Text(smartHome.allScenes.isEmpty
                 ? "Your Apple Home scenes show up here once the HomeKit check works. Make a scene like \"Movie\" (lights dimmed) and \"Movie over\" in the Home app."
                 : "Runs a scene when a movie or show starts playing in Watch, and another \(MovieMode.stopDelay) seconds after it stops (so going straight into the next episode doesn't flash the lights).")
        }
        .onAppear {
            if movieMode.enabled { smartHome.start() }
        }
        .onChange(of: movieMode.enabled) { _, on in
            if on { smartHome.start() }
        }
    }
}
