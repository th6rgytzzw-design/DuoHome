import Foundation
import SwiftUI

/// One Steam friend, as Home's side panel and the Guide show them.
struct SteamFriend: Identifiable, Equatable {
    let id: String
    let name: String
    let avatar: URL?
    /// 0 offline, 1 online, 2 busy, 3 away, 4 snooze, 5 looking to trade, 6 looking to play.
    let state: Int
    /// The game they're in, if any.
    let game: String?

    var isOnline: Bool { state > 0 }

    var status: String {
        if let game, !game.isEmpty { return "Playing \(game)" }
        switch state {
        case 1, 5, 6: return "Online"
        case 2: return "Busy"
        case 3, 4: return "Away"
        default: return "Offline"
        }
    }

    /// Green while online or playing, amber when away or busy.
    var dotColor: Color {
        switch state {
        case 1, 5, 6: return .green
        case 2, 3, 4: return .orange
        default: return .gray
        }
    }
}

/// Your Steam friends, with the SteamID and Web API key from Settings › Store
/// (`ISteamUser/GetFriendList`, then `GetPlayerSummaries`). Refreshed at most once a minute,
/// and only while something on screen asks.
@MainActor
final class SteamFriends: ObservableObject {
    static let shared = SteamFriends()

    enum Status: Equatable {
        case notSetUp
        case loading
        case ready
        /// Steam wouldn't give the list (a private friends list, or a wrong key or ID).
        case unavailable
    }

    @Published private(set) var friends: [SteamFriend] = []
    @Published private(set) var status: Status = StoreSettings.hasSteamAccount ? .loading : .notSetUp

    private var lastRefresh: Date?
    private var refreshing = false

    var online: [SteamFriend] { friends.filter(\.isOnline) }

    /// Fetches again if it's been a minute (or `force`).
    func refresh(force: Bool = false) {
        guard StoreSettings.hasSteamAccount else {
            status = .notSetUp
            friends = []
            return
        }
        if refreshing { return }
        if !force, let lastRefresh, Date().timeIntervalSince(lastRefresh) < 60 { return }
        refreshing = true
        if friends.isEmpty { status = .loading }
        let id = StoreSettings.steamID
        let key = StoreSettings.steamAPIKey
        Task { @MainActor in
            let result = await Self.fetch(steamID: id, key: key)
            refreshing = false
            lastRefresh = Date()
            if let result {
                friends = result
                status = .ready
            } else if friends.isEmpty {
                status = .unavailable
            }
        }
    }

    nonisolated private static func fetch(steamID: String, key: String) async -> [SteamFriend]? {
        guard let me = await SteamAPI.resolveSteamID(steamID, key: key),
              let listURL = URL(string: "https://api.steampowered.com/ISteamUser/GetFriendList/v1/?key=\(SteamAPI.encode(key))&steamid=\(me)&relationship=friend"),
              let listData = await SteamAPI.get(listURL),
              let listRoot = try? JSONSerialization.jsonObject(with: listData) as? [String: Any],
              let list = listRoot["friendslist"] as? [String: Any],
              let entries = list["friends"] as? [[String: Any]] else { return nil }
        let ids = entries.compactMap { $0["steamid"] as? String }
        guard !ids.isEmpty else { return [] }

        var friends: [SteamFriend] = []
        // GetPlayerSummaries takes up to 100 IDs a request.
        var start = 0
        while start < ids.count {
            let batch = ids[start..<min(start + 100, ids.count)].joined(separator: ",")
            start += 100
            guard let url = URL(string: "https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v2/?key=\(SteamAPI.encode(key))&steamids=\(batch)"),
                  let data = await SteamAPI.get(url),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let response = root["response"] as? [String: Any],
                  let players = response["players"] as? [[String: Any]] else { continue }
            for player in players {
                guard let id = player["steamid"] as? String else { continue }
                let avatar = (player["avatarmedium"] as? String ?? player["avatar"] as? String).flatMap(URL.init(string:))
                friends.append(SteamFriend(
                    id: id,
                    name: player["personaname"] as? String ?? "Friend",
                    avatar: avatar,
                    state: player["personastate"] as? Int ?? 0,
                    game: player["gameextrainfo"] as? String))
            }
        }
        // Playing first, then online, then away; names A–Z within each.
        func rank(_ f: SteamFriend) -> Int {
            if f.game?.isEmpty == false { return 0 }
            switch f.state {
            case 1, 5, 6: return 1
            case 2, 3, 4: return 2
            default: return 3
            }
        }
        return friends.sorted {
            rank($0) != rank($1) ? rank($0) < rank($1) : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// A friend's round picture, with their status dot.
struct FriendAvatar: View {
    let friend: SteamFriend
    var size: CGFloat = 38

    var body: some View {
        AsyncImage(url: friend.avatar) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Text(String(friend.name.prefix(1)).uppercased())
                    .font(.themed(size: size * 0.42, weight: .bold))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.tile)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Circle()
                .fill(friend.dotColor)
                .frame(width: size * 0.3, height: size * 0.3)
                .overlay(Circle().strokeBorder(Theme.background, lineWidth: 2))
                .offset(x: 1, y: 1)
        }
    }
}
