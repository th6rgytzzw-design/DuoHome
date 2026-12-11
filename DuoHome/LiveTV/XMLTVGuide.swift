import Foundation

/// Reads a provider's XMLTV guide (`xmltv.php`) as a stream, keeping only the channels DuoHome
/// has and the shows in a window around now, so even a big guide doesn't fill memory.
final class XMLTVParser: NSObject, XMLParserDelegate {
    /// Guide channel IDs to keep, lowercased.
    private let wanted: Set<String>
    private let windowStart: Date
    private let windowEnd: Date
    private let offset: TimeInterval
    /// A ceiling for huge guides.
    private let limit = 400_000

    private(set) var result: [String: [LiveProgram]] = [:]
    private var count = 0

    private var current: (channel: String, start: Date, end: Date)?
    private enum Field { case title, desc }
    private var field: Field?
    private var buffer = ""
    private var title = ""
    private var desc = ""

    init(wanted: Set<String>, windowStart: Date, windowEnd: Date, offset: TimeInterval) {
        self.wanted = wanted
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.offset = offset
    }

    /// Parses the file at `url` and returns each channel's shows, earliest first.
    static func parse(file url: URL, wanted: Set<String>, offset: TimeInterval) -> [String: [LiveProgram]] {
        guard !wanted.isEmpty, let stream = InputStream(url: url) else { return [:] }
        let now = Date()
        let delegate = XMLTVParser(wanted: wanted,
                                   windowStart: now.addingTimeInterval(-2 * 3600),
                                   windowEnd: now.addingTimeInterval(36 * 3600),
                                   offset: offset)
        let parser = XMLParser(stream: stream)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        parser.parse()
        var result = delegate.result
        for key in result.keys {
            result[key]?.sort { $0.start < $1.start }
        }
        return result
    }

    // MARK: XMLParserDelegate

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "programme":
            current = nil
            field = nil
            guard count < limit,
                  let rawChannel = attributeDict["channel"] else { return }
            let channel = rawChannel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard wanted.contains(channel),
                  let startText = attributeDict["start"], let start = Self.date(startText),
                  let stopText = attributeDict["stop"], let stop = Self.date(stopText) else { return }
            let begins = start.addingTimeInterval(offset)
            let ends = stop.addingTimeInterval(offset)
            guard ends > begins, ends > windowStart, begins < windowEnd else { return }
            current = (channel, begins, ends)
            title = ""
            desc = ""
        case "title":
            if current != nil && title.isEmpty {
                field = .title
                buffer = ""
            }
        case "desc":
            if current != nil && desc.isEmpty {
                field = .desc
                buffer = ""
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if field != nil { buffer += string }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if field != nil, let text = String(data: CDATABlock, encoding: .utf8) { buffer += text }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "title":
            if field == .title {
                title = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                field = nil
            }
        case "desc":
            if field == .desc {
                let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                desc = text.count > 420 ? String(text.prefix(420)) + "…" : text
                field = nil
            }
        case "programme":
            if let show = current {
                let program = LiveProgram(title: title.isEmpty ? "Untitled" : title,
                                          detail: desc.isEmpty ? nil : desc,
                                          start: show.start, end: show.end)
                result[show.channel, default: []].append(program)
                count += 1
            }
            current = nil
            field = nil
        default:
            break
        }
    }

    // MARK: Times

    /// XMLTV times: `20241211193000 +0000`, the offset optional (UTC without one). Parsed by hand,
    /// because a guide can hold hundreds of thousands of them.
    static func date(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        guard bytes.count >= 12 else { return nil }
        func number(_ from: Int, _ length: Int) -> Int? {
            guard from + length <= bytes.count else { return nil }
            var value = 0
            for index in from..<(from + length) {
                let byte = bytes[index]
                guard byte >= 48 && byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        guard let year = number(0, 4), let month = number(4, 2), let day = number(6, 2),
              let hour = number(8, 2), let minute = number(10, 2) else { return nil }
        let second = number(12, 2) ?? 0
        var zoneOffset = 0
        var index = 14
        while index < bytes.count && bytes[index] == 32 { index += 1 }
        if index + 4 < bytes.count, bytes[index] == 43 || bytes[index] == 45,
           let hours = number(index + 1, 2), let minutes = number(index + 3, 2) {
            zoneOffset = (bytes[index] == 45 ? -1 : 1) * (hours * 3600 + minutes * 60)
        }
        let days = daysFromCivil(year: year, month: month, day: day)
        let seconds = days * 86_400 + hour * 3600 + minute * 60 + second - zoneOffset
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }

    /// Days since 1970-01-01 for a date in the proleptic Gregorian calendar (Howard Hinnant's
    /// algorithm).
    private static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let shiftedMonth = (month + 9) % 12
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    // MARK: Gzip

    /// Some providers send the guide gzipped without saying so. Unpacks the file in place when it
    /// starts with gzip's magic bytes. Returns false if it couldn't.
    static func gunzipIfNeeded(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        let magic = (try? handle.read(upToCount: 2)) ?? Data()
        try? handle.close()
        guard magic.count == 2, magic[magic.startIndex] == 0x1f, magic[magic.startIndex + 1] == 0x8b else { return true }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 18 else { return false }
        let bytes = [UInt8](data.prefix(10))
        let flags = bytes[3]
        var start = 10
        if flags & 0x04 != 0, data.count > start + 2 {   // FEXTRA
            let length = Int(data[data.startIndex + start]) | (Int(data[data.startIndex + start + 1]) << 8)
            start += 2 + length
        }
        if flags & 0x08 != 0 {   // FNAME
            while start < data.count && data[data.startIndex + start] != 0 { start += 1 }
            start += 1
        }
        if flags & 0x10 != 0 {   // FCOMMENT
            while start < data.count && data[data.startIndex + start] != 0 { start += 1 }
            start += 1
        }
        if flags & 0x02 != 0 { start += 2 }   // FHCRC
        guard start < data.count - 8 else { return false }
        let deflated = data.subdata(in: (data.startIndex + start)..<(data.endIndex - 8))
        guard let inflated = try? (deflated as NSData).decompressed(using: .zlib) as Data else { return false }
        return (try? inflated.write(to: url, options: .atomic)) != nil
    }
}

extension LiveTVStore {
    /// Where the downloaded guide is kept (Caches, so iOS can clear it when space is short).
    static var guideFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DuoHome", isDirectory: true)
        try? FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        return caches.appendingPathComponent("xmltv.xml")
    }

    /// Downloads the guide to `guideFileURL`.
    static func downloadGuide(from url: URL) async throws {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }
        let (temp, response) = try await session.download(for: URLRequest(url: url))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: temp)
            throw XtreamError.http(http.statusCode)
        }
        let target = guideFileURL
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: temp, to: target)
        guard gunzipIfNeededSafely(target) else { throw XtreamError.badResponse }
    }

    private static func gunzipIfNeededSafely(_ url: URL) -> Bool {
        XMLTVParser.gunzipIfNeeded(url)
    }
}
