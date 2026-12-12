import SwiftUI

/// The quad box's controls, over up to four live channels (the video itself is drawn by
/// `LivePlayerLayer`).
///
/// Controller: the d-pad moves between boxes, and the highlighted box (with the ring) is the one
/// you hear. A makes it full screen (A again comes back), X opens the channel list for it, L1/R1
/// change its channel, Y swaps it into the first (big) box, R3 changes the layout, and B leaves
/// the quad box for normal full screen on the highlighted channel.
struct LiveQuadView: View {
    /// The whole display, safe areas included.
    let size: CGSize
    let insets: EdgeInsets

    @EnvironmentObject private var live: LivePlayer
    @EnvironmentObject private var store: LiveTVStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var infoVisible = true
    @State private var hideTask: Task<Void, Never>?
    /// The box the channel list is picking for.
    @State private var picker: Int?
    /// The list opened by itself for a new quad box: after a pick it moves on to the next
    /// empty box.
    @State private var filling = false
    @State private var pickerGroup: LiveGroup = .all
    @State private var pickerChannels: [LiveChannel] = []
    @State private var pickerFocus = 0
    @State private var banner: String?
    @State private var now = Date()

    private let clock = Timer.publish(every: 15, on: .main, in: .common).autoconnect()

    private var controllerConnected: Bool { controller.controllerName != nil }

    /// The boxes, in this view's coordinates (the same places the video is drawn).
    private var rects: [CGRect] {
        QuadGeometry.rects(layout: live.quadLayout, count: live.quadBoxes.count,
                           in: CGRect(origin: .zero, size: size))
    }

    private var focusedBox: QuadBox? {
        live.quadBoxes.indices.contains(live.quadFocus) ? live.quadBoxes[live.quadFocus] : nil
    }

    var body: some View {
        let rects = self.rects
        ZStack(alignment: .topLeading) {
            // Taps between the boxes show or hide the controls.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { toggleInfo() }

            if live.quadZoomed {
                zoomOverlay
            } else {
                ForEach(Array(live.quadBoxes.enumerated()), id: \.element.id) { index, box in
                    if index < rects.count {
                        boxOverlay(index: index, box: box, small: rects[index].width < 330)
                            .frame(width: rects[index].width, height: rects[index].height)
                            .position(x: rects[index].midX, y: rects[index].midY)
                    }
                }
            }

            if picker == nil, let warning = warningText {
                warningPill(warning)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, insets.top + 10)
                    .transition(.opacity)
            }

            if infoVisible && picker == nil && !live.quadZoomed {
                controlsBar
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, max(insets.bottom, 6) + 6)
                    .padding(.horizontal, max(insets.leading, insets.trailing) + 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if infoVisible && picker == nil {
                touchButtons
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, insets.top + 12)
                    .padding(.trailing, insets.trailing + 12)
                    .transition(.opacity)
            }

            if let picker {
                pickerPanel(for: picker)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }

            if let banner {
                Text(banner)
                    .font(.themed(size: 15, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(Theme.glass, in: .capsule)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .padding(.top, insets.top + 54)
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .foregroundStyle(Theme.text)
        .animation(.easeInOut(duration: 0.22), value: infoVisible)
        .animation(.easeInOut(duration: 0.22), value: picker)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: live.quadLayout)
        .animation(.spring(response: 0.36, dampingFraction: 0.88), value: live.quadBoxes.map(\.id))
        .onReceive(nav.liveEvents) { handle($0) }
        .onReceive(clock) { now = $0 }
        .onAppear {
            now = Date()
            poke()
            requestGuide()
            // A new quad box with only the channel you were watching: pick the next one.
            if live.quadBoxes.count > 1, live.quadBoxes.dropFirst().allSatisfy({ $0.channel == nil }) {
                openPicker(for: 1, filling: true)
            }
        }
        .onChange(of: live.quadBoxes.map { $0.channel?.id ?? 0 }) { _, _ in requestGuide() }
        .onDisappear { hideTask?.cancel() }
    }

    // MARK: Boxes

    private func boxOverlay(index: Int, box: QuadBox, small: Bool) -> some View {
        let focused = index == live.quadFocus
        let picking = picker == index
        let shown = box.upcoming ?? box.channel
        return ZStack {
            if shown == nil {
                RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                    .fill(Color.white.opacity(0.07))
                VStack(spacing: 6) {
                    Image(systemName: "plus.rectangle.on.rectangle")
                        .font(.themed(size: small ? 18 : 24, weight: .semibold))
                    Text(emptyText(focused: focused, picking: picking))
                        .font(.themed(size: small ? 11 : 13, weight: .semibold, design: .rounded))
                        .multilineTextAlignment(.center)
                }
                .foregroundStyle(Theme.text.opacity(0.7))
                .padding(6)
            } else if box.failed && box.upcoming == nil {
                Color.black.opacity(0.6)
                VStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.themed(size: small ? 16 : 22, weight: .semibold))
                    Text("Couldn't play")
                        .font(.themed(size: small ? 12 : 14, weight: .bold, design: .rounded))
                    if !small || focused {
                        Text(controllerConnected ? "A try again · X another channel" : "Tap to try again")
                            .font(.themed(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.75))
                    }
                }
                .multilineTextAlignment(.center)
                .padding(6)
            } else if let upcoming = box.upcoming {
                changingCard(upcoming, small: small)
            } else if box.buffering {
                ProgressView()
                    .tint(Color.white)
            }

            if let label = box.note ?? box.health.label, !box.failed {
                healthBadge(label, small: small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(small ? 5 : 8)
            }

            if let shown, infoVisible, box.upcoming == nil {
                caption(for: shown, focused: focused, small: small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(small ? 5 : 8)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                .strokeBorder(Theme.focus, style: StrokeStyle(lineWidth: focused || picking ? 3 : 0,
                                                              dash: picking && !focused ? [8, 6] : []))
        }
        .contentShape(Rectangle())
        .onTapGesture { tapBox(index) }
    }

    private func emptyText(focused: Bool, picking: Bool) -> String {
        if picking { return "Pick a channel" }
        if !controllerConnected { return "Tap to pick a channel" }
        return focused ? "X to pick a channel" : "Empty"
    }

    /// The channel's name and what's on, with a speaker on the box you hear.
    private func caption(for channel: LiveChannel, focused: Bool, small: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: focused ? "speaker.wave.2.fill" : "speaker.slash.fill")
                .font(.themed(size: small ? 10 : 12, weight: .bold))
                .opacity(focused ? 1 : 0.6)
            if !small {
                ChannelLogo(channel: channel, height: 24)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(channel.name)
                    .font(.themed(size: small ? 11 : 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                if !small || focused, let program = store.nowAndNext(for: channel, at: now).now {
                    Text(program.title)
                        .font(.themed(size: small ? 10 : 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.8))
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(10)))
    }

    /// L1/R1: the channel the box is about to change to, in the middle of the box.
    private func changingCard(_ channel: LiveChannel, small: Bool) -> some View {
        VStack(spacing: small ? 4 : 6) {
            ChannelLogo(channel: channel, height: small ? 26 : 38)
            Text(channel.name)
                .font(.themed(size: small ? 13 : 17, weight: .heavy, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !small, let program = store.nowAndNext(for: channel, at: now).now {
                Text(program.title)
                    .font(.themed(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, small ? 10 : 16)
        .padding(.vertical, small ? 8 : 12)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(14)))
        .padding(6)
        .onAppear { store.requestEPG(for: channel) }
    }

    private func healthBadge(_ text: String, small: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
        }
        .font(.themed(size: small ? 10 : 12, weight: .bold, design: .rounded))
        .foregroundStyle(Color.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.black.opacity(0.7)))
    }

    // MARK: Full screen box (A)

    private var zoomOverlay: some View {
        let box = focusedBox
        let channel = box.flatMap { $0.upcoming ?? $0.channel }
        return ZStack {
            if let box {
                if box.failed && box.upcoming == nil {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.themed(size: 30))
                        Text("\(box.channel?.name ?? "This channel") couldn't be played.")
                            .font(.themed(size: 17, weight: .bold, design: .rounded))
                        Text(controllerConnected ? "A try again · X another channel · B back to the quad box" : "Tap to try again")
                            .font(.themed(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.75))
                    }
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
                    .onTapGesture { live.quadRetry(at: live.quadFocus) }
                } else if box.buffering || box.upcoming != nil {
                    ProgressView()
                        .controlSize(.large)
                        .tint(Color.white)
                }
                if let label = box.note ?? box.health.label, !box.failed {
                    healthBadge(label, small: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.top, insets.top + 14)
                        .padding(.leading, insets.leading + 16)
                }
            }
            if infoVisible, let channel {
                zoomBanner(channel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.leading, insets.leading + 24)
                    .padding(.trailing, insets.trailing + 24)
                    .padding(.bottom, max(insets.bottom, 6) + 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func zoomBanner(_ channel: LiveChannel) -> some View {
        let info = store.nowAndNext(for: channel, at: now)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ChannelLogo(channel: channel, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        if let number = channel.number {
                            Text("\(number)")
                                .font(.themed(size: 16, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(Theme.text.opacity(0.6))
                        }
                        Text(channel.name)
                            .font(.themed(size: 20, weight: .heavy, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    Text("Quad box · box \(live.quadFocus + 1) of \(live.quadBoxes.count)")
                        .font(.themed(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.65))
                }
                Spacer(minLength: 8)
                Text(now, style: .time)
                    .font(.themed(size: 16, weight: .bold, design: .rounded).monospacedDigit())
            }
            LiveNowNext(now: info.now, next: info.next, date: now, showsDetail: size.width > 600, detailLines: 2)
            if controllerConnected {
                HStack(spacing: 14) {
                    Hint(glyph: "A", text: "Quad box")
                    Hint(glyph: "↑↓", text: "Channel")
                    Hint(glyph: "X", text: "Channels")
                    Hint(glyph: "B", text: "Back")
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.75))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .padding(16)
        .frame(maxWidth: min(size.width - 48, 680), alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(24)))
        .onTapGesture { live.quadToggleZoom() }
    }

    // MARK: Status and controls

    private var layoutTitle: String {
        live.quadLayout.title(count: live.quadBoxes.count)
    }

    private var controlsBar: some View {
        let playing = live.quadBoxes.filter { $0.channel != nil }.count
        return VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label(layoutTitle, systemImage: live.quadLayout.symbol)
                Text("·")
                Text("\(playing) of \(live.quadBoxes.count) playing")
                if live.quadMbps >= 0.5 {
                    Text("·")
                    Text("\(Int(live.quadMbps.rounded())) Mbps")
                }
                if let heat = heatText {
                    Text("·")
                    Text(heat)
                }
            }
            .font(.themed(size: 12, weight: .bold, design: .rounded).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if controllerConnected {
                HStack(spacing: 12) {
                    Hint(glyph: "A", text: "Full screen")
                    Hint(glyph: "X", text: "Channel")
                    Hint(glyph: "L1 R1", text: "Change")
                    Hint(glyph: "Y", text: "Big box")
                    Hint(glyph: "R3", text: "Layout")
                    Hint(glyph: "B", text: "Exit")
                }
                .font(.themed(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(18)))
    }

    /// Layout and close, for touch.
    private var touchButtons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                if live.quadZoomed {
                    Button { live.quadToggleZoom() } label: {
                        Image(systemName: "square.grid.2x2")
                            .font(.themed(size: 16, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                } else {
                    Button { cycleLayout() } label: {
                        Image(systemName: live.quadLayout.symbol)
                            .font(.themed(size: 16, weight: .bold))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                }
                Button { leaveQuad() } label: {
                    Image(systemName: "xmark")
                        .font(.themed(size: 16, weight: .bold))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            }
        }
    }

    private func warningPill(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
        .font(.themed(size: 13, weight: .bold, design: .rounded))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect(Theme.glass, in: .capsule)
        .padding(.horizontal, 60)
    }

    /// Dropped frames, stalls and a hot phone: the experimental part, said out loud.
    private var warningText: String? {
        var parts: [String] = []
        let dropping = live.quadBoxes.indices.filter { live.quadBoxes[$0].health == .droppingFrames }
        let stalled = live.quadBoxes.indices.filter { live.quadBoxes[$0].health == .stalled }
        if !dropping.isEmpty { parts.append("\(boxNames(dropping)) dropping frames") }
        if !stalled.isEmpty { parts.append("\(boxNames(stalled)) stalling") }
        switch live.thermal {
        case .serious: parts.append("The phone is hot")
        case .critical: parts.append("The phone is too hot: try fewer boxes")
        default: break
        }
        guard !parts.isEmpty else { return nil }
        if !dropping.isEmpty && live.quadBoxes.count > 2 {
            parts.append("fewer boxes may help (R3)")
        }
        return parts.joined(separator: " · ")
    }

    private func boxNames(_ positions: [Int]) -> String {
        let numbers = positions.map { "\($0 + 1)" }
        if numbers.count == 1 { return "Box \(numbers[0])" }
        return "Boxes \(numbers.dropLast().joined(separator: ", ")) and \(numbers.last ?? "")"
    }

    private var heatText: String? {
        switch live.thermal {
        case .fair: return "Phone warm"
        case .serious: return "Phone hot"
        case .critical: return "Phone too hot"
        default: return nil
        }
    }

    // MARK: Channel list for a box (X)

    private func pickerPanel(for position: Int) -> some View {
        let landscape = size.width > size.height
        let usable = size.width - insets.leading - insets.trailing
        let width = landscape ? min(max(usable * 0.42, 340), 480) : usable - 32
        return LiveChannelListPanel(
            label: filling ? "Box \(position + 1) of \(live.quadBoxes.count)" : "Box \(position + 1)",
            group: pickerGroup,
            channels: pickerChannels,
            focus: pickerFocus,
            date: now,
            playing: Set(live.quadBoxes.compactMap { $0.channel?.id }),
            controllerConnected: controllerConnected,
            hints: [("A", "Put in box"), ("Y", "Favorite"), ("L1 R1", "Page"), ("B", filling ? "Done" : "Close")],
            width: width,
            onTap: { tapPicker($0) }
        )
        .padding(.top, insets.top + 16)
        .padding(.bottom, max(insets.bottom, 6) + 10)
        .padding(.leading, insets.leading + 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func openPicker(for position: Int, filling: Bool) {
        guard live.quadBoxes.indices.contains(position) else { return }
        var group = live.group
        var channels = store.channels(in: group)
        if channels.isEmpty {
            group = .all
            channels = store.channels(in: .all)
        }
        pickerGroup = group
        pickerChannels = channels
        pickerFocus = startFocus(for: position, in: channels)
        self.filling = filling
        hideTask?.cancel()
        Haptics.select()
        withAnimation { picker = position }
    }

    /// On the box's channel, or just after the channel in the box before (a new box usually
    /// wants the channel next to the one you were watching).
    private func startFocus(for position: Int, in channels: [LiveChannel]) -> Int {
        guard !channels.isEmpty else { return 0 }
        if let current = live.quadBoxes[position].channel,
           let index = channels.firstIndex(where: { $0.id == current.id }) {
            return index
        }
        let before = live.quadBoxes[..<position].last(where: { $0.channel != nil })?.channel
        if let before, let index = channels.firstIndex(where: { $0.id == before.id }) {
            return min(index + 1, channels.count - 1)
        }
        return 0
    }

    private func closePicker(sound: Bool = true) {
        if sound { Haptics.back() }
        filling = false
        withAnimation { picker = nil }
        poke()
    }

    /// Groups ←/→ move through: empty Favorites and Recently Watched are skipped.
    private var pickerGroups: [LiveGroup] {
        store.groups.filter { group in
            switch group {
            case .favorites, .recents: return !store.channels(in: group).isEmpty
            default: return true
            }
        }
    }

    private func switchPickerGroup(by delta: Int) {
        let groups = pickerGroups
        guard !groups.isEmpty else { return }
        let index = groups.firstIndex(of: pickerGroup) ?? 0
        let next = groups[((index + delta) % groups.count + groups.count) % groups.count]
        pickerGroup = next
        pickerChannels = store.channels(in: next)
        if let position = picker {
            pickerFocus = startFocus(for: position, in: pickerChannels)
        } else {
            pickerFocus = 0
        }
        Haptics.tick()
    }

    private func movePicker(by delta: Int) {
        guard !pickerChannels.isEmpty else { Haptics.bump(); return }
        let next = min(max(pickerFocus + delta, 0), pickerChannels.count - 1)
        if next != pickerFocus {
            pickerFocus = next
            Haptics.tick()
            store.requestEPG(for: pickerChannels[next])
        } else {
            Haptics.bump()
        }
    }

    private func choosePicked() {
        guard let position = picker, pickerChannels.indices.contains(pickerFocus) else { return }
        let channel = pickerChannels[pickerFocus]
        Haptics.select()
        live.setList(pickerChannels, group: pickerGroup)
        live.quadSetChannel(channel, at: position)
        store.requestEPG(for: channel)
        if filling, let next = live.quadBoxes.indices.first(where: { $0 > position && live.quadBoxes[$0].channel == nil }) {
            // On to the next empty box.
            pickerFocus = min(pickerFocus + 1, max(pickerChannels.count - 1, 0))
            withAnimation { picker = next }
        } else {
            closePicker(sound: false)
        }
    }

    private func tapPicker(_ index: Int) {
        if index == pickerFocus {
            choosePicked()
        } else {
            pickerFocus = index
            Haptics.tick()
        }
    }

    // MARK: Behaviour

    private func requestGuide() {
        for box in live.quadBoxes {
            if let channel = box.channel { store.requestEPG(for: channel) }
        }
    }

    private func toggleInfo() {
        if infoVisible {
            withAnimation { infoVisible = false }
        } else {
            poke()
        }
    }

    /// Shows the captions and controls, and hides them again after a few seconds without input.
    private func poke() {
        if !infoVisible { withAnimation { infoVisible = true } }
        hideTask?.cancel()
        hideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled, picker == nil else { return }
            withAnimation(.easeInOut(duration: 0.3)) { infoVisible = false }
        }
    }

    private func flash(_ text: String) {
        withAnimation { banner = text }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if banner == text { withAnimation { banner = nil } }
        }
    }

    private func tapBox(_ index: Int) {
        if index != live.quadFocus {
            Haptics.tick()
            live.quadSetFocus(index)
            poke()
        } else {
            activate(index)
        }
    }

    /// A on a box: pick a channel for an empty one, try a failed one again, otherwise full screen.
    private func activate(_ position: Int) {
        guard live.quadBoxes.indices.contains(position) else { return }
        let box = live.quadBoxes[position]
        if box.channel == nil && box.upcoming == nil {
            openPicker(for: position, filling: false)
        } else if box.failed && box.upcoming == nil {
            Haptics.select()
            live.quadRetry(at: position)
        } else {
            Haptics.select()
            live.quadToggleZoom()
            poke()
        }
    }

    private func cycleLayout() {
        let next = live.quadCycleLayout()
        Haptics.select()
        flash(next.title(count: live.quadBoxes.count))
        poke()
    }

    private func leaveQuad() {
        Haptics.back()
        hideTask?.cancel()
        live.exitQuad()
    }

    /// L1/R1: the box's previous or next channel, or a note when there's none to change to.
    private func step(_ delta: Int) {
        if live.quadStep(delta) {
            Haptics.tick()
        } else {
            Haptics.bump()
            flash(live.quadBoxes.indices.contains(live.quadFocus) && live.quadBoxes[live.quadFocus].channel == nil
                  ? "Press X to pick a channel for this box"
                  : "No other channel to change to")
        }
    }

    /// Moves the highlight to the nearest box in that direction.
    private func moveFocus(_ direction: PadButton) {
        let rects = self.rects
        let focus = live.quadFocus
        guard rects.indices.contains(focus) else { return }
        let from = CGPoint(x: rects[focus].midX, y: rects[focus].midY)
        var best: (index: Int, score: CGFloat)?
        for (index, rect) in rects.enumerated() where index != focus && index < live.quadBoxes.count {
            let dx = rect.midX - from.x
            let dy = rect.midY - from.y
            let offset: (along: CGFloat, across: CGFloat)
            switch direction {
            case .right: offset = (dx, dy)
            case .left: offset = (-dx, dy)
            case .down: offset = (dy, dx)
            case .up: offset = (-dy, dx)
            default: return
            }
            guard offset.along > 1 else { continue }
            let score = offset.along + abs(offset.across) * 2
            if best == nil || score < best!.score { best = (index, score) }
        }
        if let best {
            Haptics.tick()
            live.quadSetFocus(best.index)
        } else {
            Haptics.bump()
        }
    }

    private func handle(_ button: PadButton) {
        if picker != nil {
            switch button {
            case .up: movePicker(by: -1)
            case .down: movePicker(by: 1)
            case .l1: movePicker(by: -8)
            case .r1: movePicker(by: 8)
            case .left: switchPickerGroup(by: -1)
            case .right: switchPickerGroup(by: 1)
            case .a: choosePicked()
            case .y:
                if pickerChannels.indices.contains(pickerFocus) {
                    let channel = pickerChannels[pickerFocus]
                    store.toggleFavorite(channel)
                    Haptics.select()
                    flash(store.isFavorite(channel) ? "Added \(channel.name) to Favorites" : "Removed \(channel.name) from Favorites")
                }
            case .b, .x, .menu: closePicker()
            default: break
            }
            return
        }

        if button == .menu {
            toggleInfo()
            return
        }
        poke()

        if live.quadZoomed {
            switch button {
            case .a:
                if let box = focusedBox, box.failed, box.upcoming == nil {
                    Haptics.select()
                    live.quadRetry(at: live.quadFocus)
                } else {
                    Haptics.back()
                    live.quadToggleZoom()
                }
            case .b:
                Haptics.back()
                live.quadToggleZoom()
            case .up, .l1:
                step(-1)
            case .down, .r1:
                step(1)
            case .x:
                openPicker(for: live.quadFocus, filling: false)
            default:
                break
            }
            return
        }

        switch button {
        case .up, .down, .left, .right:
            moveFocus(button)
        case .a:
            activate(live.quadFocus)
        case .x:
            openPicker(for: live.quadFocus, filling: false)
        case .l1:
            step(-1)
        case .r1:
            step(1)
        case .y:
            if live.quadFocus == 0 {
                Haptics.bump()
                flash(live.quadLayout == .oneAndThree ? "This is already the big box" : "This is already the first box")
            } else {
                Haptics.select()
                live.quadSwapToFirst()
            }
        case .r3:
            cycleLayout()
        case .b:
            leaveQuad()
        default:
            break
        }
    }
}
