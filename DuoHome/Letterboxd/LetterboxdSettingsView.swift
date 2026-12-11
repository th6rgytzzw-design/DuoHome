import SwiftUI
import UniformTypeIdentifiers

/// Settings › Letterboxd: your username, the feed, the one-time import of your export, and how
/// many films have a rating.
struct LetterboxdSettingsView: View {
    @EnvironmentObject private var media: MediaLibrary
    @ObservedObject private var letterboxd = Letterboxd.shared
    @State private var importing = false
    @State private var confirmClear = false

    private var feedStatus: String {
        if letterboxd.isReadingFeed { return "Reading…" }
        guard let read = letterboxd.feedReadAt else { return "Not read yet" }
        return read.formatted(.relative(presentation: .named))
    }

    var body: some View {
        Form {
            Section {
                TextField("Letterboxd username", text: $letterboxd.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                LabeledContent("Feed last read", value: feedStatus)
                Button {
                    Task { await letterboxd.readFeed() }
                } label: {
                    Label("Read my feed now", systemImage: "arrow.clockwise")
                }
                .disabled(letterboxd.isReadingFeed || letterboxd.username.trimmingCharacters(in: .whitespaces).isEmpty)
                if let message = letterboxd.feedMessage {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Your diary feed")
            } footer: {
                Text("DuoHome reads letterboxd.com/\(letterboxd.username.isEmpty ? "username" : letterboxd.username)/rss/ when it opens and every 3 hours. The feed has your latest 50 or so diary entries, matched to your movies by their TMDB ID. Everything it has seen is kept, so ratings build up over time.")
            }

            Section {
                Button {
                    importing = true
                } label: {
                    Label(letterboxd.importedAt == nil ? "Import your export" : "Import again", systemImage: "square.and.arrow.down")
                }
                if let imported = letterboxd.importedAt {
                    LabeledContent("Imported", value: imported.formatted(date: .abbreviated, time: .shortened))
                }
                if let summary = letterboxd.importMessage ?? letterboxd.importSummary {
                    Text(summary).font(.footnote).foregroundStyle(.secondary)
                }
                if let match = letterboxd.matchMessage {
                    HStack(spacing: 8) {
                        if letterboxd.isMatching { ProgressView().controlSize(.small) }
                        Text(match).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !letterboxd.isMatching && letterboxd.pendingMatches > 0 {
                    Button {
                        letterboxd.matchExport()
                    } label: {
                        Label("Match again", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                if !letterboxd.unmatched.isEmpty {
                    DisclosureGroup("Not found on TMDB (\(letterboxd.unmatched.count))") {
                        ForEach(letterboxd.unmatched.prefix(200), id: \.self) { name in
                            Text(name).font(.footnote)
                        }
                    }
                }
                if letterboxd.importedAt != nil {
                    Button("Remove the import", role: .destructive) { letterboxd.clearExport() }
                }
            } header: {
                Text("Your Letterboxd export")
            } footer: {
                Text("For everything older than the feed. On letterboxd.com go to Settings › Data › Export your data, save the ZIP to Files, then pick it here. You can also pick the unzipped folder, or ratings.csv with diary.csv (watch dates) and likes/films.csv (hearts). Films are matched by title and year: first to your library, then with a TMDB search. Where the feed and the export disagree, whichever is newer wins.")
            }

            Section {
                LabeledContent("Films with your rating", value: "\(letterboxd.ratedCount)")
                LabeledContent("Rated movies in your library", value: "\(letterboxd.ratedInLibrary(media.titles))")
                Button("Clear all Letterboxd data", role: .destructive) { confirmClear = true }
            } header: {
                Text("Ratings")
            } footer: {
                Text("Your stars show on movie pages next to the TMDB rating, with when you last logged it and a heart if you liked it. → from Play (or the button) opens the film on Letterboxd, for the average: in the Letterboxd app if it's installed, otherwise in the Browser.")
            }
        }
        .navigationTitle("Letterboxd")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.zip, .commaSeparatedText, .folder],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                letterboxd.importExport(from: urls)
            }
        }
        .confirmationDialog("Clear your feed entries and the import?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { letterboxd.clearAll() }
        }
    }
}
