import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings › Backup (Phase 16a): make a backup now, lock keys and passwords in it with a
/// passcode, automatic backups into a folder in Files, and restoring.
struct BackupSettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var media: MediaLibrary
    @ObservedObject private var backup = BackupManager.shared

    @State private var sheet: BackupSheet?
    @State private var madeFile: URL?
    @State private var message: String?
    @State private var passcode = ""
    @State private var passcodeAgain = ""
    @State private var passcodeMessage: String?
    /// One file picker for the three things picked in Files (SwiftUI shows only one of several).
    @State private var picking = false
    @State private var pickKind: PickKind = .backup
    @State private var restoreMessage: String?
    @State private var current: BackupContents?

    private enum PickKind {
        case folder, backup, oldLibrary

        var types: [UTType] {
            switch self {
            case .folder: return [.folder]
            case .backup: return [BackupCatalog.contentType, .data]
            case .oldLibrary: return [.json]
            }
        }
    }

    private var downloads: [BackupDownload] { BackupDownload.current(media: media) }

    var body: some View {
        Form {
            if backup.restorePending {
                Section {
                    Label("A restore is ready. Close DuoHome and open it again to finish.", systemImage: "arrow.counterclockwise.circle")
                    Button {
                        backup.closeApp()
                    } label: {
                        Label("Close DuoHome now", systemImage: "xmark.circle")
                    }
                    Button("Don't restore", role: .destructive) { backup.cancelPendingRestore() }
                } footer: {
                    Text("The backup goes in the next time DuoHome opens, before anything else loads. Until then, DuoHome carries on as it was.")
                }
            }

            Section {
                Button {
                    makeBackup()
                } label: {
                    Label(backup.work == .backingUp ? "Making a backup…" : "Back up now", systemImage: "externaldrive.badge.plus")
                }
                .disabled(backup.work != .idle)
                if let madeFile {
                    Button {
                        sheet = .export(madeFile)
                    } label: {
                        Label("Save \(madeFile.lastPathComponent) to Files", systemImage: "folder")
                    }
                    ShareLink(item: madeFile) {
                        Label("Share it", systemImage: "square.and.arrow.up")
                    }
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Backup")
            } footer: {
                Text("One .duohome file with your tiles and their art, every setting, wallpapers and your background music track, Watch's library with its TMDB matches and your watch progress, the Letterboxd import, Live TV favorites, the Store's Wishlist, the Browser's bookmarks and tabs, your themes and your play time. Downloaded movies and shows, caches, the Discord sign-in and Apple Music aren't in it (the backup lists your downloads, so you can download them again).")
            }

            Section {
                Toggle("Include keys and passwords", isOn: $backup.includeSecrets)
                if backup.includeSecrets {
                    SecureField(backup.hasPasscode ? "New passcode" : "Passcode", text: $passcode)
                        .textContentType(.newPassword)
                    SecureField("Passcode again", text: $passcodeAgain)
                        .textContentType(.newPassword)
                    Button(backup.hasPasscode ? "Change passcode" : "Set passcode") { savePasscode() }
                        .disabled(passcode.count < 4 || passcode != passcodeAgain)
                    LabeledContent("Passcode", value: backup.hasPasscode ? "Set" : "Not set yet")
                    if let passcodeMessage {
                        Text(passcodeMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Keys and passwords")
            } footer: {
                Text("Your TorBox password, TMDB, SteamGridDB and Steam keys and your Live TV password go in only with this on, locked with your passcode (AES-GCM, with the key made from the passcode by PBKDF2), since a backup file can end up anywhere. The passcode stays on this iPhone for automatic backups; you'll need it to restore them. Without it, a restore keeps the keys already on this iPhone.")
            }

            Section {
                Button {
                    pick(.folder)
                } label: {
                    LabeledContent {
                        Text(backup.folderName ?? "None")
                    } label: {
                        Label(backup.folderName == nil ? "Choose a folder…" : "Change folder…", systemImage: "folder.badge.gearshape")
                    }
                }
                Toggle("Back up automatically", isOn: $backup.autoEnabled)
                    .disabled(backup.folderName == nil)
                LabeledContent("Last automatic backup",
                               value: backup.lastAutoBackup.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
                if backup.folderName != nil {
                    Button {
                        Task { @MainActor in
                            if await backup.backUpToFolder(downloads: downloads) {
                                message = "Backed up to \(backup.folderName ?? "the folder")."
                            }
                        }
                    } label: {
                        Label("Back up there now", systemImage: "arrow.clockwise")
                    }
                    .disabled(backup.work != .idle)
                    Button("Stop using this folder", role: .destructive) { backup.forgetFolder() }
                }
                if let problem = backup.autoProblem {
                    Text(problem).font(.footnote).foregroundStyle(.orange)
                }
            } header: {
                Text("Automatic backups")
            } footer: {
                Text("Pick a folder in Files once (iCloud Drive is best). DuoHome then writes a backup there when it opens, at most once a day, and keeps the last \(BackupManager.keepAutomatic). This is the one that saves you when a re-sign or a reinstall wipes the app. Files you save yourself in that folder are never removed.")
            }

            Section {
                Button {
                    pick(.backup)
                } label: {
                    Label(backup.work == .reading ? "Opening…" : "Restore from a backup…", systemImage: "arrow.counterclockwise")
                }
                .disabled(backup.work != .idle)
                if let restoreMessage {
                    Text(restoreMessage).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Restore")
            } footer: {
                Text("Pick a .duohome file. You'll see what's in it first; restoring replaces DuoHome's tiles, settings and libraries with it, then DuoHome asks to be closed and opened again. Permissions on this iPhone (Apple Music, the microphone, HomeKit) aren't touched.")
            }

            Section("What a backup holds right now") {
                if let current {
                    LabeledContent("Tiles", value: "\(current.tiles) (\(current.gamesWithArt) games with art)")
                    LabeledContent("Watch titles", value: "\(current.watchTitles) · \(current.watchProgress) with progress")
                    LabeledContent("Wishlist games", value: "\(current.wishlistGames)")
                    LabeledContent("Themes", value: "\(current.themes)")
                    LabeledContent("Bookmarks", value: "\(current.bookmarks)")
                    LabeledContent("Live TV favorites", value: "\(current.liveFavorites)")
                    LabeledContent("Play sessions", value: "\(current.playSessions)")
                    LabeledContent("Settings", value: "\(current.settings)")
                } else {
                    ProgressView()
                }
            }

            Section {
                Button {
                    pick(.oldLibrary)
                } label: {
                    Label("Import an older library file (.json)", systemImage: "square.and.arrow.down")
                }
                ShareLink(item: store.fileURL) {
                    Label("Export just the tiles (.json)", systemImage: "square.and.arrow.up")
                }
            } header: {
                Text("Tiles only")
            } footer: {
                Text("The library file from before Phase 16: your tiles and how they open, without art or anything else.")
            }
        }
        .navigationTitle("Backup")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            current = await backup.currentContents(downloads: Downloads.shared.titleIDs.count)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .export(let url):
                DocumentExporter(url: url) { saved in
                    sheet = nil
                    if saved { message = "Saved \(url.lastPathComponent)." }
                }
                .ignoresSafeArea()
            case .restore(let item):
                RestorePreviewView(preview: item, onFinish: { restored in
                    if !restored { backup.discard(item) }
                    sheet = nil
                })
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: pickKind.types) { result in
            picked(result, kind: pickKind)
        }
    }

    private func pick(_ kind: PickKind) {
        pickKind = kind
        picking = true
    }

    private func picked(_ result: Result<URL, Error>, kind: PickKind) {
        switch kind {
        case .folder:
            guard case .success(let url) = result else { return }
            if backup.setFolder(url) {
                backup.autoEnabled = true
                message = "Automatic backups go to \(url.lastPathComponent)."
            } else {
                message = "DuoHome couldn't keep access to that folder. Try another one."
            }
        case .backup:
            guard case .success(let url) = result else { return }
            restoreMessage = nil
            Task { @MainActor in
                do {
                    let item = try await backup.readBackup(at: url)
                    sheet = .restore(item)
                } catch {
                    restoreMessage = error.localizedDescription
                }
            }
        case .oldLibrary:
            switch result {
            case .success(let url):
                restoreMessage = store.importLibrary(from: url) ? "Tiles imported." : "That file isn't a DuoHome library file."
            case .failure:
                restoreMessage = "Couldn't open that file."
            }
        }
    }

    private func makeBackup() {
        message = nil
        Task { @MainActor in
            do {
                let file = try await backup.makeBackup(downloads: downloads)
                madeFile = file
                let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value ?? 0
                message = "Made \(file.lastPathComponent) (\(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)))"
                    + (backup.includeSecrets && !backup.hasPasscode ? ". Keys and passwords weren't included: set a passcode first." : ".")
                sheet = .export(file)
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func savePasscode() {
        guard passcode.count >= 4, passcode == passcodeAgain else { return }
        backup.setPasscode(passcode)
        passcode = ""
        passcodeAgain = ""
        passcodeMessage = "Passcode saved. Backups from now on include your keys and passwords."
    }
}

// MARK: - Restore preview

/// What's in a backup, before restoring it.
private struct RestorePreviewView: View {
    let preview: RestorePreview
    /// True once it's set aside to restore.
    let onFinish: (Bool) -> Void

    @ObservedObject private var backup = BackupManager.shared
    @State private var restoreKeys = true
    @State private var passcode = ""
    @State private var confirming = false
    @State private var problem: String?
    @State private var staged = false

    private var manifest: BackupManifest { preview.manifest }
    private var contents: BackupContents { preview.contents }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Made", value: manifest.createdAt.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("On", value: "\(manifest.deviceName) (\(manifest.deviceKind))")
                    LabeledContent("DuoHome", value: manifest.appVersion)
                    LabeledContent("Kind", value: manifest.automatic ? "Automatic backup" : "Backup you made")
                } header: {
                    Text(preview.fileName)
                }

                Section("In it") {
                    LabeledContent("Tiles", value: "\(contents.tiles)")
                    LabeledContent("Games with art", value: "\(contents.gamesWithArt)")
                    LabeledContent("Watch titles", value: "\(contents.watchTitles)")
                    LabeledContent("Watch progress", value: "\(contents.watchProgress)")
                    LabeledContent("Wishlist games", value: "\(contents.wishlistGames)")
                    LabeledContent("Themes", value: "\(contents.themes)")
                    LabeledContent("Bookmarks", value: "\(contents.bookmarks)")
                    LabeledContent("Live TV favorites", value: "\(contents.liveFavorites)")
                    LabeledContent("Play sessions", value: "\(contents.playSessions)")
                    LabeledContent("Settings", value: "\(contents.settings)")
                    LabeledContent("Keys and passwords", value: manifest.hasSecrets ? "Yes, locked" : "No")
                }

                if manifest.hasSecrets {
                    Section {
                        Toggle("Restore keys and passwords", isOn: $restoreKeys)
                        if restoreKeys {
                            SecureField("Backup passcode", text: $passcode)
                                .textContentType(.password)
                        }
                    } footer: {
                        Text("Turn this off to keep the keys and passwords already on this iPhone.")
                    }
                }

                if !preview.sameDeviceKind {
                    Section {
                        Text("This backup was made on a \(manifest.deviceKind). This iPhone's own settings (CloudGear, Smart Home, downloads, open Browser tabs) stay as they are.")
                            .font(.footnote)
                    }
                }

                if !preview.downloads.isEmpty {
                    Section {
                        Text(preview.downloads.map(\.name).joined(separator: ", "))
                            .font(.footnote)
                    } header: {
                        Text("Downloaded then (\(preview.downloads.count))")
                    } footer: {
                        Text("The videos aren't in the backup. Download them again from their pages in Watch.")
                    }
                }

                Section {
                    if staged {
                        Label("Ready. Close DuoHome and open it again to finish restoring.", systemImage: "checkmark.circle")
                        Button {
                            backup.closeApp()
                        } label: {
                            Label("Close DuoHome now", systemImage: "xmark.circle")
                        }
                    } else {
                        Button(role: .destructive) {
                            confirming = true
                        } label: {
                            Label(backup.work == .restoring ? "Restoring…" : "Restore this backup", systemImage: "arrow.counterclockwise")
                        }
                        .disabled(backup.work != .idle || (manifest.hasSecrets && restoreKeys && passcode.isEmpty))
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(.red)
                    }
                } footer: {
                    Text("Restoring replaces DuoHome's tiles, settings and libraries with the backup's. It goes in when DuoHome opens next.")
                }
            }
            .navigationTitle("Restore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(staged ? "Done" : "Cancel") { onFinish(staged) }
                }
            }
            .confirmationDialog("Replace DuoHome's tiles, settings and libraries with this backup?",
                                isPresented: $confirming, titleVisibility: .visible) {
                Button("Restore", role: .destructive) { restore() }
            }
        }
        .interactiveDismissDisabled(backup.work == .restoring)
    }

    private func restore() {
        problem = nil
        let code: String? = manifest.hasSecrets && restoreKeys ? passcode : nil
        Task { @MainActor in
            do {
                try await backup.stageRestore(preview, passcode: code)
                staged = true
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

// MARK: - Helpers

private enum BackupSheet: Identifiable {
    case export(URL)
    case restore(RestorePreview)

    var id: String {
        switch self {
        case .export(let url): return "export-" + url.path
        case .restore(let preview): return "restore-" + preview.id.uuidString
        }
    }
}

/// Files' "Save to" sheet for a file.
struct DocumentExporter: UIViewControllerRepresentable {
    let url: URL
    let onDone: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onDone: (Bool) -> Void

        init(onDone: @escaping (Bool) -> Void) { self.onDone = onDone }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onDone(true)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onDone(false)
        }
    }
}

extension BackupDownload {
    /// What's downloaded right now, by title.
    @MainActor
    static func current(media: MediaLibrary) -> [BackupDownload] {
        Downloads.shared.titleIDs.compactMap { id in
            media.title(withID: id).map { BackupDownload(titleID: id, name: $0.title) }
        }
    }
}
