import Foundation

// Live TV from an IPTV provider through the Xtream Codes API (`player_api.php`).
//
// Xtream panels aren't consistent about types (a stream ID can arrive as a number or a string,
// a category as a string, a number or null), so responses are read with JSONSerialization and
// lenient helpers instead of Codable.

/// One of the provider's Live TV categories ("Sports", "UK | News").
struct LiveCategory: Codable, Identifiable, Hashable {
    let id: String
    let name: String
}

/// A live channel.
struct LiveChannel: Codable, Identifiable, Hashable {
    /// The provider's `stream_id`.
    let id: Int
    /// The provider's channel number (`num`), if it has one.
    let number: Int?
    let name: String
    /// `stream_icon`: often a plain http:// address, sometimes empty or broken.
    let logo: String?
    /// `epg_channel_id`: the channel's ID in the provider's XMLTV guide.
    let epgID: String?
    let categoryIDs: [String]
    /// The provider keeps past shows for catch-up (`tv_archive`), for a later phase.
    let hasArchive: Bool

    var logoURL: URL? {
        guard let logo, !logo.isEmpty, let url = URL(string: logo),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    /// The guide's key for this channel (XMLTV channel IDs match case-insensitively).
    var guideKey: String? {
        guard let epgID else { return nil }
        let key = epgID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return key.isEmpty ? nil : key
    }

    /// Up to two letters for a channel without a logo.
    var initials: String {
        let words = name
            .replacingOccurrences(of: "|", with: " ")
            .split(whereSeparator: { $0 == " " || $0 == "-" || $0 == ":" })
            .filter { word in word.contains(where: { $0.isLetter || $0.isNumber }) }
        let letters = words.prefix(2).compactMap { $0.first(where: { $0.isLetter || $0.isNumber }) }
        let joined = String(letters).uppercased()
        return joined.isEmpty ? "TV" : joined
    }
}

/// A show in the guide.
struct LiveProgram: Codable, Hashable, Identifiable {
    let title: String
    let detail: String?
    let start: Date
    let end: Date

    var id: String { "\(Int(start.timeIntervalSince1970))|\(title)" }

    func isOn(at date: Date) -> Bool { start <= date && date < end }

    /// How far through the show we are, 0…1.
    func progress(at date: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(max(date.timeIntervalSince(start) / total, 0), 1)
    }

    /// "9:00 – 10:30 PM"
    var timeRange: String {
        "\(LiveProgram.clock.string(from: start)) – \(LiveProgram.clock.string(from: end))"
    }

    /// "23m left" / "1h 5m left"
    func remaining(at date: Date) -> String {
        let minutes = max(Int((end.timeIntervalSince(date) / 60).rounded(.up)), 0)
        if minutes >= 60 { return "\(minutes / 60)h \(minutes % 60)m left" }
        return "\(minutes)m left"
    }

    func shifted(by seconds: TimeInterval) -> LiveProgram {
        guard seconds != 0 else { return self }
        return LiveProgram(title: title, detail: detail, start: start.addingTimeInterval(seconds),
                           end: end.addingTimeInterval(seconds))
    }

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()
}

/// What `player_api.php` says about the login.
struct XtreamAccount: Codable, Equatable {
    /// "Active", "Expired", "Banned", "Disabled"…
    let status: String
    let expires: Date?
    let isTrial: Bool
    /// How many streams the plan allows at once, and how many are open right now.
    let maxConnections: Int?
    let activeConnections: Int?
    /// `allowed_output_formats`, like ["m3u8", "ts", "rtmp"]. Empty when the panel doesn't say.
    let formats: [String]
    /// The server's time zone (`server_info.timezone`), used for guide times without a timestamp.
    let timeZone: String?
}

enum XtreamError: LocalizedError {
    case notConfigured
    case badAddress
    case unauthorized
    case accountInactive(String)
    case http(Int)
    case badResponse
    case network(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Add your provider's server address, username and password in Settings › Live TV."
        case .badAddress:
            return "That server address doesn't look right. It's usually like http://example.com:8080."
        case .unauthorized:
            return "The provider didn't accept that username and password."
        case .accountInactive(let status):
            return "The provider says this account is \(status.lowercased())."
        case .http(let code):
            return "The provider's server answered with an error (\(code))."
        case .badResponse:
            return "The provider's server sent something DuoHome couldn't read. Check the server address."
        case .network(let message):
            return "Couldn't reach the provider: \(message)"
        }
    }
}

/// Talks to one provider. Cheap to create; it holds just the address and login.
struct XtreamClient {
    let base: String
    let username: String
    let password: String
    /// For guide times that come without a timestamp.
    var serverTimeZone: TimeZone?

    init?(server: String, username: String, password: String) {
        guard let base = XtreamClient.normalizedBase(server),
              !username.isEmpty, !password.isEmpty else { return nil }
        self.base = base
        self.username = username
        self.password = password
    }

    // MARK: Addresses

    /// `scheme://host[:port][/path]`, without a trailing slash or a pasted endpoint
    /// (`player_api.php`, `get.php`, `xmltv.php`). Plain addresses get `http://`, the usual for
    /// Xtream servers.
    static func normalizedBase(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = "http://" + text
        }
        guard var comps = URLComponents(string: text), let host = comps.host, !host.isEmpty else { return nil }
        comps.query = nil
        comps.fragment = nil
        var path = comps.path
        for endpoint in ["player_api.php", "get.php", "xmltv.php", "panel_api.php"] {
            if path.lowercased().hasSuffix("/" + endpoint) {
                path = String(path.dropLast(endpoint.count + 1))
            }
        }
        while path.hasSuffix("/") { path.removeLast() }
        comps.path = path
        guard let result = comps.string else { return nil }
        return result
    }

    /// The address, username and password from a pasted M3U or API link
    /// (`…/get.php?username=…&password=…&type=m3u_plus`).
    static func credentials(fromLink raw: String) -> (server: String, username: String, password: String)? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("username="), text.contains("password="),
              let comps = URLComponents(string: text.lowercased().hasPrefix("http") ? text : "http://" + text),
              let items = comps.queryItems,
              let user = items.first(where: { $0.name == "username" })?.value, !user.isEmpty,
              let pass = items.first(where: { $0.name == "password" })?.value, !pass.isEmpty,
              let base = normalizedBase(text) else { return nil }
        return (base, user, pass)
    }

    /// Letters, digits and `-._~` stay; everything else is percent-encoded (so a `+` or `&` in a
    /// password survives).
    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    private func endpoint(_ file: String, _ extra: [(String, String)] = []) -> URL? {
        var parts = [("username", username), ("password", password)] + extra
        parts = parts.filter { !$0.1.isEmpty }
        let query = parts.map { "\(Self.encode($0.0))=\(Self.encode($0.1))" }.joined(separator: "&")
        return URL(string: "\(base)/\(file)?\(query)")
    }

    private func api(_ action: String? = nil, _ extra: [(String, String)] = []) -> URL? {
        var items: [(String, String)] = []
        if let action { items.append(("action", action)) }
        return endpoint("player_api.php", items + extra)
    }

    /// The full guide for every channel.
    var xmltvURL: URL? { endpoint("xmltv.php") }

    /// `/live/<user>/<pass>/<id>.<ext>`; `ext` is "ts" or "m3u8".
    func streamURL(channelID: Int, ext: String) -> URL? {
        URL(string: "\(base)/live/\(Self.encode(username))/\(Self.encode(password))/\(channelID).\(ext)")
    }

    // MARK: Requests

    private func fetchJSON(_ url: URL?, timeout: TimeInterval = 30) async throws -> Any {
        guard let url else { throw XtreamError.badAddress }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch let error as URLError {
            throw XtreamError.network(error.localizedDescription)
        }
        let (data, response) = result
        if let http = response as? HTTPURLResponse {
            if http.statusCode == 401 || http.statusCode == 403 { throw XtreamError.unauthorized }
            guard (200..<300).contains(http.statusCode) else { throw XtreamError.http(http.statusCode) }
        }
        guard !data.isEmpty, let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw XtreamError.badResponse
        }
        // A wrong login often comes back as {"user_info":{"auth":0}} on any action.
        if let dict = json as? [String: Any], let info = dict["user_info"] as? [String: Any],
           Lenient.int(info["auth"]) == 0 {
            throw XtreamError.unauthorized
        }
        return json
    }

    /// Checks the login and reads the account's status, expiry and stream limit.
    func account() async throws -> XtreamAccount {
        let json = try await fetchJSON(api())
        guard let dict = json as? [String: Any], let info = dict["user_info"] as? [String: Any] else {
            throw XtreamError.badResponse
        }
        guard Lenient.int(info["auth"]) != 0 else { throw XtreamError.unauthorized }
        let server = dict["server_info"] as? [String: Any]
        let expiry = Lenient.int(info["exp_date"]).flatMap { $0 > 0 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
        let formats = (info["allowed_output_formats"] as? [Any])?.compactMap { Lenient.string($0)?.lowercased() } ?? []
        return XtreamAccount(
            status: Lenient.string(info["status"]) ?? "Active",
            expires: expiry,
            isTrial: Lenient.int(info["is_trial"]) == 1,
            maxConnections: Lenient.int(info["max_connections"]),
            activeConnections: Lenient.int(info["active_cons"]),
            formats: formats,
            timeZone: Lenient.string(server?["timezone"])
        )
    }

    func categories() async throws -> [LiveCategory] {
        let json = try await fetchJSON(api("get_live_categories"))
        guard let list = json as? [Any] else {
            // Some panels answer an empty object when there's nothing.
            if json is [String: Any] { return [] }
            throw XtreamError.badResponse
        }
        return list.compactMap { entry in
            guard let dict = entry as? [String: Any],
                  let id = Lenient.string(dict["category_id"]), !id.isEmpty else { return nil }
            let name = Lenient.string(dict["category_name"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            return LiveCategory(id: id, name: (name?.isEmpty == false ? name : nil) ?? "Category \(id)")
        }
    }

    func channels() async throws -> [LiveChannel] {
        let json = try await fetchJSON(api("get_live_streams"), timeout: 90)
        guard let list = json as? [Any] else {
            if json is [String: Any] { return [] }
            throw XtreamError.badResponse
        }
        var seen = Set<Int>()
        var result: [LiveChannel] = []
        result.reserveCapacity(list.count)
        for entry in list {
            guard let dict = entry as? [String: Any],
                  let id = Lenient.int(dict["stream_id"]), seen.insert(id).inserted else { continue }
            if let type = Lenient.string(dict["stream_type"])?.lowercased(), !type.isEmpty,
               type != "live", type != "created_live", type != "radio_streams" { continue }
            var categoryIDs: [String] = []
            if let single = Lenient.string(dict["category_id"]), !single.isEmpty { categoryIDs.append(single) }
            if let many = dict["category_ids"] as? [Any] {
                for value in many {
                    if let id = Lenient.string(value), !id.isEmpty, !categoryIDs.contains(id) { categoryIDs.append(id) }
                }
            }
            let name = Lenient.string(dict["name"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let epg = Lenient.string(dict["epg_channel_id"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(LiveChannel(
                id: id,
                number: Lenient.int(dict["num"]),
                name: (name?.isEmpty == false ? name : nil) ?? "Channel \(id)",
                logo: Lenient.string(dict["stream_icon"])?.trimmingCharacters(in: .whitespacesAndNewlines),
                epgID: (epg?.isEmpty == false) ? epg : nil,
                categoryIDs: categoryIDs,
                hasArchive: Lenient.int(dict["tv_archive"]) == 1
            ))
        }
        return result
    }

    /// Now and next for one channel. Titles and descriptions come base64-encoded.
    func shortEPG(streamID: Int, limit: Int = 4) async throws -> [LiveProgram] {
        let json = try await fetchJSON(api("get_short_epg", [("stream_id", String(streamID)), ("limit", String(limit))]),
                                       timeout: 20)
        guard let dict = json as? [String: Any], let listings = dict["epg_listings"] as? [Any] else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = serverTimeZone ?? TimeZone(identifier: "UTC")
        let programs: [LiveProgram] = listings.compactMap { entry in
            guard let item = entry as? [String: Any] else { return nil }
            let start = Lenient.int(item["start_timestamp"]).map { Date(timeIntervalSince1970: TimeInterval($0)) }
                ?? Lenient.string(item["start"]).flatMap { formatter.date(from: $0) }
            let end = Lenient.int(item["stop_timestamp"]).map { Date(timeIntervalSince1970: TimeInterval($0)) }
                ?? Lenient.string(item["end"]).flatMap { formatter.date(from: $0) }
                ?? Lenient.string(item["stop"]).flatMap { formatter.date(from: $0) }
            guard let start, let end, end > start else { return nil }
            let title = Lenient.decodedText(Lenient.string(item["title"])) ?? "Untitled"
            let detail = Lenient.decodedText(Lenient.string(item["description"]))
            return LiveProgram(title: title, detail: detail, start: start, end: end)
        }
        return programs.sorted { $0.start < $1.start }
    }
}

/// Reading values whose type depends on the panel.
enum Lenient {
    static func string(_ any: Any?) -> String? {
        switch any {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    static func int(_ any: Any?) -> Int? {
        switch any {
        case let number as NSNumber: return number.intValue
        case let text as String:
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if let value = Int(trimmed) { return value }
            if let value = Double(trimmed) { return Int(value) }
            return nil
        default: return nil
        }
    }

    private static let base64Pattern = try? NSRegularExpression(pattern: "^[A-Za-z0-9+/]+={0,2}$")

    /// Xtream sends guide titles and descriptions base64-encoded; some panels send them plain.
    /// Decodes when the text is base64 that turns into readable UTF-8, and keeps it as it is
    /// otherwise.
    static func decodedText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count % 4 == 0, let pattern = base64Pattern,
           pattern.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil,
           let data = Data(base64Encoded: trimmed),
           let text = String(data: data, encoding: .utf8) {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let readable = !clean.unicodeScalars.contains { $0.value < 0x20 && $0.value != 0x0A && $0.value != 0x0D && $0.value != 0x09 }
            if readable && !clean.isEmpty { return clean }
        }
        return trimmed
    }
}
