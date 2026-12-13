import AppleArchive
import Combine
import Foundation
import System
#if canImport(UIKit)
import UIKit
#endif

/// Backup and restore (Phase 16a, Settings › Backup).
///
/// A backup is one `.duohome` file: an Apple Archive (LZFSE) of the folder `BackupCatalog`
/// describes. It's made in a temporary folder first and then saved where you choose, or copied into
/// the automatic backups folder (at most once a day, when DuoHome opens, keeping the last 5).
///
/// A restore unpacks the file, shows what's in it, then sets it aside; the next time DuoHome opens
/// it's put in place before anything loads (`applyPendingRestore`), so nothing still in memory can
/// write over it. Permissions on this phone (Apple Music, the microphone, HomeKit) aren't touched.
@MainActor
final class BackupManager: ObservableObject {
    static let shared = BackupManager()

    enum Work: Equatable {
        case idle, backingUp, reading, restoring
    }

    @Published private(set) var work: Work = .idle
    @Published private(set) var lastAutoBackup: Date?
    @Published private(set) var autoProblem: String?
    @Published private(set) var folderName: String?
    @Published private(set) var restorePending: Bool

    @Published var autoEnabled: Bool {
        didSet { UserDefaults.standard.set(autoEnabled, forKey: Keys.autoEnabled) }
    }

    @Published var includeSecrets: Bool {
        didSet { UserDefaults.standard.set(includeSecrets, forKey: Keys.includeSecrets) }
    }

    private enum Keys {
        static let autoEnabled = "backup.auto"
        static let includeSecrets = "backup.includeSecrets"
        static let folder = "backup.folderBookmark"
        static let folderName = "backup.folderName"
        static let lastAuto = "backup.lastAuto"
        static let lastAutoProblem = "backup.lastAutoProblem"
        static let restoredAt = "backup.restoredAt"
        static let restoredFrom = "backup.restoredFrom"
        /// In the Keychain, on this phone only (never in a backup).
        static let passcode = "backup.passcode"
    }

    nonisolated static let autoPrefix = "DuoHome Auto "
    nonisolated static let keepAutomatic = 5

    private init() {
        let defaults = UserDefaults.standard
        autoEnabled = defaults.bool(forKey: Keys.autoEnabled)
        includeSecrets = defaults.bool(forKey: Keys.includeSecrets)
        lastAutoBackup = defaults.object(forKey: Keys.lastAuto) as? Date
        autoProblem = defaults.string(forKey: Keys.lastAutoProblem)
        folderName = defaults.string(forKey: Keys.folderName)
        restorePending = FileManager.default.fileExists(atPath: BackupPaths.pendingRestore.path)
    }

    // MARK: Passcode

    var hasPasscode: Bool { !(Keychain.get(Keys.passcode) ?? "").isEmpty }

    func setPasscode(_ value: String) {
        Keychain.set(value, for: Keys.passcode)
        objectWillChange.send()
    }

    /// Keys and passwords go in only when they're turned on and there's a passcode to lock them.
    private var sealingPasscode: String? {
        guard includeSecrets, let passcode = Keychain.get(Keys.passcode), !passcode.isEmpty else { return nil }
        return passcode
    }

    // MARK: Making a backup

    /// Makes a backup file in a temporary folder, ready to save where you choose.
    func makeBackup(downloads: [BackupDownload]) async throws -> URL {
        guard work == .idle else { throw BackupError.busy }
        work = .backingUp
        defer { work = .idle }
        return try await makeFile(automatic: false, downloads: downloads)
    }

    private func makeFile(automatic: Bool, downloads: [BackupDownload]) async throws -> URL {
        SyncLedger.shared.saveNow()
        let settings = BackupCatalog.currentSettings()
        let secrets = sealingPasscode.map { (BackupCatalog.currentSecrets(), $0) }
        let input = BackupInput(
            automatic: automatic,
            fileName: Self.fileName(automatic: automatic, date: Date()),
            sharedSettings: settings.shared,
            deviceSettings: settings.device,
            secrets: secrets?.0,
            passcode: secrets?.1,
            downloads: downloads,
            appVersion: Self.appVersion,
            deviceName: Self.deviceName
        )
        return try await Task.detached(priority: .userInitiated) {
            try BackupArchive.write(input)
        }.value
    }

    nonisolated static func fileName(automatic: Bool, date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: date)
        return (automatic ? autoPrefix : "DuoHome ") + day + "." + BackupCatalog.fileExtension
    }

    static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    static var deviceName: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }

    // MARK: Automatic backups

    /// The folder picked in Files for automatic backups.
    func setFolder(_ url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        UserDefaults.standard.set(data, forKey: Keys.folder)
        UserDefaults.standard.set(url.lastPathComponent, forKey: Keys.folderName)
        folderName = url.lastPathComponent
        autoProblem = nil
        UserDefaults.standard.removeObject(forKey: Keys.lastAutoProblem)
        return true
    }

    func forgetFolder() {
        UserDefaults.standard.removeObject(forKey: Keys.folder)
        UserDefaults.standard.removeObject(forKey: Keys.folderName)
        folderName = nil
        autoEnabled = false
    }

    private func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: Keys.folder) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: Keys.folder)
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    /// When DuoHome opens: a backup in the picked folder, at most once a day.
    func autoBackupIfDue(downloads: [BackupDownload]) async {
        guard autoEnabled, work == .idle, !restorePending else { return }
        if let last = lastAutoBackup, Calendar.current.isDateInToday(last) { return }
        await backUpToFolder(downloads: downloads)
    }

    /// Settings › Backup › Back up there now (or the daily one).
    @discardableResult
    func backUpToFolder(downloads: [BackupDownload]) async -> Bool {
        guard work == .idle else { return false }
        guard let folder = resolveFolder() else {
            report("Pick a folder for automatic backups again (DuoHome lost track of it).")
            return false
        }
        work = .backingUp
        defer { work = .idle }
        do {
            let file = try await makeFile(automatic: true, downloads: downloads)
            let name = file.lastPathComponent
            try await Task.detached(priority: .utility) {
                defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
                try BackupFolder.store(file, in: folder, as: name, keep: BackupManager.keepAutomatic)
            }.value
            let now = Date()
            lastAutoBackup = now
            UserDefaults.standard.set(now, forKey: Keys.lastAuto)
            report(nil)
            return true
        } catch {
            report("The last automatic backup didn't work: \(error.localizedDescription)")
            return false
        }
    }

    private func report(_ problem: String?) {
        autoProblem = problem
        if let problem {
            UserDefaults.standard.set(problem, forKey: Keys.lastAutoProblem)
        } else {
            UserDefaults.standard.removeObject(forKey: Keys.lastAutoProblem)
        }
    }

    // MARK: Restoring

    /// Unpacks a backup picked in Files and says what's in it.
    func readBackup(at url: URL) async throws -> RestorePreview {
        guard work == .idle else { throw BackupError.busy }
        work = .reading
        defer { work = .idle }
        return try await Task.detached(priority: .userInitiated) {
            try BackupArchive.read(url)
        }.value
    }

    /// A preview that wasn't restored: its unpacked copy goes.
    func discard(_ preview: RestorePreview) {
        let folder = preview.folder
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: folder) }
    }

    /// Puts keys and passwords in place now (when asked for and the passcode opens them), and sets
    /// the rest aside for the next time DuoHome opens.
    func stageRestore(_ preview: RestorePreview, passcode: String?) async throws {
        guard work == .idle else { throw BackupError.busy }
        work = .restoring
        defer { work = .idle }
        if let passcode, preview.manifest.hasSecrets {
            let sealedURL = preview.folder.appendingPathComponent("shared/secrets.sealed")
            let secrets = try await Task.detached(priority: .userInitiated) { () throws -> [String: String] in
                guard let data = try? Data(contentsOf: sealedURL) else { throw SecretBox.Failure.unreadable }
                return try SecretBox.open(data, passcode: passcode)
            }.value
            for (key, value) in secrets where BackupCatalog.secretKeys.contains(key) {
                Keychain.set(value, for: key)
            }
        }
        let options = RestoreOptions(restoreDeviceSettings: preview.sameDeviceKind, backupDate: preview.manifest.createdAt)
        try await Task.detached(priority: .userInitiated) {
            try BackupArchive.setAside(preview.folder, options: options)
        }.value
        restorePending = true
    }

    /// Calls off a restore that's waiting for DuoHome to reopen.
    func cancelPendingRestore() {
        try? FileManager.default.removeItem(at: BackupPaths.pendingRestore)
        restorePending = false
    }

    /// Closes DuoHome so a waiting restore goes in when it's opened again.
    func closeApp() {
        #if canImport(UIKit)
        UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { exit(0) }
        #endif
    }

    /// After a restore went in: a line for a toast, once.
    func takeRestoreNotice() -> String? {
        let defaults = UserDefaults.standard
        guard let restoredAt = defaults.object(forKey: Keys.restoredAt) as? Date else { return nil }
        defaults.removeObject(forKey: Keys.restoredAt)
        guard Date().timeIntervalSince(restoredAt) < 600 else { return nil }
        if let from = defaults.object(forKey: Keys.restoredFrom) as? Date {
            return "Restored your backup from \(from.formatted(date: .abbreviated, time: .shortened))."
        }
        return "Restored your backup."
    }

    /// Run once, first thing when DuoHome opens (before any library or setting loads): puts a
    /// waiting restore in place.
    nonisolated static func applyPendingRestore() {
        BackupArchive.applyPending()
    }

    // MARK: What a backup would hold now

    func currentContents(downloads: Int) async -> BackupContents {
        let shared = BackupCatalog.currentSettings().shared
        return await Task.detached(priority: .utility) {
            BackupContents.count(documents: BackupPaths.documents, support: BackupPaths.support,
                                 sharedSettings: shared, downloads: downloads)
        }.value
    }
}

// MARK: - Errors and values

enum BackupError: LocalizedError {
    case busy, archiveFailed, notABackup, newerFormat, unreadable

    var errorDescription: String? {
        switch self {
        case .busy: return "A backup or restore is already running."
        case .archiveFailed: return "Couldn't write the backup file."
        case .notABackup: return "That file isn't a DuoHome backup."
        case .newerFormat: return "That backup is from a newer DuoHome. Update DuoHome first."
        case .unreadable: return "Couldn't open that backup."
        }
    }
}

/// Everything a backup needs from the main thread, handed to the writer.
struct BackupInput {
    var automatic: Bool
    var fileName: String
    var sharedSettings: [String: SettingValue]
    var deviceSettings: [String: SettingValue]
    var secrets: [String: String]?
    var passcode: String?
    var downloads: [BackupDownload]
    var appVersion: String
    var deviceName: String
}

/// An unpacked backup, waiting to be restored.
struct RestorePreview: Identifiable {
    let id = UUID()
    let manifest: BackupManifest
    /// Counted from the unpacked files.
    let contents: BackupContents
    let folder: URL
    let fileName: String
    let downloads: [BackupDownload]
    /// Made on the same kind of device (iPhone to iPhone): its device-only settings come back too.
    var sameDeviceKind: Bool { manifest.deviceKind == DeviceInfo.kind }
}

struct RestoreOptions: Codable {
    var restoreDeviceSettings: Bool
    var backupDate: Date
}

// MARK: - The archive

/// Writing, reading and putting backups in place. Runs off the main thread.
enum BackupArchive {
    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: Writing

    static func write(_ input: BackupInput) throws -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("BackupStaging-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        let documents = staging.appendingPathComponent("shared/documents", isDirectory: true)
        let support = staging.appendingPathComponent("shared/support", isDirectory: true)
        let device = staging.appendingPathComponent("device", isDirectory: true)
        for folder in [documents, support, device] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }

        for path in BackupCatalog.sharedDocumentPaths {
            try copyIfPresent(BackupPaths.documents.appendingPathComponent(path), to: documents.appendingPathComponent(path))
        }
        for path in BackupCatalog.sharedSupportPaths {
            try copyIfPresent(BackupPaths.support.appendingPathComponent(path), to: support.appendingPathComponent(path))
        }

        try encoder.encode(input.sharedSettings).write(to: staging.appendingPathComponent("shared/settings.json"))
        try encoder.encode(input.deviceSettings).write(to: device.appendingPathComponent("settings.json"))
        try encoder.encode(input.downloads).write(to: device.appendingPathComponent("downloads.json"))

        var hasSecrets = false
        if let secrets = input.secrets, let passcode = input.passcode, !secrets.isEmpty {
            let sealed = try SecretBox.seal(secrets, passcode: passcode)
            try sealed.write(to: staging.appendingPathComponent("shared/secrets.sealed"))
            hasSecrets = true
        }

        let contents = BackupContents.count(documents: documents, support: support,
                                            sharedSettings: input.sharedSettings, downloads: input.downloads.count)
        let manifest = BackupManifest(createdAt: Date(), appVersion: input.appVersion, deviceKind: DeviceInfo.kind,
                                      deviceID: DeviceInfo.id, deviceName: input.deviceName,
                                      automatic: input.automatic, hasSecrets: hasSecrets, contents: contents)
        try encoder.encode(manifest).write(to: staging.appendingPathComponent("manifest.json"))

        let outFolder = fm.temporaryDirectory.appendingPathComponent("BackupOut-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: outFolder, withIntermediateDirectories: true)
        let out = outFolder.appendingPathComponent(input.fileName)
        try compress(staging, to: out)
        let size = (try? fm.attributesOfItem(atPath: out.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0 else { throw BackupError.archiveFailed }
        return out
    }

    private static func copyIfPresent(_ source: URL, to destination: URL) throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: destination)
    }

    private static func compress(_ folder: URL, to archive: URL) throws {
        guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .writeOnly,
                                                      options: [.create, .truncate],
                                                      permissions: FilePermissions(rawValue: 0o644)) else {
            throw BackupError.archiveFailed
        }
        defer { try? file.close() }
        guard let compressor = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: file) else {
            throw BackupError.archiveFailed
        }
        defer { try? compressor.close() }
        guard let encoder = ArchiveStream.encodeStream(writingTo: compressor) else {
            throw BackupError.archiveFailed
        }
        defer { try? encoder.close() }
        guard let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT,MOD,MTM") else {
            throw BackupError.archiveFailed
        }
        try encoder.writeDirectoryContents(archiveFrom: FilePath(folder.path), keySet: keys)
    }

    // MARK: Reading

    static func read(_ picked: URL) throws -> RestorePreview {
        let fm = FileManager.default
        // The picked file may be in iCloud Drive: copy it in first.
        let local = fm.temporaryDirectory.appendingPathComponent("BackupIn-\(UUID().uuidString).\(BackupCatalog.fileExtension)")
        let scoped = picked.startAccessingSecurityScopedResource()
        defer { if scoped { picked.stopAccessingSecurityScopedResource() } }
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: picked, options: [], error: &coordinatorError) { url in
            do { try fm.copyItem(at: url, to: local) } catch { copyError = error }
        }
        defer { try? fm.removeItem(at: local) }
        if coordinatorError != nil || copyError != nil { throw BackupError.unreadable }

        let folder = fm.temporaryDirectory.appendingPathComponent("BackupRestore-\(UUID().uuidString)", isDirectory: true)
        do {
            try extract(local, to: folder)
        } catch {
            try? fm.removeItem(at: folder)
            throw BackupError.notABackup
        }
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("manifest.json")),
              let manifest = try? decoder.decode(BackupManifest.self, from: data),
              manifest.format == BackupCatalog.format else {
            try? fm.removeItem(at: folder)
            throw BackupError.notABackup
        }
        guard manifest.version <= BackupCatalog.version else {
            try? fm.removeItem(at: folder)
            throw BackupError.newerFormat
        }
        let shared = (try? Data(contentsOf: folder.appendingPathComponent("shared/settings.json")))
            .flatMap { try? decoder.decode([String: SettingValue].self, from: $0) } ?? [:]
        let downloads = (try? Data(contentsOf: folder.appendingPathComponent("device/downloads.json")))
            .flatMap { try? decoder.decode([BackupDownload].self, from: $0) } ?? []
        let contents = BackupContents.count(documents: folder.appendingPathComponent("shared/documents"),
                                            support: folder.appendingPathComponent("shared/support"),
                                            sharedSettings: shared, downloads: downloads.count)
        return RestorePreview(manifest: manifest, contents: contents, folder: folder,
                              fileName: picked.lastPathComponent, downloads: downloads)
    }

    private static func extract(_ archive: URL, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let file = ArchiveByteStream.fileStream(path: FilePath(archive.path), mode: .readOnly, options: [],
                                                      permissions: FilePermissions(rawValue: 0o644)) else {
            throw BackupError.unreadable
        }
        defer { try? file.close() }
        guard let decompressor = ArchiveByteStream.decompressionStream(readingFrom: file) else {
            throw BackupError.unreadable
        }
        defer { try? decompressor.close() }
        guard let decoder = ArchiveStream.decodeStream(readingFrom: decompressor) else {
            throw BackupError.unreadable
        }
        defer { try? decoder.close() }
        guard let extractor = ArchiveStream.extractStream(extractingTo: FilePath(folder.path),
                                                          flags: [.ignoreOperationNotPermitted]) else {
            throw BackupError.unreadable
        }
        defer { try? extractor.close() }
        _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor)
    }

    // MARK: Putting it in place

    static func setAside(_ folder: URL, options: RestoreOptions) throws {
        let fm = FileManager.default
        let pending = BackupPaths.pendingRestore
        if fm.fileExists(atPath: pending.path) { try fm.removeItem(at: pending) }
        try fm.createDirectory(at: pending.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.moveItem(at: folder, to: pending)
        try encoder.encode(options).write(to: pending.appendingPathComponent("restore.json"))
    }

    /// The restore waiting from last time, if there is one.
    static func applyPending() {
        let fm = FileManager.default
        let pending = BackupPaths.pendingRestore
        guard fm.fileExists(atPath: pending.path) else { return }
        defer { try? fm.removeItem(at: pending) }
        guard let data = try? Data(contentsOf: pending.appendingPathComponent("manifest.json")),
              let manifest = try? decoder.decode(BackupManifest.self, from: data),
              manifest.format == BackupCatalog.format, manifest.version <= BackupCatalog.version else { return }
        let options = (try? Data(contentsOf: pending.appendingPathComponent("restore.json")))
            .flatMap { try? decoder.decode(RestoreOptions.self, from: $0) }
            ?? RestoreOptions(restoreDeviceSettings: false, backupDate: manifest.createdAt)

        // Tiles and their art, and the files in Application Support/DuoHome.
        let documents = pending.appendingPathComponent("shared/documents", isDirectory: true)
        for path in BackupCatalog.sharedDocumentPaths {
            replace(BackupPaths.documents.appendingPathComponent(path), with: documents.appendingPathComponent(path))
        }
        try? fm.createDirectory(at: BackupPaths.support, withIntermediateDirectories: true)
        let support = pending.appendingPathComponent("shared/support", isDirectory: true)
        for path in BackupCatalog.sharedSupportPaths {
            replace(BackupPaths.support.appendingPathComponent(path), with: support.appendingPathComponent(path))
        }

        // Settings: DuoHome's own keys are replaced; everything else in UserDefaults is left be.
        let shared = (try? Data(contentsOf: pending.appendingPathComponent("shared/settings.json")))
            .flatMap { try? decoder.decode([String: SettingValue].self, from: $0) } ?? [:]
        let device: [String: SettingValue]? = options.restoreDeviceSettings
            ? (try? Data(contentsOf: pending.appendingPathComponent("device/settings.json")))
                .flatMap { try? decoder.decode([String: SettingValue].self, from: $0) }
            : nil
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys {
            switch BackupCatalog.scope(of: key) {
            case .shared: defaults.removeObject(forKey: key)
            case .device: if device != nil { defaults.removeObject(forKey: key) }
            case .skipped: break
            }
        }
        for (key, value) in shared where BackupCatalog.scope(of: key) == .shared {
            defaults.set(value.plistValue, forKey: key)
        }
        for (key, value) in device ?? [:] where BackupCatalog.scope(of: key) == .device {
            defaults.set(value.plistValue, forKey: key)
        }
        defaults.set(Date(), forKey: "backup.restoredAt")
        defaults.set(options.backupDate, forKey: "backup.restoredFrom")
    }

    /// Swaps one file or folder for the backup's copy (or removes it, if the backup has none).
    private static func replace(_ destination: URL, with source: URL) {
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        guard fm.fileExists(atPath: source.path) else { return }
        try? fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? fm.moveItem(at: source, to: destination)) == nil {
            try? fm.copyItem(at: source, to: destination)
        }
    }
}

// MARK: - The automatic backups folder

enum BackupFolder {
    /// Copies a backup into the picked folder (iCloud Drive or On My iPhone) and keeps only the
    /// newest automatic ones.
    static func store(_ file: URL, in folder: URL, as name: String, keep: Int) throws {
        let fm = FileManager.default
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let destination = folder.appendingPathComponent(name)
        var coordinatorError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinatorError) { url in
            do {
                if fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
                try fm.copyItem(at: file, to: url)
            } catch {
                copyError = error
            }
        }
        if let error = coordinatorError ?? copyError { throw error }
        prune(folder, keep: keep)
    }

    /// Removes automatic backups past the newest `keep` (names sort by date). Files you saved
    /// yourself are never touched.
    private static func prune(_ folder: URL, keep: Int) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: []) else { return }
        // iCloud files that aren't downloaded show as ".<name>.icloud".
        func plainName(_ url: URL) -> String {
            var name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(".icloud".count))
            }
            return name
        }
        let automatic = entries
            .filter {
                let name = plainName($0)
                return name.hasPrefix(BackupManager.autoPrefix) && name.hasSuffix("." + BackupCatalog.fileExtension)
            }
            .sorted { plainName($0) > plainName($1) }
        for old in automatic.dropFirst(keep) {
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: old, options: .forDeleting, error: &error) { url in
                try? fm.removeItem(at: url)
            }
        }
    }
}
