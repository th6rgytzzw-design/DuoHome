import Foundation
import UIKit

/// Emulators DuoHome can add games for (Add › Emulator game). Each game is a tile set to its
/// console, so it lands on that console's Games shelf.
///
/// How each opens a game (researched Dec 11, 2026):
/// - ARMSX2 (PS2): `armsx2://launch?game=<file name>`. ARMSX2 2.6+ copies this link for you:
///   hold a game in its library › Copy Launch Link.
/// - MeloNX (Switch): it answers `melonx://game…` links, but the format isn't documented, so its
///   tiles open MeloNX unless you paste a game link MeloNX gives you.
/// - Dolphin (Wii, GameCube): no game links known, so its tiles open DolphiniOS (found among
///   your installed apps) and you pick the game there.
/// - RewindBox: per-game play links with the DuoHome patch (see the README).
enum Emulator: String, CaseIterable, Identifiable {
    case armsx2, melonx, dolphin, rewindBox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .armsx2: return "ARMSX2"
        case .melonx: return "MeloNX"
        case .dolphin: return "Dolphin"
        case .rewindBox: return "RewindBox"
        }
    }

    var consoles: [GameConsole] {
        switch self {
        case .armsx2: return [.ps2]
        case .melonx: return [.nintendoSwitch]
        case .dolphin: return [.wii, .gc]
        case .rewindBox: return GameConsole.rewindBox
        }
    }

    /// What the card says it does.
    var summary: String {
        switch self {
        case .armsx2: return "Starts the game (type its file name)"
        case .melonx: return "Opens MeloNX"
        case .dolphin: return "Opens Dolphin"
        case .rewindBox: return "Starts the game (with the patch)"
        }
    }

    /// The emulators for a console, dedicated ones first.
    static func emulators(for console: GameConsole) -> [Emulator] {
        allCases.filter { $0.consoles.contains(console) }
    }

    /// The emulator a pasted launch link belongs to, by its scheme.
    static func from(link: URL) -> Emulator? {
        switch link.scheme?.lowercased() {
        case "armsx2": return .armsx2
        case "melonx": return .melonx
        case "rewindbox": return .rewindBox
        default: return nil
        }
    }

    // MARK: Links

    /// ARMSX2's launch link for a game file ("Ratchet & Clank.iso").
    static func armsx2Link(fileName: String) -> String {
        "armsx2://launch?game=\(encode(fileName))"
    }

    /// A game's name from a launch link: ARMSX2's file name without its extension, or a name or
    /// title parameter.
    static func gameName(from link: URL) -> String? {
        let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems ?? []
        for key in ["name", "title", "game"] {
            guard let value = items.first(where: { $0.name.lowercased() == key })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { continue }
            let file = (value as NSString).lastPathComponent
            return fileExtensions.contains((file as NSString).pathExtension.lowercased())
                ? (file as NSString).deletingPathExtension : file
        }
        return nil
    }

    /// Typed text that looks like a game file name rather than a title.
    static func looksLikeFileName(_ text: String) -> Bool {
        fileExtensions.contains((text as NSString).pathExtension.lowercased())
    }

    private static let fileExtensions: Set<String> = [
        "iso", "chd", "cso", "bin", "img", "gz", "elf", "zso", "rvz", "wbfs", "gcm", "ciso", "wia",
        "nsp", "xci", "nro", "nca"
    ]

    /// Only unreserved characters stay, so names with & = + or % survive.
    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    // MARK: Finding the app

    /// Words that identify this emulator's app among installed apps.
    var appNameKeys: [String] {
        switch self {
        case .armsx2: return ["ARMSX2"]
        case .melonx: return ["MeloNX"]
        case .dolphin: return ["Dolphin"]
        case .rewindBox: return ["RewindBox"]
        }
    }

    /// The emulator's installed app, if iOS will list it.
    func installedApp(in apps: [InstalledApp]) -> InstalledApp? {
        apps.first { app in appNameKeys.contains { app.name.localizedCaseInsensitiveContains($0) } }
    }
}
