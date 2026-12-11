import SwiftUI

enum GuideRow: Identifiable, Equatable {
    case section(AppSection)
    case discord
    case discordApp
    case recent(LauncherItem)
    case add
    case settings

    var id: String {
        switch self {
        case .section(let section): return "section-\(section.rawValue)"
        case .discord: return "discord"
        case .discordApp: return "discordApp"
        case .recent(let item): return "recent-\(item.id.uuidString)"
        case .add: return "add"
        case .settings: return "settings"
        }
    }

    var title: String {
        switch self {
        case .section(let section): return section.title
        case .discord: return "Discord"
        case .discordApp: return "Open the Discord app"
        case .recent(let item): return item.name
        case .add: return "Add to library"
        case .settings: return "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .section(let section): return section.symbol
        case .discord: return "bubble.left.and.bubble.right.fill"
        case .discordApp: return "arrow.up.forward.app.fill"
        case .recent(let item): return item.category.symbol
        case .add: return "plus.circle.fill"
        case .settings: return "gearshape.fill"
        }
    }

    var group: String {
        switch self {
        case .section: return "Go to"
        case .discord, .discordApp: return "Social"
        case .recent: return "Recently played"
        case .add, .settings: return "DuoHome"
        }
    }
}

/// Slide-out glass panel opened with the Menu button.
struct GuideView: View {
    let rows: [GuideRow]
    let highlighted: Int
    let profileName: String
    let onSelect: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                AvatarView(name: profileName, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(profileName)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                    TimelineView(.everyMinute) { context in
                        Text(context.date, style: .time)
                    }
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
                }
            }
            .padding(.bottom, 10)

            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                            if index == 0 || rows[index - 1].group != row.group {
                                Text(row.group.uppercased())
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(Theme.text.opacity(0.55))
                                    .padding(.top, index == 0 ? 0 : 12)
                                    .padding(.leading, 12)
                            }
                            Button { onSelect(index) } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: row.symbol)
                                        .font(.system(size: 17, weight: .semibold))
                                        .frame(width: 28)
                                    Text(row.title)
                                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(Theme.text.opacity(index == highlighted ? 0.2 : 0))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Theme.text.opacity(index == highlighted ? 0.6 : 0), lineWidth: 1.5)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(row.id)
                        }
                    }
                }
                // Five tabs plus everything else can run past a short screen.
                .onChange(of: highlighted) { _, index in
                    guard rows.indices.contains(index) else { return }
                    withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(rows[index].id, anchor: .center) }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 14) {
                Hint(glyph: "A", text: "Select")
                Hint(glyph: "B", text: "Close")
            }
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.8))
            .padding(.leading, 6)
        }
        .padding(20)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Theme.text)
        .glassEffect(.regular, in: .rect(cornerRadius: 32))
        .animation(.easeInOut(duration: 0.15), value: highlighted)
    }
}
