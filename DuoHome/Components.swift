import SwiftUI
import UIKit

// Console-dashboard look: full-bleed art behind everything, Liquid Glass for every control.

// MARK: - Backdrop

struct HeroBackdrop: View {
    let item: LauncherItem?
    let art: UIImage?

    var body: some View {
        let accent = Color(hex: item?.accentHex ?? "#2A3150")
        ZStack {
            Color.black
            if let art {
                Color.clear
                    .overlay {
                        Image(uiImage: art)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()
                    .id(item?.id)
                    .transition(.opacity)
            } else {
                LinearGradient(
                    colors: [accent, accent.opacity(0.35), .black],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
                .id(item?.id)
                .transition(.opacity)
                Color.clear.overlay(alignment: .topTrailing) {
                    Image(systemName: item?.category.symbol ?? "sparkles")
                        .font(.system(size: 320, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.07))
                        .rotationEffect(.degrees(-12))
                        .offset(x: 60, y: 40)
                }
                .clipped()
            }
            // Scrims keep text readable on any artwork.
            LinearGradient(colors: [.black.opacity(0.9), .black.opacity(0.35), .clear],
                           startPoint: .bottom, endPoint: .center)
            LinearGradient(colors: [.black.opacity(0.55), .clear],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.black.opacity(0.5), .clear],
                           startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.22))
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.45), value: item?.id)
    }
}

// MARK: - Header

struct HeaderBar: View {
    let profileName: String
    let controllerName: String?
    let onAdd: () -> Void
    let onGuide: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(name: profileName, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(profileName)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                Text(controllerName ?? "No controller")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            Spacer(minLength: 8)
            StatusCluster(controllerName: controllerName)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .glassEffect(.regular, in: .capsule)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    Button(action: onGuide) {
                        Image(systemName: "line.3.horizontal")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
    }
}

struct AvatarView: View {
    let name: String
    var size: CGFloat = 40

    private var initials: String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }.map { String($0) }
        let joined = letters.joined()
        return joined.isEmpty ? "P" : joined.uppercased()
    }

    var body: some View {
        Text(initials)
            .font(.system(size: size * 0.38, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .glassEffect(Glass.regular.tint(Color(hex: "#5B8CFF").opacity(0.55)), in: .circle)
    }
}

struct StatusCluster: View {
    let controllerName: String?

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 12) {
                Image(systemName: controllerName == nil ? "gamecontroller" : "gamecontroller.fill")
                    .foregroundStyle(controllerName == nil ? Color.white.opacity(0.45) : Color.green)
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

// MARK: - Shelves

struct ShelfPills: View {
    let shelves: [Shelf]
    let selected: Int
    let accent: Color
    let showShoulderHints: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if showShoulderHints { ButtonGlyph("L1").opacity(0.85) }
                    ForEach(shelves.indices, id: \.self) { i in
                        let active = i == selected
                        Button { onSelect(i) } label: {
                            Text(shelves[i].title)
                                .font(.system(size: 15, weight: active ? .bold : .medium, design: .rounded))
                                .foregroundStyle(active ? Color.white : Color.white.opacity(0.7))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 9)
                        }
                        .buttonStyle(.plain)
                        .glassEffect(
                            active ? Glass.regular.tint(accent.opacity(0.6)).interactive() : Glass.regular.interactive(),
                            in: .capsule
                        )
                    }
                    if showShoulderHints { ButtonGlyph("R1").opacity(0.85) }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 4)
            }
        }
        .scrollClipDisabled()
    }
}

// MARK: - Selected item details

struct HeroDetails: View {
    let item: LauncherItem?
    let accent: Color
    let compact: Bool
    let onPlay: () -> Void
    let onManage: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 12) {
            if let item {
                HStack(spacing: 10) {
                    Label(item.category.singular, systemImage: item.category.symbol)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .glassEffect(.regular, in: .capsule)
                    if let last = item.lastLaunched {
                        Text("Played \(last, format: .relative(presentation: .named))")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.78))
                    }
                }
                Text(item.name)
                    .font(.system(size: compact ? 30 : 44, weight: .heavy, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
                GlassEffectContainer(spacing: 12) {
                    HStack(spacing: 12) {
                        Button(action: onPlay) {
                            HStack(spacing: 8) {
                                ButtonGlyph("A")
                                Text(item.category == .game || item.category == .emulator ? "Play" : "Open")
                            }
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(accent)
                        .controlSize(.large)

                        Button(action: onManage) {
                            HStack(spacing: 8) {
                                ButtonGlyph("X")
                                Text("Manage")
                            }
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 6)
                        }
                        .buttonStyle(.glass)
                        .controlSize(.large)
                    }
                }
            } else {
                Text("Nothing here yet")
                    .font(.system(size: compact ? 28 : 40, weight: .heavy, design: .rounded))
                Text("Press Y or tap + to add a game or app")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.75))
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeInOut(duration: 0.2), value: item?.id)
    }
}

// MARK: - Tile

struct TileView: View {
    let item: LauncherItem
    let art: UIImage?
    let size: CGFloat
    var selected: Bool = false
    var launching: Bool = false

    private var accent: Color { Color(hex: item.accentHex) }
    private var corner: CGFloat { size * 0.1 }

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
                .strokeBorder(Color.white, lineWidth: selected ? 3 : 0)
        }
        .shadow(color: selected ? accent.opacity(0.9) : .black.opacity(0.5),
                radius: selected ? 22 : 8, y: selected ? 0 : 4)
        .scaleEffect(launching ? 1.16 : (selected ? 1.08 : 1.0))
        .opacity(selected || launching ? 1 : 0.85)
        .brightness(launching ? 0.15 : 0)
        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: selected)
        .animation(.easeOut(duration: 0.2), value: launching)
    }
}

// MARK: - Button hints

struct HintBar: View {
    let controllerConnected: Bool

    var body: some View {
        HStack(spacing: 18) {
            if controllerConnected {
                Hint(glyph: "A", text: "Open")
                Hint(glyph: "X", text: "Manage")
                Hint(glyph: "Y", text: "Add")
                Hint(glyph: "≡", text: "Guide")
            } else {
                Text("Tap to select · tap again to open · hold to manage")
            }
        }
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.white.opacity(0.85))
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .glassEffect(.regular, in: .capsule)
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
            .background(Capsule().fill(Color.white.opacity(0.92)))
    }
}

// MARK: - Misc

struct EmptyShelfView: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 26, weight: .semibold))
            Text("Nothing on this shelf yet")
                .font(.system(size: 16, weight: .bold, design: .rounded))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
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
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 24)
    }
}
