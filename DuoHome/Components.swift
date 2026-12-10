import SwiftUI
import UIKit

// MARK: - Tile

struct TileView: View {
    let item: LauncherItem
    let art: UIImage?
    let size: CGFloat
    var selected: Bool = false
    var launching: Bool = false

    private var accent: Color { Color(hex: item.accentHex) }
    private var corner: CGFloat { size * 0.12 }

    var body: some View {
        ZStack {
            if let art {
                Color.clear.overlay {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                }
            } else {
                LinearGradient(
                    colors: [accent, accent.opacity(0.55)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: size * 0.06) {
                    Image(systemName: item.category.symbol)
                        .font(.system(size: size * 0.26, weight: .semibold))
                    Text(item.name.isEmpty ? "New" : item.name)
                        .font(.system(size: max(12, size * 0.11), weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, size * 0.08)
                }
                .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white, lineWidth: selected ? 4 : 0)
        }
        .shadow(color: selected ? accent.opacity(0.85) : .black.opacity(0.45), radius: selected ? 20 : 6)
        .scaleEffect(launching ? 1.2 : (selected ? 1.1 : 0.94))
        .brightness(launching ? 0.15 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: selected)
        .animation(.easeOut(duration: 0.2), value: launching)
    }
}

// MARK: - Top bar

struct TopBar: View {
    let shelves: [Shelf]
    let shelfIndex: Int
    let controllerName: String?
    let onSelectShelf: (Int) -> Void
    let onAdd: () -> Void
    let onSettings: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 16) {
                Text("DuoHome")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                Spacer()
                StatusCluster(controllerName: controllerName)
                Button(action: onAdd) { Image(systemName: "plus.circle.fill") }
                Button(action: onSettings) { Image(systemName: "gearshape.fill") }
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .buttonStyle(.plain)
            .padding(.horizontal, 24)

            ViewThatFits(in: .horizontal) {
                shelfRow
                ScrollView(.horizontal, showsIndicators: false) { shelfRow }
            }
        }
        .foregroundStyle(.white)
    }

    private var shelfRow: some View {
        HStack(spacing: 6) {
            if controllerName != nil { ButtonGlyph("L1").opacity(0.8) }
            ForEach(shelves.indices, id: \.self) { i in
                let active = i == shelfIndex
                Button { onSelectShelf(i) } label: {
                    Text(shelves[i].title)
                        .font(.system(size: 16, weight: active ? .bold : .medium, design: .rounded))
                        .foregroundStyle(active ? Color.white : Color.white.opacity(0.55))
                        .padding(.vertical, 7)
                        .padding(.horizontal, 14)
                        .background(Capsule().fill(Color.white.opacity(active ? 0.18 : 0)))
                }
                .buttonStyle(.plain)
            }
            if controllerName != nil { ButtonGlyph("R1").opacity(0.8) }
        }
        .padding(.horizontal, 24)
    }
}

struct StatusCluster: View {
    let controllerName: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 14) {
                Image(systemName: controllerName == nil ? "gamecontroller" : "gamecontroller.fill")
                    .foregroundStyle(controllerName == nil ? Color.white.opacity(0.4) : Color.green)
                BatteryLabel(tick: context.date)
                Text(context.date, style: .time)
                    .monospacedDigit()
            }
        }
    }
}

struct BatteryLabel: View {
    let tick: Date   // forces a refresh every minute

    var body: some View {
        let level = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        if level >= 0 {
            HStack(spacing: 4) {
                Image(systemName: (state == .charging || state == .full) ? "battery.100.bolt" : symbol(for: level))
                Text("\(Int((level * 100).rounded()))%")
                    .monospacedDigit()
            }
        }
    }

    private func symbol(for level: Float) -> String {
        if level > 0.75 { return "battery.100" }
        if level > 0.5 { return "battery.75" }
        if level > 0.25 { return "battery.50" }
        if level > 0.1 { return "battery.25" }
        return "battery.0"
    }
}

// MARK: - Selected item info

struct HeroInfo: View {
    let item: LauncherItem?

    var body: some View {
        VStack(spacing: 6) {
            Text(item?.name ?? "Nothing here yet")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let item {
                HStack(spacing: 8) {
                    Label(item.category.singular, systemImage: item.category.symbol)
                    if let last = item.lastLaunched {
                        Text("·")
                        Text("Played \(last, format: .relative(presentation: .named))")
                    }
                }
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }
}

// MARK: - Background

struct BackdropView: View {
    let item: LauncherItem?
    let art: UIImage?

    var body: some View {
        let accent = Color(hex: item?.accentHex ?? "#3A3F55")
        ZStack {
            Color.black
            LinearGradient(
                colors: [accent.opacity(0.7), accent.opacity(0.18), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let art {
                Color.clear.overlay {
                    Image(uiImage: art)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 50)
                        .opacity(0.35)
                }
                .clipped()
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.4), value: item?.id)
    }
}

// MARK: - Button hints

struct HintBar: View {
    let controllerConnected: Bool

    var body: some View {
        Group {
            if controllerConnected {
                HStack(spacing: 22) {
                    Hint(glyph: "A", text: "Open")
                    Hint(glyph: "X", text: "Edit")
                    Hint(glyph: "Y", text: "Add")
                    Hint(glyph: "≡", text: "Settings")
                }
            } else {
                Text("Tap to select · tap again to open · press and hold to edit")
                    .multilineTextAlignment(.center)
            }
        }
        .font(.system(size: 14, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.white.opacity(0.75))
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }
}

struct Hint: View {
    let glyph: String
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            ButtonGlyph(glyph)
            Text(text)
        }
    }
}

struct ButtonGlyph: View {
    let label: String
    init(_ label: String) { self.label = label }

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(.black)
            .padding(.horizontal, label.count > 1 ? 7 : 0)
            .frame(minWidth: 22, minHeight: 22)
            .background(Capsule().fill(Color.white.opacity(0.9)))
    }
}

// MARK: - Misc

struct EmptyShelfView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray")
                .font(.system(size: 34, weight: .semibold))
            Text("Nothing on this shelf yet")
                .font(.system(size: 17, weight: .bold, design: .rounded))
            Text("Press Y or tap + to add a game or app")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .opacity(0.7)
        }
        .foregroundStyle(.white)
    }
}

struct ToastView: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.horizontal, 24)
    }
}
