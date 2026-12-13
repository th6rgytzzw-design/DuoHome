import ImagePlayground
import CoreTransferable
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import UniformTypeIdentifiers

// Settings › Appearance › Themes: make a theme from a description, edit it by hand, keep a list
// of them, share them as .duotheme files.

private struct CloseSettingsKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Closes the whole Settings sheet (so a theme can be tried on the real screens).
    var closeSettings: () -> Void {
        get { self[CloseSettingsKey.self] }
        set { self[CloseSettingsKey.self] = newValue }
    }
}

/// The theme maker's state, kept while Settings is open.
@MainActor
final class ThemeMakerModel: ObservableObject {
    @Published var description = ""
    @Published var adjustment = ""
    @Published var draft: ThemeSpec?
    @Published var working = false
    @Published var message: String?

    func make(variety: Bool = false) {
        let wish = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wish.isEmpty else { return }
        run(wish, base: nil, variety: variety)
    }

    func surprise() {
        let idea = ThemeMaker.surprises.randomElement() ?? "a quiet snowy cabin"
        description = idea
        run(idea, base: nil, variety: true)
    }

    func tryAgain() {
        let earlier = draft?.prompt ?? ""
        let wish = earlier.isEmpty ? description : earlier
        guard !wish.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        // Same description, a new take (the same theme slot, so the list doesn't fill up).
        let keepID = draft?.id
        run(wish, base: nil, variety: true, keepID: keepID)
    }

    func adjust() {
        let change = adjustment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let draft, !change.isEmpty else { return }
        run(change, base: draft, variety: false)
        adjustment = ""
    }

    private func run(_ wish: String, base: ThemeSpec?, variety: Bool, keepID: UUID? = nil) {
        guard !working else { return }
        working = true
        message = nil
        Task { @MainActor in
            defer { working = false }
            do {
                var spec = try await ThemeMaker.make(from: wish, adjusting: base, variety: variety)
                if let keepID {
                    spec.id = keepID
                    if let old = draft, old.id == keepID {
                        spec.hasPicture = old.hasPicture
                        if old.wallpaper == .picture { spec.wallpaper = .picture }
                        spec = spec.checked()
                    }
                }
                withAnimation(.easeInOut(duration: 0.25)) { draft = spec }
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

struct ThemesSettingsView: View {
    @ObservedObject private var themes = ThemeStore.shared
    @StateObject private var maker = ThemeMakerModel()
    @Environment(\.closeSettings) private var closeSettings
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @Environment(\.colorScheme) private var scheme

    @State private var importing = false
    @State private var notice: String?
    @State private var renaming: ThemeSpec?
    @State private var newName = ""
    @State private var editing: ThemeSpec?
    @State private var confirmDelete: ThemeSpec?
    @State private var showPlayground = false
    @FocusState private var describing: Bool

    private var unavailable: String? { ThemeMaker.unavailableReason }

    /// What Image Playground starts from: the theme's picture idea, or what it was made from.
    private var playgroundConcept: String {
        guard let draft = maker.draft else { return "" }
        return draft.pictureIdea.isEmpty ? draft.prompt : draft.pictureIdea
    }

    var body: some View {
        Form {
            makerSection
            if let draft = maker.draft {
                draftSection(draft)
            }
            listSection
            Section {
                Button {
                    importing = true
                } label: {
                    Label("Add a theme from a file", systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text("Every new theme is tried for 15 seconds first: press A (or tap Keep) to keep it, or B to go back. If a theme ever makes DuoHome hard to use, hold B while DuoHome opens and it starts on the Default theme.")
            }
        }
        .navigationTitle("Themes")
        .inlineNavigationTitle()
        .navigationDestination(item: $editing) { spec in
            ThemeEditorView(original: spec) { edited, tryIt in
                if tryIt {
                    startTrial(edited)
                } else {
                    themes.save(edited)
                    if maker.draft?.id == edited.id { maker.draft = themes.theme(edited.id) }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [ThemeFiles.contentType, .json]) { result in
            switch result {
            case .success(let url):
                do {
                    let spec = try ThemeFiles.importTheme(from: url)
                    notice = "Added \(spec.name). Tap it to try it."
                } catch {
                    notice = error.localizedDescription
                }
            case .failure:
                notice = "Couldn't open that file."
            }
        }
        .alert("Rename theme", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $newName)
            Button("Rename") {
                if let renaming { themes.rename(renaming.id, to: newName) }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \(confirmDelete?.name ?? "theme")?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let confirmDelete {
                    themes.delete(confirmDelete.id)
                    if maker.draft?.id == confirmDelete.id { maker.draft = nil }
                }
                confirmDelete = nil
            }
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .imagePlaygroundSheet(isPresented: $showPlayground,
                              concept: playgroundConcept,
                              onCompletion: { url in pictureMade(url) },
                              onCancellation: {})
    }

    // MARK: Make

    private var makerSection: some View {
        Section {
            if let unavailable {
                Label(unavailable, systemImage: "apple.intelligence")
                    .foregroundStyle(.secondary)
            } else {
                TextField("Describe a theme: “rainy neon city”, “Game Boy green”, “cozy cabin at night”…",
                          text: $maker.description, axis: .vertical)
                    .lineLimit(2...5)
                    .focused($describing)
                    .submitLabel(.done)
                    .disabled(maker.working)
                HStack {
                    Button {
                        describing = false
                        maker.make()
                    } label: {
                        Label("Make it", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(maker.working || maker.description.trimmingCharacters(in: .whitespaces).isEmpty)
                    Spacer()
                    Button {
                        describing = false
                        maker.surprise()
                    } label: {
                        Label("Surprise me", systemImage: "dice")
                    }
                    .buttonStyle(.bordered)
                    .disabled(maker.working)
                }
                if maker.working {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Making your theme…").foregroundStyle(.secondary)
                    }
                }
                if let message = maker.message {
                    Label(message, systemImage: "exclamationmark.bubble")
                        .foregroundStyle(.secondary)
                }
            }
            Button {
                let spec = themes.duplicate(ThemeSpec.defaultID)
                editing = spec
            } label: {
                Label("Make one by hand", systemImage: "slider.horizontal.3")
            }
        } header: {
            Text("Make a theme")
        } footer: {
            Text("Made on this iPhone with Apple Intelligence. A theme can change colors, fonts, corners, glass, focus zoom and the wallpaper; screens, buttons and layouts stay as they are, and text is always kept readable.")
        }
    }

    private func draftSection(_ draft: ThemeSpec) -> some View {
        Section {
            ThemePreview(spec: draft, dark: draft.mode == .dark || (draft.mode == .both && scheme == .dark))
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(draft.name).font(.headline)
                if !draft.summary.isEmpty {
                    Text(draft.summary).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Button {
                startTrial(draft)
            } label: {
                Label("Try it on", systemImage: "eye")
            }
            .disabled(maker.working)
            Button {
                maker.tryAgain()
            } label: {
                Label("Try again", systemImage: "arrow.clockwise")
            }
            .disabled(maker.working || unavailable != nil)
            if unavailable == nil {
                HStack {
                    TextField("Change something: warmer, rounder, less blue…", text: $maker.adjustment)
                        .submitLabel(.go)
                        .onSubmit { maker.adjust() }
                    Button("Change") { maker.adjust() }
                        .disabled(maker.working || maker.adjustment.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Button {
                themes.save(draft)
                editing = themes.theme(draft.id)
            } label: {
                Label("Edit by hand", systemImage: "slider.horizontal.3")
            }
            if supportsImagePlayground {
                Button {
                    showPlayground = true
                } label: {
                    Label(draft.hasPicture ? "Make a new wallpaper picture" : "Make a wallpaper picture",
                          systemImage: "apple.image.playground")
                }
                .disabled(maker.working)
            }
            Button("Discard", role: .destructive) {
                withAnimation { maker.draft = nil }
            }
        } header: {
            Text("New theme")
        } footer: {
            if supportsImagePlayground {
                Text("Wallpaper pictures are made in Apple's Image Playground, which is touch only. The idea starts as “\(draft.pictureIdea)”; you can change it there.")
            }
        }
    }

    private func pictureMade(_ url: URL) {
        guard var draft = maker.draft, let data = try? Data(contentsOf: url) else { return }
        guard ThemeStore.writePicture(data, for: draft.id) else {
            notice = "That picture couldn't be saved."
            return
        }
        draft.hasPicture = true
        draft.wallpaper = .picture
        if draft.wallpaperDim == 0 { draft.wallpaperDim = 0.25 }
        maker.draft = draft.checked()
        // Already saved (tried or edited)? Update the saved copy too.
        if themes.saved.contains(where: { $0.id == draft.id }) { themes.save(draft) }
    }

    // MARK: List

    private var listSection: some View {
        Section {
            ForEach(themes.all) { spec in
                themeRow(spec)
            }
        } header: {
            Text("Your themes")
        } footer: {
            Text("Touch and hold a theme to edit, rename, share or delete it.")
        }
    }

    private func themeRow(_ spec: ThemeSpec) -> some View {
        Button {
            if spec.id == themes.activeID { return }
            if spec.isBuiltIn {
                themes.use(spec.id)
            } else {
                startTrial(spec)
            }
        } label: {
            HStack(spacing: 12) {
                ThemeSwatches(spec: spec)
                VStack(alignment: .leading, spacing: 2) {
                    Text(spec.name).foregroundStyle(.primary)
                    Text(spec.isBuiltIn ? spec.summary : modeLine(spec))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if spec.id == themes.activeID {
                    Image(systemName: "checkmark").foregroundStyle(.tint)
                }
            }
        }
        .contextMenu {
            if !spec.isBuiltIn {
                Button {
                    editing = spec
                } label: { Label("Edit", systemImage: "slider.horizontal.3") }
                Button {
                    newName = spec.name
                    renaming = spec
                } label: { Label("Rename", systemImage: "pencil") }
            }
            Button {
                editing = themes.duplicate(spec.id)
            } label: { Label(spec.isBuiltIn ? "Make a copy to edit" : "Duplicate", systemImage: "plus.square.on.square") }
            if !spec.isBuiltIn {
                ShareLink(item: ThemeShareItem(spec: spec), preview: SharePreview(spec.name)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
            if !spec.isBuiltIn {
                Button(role: .destructive) {
                    confirmDelete = spec
                } label: { Label("Delete", systemImage: "trash") }
            }
        }
    }

    private func modeLine(_ spec: ThemeSpec) -> String {
        let mode: String
        switch spec.mode {
        case .both: mode = "Light and Dark"
        case .dark: mode = "Dark"
        case .light: mode = "Light"
        }
        return spec.summary.isEmpty ? mode : "\(mode) · \(spec.summary)"
    }

    /// Closes Settings and puts the theme on for 15 seconds, on the real screens.
    private func startTrial(_ spec: ThemeSpec) {
        describing = false
        closeSettings()
        // Let the sheet go first, so the redraw happens with the app in view.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            ThemeStore.shared.tryOut(spec)
        }
    }
}

/// A theme handed to the share sheet; the .duotheme file is written when it's shared.
struct ThemeShareItem: Transferable {
    let spec: ThemeSpec

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: ThemeFiles.contentType) { item in
            guard let url = ThemeFiles.export(item.spec) else { throw CocoaError(.fileWriteUnknown) }
            return SentTransferredFile(url)
        }
    }
}

// MARK: - Editing by hand

struct ThemeEditorView: View {
    let original: ThemeSpec
    /// Saves; the flag says whether to try it on right away.
    let onSave: (ThemeSpec, Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var spec: ThemeSpec
    @State private var editingDark = true

    init(original: ThemeSpec, onSave: @escaping (ThemeSpec, Bool) -> Void) {
        self.original = original
        self.onSave = onSave
        _spec = State(initialValue: original)
        _editingDark = State(initialValue: original.mode != .light)
    }

    private var showsDark: Bool {
        switch spec.mode {
        case .dark: return true
        case .light: return false
        case .both: return editingDark
        }
    }

    var body: some View {
        Form {
            Section {
                ThemePreview(spec: spec.checked(), dark: showsDark)
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                TextField("Name", text: $spec.name)
                TextField("A line about it", text: $spec.summary)
            }

            Section {
                Picker("Made for", selection: $spec.mode) {
                    ForEach(ThemeMode.allCases) { Text($0.title).tag($0) }
                }
                if spec.mode == .both {
                    Picker("Editing", selection: $editingDark) {
                        Text("Dark colors").tag(true)
                        Text("Light colors").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                colorRow("Background", \.background)
                colorRow("Cards and tiles", \.tile)
                colorRow("Text", \.text)
                colorRow("Accent", \.accent)
                DisclosureGroup("Fine-tune") {
                    colorRow("Selection ring", \.focus, derive: false)
                    colorRow("Main button", \.prominent, derive: false)
                    colorRow("Main button text", \.onProminent, derive: false)
                    colorRow("Raised surfaces", \.raised, derive: false)
                    colorRow("Deep tiles", \.tileDeep, derive: false)
                    colorRow("Text on solid fills", \.inverseText, derive: false)
                    colorRow("Shade over artwork", \.scrim, derive: false)
                    colorRow("Shade behind panels", \.veil, derive: false)
                }
                if let note = readabilityNote {
                    Label(note, systemImage: "textformat.size")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Colors")
            } footer: {
                Text("Changing one of the four main colors fills in the rest to match. “Dark only” and “Light only” themes keep DuoHome in that appearance while they're on.")
            }

            Section("Text") {
                Picker("Font", selection: $spec.font) {
                    ForEach(ThemeFont.allCases) { Text($0.title).tag($0) }
                }
                Picker("Weight", selection: $spec.weight) {
                    ForEach(ThemeWeight.allCases) { Text($0.title).tag($0) }
                }
                slider("Size", value: $spec.textScale, range: 0.9...1.1, display: "\(Int((spec.textScale * 100).rounded()))%")
            }

            Section("Shape and glass") {
                slider("Corners", value: $spec.roundness, range: 0.15...2.2, display: roundnessWord)
                Picker("Glass", selection: $spec.glass) {
                    ForEach(ThemeGlass.allCases) { Text($0.title).tag($0) }
                }
                slider("Focus zoom", value: $spec.focusZoom, range: 0...2, display: "\(Int((spec.focusZoom * 100).rounded()))%")
                slider("Art color", value: $spec.artColor, range: 0...1, display: "\(Int((spec.artColor * 100).rounded()))%")
            }

            Section {
                Picker("Wallpaper", selection: $spec.wallpaper) {
                    ForEach(ThemeWallpaper.allCases.filter { $0 != .picture || spec.hasPicture }) { Text($0.title).tag($0) }
                }
                if spec.wallpaper != .yours && spec.wallpaper != .plain {
                    slider("Dim", value: $spec.wallpaperDim, range: 0...0.8, display: "\(Int((spec.wallpaperDim * 100).rounded()))%")
                }
            } header: {
                Text("Wallpaper")
            } footer: {
                Text("“Your wallpapers” keeps the ones set in Settings › Appearance. Patterns are drawn in the theme's colors.")
            }

            Section {
                Button {
                    onSave(spec.checked(), true)
                    dismiss()
                } label: {
                    Label("Save and try it on", systemImage: "eye")
                }
                Button {
                    onSave(spec.checked(), false)
                    dismiss()
                } label: {
                    Label("Save", systemImage: "checkmark")
                }
                if spec != original {
                    Button("Undo changes", role: .destructive) { spec = original }
                }
            }
        }
        .navigationTitle(spec.name.isEmpty ? "Theme" : spec.name)
        .inlineNavigationTitle()
    }

    private var roundnessWord: String {
        switch spec.roundness {
        case ..<0.45: return "Square"
        case ..<0.85: return "Less round"
        case ..<1.2: return "As designed"
        case ..<1.7: return "Rounder"
        default: return "Very round"
        }
    }

    /// What the readability check will change, if anything.
    private var readabilityNote: String? {
        let palette = spec.colors(dark: showsDark)
        let fixed = ThemeContrast.fixed(palette, dark: showsDark)
        var changed: [String] = []
        if ThemeHex.normalize(palette.text) != fixed.text { changed.append("text") }
        if ThemeHex.normalize(palette.focus) != fixed.focus { changed.append("selection ring") }
        if ThemeHex.normalize(palette.onProminent) != fixed.onProminent { changed.append("main button text") }
        if ThemeHex.normalize(palette.accent) != fixed.accent { changed.append("accent") }
        if ThemeHex.normalize(palette.inverseText) != fixed.inverseText { changed.append("text on solid fills") }
        guard !changed.isEmpty else { return nil }
        return "To keep it readable, DuoHome will adjust the \(ListFormatter.localizedString(byJoining: changed)) a little. The preview shows the result."
    }

    private func colorRow(_ title: String, _ key: WritableKeyPath<ThemeColors, String>, derive: Bool = true) -> some View {
        let dark = showsDark
        let binding = Binding<Color>(
            get: { Color(uiColor: ThemeHex.uiColor(spec.colors(dark: dark)[keyPath: key])) },
            set: { color in
                let hex = ThemeHex.hex(UIColor(color))
                var palette = spec.colors(dark: dark)
                palette[keyPath: key] = hex
                if derive {
                    palette = ThemeColors.derived(background: palette.background, surface: palette.tile,
                                                  text: palette.text, accent: palette.accent, dark: dark)
                }
                if dark { spec.dark = palette } else { spec.light = palette }
                // A one-appearance theme keeps its other half in step (screens that are always Dark use it).
                if spec.mode == .dark { spec.light = palette.flipped(toDark: false) }
                if spec.mode == .light { spec.dark = palette.flipped(toDark: true) }
            })
        return ColorPicker(title, selection: binding, supportsOpacity: false)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, display: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(display).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: value, in: range)
        }
    }
}
