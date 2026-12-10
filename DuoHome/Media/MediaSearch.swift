import Foundation

/// One search hit, with a short note on why it matched when it wasn't the title
/// (for example "With Tom Hanks" or "Directed by Greta Gerwig").
struct MediaSearchResult: Identifiable {
    let title: MediaTitle
    let reason: String?

    var id: String { title.id }
}

/// Searches your Movies & TV library by title, actor, director and other crew, genre, year
/// or decade ("1994", "90s"), and movie collection. Every word you type has to match something.
struct MediaSearchIndex {
    private struct Name {
        let display: String
        let words: [String]
    }

    private struct PersonEntry {
        let name: Name
        let label: String     // "With", "Directed by", …
    }

    private struct Entry {
        let title: MediaTitle
        let titleWords: [String]
        let titleSquashed: String
        let people: [PersonEntry]
        let genres: [Name]
        let collection: [String]
        let year: Int?
    }

    private let entries: [Entry]

    init(titles: [MediaTitle]) {
        entries = titles.map { title in
            var people: [PersonEntry] = title.cast.map {
                PersonEntry(name: Self.name($0.name), label: "With")
            }
            for member in title.crew {
                people.append(PersonEntry(name: Self.name(member.name), label: Self.crewLabel(member.role)))
            }
            return Entry(
                title: title,
                titleWords: Self.words(title.title),
                titleSquashed: Self.squash(title.title),
                people: people,
                genres: title.genres.map { Self.name($0) },
                collection: Self.words(title.collection ?? ""),
                year: title.year
            )
        }
    }

    func search(_ query: String, limit: Int = 300) -> [MediaSearchResult] {
        let tokens = Self.words(query)
        guard !tokens.isEmpty else { return [] }
        let phrase = Self.squash(query)

        var hits: [(score: Double, result: MediaSearchResult)] = []
        for entry in entries {
            var covered = Set<Int>()
            var score = 0.0

            // Title
            var titleCount = 0
            for (i, token) in tokens.enumerated() {
                if entry.titleWords.contains(where: { $0.hasPrefix(token) }) {
                    covered.insert(i); titleCount += 1; score += 10
                } else if token.count >= 3, entry.titleSquashed.contains(token) {
                    covered.insert(i); titleCount += 1; score += 6
                }
            }
            if !phrase.isEmpty, entry.titleSquashed.hasPrefix(phrase) { score += 20 }
            if !phrase.isEmpty, entry.titleSquashed == phrase { score += 30 }

            // People: the one person who matches the most words.
            var bestPerson: (entry: PersonEntry, matched: Set<Int>)?
            for person in entry.people {
                var matched = Set<Int>()
                for (i, token) in tokens.enumerated() where person.name.words.contains(where: { $0.hasPrefix(token) }) {
                    matched.insert(i)
                }
                if !matched.isEmpty, matched.count > (bestPerson?.matched.count ?? 0) {
                    bestPerson = (entry: person, matched: matched)
                }
            }
            if let bestPerson {
                covered.formUnion(bestPerson.matched)
                score += Double(bestPerson.matched.count) * 5
                if bestPerson.matched.count == tokens.count, tokens.count > 1 { score += 8 }
            }

            // Genres
            var genreHit: String?
            for genre in entry.genres {
                var matched = Set<Int>()
                for (i, token) in tokens.enumerated() where genre.words.contains(where: { $0.hasPrefix(token) }) {
                    matched.insert(i)
                }
                if !matched.isEmpty {
                    covered.formUnion(matched)
                    score += Double(matched.count) * 4
                    if genreHit == nil { genreHit = genre.display }
                }
            }

            // Year or decade
            var yearHit = false
            if let year = entry.year {
                for (i, token) in tokens.enumerated() where Self.matches(year: year, token: token) {
                    covered.insert(i); score += 4; yearHit = true
                }
            }

            // Collection ("lord of the rings collection")
            for (i, token) in tokens.enumerated() where entry.collection.contains(where: { $0.hasPrefix(token) }) {
                if !covered.contains(i) { covered.insert(i); score += 3 }
            }

            guard covered.count == tokens.count else { continue }

            let reason: String?
            if titleCount == tokens.count {
                reason = nil
            } else if let bestPerson {
                reason = "\(bestPerson.entry.label) \(bestPerson.entry.name.display)"
            } else if let genreHit {
                reason = genreHit
            } else if yearHit, let year = entry.year {
                reason = String(year)
            } else {
                reason = entry.title.collection
            }

            score += (entry.title.rating ?? 0) * 0.05
            if entry.title.kind == .other { score -= 2 }
            hits.append((score: score, result: MediaSearchResult(title: entry.title, reason: reason)))
        }

        return hits
            .sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                return $0.result.title.title.localizedCaseInsensitiveCompare($1.result.title.title) == .orderedAscending
            }
            .prefix(limit)
            .map { $0.result }
    }

    // MARK: Text helpers

    /// Lowercased, accents removed, split into words. "Amélie (2001)" → ["amelie", "2001"].
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        return folded
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// Words run together, so "spiderman" finds "Spider-Man".
    static func squash(_ text: String) -> String {
        words(text).joined()
    }

    private static func name(_ text: String) -> Name {
        Name(display: text, words: words(text))
    }

    private static func crewLabel(_ role: String) -> String {
        switch role {
        case "Director": return "Directed by"
        case "Creator": return "Created by"
        case "Screenplay", "Writer", "Story": return "Written by"
        case "Novel": return "Based on the novel by"
        case "Original Music Composer": return "Music by"
        case "Executive Producer": return "Produced by"
        default: return role
        }
    }

    /// "1994" matches 1994; "90s", "1990s" and "'90s" match the decade.
    private static func matches(year: Int, token: String) -> Bool {
        if token.count == 4, let value = Int(token) { return value == year }
        guard token.hasSuffix("s") else { return false }
        let digits = String(token.dropLast())
        guard digits.count == 2 || digits.count == 4, let value = Int(digits) else { return false }
        let decade: Int
        if digits.count == 4 {
            decade = value
        } else {
            decade = value <= 30 ? 2000 + value : 1900 + value
        }
        guard decade % 10 == 0 else { return false }
        return year >= decade && year < decade + 10
    }
}

extension MediaLibrary {
    /// Live search over the library. Empty text returns nothing; see `searchSuggestions`.
    func search(_ query: String) -> [MediaSearchResult] {
        searchIndex.search(query)
    }

    /// Shown before you type anything: the newest additions.
    func searchSuggestions(limit: Int = 30) -> [MediaSearchResult] {
        titles
            .filter { $0.kind != .other }
            .sorted { $0.addedAt > $1.addedAt }
            .prefix(limit)
            .map { MediaSearchResult(title: $0, reason: nil) }
    }
}
