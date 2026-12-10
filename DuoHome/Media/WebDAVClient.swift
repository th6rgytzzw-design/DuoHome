import Foundation

enum WebDAVError: LocalizedError {
    case badURL
    case unauthorized
    case status(Int)

    var errorDescription: String? {
        switch self {
        case .badURL: return "The server address doesn't look right."
        case .unauthorized: return "TorBox rejected the login. For TorBox, use the username torbox and your API key as the password."
        case .status(let code): return "The WebDAV server answered with error \(code)."
        }
    }
}

struct DAVEntry {
    var href = ""
    var displayName: String?
    var isDirectory = false
    var size: Int64 = 0
    var modified: Date?

    var name: String {
        if let displayName, !displayName.isEmpty { return displayName }
        let decoded = href.removingPercentEncoding ?? href
        let trimmed = decoded.hasSuffix("/") ? String(decoded.dropLast()) : decoded
        return trimmed.components(separatedBy: "/").last ?? trimmed
    }
}

/// Lists video files on a WebDAV server (like TorBox) by walking folders with PROPFIND.
struct WebDAVClient {
    let base: URL
    let username: String
    let password: String

    static let videoExtensions: Set<String> = ["mkv", "mp4", "m4v", "avi", "mov", "ts", "m2ts", "webm", "wmv", "mpg", "mpeg", "flv"]
    private static let skippedFolders: Set<String> = ["sample", "samples", "extras", "featurettes", "subs", "subtitles", "screens", "proof"]

    var authorizationHeader: String {
        "Basic " + Data("\(username):\(password)".utf8).base64EncodedString()
    }

    init?(server: String, username: String, password: String) {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.lowercased().hasPrefix("http") { text = "https://" + text }
        guard let url = URL(string: text), url.host != nil else { return nil }
        self.base = url
        self.username = username
        self.password = password
    }

    /// Re-encodes a server path the same way every time, so paths compare reliably.
    static func canonicalPath(_ href: String) -> String {
        var path = href
        if path.lowercased().hasPrefix("http"), let comps = URLComponents(string: path) {
            path = comps.percentEncodedPath
        }
        let decoded = path.removingPercentEncoding ?? path
        let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? decoded
        return encoded.isEmpty ? "/" : encoded
    }

    private static func trimmedSlash(_ path: String) -> String {
        path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    func url(forPath path: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = base.scheme
        comps.host = base.host
        comps.port = base.port
        comps.percentEncodedPath = Self.canonicalPath(path)
        return comps.url
    }

    /// Walks the folders breadth-first, a few at a time.
    func listVideoFiles(maxDepth: Int = 4) async throws -> [MediaFile] {
        let rootPath = Self.canonicalPath(base.path.isEmpty ? "/" : base.path)
        var queue: [(path: String, depth: Int)] = [(rootPath, 0)]
        var visited: Set<String> = [Self.trimmedSlash(rootPath)]
        var files: [MediaFile] = []

        while !queue.isEmpty {
            let batch = Array(queue.prefix(6))
            queue.removeFirst(batch.count)

            try await withThrowingTaskGroup(of: (String, Int, [DAVEntry]).self) { group in
                for item in batch {
                    group.addTask {
                        (item.path, item.depth, try await self.propfind(path: item.path))
                    }
                }
                for try await (folderPath, depth, entries) in group {
                    let folderKey = Self.trimmedSlash(folderPath)
                    let folderName = (folderKey.removingPercentEncoding ?? folderKey).components(separatedBy: "/").last
                    for entry in entries {
                        let path = Self.canonicalPath(entry.href)
                        let key = Self.trimmedSlash(path)
                        if key == folderKey { continue }   // the folder itself
                        if entry.isDirectory {
                            let lower = entry.name.lowercased()
                            if depth < maxDepth, !Self.skippedFolders.contains(lower), visited.insert(key).inserted {
                                queue.append((path, depth + 1))
                            }
                        } else {
                            let ext = (entry.name as NSString).pathExtension.lowercased()
                            guard Self.videoExtensions.contains(ext) else { continue }
                            let isSample = entry.name.lowercased().contains("sample") && entry.size < 400_000_000
                            guard !isSample else { continue }
                            files.append(MediaFile(
                                href: path,
                                name: entry.name,
                                folder: depth == 0 ? nil : folderName,
                                size: entry.size,
                                modified: entry.modified
                            ))
                        }
                    }
                }
            }
        }
        return files
    }

    func propfind(path: String) async throws -> [DAVEntry] {
        guard let url = url(forPath: path) else { throw WebDAVError.badURL }
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "PROPFIND"
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue(authorizationHeader, forHTTPHeaderField: "Authorization")
        request.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:displayname/><d:getcontentlength/><d:getlastmodified/><d:resourcetype/></d:prop></d:propfind>
        """.utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WebDAVError.status(0) }
        if http.statusCode == 401 || http.statusCode == 403 { throw WebDAVError.unauthorized }
        guard http.statusCode == 207 || http.statusCode == 200 else { throw WebDAVError.status(http.statusCode) }
        return DAVResponseParser.parse(data)
    }
}

/// Parses a PROPFIND multistatus response. Namespace prefixes vary by server, so it matches local names.
final class DAVResponseParser: NSObject, XMLParserDelegate {
    private var entries: [DAVEntry] = []
    private var current: DAVEntry?
    private var text = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    static func parse(_ data: Data) -> [DAVEntry] {
        let delegate = DAVResponseParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        parser.parse()
        return delegate.entries
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        switch elementName.lowercased() {
        case "response": current = DAVEntry()
        case "collection": current?.isDirectory = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        text += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName.lowercased() {
        case "href": current?.href = value
        case "displayname": current?.displayName = value
        case "getcontentlength": current?.size = Int64(value) ?? 0
        case "getlastmodified": current?.modified = Self.dateFormatter.date(from: value)
        case "response":
            if let entry = current, !entry.href.isEmpty { entries.append(entry) }
            current = nil
        default: break
        }
        text = ""
    }
}

/// Stops redirects so we can see where the server sends the actual file.
final class RedirectCatcher: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
