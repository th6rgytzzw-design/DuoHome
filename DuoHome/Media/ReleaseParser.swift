import Foundation

struct ParsedRelease: Equatable {
    enum Kind { case movie, episode, unknown }

    var kind: Kind
    var title: String
    var year: Int?
    var season: Int?
    var episode: Int?

    /// Groups files that belong to the same movie or show.
    var groupKey: String {
        let base = ReleaseParser.normalized(title)
        switch kind {
        case .episode: return "tv|\(base)"
        case .movie: return "movie|\(base)|\(year.map(String.init) ?? "")"
        case .unknown: return "other|\(base)"
        }
    }
}

/// Works out what a file is from its name, since everything sits in one flat folder.
/// Handles "Show.Name.S01E02...", "Show Name 1x02", season-pack folders ("Show.S01.1080p/E02.mkv"),
/// and "Movie.Title.2019.2160p..." style names.
enum ReleaseParser {
    private static let sep = "[\\s._\\-]"

    private static let episodePatterns = [
        "(?i)(?:^|[\\s._\\-\\[(])s(\\d{1,2})[\\s._\\-]*e(\\d{1,3})",
        "(?i)(?:^|[\\s._\\-\\[(])(\\d{1,2})x(\\d{2,3})(?=$|[\\s._\\-\\])])",
        "(?i)season[\\s._\\-]*(\\d{1,2})[\\s._\\-]*(?:episode|ep)[\\s._\\-]*(\\d{1,3})"
    ]

    private static let yearPattern = "(?:^|[\\s._\\-\\[(])((?:19|20)\\d{2})(?=$|[\\s._\\-\\])])"

    private static let qualityPattern =
        "(?i)[\\s._\\-\\[(](?:2160p|1080p|1080i|720p|576p|480p|4k|uhd|bluray|blu-ray|bdrip|brrip|bdremux|web-?dl|webrip|web|hdtv|hdrip|dvdrip|dvd|remux|hdr10\\+?|hdr|dv|dovi|x264|x265|h\\.?264|h\\.?265|hevc|avc|aac|ac3|eac3|ddp?5\\.1|dts|truehd|atmos|proper|repack|extended|unrated|imax|internal|multi)(?=$|[\\s._\\-\\])])"

    static func parse(fileName: String, folderName: String?) -> ParsedRelease {
        let base = (fileName as NSString).deletingPathExtension

        // 1. Episode marker in the file name.
        if let match = firstMatch(of: episodePatterns, in: base),
           let season = Int(match.groups[0] ?? ""), let episode = Int(match.groups[1] ?? "") {
            var (title, year) = splitTrailingYear(clean(String(base[..<match.range.lowerBound])))
            if title.isEmpty, let folderName {
                let fromFolder = showTitle(fromFolder: folderName)
                title = fromFolder.title
                year = year ?? fromFolder.year
            }
            if !title.isEmpty {
                return ParsedRelease(kind: .episode, title: title, year: year, season: season, episode: episode)
            }
        }

        // 2. Season-pack folder with episode-only file names.
        if let folderName, let season = seasonNumber(inFolder: folderName), let episode = bareEpisode(in: base) {
            let fromFolder = showTitle(fromFolder: folderName)
            if !fromFolder.title.isEmpty {
                return ParsedRelease(kind: .episode, title: fromFolder.title, year: fromFolder.year, season: season, episode: episode)
            }
        }

        // 3. Movie with a year in the file name, then in the folder name.
        if let movie = movieWithYear(base) { return ParsedRelease(kind: .movie, title: movie.title, year: movie.year) }
        if let folderName, let movie = movieWithYear(folderName) {
            return ParsedRelease(kind: .movie, title: movie.title, year: movie.year)
        }

        // 4. No year: take the text before the quality tags and let TMDB decide.
        let title = clean(beforeQualityTags(base))
        if title.count >= 2 { return ParsedRelease(kind: .movie, title: title, year: nil) }
        return ParsedRelease(kind: .unknown, title: clean(base))
    }

    /// A readable name for files that don't match anything.
    static func displayName(for fileName: String) -> String {
        let base = (fileName as NSString).deletingPathExtension
        let cleaned = clean(beforeQualityTags(base))
        return cleaned.isEmpty ? base : cleaned
    }

    static func normalized(_ title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let scalars = folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(scalars))
    }

    // MARK: Pieces

    private static func movieWithYear(_ text: String) -> (title: String, year: Int)? {
        // Use the last year that has a title in front of it ("2001 A Space Odyssey 1968" → 1968).
        for match in allMatches(yearPattern, in: text).reversed() {
            guard let yearText = match.groups[0], let year = Int(yearText) else { continue }
            let title = clean(String(text[..<match.range.lowerBound]))
            if !title.isEmpty { return (title, year) }
        }
        return nil
    }

    private static func showTitle(fromFolder folder: String) -> (title: String, year: Int?) {
        var text = folder
        let cutPatterns = [
            "(?i)(?:^|[\\s._\\-\\[(])s\\d{1,2}(?:[\\s._\\-]*e\\d{1,3})?(?=$|[\\s._\\-\\])])",
            "(?i)(?:^|[\\s._\\-\\[(])season[\\s._\\-]*\\d{1,2}",
            "(?i)(?:^|[\\s._\\-\\[(])(?:complete|the complete series)"
        ]
        if let match = firstMatch(of: cutPatterns, in: text) {
            text = String(text[..<match.range.lowerBound])
        } else {
            text = beforeQualityTags(text)
        }
        return splitTrailingYear(clean(text))
    }

    private static func seasonNumber(inFolder folder: String) -> Int? {
        let patterns = [
            "(?i)(?:^|[\\s._\\-\\[(])s(\\d{1,2})(?=$|[\\s._\\-\\])])",
            "(?i)season[\\s._\\-]*(\\d{1,2})"
        ]
        guard let match = firstMatch(of: patterns, in: folder) else { return nil }
        return Int(match.groups[0] ?? "")
    }

    private static func bareEpisode(in name: String) -> Int? {
        let patterns = [
            "(?i)(?:^|[\\s._\\-\\[(])e(?:p(?:isode)?)?[\\s._\\-]*(\\d{1,3})(?=$|[\\s._\\-\\])])",
            "^(\\d{1,3})(?=[\\s._\\-])"
        ]
        guard let match = firstMatch(of: patterns, in: name) else { return nil }
        return Int(match.groups[0] ?? "")
    }

    private static func beforeQualityTags(_ text: String) -> String {
        guard let match = firstMatch(of: [qualityPattern], in: text) else { return text }
        return String(text[..<match.range.lowerBound])
    }

    private static func splitTrailingYear(_ title: String) -> (String, Int?) {
        guard let match = firstMatch(of: ["^(.*?)[\\s(]+((?:19|20)\\d{2})\\)?$"], in: title),
              let rest = match.groups[0], let yearText = match.groups[1], let year = Int(yearText),
              !rest.trimmingCharacters(in: .whitespaces).isEmpty else {
            return (title, nil)
        }
        return (clean(rest), year)
    }

    static func clean(_ raw: String) -> String {
        var text = raw
        // Leading release-group tags like "[Group] ".
        while let match = firstMatch(of: ["^\\s*\\[[^\\]]*\\]\\s*"], in: text) {
            text = String(text[match.range.upperBound...])
        }
        text = text.replacingOccurrences(of: "_", with: " ")
        // Dots become spaces unless they're part of an abbreviation like "S.H.I.E.L.D".
        if !text.contains(" ") || text.filter({ $0 == "." }).count > 2 {
            text = text.replacingOccurrences(of: ".", with: " ")
        }
        text = text.replacingOccurrences(of: "[\\[\\]{}()]", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:._,"))
    }

    // MARK: Regex helpers

    private struct Match {
        var range: Range<String.Index>
        var groups: [String?]
    }

    private static var regexCache: [String: NSRegularExpression] = [:]
    private static let cacheLock = NSLock()

    private static func regex(_ pattern: String) -> NSRegularExpression? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = regexCache[pattern] { return cached }
        let compiled = try? NSRegularExpression(pattern: pattern)
        regexCache[pattern] = compiled
        return compiled
    }

    private static func makeMatch(_ result: NSTextCheckingResult, in text: String) -> Match? {
        guard let range = Range(result.range, in: text) else { return nil }
        let ns = text as NSString
        var groups: [String?] = []
        if result.numberOfRanges > 1 {
            for i in 1..<result.numberOfRanges {
                let r = result.range(at: i)
                groups.append(r.location == NSNotFound ? nil : ns.substring(with: r))
            }
        }
        return Match(range: range, groups: groups)
    }

    private static func firstMatch(of patterns: [String], in text: String) -> Match? {
        let full = NSRange(location: 0, length: (text as NSString).length)
        for pattern in patterns {
            guard let re = regex(pattern), let result = re.firstMatch(in: text, range: full) else { continue }
            if let match = makeMatch(result, in: text) { return match }
        }
        return nil
    }

    private static func allMatches(_ pattern: String, in text: String) -> [Match] {
        guard let re = regex(pattern) else { return [] }
        let full = NSRange(location: 0, length: (text as NSString).length)
        return re.matches(in: text, range: full).compactMap { makeMatch($0, in: text) }
    }
}
