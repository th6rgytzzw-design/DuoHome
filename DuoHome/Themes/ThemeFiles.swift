import Foundation
import UniformTypeIdentifiers

/// .duotheme files: a theme's settings as JSON, with its wallpaper picture inside if it has one.
enum ThemeFiles {
    static let contentType = UTType(exportedAs: "com.duohome.theme", conformingTo: .json)

    private struct Envelope: Codable {
        var format: String
        var version: Int
        var theme: ThemeSpec
        /// The wallpaper picture as base64 JPEG.
        var picture: String?
    }

    /// Writes a theme to a temporary .duotheme file for sharing.
    static func export(_ spec: ThemeSpec) -> URL? {
        var picture: String?
        if spec.hasPicture, let data = try? Data(contentsOf: ThemeStore.pictureFile(for: spec.id)) {
            picture = data.base64EncodedString()
        }
        let envelope = Envelope(format: "duohome-theme", version: 1, theme: spec, picture: picture)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(envelope) else { return nil }
        let safeName = spec.name.components(separatedBy: CharacterSet.alphanumerics.union(.whitespaces).inverted).joined()
        let name = safeName.trimmingCharacters(in: .whitespaces).isEmpty ? "Theme" : safeName
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ThemeExport", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("\(name).duotheme")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    enum ImportError: LocalizedError {
        case unreadable

        var errorDescription: String? { "That file isn't a DuoHome theme." }
    }

    /// Reads a .duotheme (or plain theme JSON) file and saves it as a new theme. It isn't put on.
    @MainActor
    static func importTheme(from url: URL) throws -> ThemeSpec {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), data.count < 30_000_000 else { throw ImportError.unreadable }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var spec: ThemeSpec
        var picture: Data?
        if let envelope = try? decoder.decode(Envelope.self, from: data), envelope.format == "duohome-theme" {
            spec = envelope.theme
            picture = envelope.picture.flatMap { Data(base64Encoded: $0) }
        } else if let bare = try? decoder.decode(ThemeSpec.self, from: data),
                  (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["dark"] != nil {
            spec = bare
        } else {
            throw ImportError.unreadable
        }
        // Always a new theme, so importing never overwrites one that's already saved.
        spec.id = UUID()
        spec.createdAt = Date()
        spec.hasPicture = false
        if let picture, ThemeStore.writePicture(picture, for: spec.id) {
            spec.hasPicture = true
        }
        let checked = spec.checked()
        ThemeStore.shared.save(checked)
        return ThemeStore.shared.theme(checked.id)
    }

    /// A theme file opened from another app.
    @MainActor
    static func openShared(_ url: URL, nav: NavState) {
        guard url.pathExtension.lowercased() == "duotheme" || url.pathExtension.lowercased() == "json" else { return }
        do {
            let spec = try importTheme(from: url)
            nav.showToast("Added the theme \(spec.name). Find it in Settings › Appearance › Themes.")
        } catch {
            nav.showToast(error.localizedDescription)
        }
    }
}
