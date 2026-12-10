import PhotosUI
import SwiftUI
import UIKit

/// Add / edit sheet. Touch-driven; B on the controller closes it.
struct EditorView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    let isNew: Bool

    @State private var item: LauncherItem
    @State private var art: UIImage?
    @State private var artChanged = false
    @State private var accent: Color
    @State private var photo: PhotosPickerItem?
    @State private var confirmDelete = false
    @State private var testMessage: String?

    init(item: LauncherItem, isNew: Bool, initialArt: UIImage?) {
        self.isNew = isNew
        _item = State(initialValue: item)
        _art = State(initialValue: initialArt)
        _accent = State(initialValue: Color(hex: item.accentHex))
    }

    private var preview: LauncherItem {
        var p = item
        p.accentHex = accent.hexString
        return p
    }

    private var canSave: Bool {
        !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasLaunchTarget: Bool {
        let target = item.target.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = item.fallbackShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        return !target.isEmpty || (item.method == .bundleID && !fallback.isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TileView(item: preview, art: art, size: 132)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)

                Section("Details") {
                    TextField("Name", text: $item.name)
                        .textInputAutocapitalization(.words)
                    Picker("Shelf", selection: $item.category) {
                        ForEach(ItemCategory.allCases) { category in
                            Label(category.singular, systemImage: category.symbol).tag(category)
                        }
                    }
                    ColorPicker("Tile color", selection: $accent, supportsOpacity: false)
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(art == nil ? "Add cover art" : "Change cover art", systemImage: "photo.on.rectangle")
                    }
                    if art != nil {
                        Button("Remove cover art", role: .destructive) {
                            art = nil
                            artChanged = true
                        }
                    }
                }

                Section {
                    Picker("Open with", selection: $item.method) {
                        ForEach(LaunchMethod.allCases) { method in
                            Text(method.title).tag(method)
                        }
                    }
                    switch item.method {
                    case .bundleID:
                        TextField("Bundle ID, e.g. com.firecore.infuse", text: $item.target)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField("Fallback shortcut (optional), e.g. Open Kodi", text: $item.fallbackShortcut)
                            .autocorrectionDisabled()
                    case .shortcut:
                        TextField("Shortcut name, e.g. Open Kodi", text: $item.target)
                            .autocorrectionDisabled()
                        TextField("Text to pass in (optional)", text: $item.shortcutInput)
                            .autocorrectionDisabled()
                    case .url:
                        TextField("e.g. infuse://", text: $item.target)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Button {
                        test()
                    } label: {
                        Label("Test it", systemImage: "play.fill")
                    }
                    .disabled(!hasLaunchTarget)
                    if let testMessage {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("How to open it")
                } footer: {
                    Text(item.method.help)
                }

                if !isNew {
                    Section {
                        Button("Remove from library", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "Add to library" : "Edit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .disabled(!canSave)
                }
            }
            .onChange(of: item.method) { oldMethod, newMethod in
                carryTarget(from: oldMethod, to: newMethod)
            }
            .onChange(of: photo) { _, newValue in
                guard let newValue else { return }
                Task { @MainActor in
                    if let data = try? await newValue.loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        art = image.resized(maxSide: 768)
                        artChanged = true
                    }
                }
            }
            .confirmationDialog("Remove \(item.name) from DuoHome?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    store.delete(item.id)
                    dismiss()
                }
            } message: {
                Text("This only removes the tile. The app itself stays installed.")
            }
        }
    }

    /// Switching a shortcut tile to Bundle ID keeps its shortcut as the fallback, and back again.
    private func carryTarget(from oldMethod: LaunchMethod, to newMethod: LaunchMethod) {
        switch (oldMethod, newMethod) {
        case (.shortcut, .bundleID):
            if item.fallbackShortcut.isEmpty { item.fallbackShortcut = item.target }
            item.target = ""
        case (.bundleID, .shortcut):
            item.target = item.fallbackShortcut
        case (_, .url) where !item.target.contains("://"):
            item.target = ""
        case (.url, _):
            item.target = ""
        default:
            break
        }
        testMessage = nil
    }

    private func save() {
        var saved = item
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.target = saved.target.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.fallbackShortcut = saved.fallbackShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        saved.accentHex = accent.hexString
        if artChanged {
            store.setArt(art, for: saved.id)
            saved.hasArt = art != nil
        }
        store.upsert(saved)
        dismiss()
    }

    private func test() {
        let probe = item
        Task { @MainActor in
            let opened = await AppLauncher.launch(probe)
            switch (opened, probe.method) {
            case (true, _):
                testMessage = "Sent. If the right app opened, you're set."
            case (false, .url):
                testMessage = "iOS couldn't open that URL. Check the scheme, or use a Shortcut instead."
            case (false, .shortcut):
                testMessage = "Couldn't reach Shortcuts."
            case (false, .bundleID):
                testMessage = "Couldn't open that bundle ID. Check it in your sideloading app, or add a fallback shortcut."
            }
        }
    }
}
