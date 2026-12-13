import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Pick a tile's art from SteamGridDB: find the game, then choose its square tile, box art,
/// banner and logo from everything SteamGridDB has.
struct ArtworkPickerView: View {
    @Binding var item: LauncherItem
    /// The square tile art the editor shows and saves.
    @Binding var tileArt: UIImage?
    @Binding var tileArtChanged: Bool

    @EnvironmentObject private var store: LibraryStore

    @State private var query: String
    @State private var games: [SteamGridDB.Game] = []
    @State private var gameID: Int?
    @State private var kind: ArtKind = .box
    @State private var pictures: [SteamGridDB.Picture] = []
    @State private var loading = false
    @State private var applying: Int?
    @State private var chosen: [ArtKind: Int] = [:]
    @State private var message: String?

    init(item: Binding<LauncherItem>, tileArt: Binding<UIImage?>, tileArtChanged: Binding<Bool>) {
        _item = item
        _tileArt = tileArt
        _tileArtChanged = tileArtChanged
        _query = State(initialValue: item.wrappedValue.name)
        _gameID = State(initialValue: item.wrappedValue.steamGridID)
    }

    var body: some View {
        Form {
            if !SteamGridDB.isConfigured {
                Section {
                    Text("Add a free SteamGridDB API key in Settings › Artwork to find art here.")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    TextField("Game name", text: $query)
                        .autocorrectionDisabled()
                        .onSubmit { search() }
                    Button("Search") { search() }
                        .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || !SteamGridDB.isConfigured)
                }
                ForEach(games) { game in
                    Button {
                        choose(game)
                    } label: {
                        HStack {
                            Text(game.name).foregroundStyle(Theme.text)
                            Spacer()
                            if game.id == gameID {
                                Image(systemName: "checkmark").foregroundStyle(Theme.text)
                            }
                        }
                    }
                }
            } header: {
                Text("Game")
            }

            if gameID != nil {
                Section {
                    Picker("Kind", selection: $kind) {
                        ForEach(ArtKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)

                    if loading {
                        HStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                    } else if pictures.isEmpty {
                        Text("SteamGridDB has no \(kind.title.lowercased()) for this game yet.")
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: thumbWidth), spacing: 10)], spacing: 10) {
                            ForEach(pictures) { picture in
                                Button {
                                    apply(picture)
                                } label: {
                                    thumbnail(picture)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    if hasCurrent {
                        Button("Remove \(kind.title.lowercased())", role: .destructive) { remove() }
                    }
                } header: {
                    Text("Choose art")
                } footer: {
                    Text("Box art shows on the Games shelf, the banner fills the screen behind the tile, and the logo replaces the name above Play.")
                }
            }

            if let message {
                Section {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Artwork")
        .inlineNavigationTitle()
        .task {
            if gameID != nil {
                await loadPictures()
            } else if SteamGridDB.isConfigured {
                search()
            }
        }
        .onChange(of: kind) { _, _ in
            Task { await loadPictures() }
        }
    }

    // MARK: Pieces

    private var thumbWidth: CGFloat {
        switch kind {
        case .tile: return 96
        case .box: return 90
        case .hero: return 240
        case .logo: return 150
        }
    }

    private var hasCurrent: Bool {
        kind == .tile ? tileArt != nil : item.has(kind)
    }

    private func thumbnail(_ picture: SteamGridDB.Picture) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                .fill(kind == .logo ? Theme.tileDeep : Theme.tile)
            AsyncImage(url: URL(string: picture.thumb)) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFit()
                } else {
                    ProgressView()
                }
            }
            .padding(kind == .logo ? 8 : 0)
            if applying == picture.id {
                Theme.imageShade.opacity(0.4)
                ProgressView().tint(Theme.onImage)
            }
        }
        .aspectRatio(kind.aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: chosen[kind] == picture.id ? 3 : 0)
        }
    }

    // MARK: Actions

    private func search() {
        let term = query
        message = nil
        Task { @MainActor in
            do {
                games = try await SteamGridDB.search(term)
                if games.isEmpty {
                    message = "No games found for “\(term)”. Try a shorter or different name."
                } else if gameID == nil, let first = games.first {
                    choose(first)
                }
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func choose(_ game: SteamGridDB.Game) {
        gameID = game.id
        item.steamGridID = game.id
        chosen = [:]
        Task { await loadPictures() }
    }

    @MainActor
    private func loadPictures() async {
        guard let gameID else { return }
        let wanted = kind
        loading = true
        defer { loading = false }
        do {
            let found = try await SteamGridDB.images(wanted, gameID: gameID)
            if wanted == kind { pictures = found }
        } catch {
            pictures = []
            message = error.localizedDescription
        }
    }

    private func apply(_ picture: SteamGridDB.Picture) {
        let target = kind
        applying = picture.id
        Task { @MainActor in
            defer { applying = nil }
            guard let image = await SteamGridDB.download(picture.url) else {
                message = "Couldn't download that image. Try another."
                return
            }
            set(image, kind: target)
            chosen[target] = picture.id
            Haptics.select()
        }
    }

    private func remove() {
        set(nil, kind: kind)
        chosen[kind] = nil
    }

    /// Tile art goes through the editor (saved with the tile); the others are saved right away.
    private func set(_ image: UIImage?, kind: ArtKind) {
        if kind == .tile {
            tileArt = image
            tileArtChanged = true
            return
        }
        if store.contains(item.id) {
            store.updateArt(image, kind: kind, itemID: item.id)
        } else {
            store.setArt(image, for: item.id, kind: kind)
        }
        item.setHas(kind, image != nil)
    }
}
