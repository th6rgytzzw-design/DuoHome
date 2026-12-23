import CommonCrypto
import CryptoKit
import Foundation
import Security
import UniformTypeIdentifiers

/// Where DuoHome keeps its things.
enum BackupPaths {
    /// Application Support/DuoHome: the Watch library, watch progress, Letterboxd, themes,
    /// wallpapers, play time and more.
    static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
    }

    /// Documents: the tiles (library.json) and their art (Art/).
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// A restore waiting for DuoHome to open again (outside the DuoHome folder, which it replaces).
    static var pendingRestore: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome-PendingRestore", isDirectory: true)
    }
}

/// What goes into a backup, and what's shared with the Mac app later (Phase 19) versus kept to
/// this device. Everything in a backup is plain JSON or an image or audio file, so a backup made
/// on the iPhone can be read by the Mac app too.
///
/// Inside the archive:
/// - `manifest.json`: date, app version, device, and how many of each thing.
/// - `shared/documents/`: `library.json` (tiles) and `Art/`.
/// - `shared/support/`: the files listed in `sharedSupportPaths`.
/// - `shared/settings.json`: DuoHome's settings that both devices use.
/// - `shared/secrets.sealed`: keys and passwords, locked with your passcode (only if you chose to
///   include them).
/// - `device/settings.json`: this device's own settings (CloudGear, Smart Home, downloads, open
///   Browser tabs).
/// - `device/downloads.json`: what was downloaded (not the videos), so it can be downloaded again.
enum BackupCatalog {
    static let format = "duohome-backup"
    static let version = 1
    static let fileExtension = "duohome"
    static let contentType = UTType(exportedAs: "com.duohome.backup", conformingTo: .data)

    /// Tiles and art, in Documents.
    static let sharedDocumentPaths = ["library.json", "Art"]

    /// Files and folders under Application Support/DuoHome that belong in a backup. Anything not
    /// listed (downloads, the channel cache) stays out.
    static let sharedSupportPaths = [
        "media-library.json",          // Watch's library and its TMDB matches
        "watch-progress.json",         // where you are in everything
        "collections.json",            // TMDB collections, so they aren't fetched again
        "letterboxd.json",             // the Letterboxd feed and import
        "Store/wishlist-v1.json",      // the Store's Wishlist
        "Store/gfn-seen-v1.json",      // when each GeForce NOW game was first seen (New on GeForce NOW)
        "Themes",                      // your themes and their pictures
        "Wallpapers",                  // wallpaper photos
        "BackgroundMusic",             // your own background music track
        "playtime.json",               // play time sessions
        "sync-ledger.json",            // when each thing last changed
        "steam-library.json"           // your Steam library (Cloud)
    ]

    /// UserDefaults keys DuoHome owns, by prefix (and a few whole keys).
    static let ownedPrefixes = [
        "profileName", "appearance", "wallpapers.", "theme.", "store.", "letterboxd.", "live.",
        "browser.", "sounds.", "bgm.", "cloud.", "smartHome.", "movieMode.", "downloads.", "media.",
        "player.", "watch.", "games.", "voice.", "steamLibrary.", "home.", "display."
    ]

    /// Never backed up: caches, state that only means something right now, and this install's
    /// own bookkeeping.
    static let skippedKeys: Set<String> = [
        "theme.trialPrevious", "store.owned", "store.ownedAt", "store.wishlistCheckedAt",
        "steamLibrary.checkedAt", "playtime.pending", "device.id"
    ]
    static let skippedPrefixes = ["backup."]

    /// Settings that belong to this device: CloudGear's setup, Smart Home and movie mode
    /// (HomeKit), downloads, the Browser's open tabs, and the displays (Phase 17).
    static let devicePrefixes = [
        "cloud.bundleID", "cloud.linkPattern", "cloud.storeOnlyFallback", "smartHome.", "movieMode.",
        "downloads.", "browser.tabs", "browser.tabIndex", "display."
    ]

    /// Keychain items: the TorBox password, TMDB, SteamGridDB, the Live TV password and the Steam
    /// Web API key.
    static let secretKeys = ["media.password", "media.tmdbKey", "steamgriddb.apiKey", "live.password", "store.steamAPIKey"]

    enum Scope { case shared, device, skipped }

    static func scope(of key: String) -> Scope {
        guard ownedPrefixes.contains(where: { key.hasPrefix($0) }) else { return .skipped }
        if skippedKeys.contains(key) || skippedPrefixes.contains(where: { key.hasPrefix($0) }) { return .skipped }
        if devicePrefixes.contains(where: { key.hasPrefix($0) }) { return .device }
        return .shared
    }

    /// DuoHome's settings right now, split into shared and this device's.
    static func currentSettings() -> (shared: [String: SettingValue], device: [String: SettingValue]) {
        var shared: [String: SettingValue] = [:]
        var device: [String: SettingValue] = [:]
        for (key, value) in UserDefaults.standard.dictionaryRepresentation() {
            let scope = scope(of: key)
            guard scope != .skipped, let converted = SettingValue(any: value) else { continue }
            if scope == .shared { shared[key] = converted } else { device[key] = converted }
        }
        return (shared, device)
    }

    /// The keys and passwords that are set.
    static func currentSecrets() -> [String: String] {
        var secrets: [String: String] = [:]
        for key in secretKeys {
            if let value = Keychain.get(key), !value.isEmpty { secrets[key] = value }
        }
        return secrets
    }
}

// MARK: - Settings as JSON

/// A UserDefaults value as plain JSON: strings, numbers, true/false, dates, data (base64), lists
/// and dictionaries. Each value says what it is, so it comes back as the same type.
indirect enum SettingValue: Codable, Equatable {
    case string(String)
    case bool(Bool)
    case int(Int)
    case double(Double)
    case date(Date)
    case data(Data)
    case array([SettingValue])
    case dictionary([String: SettingValue])

    init?(any value: Any) {
        switch value {
        case let string as String:
            self = .string(string)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if CFNumberIsFloatType(number as CFNumber) {
                self = .double(number.doubleValue)
            } else {
                self = .int(number.intValue)
            }
        case let date as Date:
            self = .date(date)
        case let data as Data:
            self = .data(data)
        case let array as [Any]:
            self = .array(array.compactMap { SettingValue(any: $0) })
        case let dictionary as [String: Any]:
            var converted: [String: SettingValue] = [:]
            for (key, value) in dictionary {
                if let item = SettingValue(any: value) { converted[key] = item }
            }
            self = .dictionary(converted)
        default:
            return nil
        }
    }

    /// Back to what UserDefaults stores.
    var plistValue: Any {
        switch self {
        case .string(let value): return value
        case .bool(let value): return value
        case .int(let value): return value
        case .double(let value): return value
        case .date(let value): return value
        case .data(let value): return value
        case .array(let values): return values.map(\.plistValue)
        case .dictionary(let values): return values.mapValues(\.plistValue)
        }
    }

    private enum CodingKeys: String, CodingKey { case type, value }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .string(let value):
            try c.encode("string", forKey: .type)
            try c.encode(value, forKey: .value)
        case .bool(let value):
            try c.encode("bool", forKey: .type)
            try c.encode(value, forKey: .value)
        case .int(let value):
            try c.encode("int", forKey: .type)
            try c.encode(value, forKey: .value)
        case .double(let value):
            try c.encode("double", forKey: .type)
            try c.encode(value, forKey: .value)
        case .date(let value):
            try c.encode("date", forKey: .type)
            try c.encode(value, forKey: .value)
        case .data(let value):
            try c.encode("data", forKey: .type)
            try c.encode(value, forKey: .value)
        case .array(let values):
            try c.encode("array", forKey: .type)
            try c.encode(values, forKey: .value)
        case .dictionary(let values):
            try c.encode("dictionary", forKey: .type)
            try c.encode(values, forKey: .value)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "string": self = .string(try c.decode(String.self, forKey: .value))
        case "bool": self = .bool(try c.decode(Bool.self, forKey: .value))
        case "int": self = .int(try c.decode(Int.self, forKey: .value))
        case "double": self = .double(try c.decode(Double.self, forKey: .value))
        case "date": self = .date(try c.decode(Date.self, forKey: .value))
        case "data": self = .data(try c.decode(Data.self, forKey: .value))
        case "array": self = .array(try c.decode([SettingValue].self, forKey: .value))
        case "dictionary": self = .dictionary(try c.decode([String: SettingValue].self, forKey: .value))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown setting type")
        }
    }
}

// MARK: - Manifest

/// `manifest.json`: what's in a backup, for the restore preview.
struct BackupManifest: Codable, Equatable {
    var format: String = BackupCatalog.format
    var version: Int = BackupCatalog.version
    var createdAt: Date
    var appVersion: String
    var deviceKind: String
    var deviceID: String
    var deviceName: String
    var automatic: Bool
    var hasSecrets: Bool
    var contents: BackupContents
}

/// How many of each thing a backup holds.
struct BackupContents: Codable, Equatable {
    var tiles: Int = 0
    var gamesWithArt: Int = 0
    var watchTitles: Int = 0
    var watchProgress: Int = 0
    var wishlistGames: Int = 0
    var themes: Int = 0
    var bookmarks: Int = 0
    var liveFavorites: Int = 0
    var playSessions: Int = 0
    var settings: Int = 0
    var downloads: Int = 0

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func int(_ key: CodingKeys) -> Int { (try? c.decodeIfPresent(Int.self, forKey: key)) ?? 0 }
        tiles = int(.tiles)
        gamesWithArt = int(.gamesWithArt)
        watchTitles = int(.watchTitles)
        watchProgress = int(.watchProgress)
        wishlistGames = int(.wishlistGames)
        themes = int(.themes)
        bookmarks = int(.bookmarks)
        liveFavorites = int(.liveFavorites)
        playSessions = int(.playSessions)
        settings = int(.settings)
        downloads = int(.downloads)
    }

    private enum CodingKeys: String, CodingKey {
        case tiles, gamesWithArt, watchTitles, watchProgress, wishlistGames, themes, bookmarks
        case liveFavorites, playSessions, settings, downloads
    }

    /// Counts what's in an unpacked backup (or DuoHome's own folders laid out the same way).
    static func count(documents: URL, support: URL, sharedSettings: [String: SettingValue], downloads: Int) -> BackupContents {
        var contents = BackupContents()
        if let data = try? Data(contentsOf: documents.appendingPathComponent("library.json")),
           let tiles = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            contents.tiles = tiles.count
            contents.gamesWithArt = tiles.filter { tile in
                let category = tile["category"] as? String ?? ""
                let playable = ["game", "emulator", "cloud"].contains(category)
                let art = ["hasArt", "hasBoxArt", "hasHero"].contains { tile[$0] as? Bool == true }
                return playable && art
            }.count
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("media-library.json")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let titles = root["titles"] as? [Any] {
            contents.watchTitles = titles.count
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("watch-progress.json")),
           let progress = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            contents.watchProgress = progress.count
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("Store/wishlist-v1.json")),
           let list = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            contents.wishlistGames = list.count
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("Themes/themes.json")),
           let list = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            contents.themes = list.count
        }
        if let data = try? Data(contentsOf: support.appendingPathComponent("playtime.json")),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let sessions = root["sessions"] as? [Any] {
            contents.playSessions = sessions.count
        }
        if case .data(let data)? = sharedSettings["browser.bookmarks"],
           let list = try? JSONSerialization.jsonObject(with: data) as? [Any] {
            contents.bookmarks = list.count
        }
        if case .array(let list)? = sharedSettings["live.favorites"] {
            contents.liveFavorites = list.count
        }
        contents.settings = sharedSettings.count
        contents.downloads = downloads
        return contents
    }
}

/// A downloaded movie or episode's title, listed in a backup so it can be downloaded again.
struct BackupDownload: Codable, Equatable {
    var titleID: String
    var name: String
}

// MARK: - Keys and passwords

/// Keys and passwords in a backup, locked with a passcode: AES-GCM with a 256-bit key made from
/// the passcode by PBKDF2 (HMAC-SHA256, 600,000 rounds, a random salt).
enum SecretBox {
    struct Sealed: Codable {
        var format = "duohome-secrets"
        var version = 1
        var kdf = "PBKDF2-HMAC-SHA256"
        var iterations: Int
        var salt: Data
        /// AES-GCM's nonce, ciphertext and tag together.
        var box: Data
    }

    enum Failure: LocalizedError {
        case wrongPasscode, unreadable, keyFailed

        var errorDescription: String? {
            switch self {
            case .wrongPasscode: return "That passcode doesn't open this backup's keys and passwords."
            case .unreadable: return "The keys and passwords in this backup can't be read."
            case .keyFailed: return "Couldn't lock the keys and passwords."
            }
        }
    }

    static let iterations = 600_000

    static func seal(_ secrets: [String: String], passcode: String) throws -> Data {
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, 16, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw Failure.keyFailed }
        let key = try deriveKey(passcode: passcode, salt: salt, iterations: iterations)
        let plain = try JSONEncoder().encode(secrets)
        guard let combined = try AES.GCM.seal(plain, using: key).combined else { throw Failure.keyFailed }
        let sealed = Sealed(iterations: iterations, salt: salt, box: combined)
        return try JSONEncoder().encode(sealed)
    }

    static func open(_ data: Data, passcode: String) throws -> [String: String] {
        guard let sealed = try? JSONDecoder().decode(Sealed.self, from: data), sealed.format == "duohome-secrets" else {
            throw Failure.unreadable
        }
        let key = try deriveKey(passcode: passcode, salt: sealed.salt, iterations: sealed.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: sealed.box) else { throw Failure.unreadable }
        guard let plain = try? AES.GCM.open(box, using: key) else { throw Failure.wrongPasscode }
        guard let secrets = try? JSONDecoder().decode([String: String].self, from: plain) else { throw Failure.unreadable }
        return secrets
    }

    private static func deriveKey(passcode: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let password = Array(passcode.utf8)
        let saltBytes = Array(salt)
        guard !password.isEmpty, !saltBytes.isEmpty, iterations > 0 else { throw Failure.keyFailed }
        let length = 32
        let passwordCount = password.count
        let saltCount = saltBytes.count
        var derived = [UInt8](repeating: 0, count: length)
        let status: Int32 = derived.withUnsafeMutableBufferPointer { derivedBuffer in
            password.withUnsafeBufferPointer { passwordBuffer in
                saltBytes.withUnsafeBufferPointer { saltBuffer in
                    passwordBuffer.baseAddress!.withMemoryRebound(to: CChar.self, capacity: passwordCount) { passwordPointer in
                        CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                             passwordPointer, passwordCount,
                                             saltBuffer.baseAddress, saltCount,
                                             CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                             UInt32(iterations),
                                             derivedBuffer.baseAddress, length)
                    }
                }
            }
        }
        guard status == Int32(kCCSuccess) else { throw Failure.keyFailed }
        return SymmetricKey(data: Data(derived))
    }
}
