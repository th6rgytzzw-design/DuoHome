import PhotosUI
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Settings › Appearance: Light / Dark / Match System, and wallpapers with blur and dim.
struct AppearanceSettingsView: View {
    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.dark.rawValue
    @ObservedObject private var wallpapers = WallpaperSettings.shared
    @ObservedObject private var themes = ThemeStore.shared

    @State private var editingTab: WallpaperSlot = .home
    @State private var photoItem: PhotosPickerItem?
    @State private var loadingPhoto = false

    /// The wallpaper being edited: the shared one, or the chosen tab's.
    private var slot: WallpaperSlot { wallpapers.perTab ? editingTab : .all }
    private var config: WallpaperConfig { wallpapers.config(for: slot) }

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    ThemesSettingsView()
                } label: {
                    HStack(spacing: 12) {
                        ThemeSwatches(spec: themes.active)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Themes")
                            Text(themes.active.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: {
                Text("Describe a look and Apple Intelligence makes it: colors, fonts, corners, glass and wallpaper.")
            }

            Section {
                Picker("Appearance", selection: $appearanceRaw) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(themes.active.mode != .both)
            } header: {
                Text("Light and Dark")
            } footer: {
                if themes.active.mode == .dark {
                    Text("\(themes.active.name) is made for Dark, so DuoHome stays dark while it's on.")
                } else if themes.active.mode == .light {
                    Text("\(themes.active.name) is made for Light, so DuoHome stays light while it's on.")
                } else {
                    Text("Match System follows your iPhone's Light and Dark setting. Videos always play on black.")
                }
            }

            Section {
                Picker("Wallpaper", selection: $wallpapers.perTab) {
                    Text("One for everything").tag(false)
                    Text("One per tab").tag(true)
                }
                .pickerStyle(.segmented)

                if wallpapers.perTab {
                    Picker("Tab", selection: $editingTab) {
                        ForEach(WallpaperSlot.tabs) { tab in
                            Text(tab.title).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                preview
                    .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))

                choices
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))

                sliderRow(title: "Blur", value: config.blur, range: 0...40, display: "\(Int(config.blur.rounded()))") { value in
                    wallpapers.update(slot) { $0.blur = value }
                }
                sliderRow(title: "Dim", value: config.dim, range: 0...0.85, display: "\(Int((config.dim * 100).rounded()))%") { value in
                    wallpapers.update(slot) { $0.dim = value }
                }

                if config.kind == .photo, wallpapers.hasPhoto(for: slot) {
                    Button("Remove photo", role: .destructive) {
                        wallpapers.removePhoto(for: slot)
                    }
                }
            } header: {
                Text("Wallpaper")
            } footer: {
                if themes.active.wallpaper != .yours {
                    Text("\(themes.active.name) brings its own wallpaper, so these are kept for later. To use them with this theme, set its Wallpaper to “Your wallpapers” in Themes.")
                }
                Text("Shows behind Home and Games when there's no cover art, behind Music when nothing is playing, behind Watch until a title's art loads, and around the Browser. Dim fades it toward the background color so text stays easy to read.")
            }
        }
        .navigationTitle("Appearance")
        .inlineNavigationTitle()
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            let target = slot
            loadingPhoto = true
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    wallpapers.setPhoto(image, for: target)
                }
                loadingPhoto = false
                photoItem = nil
            }
        }
    }

    // MARK: Preview

    /// The wallpaper as set, with a mock row of tiles on top.
    private var preview: some View {
        let photo = config.kind == .photo ? wallpapers.photo(for: slot) : nil
        return WallpaperCanvas(config: config, photo: photo, blurScale: 0.4)
            .frame(height: 170)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: Theme.radius(4), style: .continuous)
                        .fill(Theme.text.opacity(0.85))
                        .frame(width: 96, height: 12)
                    HStack(spacing: 8) {
                        ForEach(0..<4, id: \.self) { index in
                            RoundedRectangle(cornerRadius: Theme.radius(7), style: .continuous)
                                .fill(Theme.tile)
                                .frame(width: 44, height: 44)
                                .overlay {
                                    RoundedRectangle(cornerRadius: Theme.radius(7), style: .continuous)
                                        .strokeBorder(Theme.focus, lineWidth: index == 0 ? 2 : 0)
                                }
                        }
                    }
                }
                .padding(14)
            }
            .overlay {
                if loadingPhoto {
                    ProgressView().tint(Theme.text)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius(16), style: .continuous))
            .animation(.easeInOut(duration: 0.2), value: config)
    }

    // MARK: Choices

    private var choices: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 10)], spacing: 12) {
            choiceTile("None", selected: config.kind == .none, action: {
                wallpapers.update(slot) { $0.kind = .none }
            }) {
                Theme.background
            }

            ForEach(BuiltInWallpaper.allCases) { style in
                choiceTile(style.title, selected: config.kind == .builtIn && config.builtIn == style, action: {
                    wallpapers.update(slot) {
                        $0.kind = .builtIn
                        $0.builtIn = style
                    }
                }) {
                    BuiltInWallpaperView(style: style)
                }
            }

            if wallpapers.hasPhoto(for: slot), let photo = wallpapers.photo(for: slot) {
                choiceTile("Your photo", selected: config.kind == .photo, action: {
                    wallpapers.update(slot) { $0.kind = .photo }
                }) {
                    Color.clear.overlay {
                        Image(uiImage: photo).resizable().scaledToFill()
                    }
                }
            }

            PhotosPicker(selection: $photoItem, matching: .images) {
                VStack(spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                            .fill(Theme.text.opacity(0.06))
                        Image(systemName: "photo.badge.plus")
                            .font(.themed(size: 22, weight: .regular))
                            .foregroundStyle(Theme.text.opacity(0.7))
                    }
                    .frame(height: 60)
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                            .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
                    }
                    Text("From Photos")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func choiceTile<Thumbnail: View>(_ title: String, selected: Bool, action: @escaping () -> Void,
                                            @ViewBuilder thumbnail: () -> Thumbnail) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                thumbnail()
                    .frame(height: 60)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.radius(12), style: .continuous)
                            .strokeBorder(selected ? Theme.focus : Theme.text.opacity(0.12), lineWidth: selected ? 2.5 : 1)
                    }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.text.opacity(selected ? 1 : 0.7))
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Sliders

    private func sliderRow(title: String, value: Double, range: ClosedRange<Double>, display: String,
                           set: @escaping (Double) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(display)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { value }, set: set), in: range)
        }
    }
}
