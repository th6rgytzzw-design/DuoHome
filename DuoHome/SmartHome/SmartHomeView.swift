import HomeKit
import SwiftUI
import UIKit

/// The Smart Home tab (Phase 11): your Apple Home's scenes, rooms and cameras as glass tiles.
///
/// Pills along the top (Scenes · each room · Cameras), moved between with L1/R1. Each holds a
/// column of tiles: ↑/↓ move, A toggles a light or switch (runs a scene, opens a camera), ←/→
/// dim a light (or change a fan's speed, a blind's position, a thermostat's temperature). The
/// panel beside the tiles shows the highlighted one bigger, with a camera's latest snapshot.
struct SmartHomeView: View {
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var smartHome = SmartHome.shared

    @State private var groupID: String?
    /// The highlighted tile in each pill.
    @State private var tileIndex: [String: Int] = [:]

    private var controllerConnected: Bool { controller.controllerName != nil }

    var body: some View {
        let groups = smartHome.groups()
        let current = currentGroup(in: groups)

        GeometryReader { geo in
            let size = geo.size
            let portrait = size.height > size.width

            Group {
                if let blocker = blocker {
                    blocker
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                } else if let current {
                    let index = clampedIndex(in: current)
                    let tile = current.tiles.indices.contains(index) ? current.tiles[index] : nil
                    VStack(alignment: .leading, spacing: 14) {
                        pills(groups, current: current)
                        if portrait {
                            VStack(alignment: .leading, spacing: 14) {
                                if let tile { SmartHero(tile: tile, compact: true, controllerConnected: controllerConnected) }
                                tileList(current, focused: index)
                            }
                            .padding(.horizontal, 28)
                        } else {
                            HStack(alignment: .top, spacing: 24) {
                                if let tile {
                                    SmartHero(tile: tile, compact: false, controllerConnected: controllerConnected)
                                        .frame(width: min(size.width * 0.38, 440))
                                }
                                tileList(current, focused: index)
                            }
                            .padding(.horizontal, 28)
                        }
                        if controllerConnected { hints(for: tile) }
                    }
                } else {
                    emptyHome
                        .padding(.horizontal, 28)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .onReceive(nav.sectionEvents) { handle($0) }
        .onAppear {
            smartHome.start()
            nav.backdrop = Backdrop(id: "smartHome", image: nil, url: nil)
        }
        .onChange(of: smartHome.lastError) { _, message in
            if let message { nav.showToast(message) }
        }
    }

    // MARK: Pills and tiles

    private func currentGroup(in groups: [SmartGroup]) -> SmartGroup? {
        groups.first { $0.id == groupID } ?? groups.first { $0.id != "scenes" } ?? groups.first
    }

    private func clampedIndex(in group: SmartGroup) -> Int {
        min(max(tileIndex[group.id] ?? 0, 0), max(group.tiles.count - 1, 0))
    }

    private func pills(_ groups: [SmartGroup], current: SmartGroup) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        if controllerConnected && groups.count > 1 { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                        ForEach(groups) { group in
                            let active = group.id == current.id
                            Button {
                                select(group.id)
                            } label: {
                                Text(group.title)
                                    .font(.themed(size: 15, weight: active ? .bold : .medium, design: .rounded))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .pill(active: active)
                            }
                            .buttonStyle(.plain)
                            .id(group.id)
                        }
                        if controllerConnected && groups.count > 1 { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                        if smartHome.homes.count > 1, let home = smartHome.home {
                            Button { switchHome() } label: {
                                Label(home.name, systemImage: "house")
                                    .font(.themed(size: 14, weight: .semibold, design: .rounded))
                            }
                            .buttonStyle(.glass)
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 2)
                }
            }
            .scrollClipDisabled()
            .onChange(of: current.id) { _, id in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func tileList(_ group: SmartGroup, focused: Int) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 10) {
                    ForEach(Array(group.tiles.enumerated()), id: \.element.id) { index, tile in
                        SmartTileCard(
                            tile: tile,
                            status: smartHome.status(tile),
                            isOn: smartHome.isOn(tile),
                            level: smartHome.level(tile),
                            focused: index == focused,
                            showsGlyph: controllerConnected && index == focused && smartHome.canAdjust(tile)
                        )
                        .id(tile.id)
                        .onTapGesture {
                            tileIndex[group.id] = index
                            activate(tile)
                        }
                    }
                }
                .padding(.vertical, 6)
                .padding(.bottom, 24)
            }
            .scrollClipDisabled()
            .onChange(of: focused) { _, index in
                guard group.tiles.indices.contains(index) else { return }
                withAnimation(.easeOut(duration: 0.18)) { proxy.scrollTo(group.tiles[index].id, anchor: .center) }
            }
        }
    }

    private func hints(for tile: SmartTile?) -> some View {
        HStack(spacing: 16) {
            Hint(glyph: "↑↓", text: "Move")
            if let tile {
                if smartHome.canAdjust(tile) { Hint(glyph: "← →", text: adjustLabel(tile)) }
                if smartHome.canToggle(tile) { Hint(glyph: "A", text: actionLabel(tile)) }
            }
            Hint(glyph: "L1 R1", text: "Rooms")
            Hint(glyph: "X", text: "Refresh")
            if smartHome.homes.count > 1 { Hint(glyph: "Y", text: "Home") }
        }
        .font(.themed(size: 13, weight: .semibold, design: .rounded))
        .foregroundStyle(Theme.text.opacity(0.75))
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 30)
        .padding(.bottom, 4)
    }

    private func adjustLabel(_ tile: SmartTile) -> String {
        switch tile.kind {
        case .light: return "Dim"
        case .fan: return "Speed"
        case .cover: return "Position"
        case .thermostat: return "Temperature"
        default: return "Adjust"
        }
    }

    private func actionLabel(_ tile: SmartTile) -> String {
        switch tile.kind {
        case .scene: return "Run"
        case .camera: return "Watch live"
        case .cover: return (smartHome.isOn(tile) ?? false) ? "Close" : "Open"
        default: return (smartHome.isOn(tile) ?? false) ? "Turn off" : "Turn on"
        }
    }

    // MARK: States before there's anything to show

    /// Why there's nothing to show yet: no HomeKit in this build, no permission, or loading.
    private var blocker: AnyView? {
        if !smartHome.started {
            return AnyView(SmartHomeUnavailableCard(onTryAnyway: { smartHome.start(force: true) }))
        }
        if smartHome.authorization.contains(.determined) && !smartHome.isAuthorized {
            return AnyView(card(
                symbol: "lock.fill",
                title: "Allow DuoHome to use Apple Home",
                text: "Turn on HomeKit for DuoHome in the Settings app (Privacy & Security › HomeKit), then come back.",
                button: ("Open Settings", { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } })
            ))
        }
        if !smartHome.loaded {
            return AnyView(
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Connecting to Apple Home…")
                        .font(.themed(size: 17, weight: .semibold, design: .rounded))
                }
                .padding(24)
                .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
                .padding(.top, 20)
            )
        }
        return nil
    }

    private var emptyHome: some View {
        card(
            symbol: "homekit",
            title: smartHome.homes.isEmpty ? "No homes yet" : "Nothing in this home yet",
            text: smartHome.homes.isEmpty
                ? "HomeKit gave DuoHome no homes. If the Home app has your home, this copy of DuoHome may be missing the HomeKit entitlement: see Settings › Smart Home › HomeKit check."
                : "Add accessories and scenes in the Home app and they'll show up here.",
            button: ("HomeKit check", { nav.showSettings = true })
        )
    }

    private func card(symbol: String, title: String, text: String, button: (String, () -> Void)?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: symbol)
                .font(.themed(size: 40, weight: .semibold))
            Text(title)
                .font(.themed(size: 26, weight: .heavy, design: .rounded))
            Text(text)
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 560, alignment: .leading)
            if let button {
                Button(action: button.1) {
                    Text(button.0)
                        .font(.themed(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.onProminent)
                }
                .prominentGlassButton()
            }
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: 620, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.top, 20)
    }

    // MARK: Controller

    private func handle(_ button: PadButton) {
        let groups = smartHome.groups()
        guard blocker == nil, let group = currentGroup(in: groups) else {
            if button == .a, !smartHome.started { smartHome.start(force: true) }
            return
        }
        let index = clampedIndex(in: group)
        let tile = group.tiles.indices.contains(index) ? group.tiles[index] : nil
        switch button {
        case .up, .down:
            let next = index + (button == .up ? -1 : 1)
            if group.tiles.indices.contains(next) {
                tileIndex[group.id] = next
                Haptics.tick()
            } else {
                Haptics.bump()
            }
        case .left, .right:
            guard let tile, smartHome.adjust(tile, by: button == .left ? -1 : 1) else {
                Haptics.bump()
                return
            }
            Haptics.tick()
        case .a:
            if let tile { activate(tile) }
        case .l1, .r1:
            guard groups.count > 1, let i = groups.firstIndex(where: { $0.id == group.id }) else {
                Haptics.bump()
                return
            }
            let next = (i + (button == .l1 ? -1 : 1) + groups.count) % groups.count
            select(groups[next].id)
        case .x:
            Haptics.select()
            smartHome.refresh()
            nav.showToast("Refreshing…")
        case .y:
            if smartHome.homes.count > 1 { switchHome() } else { Haptics.bump() }
        default:
            break
        }
    }

    private func select(_ id: String) {
        guard id != groupID else { return }
        withAnimation(.easeInOut(duration: 0.2)) { groupID = id }
        Haptics.tick()
    }

    private func activate(_ tile: SmartTile) {
        switch tile.kind {
        case .camera:
            Haptics.select()
            withAnimation(.easeInOut(duration: 0.2)) { nav.cameraViewer = tile.id }
        case .scene:
            Haptics.launch()
            smartHome.toggle(tile)
            nav.showToast("Running \(tile.name)")
        default:
            if let message = smartHome.toggle(tile) {
                Haptics.bump()
                nav.showToast(message)
            } else if smartHome.canToggle(tile) {
                Haptics.select()
            }
        }
    }

    private func switchHome() {
        let homes = smartHome.homes
        guard homes.count > 1, let current = smartHome.home,
              let i = homes.firstIndex(where: { $0.uniqueIdentifier == current.uniqueIdentifier }) else { return }
        let next = homes[(i + 1) % homes.count]
        smartHome.selectedHomeID = next.uniqueIdentifier.uuidString
        groupID = nil
        tileIndex = [:]
        Haptics.tab()
        nav.showToast(next.name)
    }
}

// MARK: - Tiles

/// One accessory, scene or camera: a wide glass tile with its icon, name, state and level.
struct SmartTileCard: View {
    let tile: SmartTile
    let status: String
    let isOn: Bool?
    let level: Double?
    let focused: Bool
    let showsGlyph: Bool

    var body: some View {
        let on = isOn ?? false
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(Theme.text.opacity(on ? 0.9 : 0.12))
                Image(systemName: on ? tile.kind.symbol.on : tile.kind.symbol.off)
                    .font(.themed(size: 19, weight: .semibold))
                    .foregroundStyle(on ? Theme.inverseText : Theme.text)
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(tile.name)
                    .font(.themed(size: 17, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(status)
                    .font(.themed(size: 13, weight: .medium, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text.opacity(tile.isReachable ? 0.7 : 0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let level, isOn != false {
                HStack(spacing: 8) {
                    if showsGlyph { ButtonGlyph("←").foregroundStyle(Theme.text.opacity(0.6)) }
                    ProgressBar(fraction: level)
                        .frame(width: 70, height: 5)
                    if showsGlyph { ButtonGlyph("→").foregroundStyle(Theme.text.opacity(0.6)) }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: Theme.radius(20), style: .continuous)
                .fill(Theme.text.opacity(focused ? 0.14 : 0.0))
        )
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(20)))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radius(20), style: .continuous)
                .strokeBorder(Theme.focus, lineWidth: focused ? 2 : 0)
        )
        .opacity(tile.isReachable ? 1 : 0.6)
        .contentShape(RoundedRectangle(cornerRadius: Theme.radius(20), style: .continuous))
        .animation(.easeInOut(duration: 0.15), value: focused)
    }
}

/// The highlighted tile, bigger: its state, a level slider for touch, a scene's accessories, or
/// a camera's latest snapshot.
struct SmartHero: View {
    let tile: SmartTile
    let compact: Bool
    let controllerConnected: Bool
    @ObservedObject private var smartHome = SmartHome.shared

    var body: some View {
        let on = smartHome.isOn(tile) ?? false
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            if tile.kind == .camera, let profile = tile.camera {
                CameraSnapshotView(profile: profile, accessoryID: tile.id)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxHeight: compact ? 170 : 260)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radius(18), style: .continuous))
            } else if !compact {
                ZStack {
                    Circle().fill(Theme.text.opacity(on ? 0.9 : 0.12))
                    Image(systemName: on ? tile.kind.symbol.on : tile.kind.symbol.off)
                        .font(.themed(size: 44, weight: .semibold))
                        .foregroundStyle(on ? Theme.inverseText : Theme.text)
                }
                .frame(width: 96, height: 96)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tile.name)
                    .font(.themed(size: compact ? 24 : 32, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                Text([tile.roomName, smartHome.status(tile)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.themed(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.75))
            }
            if smartHome.canAdjust(tile), let level = smartHome.level(tile) {
                // Touch: drag to set. Controller: ← →.
                Slider(value: Binding(
                    get: { level },
                    set: { newValue in setLevel(newValue, current: level) }
                ), in: 0...1)
                .tint(Theme.text)
                .frame(maxWidth: 360)
            }
            if tile.kind == .scene, let set = tile.actionSet {
                let names = Self.accessoryNames(in: set)
                if !names.isEmpty {
                    Text(names.prefix(6).joined(separator: ", ") + (names.count > 6 ? " and \(names.count - 6) more" : ""))
                        .font(.themed(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                        .lineLimit(compact ? 2 : 4)
                }
            }
            if !tile.isReachable {
                Label("Not responding. Check it in the Home app.", systemImage: "exclamationmark.triangle")
                    .font(.themed(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.75))
            }
        }
        .foregroundStyle(Theme.text)
        .padding(compact ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(26)))
    }

    /// The slider moves in 10% steps; each step is one ← or →.
    private func setLevel(_ value: Double, current: Double) {
        let steps = Int(((value - current) * 10).rounded())
        guard steps != 0 else { return }
        for _ in 0..<abs(steps) { smartHome.adjust(tile, by: steps > 0 ? 1 : -1) }
    }

    /// The accessories a scene changes.
    static func accessoryNames(in set: HMActionSet) -> [String] {
        let selector = NSSelectorFromString("characteristic")
        let names = set.actions.compactMap { action -> String? in
            guard action.responds(to: selector),
                  let characteristic = action.value(forKey: "characteristic") as? HMCharacteristic else { return nil }
            return characteristic.service?.accessory?.name
        }
        return Array(Set(names)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

/// Shown when this copy of DuoHome can't use HomeKit: what the check found, and a way to try
/// anyway.
struct SmartHomeUnavailableCard: View {
    let onTryAnyway: () -> Void

    var body: some View {
        let signature = HomeKitCheck.signatureHasHomeKit()
        let profile = HomeKitCheck.profile()
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "homekit")
                .font(.themed(size: 40, weight: .semibold))
            Text("HomeKit isn't available in this copy")
                .font(.themed(size: 26, weight: .heavy, design: .rounded))
            Text("Apple Home needs the HomeKit entitlement, and the tool you sideload with has to keep it when it signs DuoHome. This copy doesn't have it:")
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
            VStack(alignment: .leading, spacing: 6) {
                checkLine("Signed with HomeKit", signature)
                checkLine("Provisioning profile allows HomeKit", profile.map(\.allowsHomeKit))
            }
            .font(.themed(size: 15, weight: .semibold, design: .rounded))
            Text("Installing DuoHome.ipa with Impactor (from a computer) asks Apple for HomeKit, even on a free Apple ID. Everything else in DuoHome works as normal. Settings › Smart Home › HomeKit check has the details.")
                .font(.themed(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.7))
            Button(action: onTryAnyway) {
                Text("Try anyway")
                    .font(.themed(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.onProminent)
            }
            .prominentGlassButton()
        }
        .foregroundStyle(Theme.text)
        .padding(24)
        .frame(maxWidth: 620, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.top, 20)
    }

    private func checkLine(_ label: String, _ value: Bool?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: value == true ? "checkmark.circle.fill" : value == false ? "xmark.circle.fill" : "questionmark.circle")
            Text(label + ": " + (value == true ? "yes" : value == false ? "no" : "can't tell"))
        }
    }
}
