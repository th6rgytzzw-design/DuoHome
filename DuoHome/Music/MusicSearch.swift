import Foundation
import MediaPlayer
import UIKit

/// One search result: a song, album, artist or playlist, from Apple Music's catalog or your library.
struct MusicResult: Identifiable {
    enum Kind {
        case song, album, artist, playlist

        var title: String {
            switch self {
            case .song: return "Song"
            case .album: return "Album"
            case .artist: return "Artist"
            case .playlist: return "Playlist"
            }
        }
    }

    /// What playing it means.
    enum Playable {
        case librarySong(MPMediaItem)
        case libraryCollection(MPMediaItemCollection)
        case catalogSong(String)
        case catalogAlbum(String)
        case catalogArtist(String)
    }

    let id: String
    let kind: Kind
    let title: String
    let subtitle: String
    let artworkURL: URL?
    let artwork: UIImage?
    let playable: Playable
}

enum MusicSearch {
    // MARK: Apple Music catalog (public iTunes Search API, no developer token needed)

    private struct Response: Decodable {
        struct Result: Decodable {
            let wrapperType: String?
            let kind: String?
            let trackId: Int?
            let trackName: String?
            let collectionId: Int?
            let collectionName: String?
            let artistId: Int?
            let artistName: String?
            let artworkUrl100: String?
            let primaryGenreName: String?
            let trackNumber: Int?
            let discNumber: Int?
        }
        let results: [Result]
    }

    private static var country: String {
        (Locale.current.region?.identifier ?? "US").lowercased()
    }

    /// Songs, albums and artists matching the text, songs first.
    static func catalog(_ term: String) async -> [MusicResult] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        async let songs = query(trimmed, entity: "song", limit: 20)
        async let albums = query(trimmed, entity: "album", limit: 12)
        async let artists = query(trimmed, entity: "musicArtist", limit: 6)
        let (s, al, ar) = await (songs, albums, artists)

        var results: [MusicResult] = []
        for r in ar {
            guard let id = r.artistId, let name = r.artistName else { continue }
            results.append(MusicResult(id: "artist-\(id)", kind: .artist, title: name,
                                       subtitle: r.primaryGenreName.map { "Artist · \($0)" } ?? "Artist",
                                       artworkURL: nil, artwork: nil, playable: .catalogArtist(String(id))))
        }
        for r in s {
            guard let id = r.trackId, let name = r.trackName else { continue }
            results.append(MusicResult(id: "song-\(id)", kind: .song, title: name,
                                       subtitle: "Song · \(r.artistName ?? "")",
                                       artworkURL: bigArtwork(r.artworkUrl100), artwork: nil,
                                       playable: .catalogSong(String(id))))
        }
        for r in al {
            guard let id = r.collectionId, let name = r.collectionName else { continue }
            results.append(MusicResult(id: "album-\(id)", kind: .album, title: name,
                                       subtitle: "Album · \(r.artistName ?? "")",
                                       artworkURL: bigArtwork(r.artworkUrl100), artwork: nil,
                                       playable: .catalogAlbum(String(id))))
        }
        // Artists without art read better after the songs and albums.
        return results.filter { $0.kind != .artist } + results.filter { $0.kind == .artist }
    }

    /// An album's songs in order, by catalog ID.
    static func albumTrackIDs(_ albumID: String) async -> [String] {
        let tracks = await lookup(albumID, limit: 200)
            .filter { $0.wrapperType == "track" && $0.trackId != nil }
            .sorted { (($0.discNumber ?? 1), ($0.trackNumber ?? 0)) < (($1.discNumber ?? 1), ($1.trackNumber ?? 0)) }
        return tracks.compactMap { $0.trackId.map { String($0) } }
    }

    /// An artist's songs (Apple's lookup returns their best-known first).
    static func artistTrackIDs(_ artistID: String) async -> [String] {
        await lookup(artistID, limit: 25)
            .filter { $0.wrapperType == "track" && $0.trackId != nil }
            .compactMap { $0.trackId.map { String($0) } }
    }

    private static func query(_ term: String, entity: String, limit: Int) async -> [Response.Result] {
        var components = URLComponents(string: "https://itunes.apple.com/search")
        components?.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: entity),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        return await fetch(components?.url)
    }

    private static func lookup(_ id: String, limit: Int) async -> [Response.Result] {
        var components = URLComponents(string: "https://itunes.apple.com/lookup")
        components?.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "country", value: country),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        return await fetch(components?.url)
    }

    private static func fetch(_ url: URL?) async -> [Response.Result] {
        guard let url,
              let result = try? await URLSession.shared.data(from: url),
              let decoded = try? JSONDecoder().decode(Response.self, from: result.0) else { return [] }
        return decoded.results
    }

    private static func bigArtwork(_ small: String?) -> URL? {
        guard let small else { return nil }
        return URL(string: small.replacingOccurrences(of: "100x100bb", with: "400x400bb"))
    }

    // MARK: Your library

    /// Playlists, albums, artists and songs in your library whose names contain the text.
    static func library(_ term: String) -> [MusicResult] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, MPMediaLibrary.authorizationStatus() == .authorized else { return [] }
        let art = CGSize(width: 300, height: 300)
        var results: [MusicResult] = []

        let playlists = (MPMediaQuery.playlists().collections ?? [])
            .compactMap { $0 as? MPMediaPlaylist }
            .filter { ($0.name ?? "").localizedCaseInsensitiveContains(trimmed) && $0.count > 0 }
            .prefix(10)
        for list in playlists {
            results.append(MusicResult(id: "lib-playlist-\(list.persistentID)", kind: .playlist,
                                       title: list.name ?? "Playlist", subtitle: "Playlist · \(list.count) songs",
                                       artworkURL: nil, artwork: list.representativeItem?.artwork?.image(at: art),
                                       playable: .libraryCollection(list)))
        }

        let albumQuery = MPMediaQuery.albums()
        albumQuery.addFilterPredicate(MPMediaPropertyPredicate(value: trimmed, forProperty: MPMediaItemPropertyAlbumTitle,
                                                               comparisonType: .contains))
        for album in (albumQuery.collections ?? []).prefix(12) {
            let item = album.representativeItem
            results.append(MusicResult(id: "lib-album-\(item?.albumPersistentID ?? 0)", kind: .album,
                                       title: item?.albumTitle ?? "Album",
                                       subtitle: "Album · \(item?.albumArtist ?? item?.artist ?? "")",
                                       artworkURL: nil, artwork: item?.artwork?.image(at: art),
                                       playable: .libraryCollection(album)))
        }

        let artistQuery = MPMediaQuery.artists()
        artistQuery.addFilterPredicate(MPMediaPropertyPredicate(value: trimmed, forProperty: MPMediaItemPropertyArtist,
                                                                comparisonType: .contains))
        for artist in (artistQuery.collections ?? []).prefix(6) {
            let item = artist.representativeItem
            results.append(MusicResult(id: "lib-artist-\(item?.artistPersistentID ?? 0)", kind: .artist,
                                       title: item?.artist ?? "Artist", subtitle: "Artist · \(artist.count) songs",
                                       artworkURL: nil, artwork: item?.artwork?.image(at: art),
                                       playable: .libraryCollection(artist)))
        }

        let songQuery = MPMediaQuery.songs()
        songQuery.addFilterPredicate(MPMediaPropertyPredicate(value: trimmed, forProperty: MPMediaItemPropertyTitle,
                                                              comparisonType: .contains))
        for song in (songQuery.items ?? []).prefix(30) {
            results.append(MusicResult(id: "lib-song-\(song.persistentID)", kind: .song,
                                       title: song.title ?? "Song", subtitle: "Song · \(song.artist ?? "")",
                                       artworkURL: nil, artwork: song.artwork?.image(at: art),
                                       playable: .librarySong(song)))
        }
        return results
    }
}
