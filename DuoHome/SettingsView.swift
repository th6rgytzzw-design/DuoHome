import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @Environment(\.dismiss) private var dismiss

    @AppStorage("profileName") private var profileName = "Player 1"
    @State private var confirmReset = false
    @State private var importing = false
    @State private var importMessage: String?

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

                Section {
                    LabeledContent("Controller", value: controller.controllerName ?? "Not connected")
                    LabeledContent("Library", value: "\(store.items.count) items")
                }

                Section("Controls") {
                    LabeledContent("D-pad / left stick", value: "Move")
                    LabeledContent("A", value: "Open")
                    LabeledContent("B", value: "Close menus")
                    LabeledContent("X", value: "Manage selected")
                    LabeledContent("Y", value: "Add")
                    LabeledContent("L1 / R1, up / down", value: "Switch shelf")
                    LabeledContent("L2 / R2", value: "Jump 5")
                    LabeledContent("Menu (≡)", value: "Guide: Discord, recent, settings")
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
