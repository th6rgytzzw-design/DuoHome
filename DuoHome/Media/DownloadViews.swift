import SwiftUI

// Download marks for posters and episodes, and Settings › Downloads.

private func byteText(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(bytes, 0), countStyle: .file)
}

/// A small ring that fills as a download goes.
struct DownloadRing: View {
    let fraction: Double
    var size: CGFloat = 18
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(Theme.text.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(min(fraction, 1), 0.02))
                .stroke(Theme.text, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// One file's download: nothing, a ring while it downloads, a pause sign, a warning or a tick.
struct DownloadMark: View {
    let file: MediaFile
    var size: CGFloat = 18
    var showsText = false

    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        if let item = downloads.item(for: file) {
            HStack(spacing: 6) {
                switch item.state {
                case .done:
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.themed(size: size * 0.95, weight: .semibold))
                case .queued, .downloading:
                    DownloadRing(fraction: downloads.fraction(for: item), size: size)
                case .paused:
                    Image(systemName: "pause.circle")
                        .font(.themed(size: size * 0.95, weight: .semibold))
                case .failed:
                    Image(systemName: "exclamationmark.circle")
                        .font(.themed(size: size * 0.95, weight: .semibold))
                }
                if showsText {
                    Text(Self.label(for: item, fraction: downloads.fraction(for: item)))
                        .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(Theme.text.opacity(0.85))
        }
    }

    static func label(for item: DownloadItem, fraction: Double) -> String {
        switch item.state {
        case .done: return "Downloaded"
        case .queued: return item.attempts > 0 ? "Waiting to try again" : "Waiting"
        case .downloading: return "\(Int((fraction * 100).rounded(.down)))%"
        case .paused: return "Paused at \(Int((fraction * 100).rounded(.down)))%"
        case .failed: return "Didn't finish"
        }
    }
}

/// A poster's corner mark for a title with downloads: a tick when everything is saved, a ring
/// while something downloads.
struct TitleDownloadBadge: View {
    let titleID: String

    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        let items = downloads.items(forTitle: titleID)
        if !items.isEmpty {
            Group {
                if items.allSatisfy({ $0.state == .done }) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.themed(size: 15, weight: .bold))
                } else if items.contains(where: \.isActive) {
                    DownloadRing(fraction: progress(items), size: 16, lineWidth: 2.5)
                } else {
                    Image(systemName: "pause.circle.fill")
                        .font(.themed(size: 15, weight: .bold))
                }
            }
            .foregroundStyle(Theme.text)
            .padding(5)
            .glassEffect(Theme.glass, in: .circle)
        }
    }

    private func progress(_ items: [DownloadItem]) -> Double {
        var done: Double = 0
        var total: Double = 0
        for item in items {
            let size = Double(max(item.totalBytes, item.file.size, 1))
            total += size
            done += size * downloads.fraction(for: item)
        }
        return total > 0 ? done / total : 0
    }
}

/// Settings › Downloads: space, Wi-Fi only, which version, and every download.
struct DownloadsSettingsView: View {
    @EnvironmentObject private var media: MediaLibrary
    @ObservedObject private var downloads = Downloads.shared
    @State private var confirmRemoveAll = false

    private var sortedItems: [DownloadItem] {
        downloads.items.values.sorted { lhs, rhs in
            if lhs.titleID != rhs.titleID {
                return (titleName(lhs)).localizedCaseInsensitiveCompare(titleName(rhs)) == .orderedAscending
            }
            return (lhs.episodeID ?? lhs.file.name) < (rhs.episodeID ?? rhs.file.name)
        }
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Downloads use", value: byteText(downloads.bytesUsed))
                if let free = Downloads.freeSpace {
                    LabeledContent("Free on this iPhone", value: byteText(free))
                }
                Toggle("Wi-Fi only", isOn: $downloads.wifiOnly)
                Picker("Version to download", selection: $downloads.version) {
                    ForEach(DownloadVersion.allCases) { version in
                        Text(version.title).tag(version)
                    }
                }
            } header: {
                Text("Space and settings")
            } footer: {
                Text("Files download at full size, since nothing re-encodes them: a 1080p episode is roughly 1–4 GB and a 4K remux can be 40–80 GB. Version to download picks which copy of a movie Download saves when TorBox has more than one; each copy in a movie's Versions list also has its own download button. Wi-Fi only applies to downloads that start (or carry on) after you change it.")
            }

            Section {
                if sortedItems.isEmpty {
                    Text("Nothing downloaded yet. Open a movie or show in Watch and press X (or tap Download).")
                        .foregroundStyle(.secondary)
                }
                ForEach(sortedItems) { item in
                    row(item)
                        .swipeActions {
                            Button("Remove", role: .destructive) {
                                Task { await downloads.remove(item.id) }
                            }
                        }
                }
            } header: {
                Text("Downloads")
            } footer: {
                if !sortedItems.isEmpty {
                    Text("Swipe left to remove one. Tap a paused or unfinished one to carry on, or one in progress to pause it.")
                }
            }

            if !sortedItems.isEmpty {
                Section {
                    Button("Remove all downloads", role: .destructive) { confirmRemoveAll = true }
                }
            }
        }
        .navigationTitle("Downloads")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove every download from this iPhone?", isPresented: $confirmRemoveAll, titleVisibility: .visible) {
            Button("Remove all", role: .destructive) {
                Task { await downloads.removeAll() }
            }
        }
    }

    private func titleName(_ item: DownloadItem) -> String {
        media.title(withID: item.titleID)?.title ?? item.file.name
    }

    private func row(_ item: DownloadItem) -> some View {
        let title = media.title(withID: item.titleID)
        let episode = item.episodeID.flatMap { id in title?.episodes.first { $0.id == id } }
        let fraction = downloads.fraction(for: item)
        return Button {
            Task {
                switch item.state {
                case .queued, .downloading: await downloads.pause(item.id)
                case .paused, .failed: await downloads.resume(item.id)
                case .done: break
                }
            }
        } label: {
            HStack(spacing: 12) {
                DownloadMark(file: item.file, size: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title?.title ?? item.file.name)
                        .lineLimit(1)
                    if let episode {
                        Text("\(episode.code) · \(episode.displayName)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text(detail(item, fraction: fraction))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Text(byteText(item.totalBytes > 0 ? item.totalBytes : item.file.size))
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func detail(_ item: DownloadItem, fraction: Double) -> String {
        var text = DownloadMark.label(for: item, fraction: fraction)
        if item.state == .downloading || item.state == .paused {
            let total = item.totalBytes > 0 ? item.totalBytes : item.file.size
            text += " · \(byteText(Int64(Double(total) * fraction))) of \(byteText(total))"
        }
        if item.state != .done, let error = item.error { text += " · \(error)" }
        return text
    }
}
