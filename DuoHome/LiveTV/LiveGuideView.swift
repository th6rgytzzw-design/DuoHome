import Combine
import SwiftUI

/// Watch › TV Guide: channels down the side, half-hour columns across, from the provider's XMLTV
/// guide (with its short guide for channels the XMLTV guide misses). The highlighted channel
/// plays in the preview in the corner, next to what the highlighted show is about.
///
/// Controller: ←/→ move through time, ↑/↓ change channel, A watches full screen, Y adds the
/// channel to Favorites, L1/R1 change category, X downloads the guide again, B jumps back to
/// now. ↑ from the top row reaches the Watch pills.
struct LiveGuideView: View {
    let events: PassthroughSubject<PadButton, Never>
    let hasFocus: Bool
    let onExitTop: () -> Void

    @EnvironmentObject private var store: LiveTVStore
    @EnvironmentObject private var live: LivePlayer
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var controller: ControllerInput

    @State private var group: LiveGroup = .all
    @State private var rowFocus = 0
    /// The moment the highlight sits on; the show on then is highlighted in each row.
    @State private var timeFocus = Date()
    /// The left edge of the grid, on a half hour.
    @State private var windowStart = LiveGuideView.halfHour(before: Date())
    @State private var spanMinutes: Double = 120
    @State private var now = Date()
    @State private var didSetUp = false

    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()
    private static let side: CGFloat = 28
    private static let owner = "tv-guide"
    private static let rowHeight: CGFloat = 52
    /// How far ahead the guide goes.
    private static let horizon: TimeInterval = 34 * 3600

    private var controllerConnected: Bool { controller.controllerName != nil }

    static func halfHour(before date: Date) -> Date {
        let seconds = date.timeIntervalSince1970
        return Date(timeIntervalSince1970: (seconds / 1800).rounded(.down) * 1800)
    }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            Group {
                if !store.isConfigured || store.channels.isEmpty || !store.channelsMatchLogin {
                    notReadyCard
                } else {
                    guide(size: size)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .foregroundStyle(Theme.text)
        .onReceive(events) { handle($0) }
        .onReceive(clock) { tick($0) }
        .onAppear { setUp() }
        .onDisappear { live.stopPreview(owner: Self.owner) }
        // Back from full screen: land on the channel that was being watched.
        .onChange(of: live.mode) { oldMode, newMode in
            guard oldMode == .fullScreen, newMode == .preview, let channel = live.channel else { return }
            if group != live.group { group = live.group }
            if let index = store.channels(in: group).firstIndex(where: { $0.id == channel.id }) { rowFocus = index }
        }
    }

    // MARK: Not ready

    private var notReadyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "calendar.day.timeline.left")
                .font(.themed(size: 36, weight: .semibold))
            Text("TV Guide")
                .font(.themed(size: 28, weight: .heavy, design: .rounded))
            Text(store.isConfigured
                 ? (store.state.isLoading ? (store.state.message ?? "Loading…") : "Load your channels first. The guide shows what's on across them.")
                 : "Add your IPTV provider in Settings › Live TV, and the guide shows what's on across your channels.")
                .font(.themed(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.text.opacity(0.8))
                .frame(maxWidth: 560, alignment: .leading)
            if case .failed(let message) = store.state {
                Text(message)
                    .font(.themed(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.text.opacity(0.7))
            }
            Button { activateNotReady() } label: {
                HStack(spacing: 8) {
                    if controllerConnected { ButtonGlyph("A") }
                    Text(store.isConfigured ? "Load channels" : "Open Settings")
                }
                .font(.themed(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.onProminent)
            }
            .prominentGlassButton()
            .disabled(store.state.isLoading)
        }
        .padding(24)
        .frame(maxWidth: 640, alignment: .leading)
        .glassEffect(Theme.glass, in: .rect(cornerRadius: Theme.radius(28)))
        .padding(.horizontal, Self.side)
        .padding(.vertical, 12)
    }

    private func activateNotReady() {
        if store.isConfigured {
            Task { await store.refresh() }
        } else {
            nav.showSettings = true
        }
    }

    // MARK: Guide

    private func guide(size: CGSize) -> some View {
        let channels = store.channels(in: group)
        let focusedChannel = channels.indices.contains(rowFocus) ? channels[rowFocus] : nil
        let focusedProgram = focusedChannel.flatMap { program(on: $0, at: timeFocus) }
        let portrait = size.height > size.width
        let contentWidth = size.width - Self.side * 2
        let topHeight = min(portrait ? size.height * 0.24 : size.height * 0.36, 300)
        let previewWidth = min(topHeight * 16 / 9, contentWidth * (portrait ? 0.48 : 0.42))
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 18) {
                previewBox(focusedChannel, width: previewWidth)
                details(channel: focusedChannel, program: focusedProgram, compact: portrait)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(height: previewWidth * 9 / 16, alignment: .top)
            .padding(.horizontal, Self.side)

            grid(channels, width: contentWidth)
                .padding(.horizontal, Self.side)

            hints
        }
        .padding(.top, 4)
    }

    /// The preview: the live player draws the video over this box.
    private func previewBox(_ channel: LiveChannel?, width: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .fill(Color.black.opacity(0.55))
            if let channel {
                ChannelLogo(channel: channel, height: 36)
            }
        }
        .frame(width: width, height: width * 9 / 16)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius(14), style: .continuous)
                .strokeBorder(Theme.text.opacity(0.12), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if let channel { watch(channel) }
        }
        .livePreviewSlot(live, owner: Self.owner)
    }

    private func details(channel: LiveChannel?, program: LiveProgram?, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let channel {
                HStack(spacing: 8) {
                    if let number = channel.number {
                        Text("\(number)")
                            .font(.themed(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.text.opacity(0.6))
                    }
                    Text(channel.name)
                        .font(.themed(size: 14, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    if store.isFavorite(channel) {
                        Image(systemName: "star.fill").font(.themed(size: 11, weight: .bold))
                    }
                }
                .foregroundStyle(Theme.text.opacity(0.85))
                if let program {
                    Text(program.title)
                        .font(.themed(size: compact ? 18 : 24, weight: .heavy, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(timing(of: program))
                        .font(.themed(size: 13, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Theme.text.opacity(0.75))
                    if program.isOn(at: now) {
                        LiveProgressBar(fraction: program.progress(at: now))
                            .frame(maxWidth: 320)
                            .frame(height: 4)
                    }
                    if let detail = program.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.themed(size: 13, weight: .regular, design: .rounded))
                            .foregroundStyle(Theme.text.opacity(0.8))
                            .lineLimit(compact ? 2 : 4)
                    }
                } else {
                    Text(store.guideState.isLoading ? "Loading the guide…" : "No guide information here")
                        .font(.themed(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.7))
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func timing(of program: LiveProgram) -> String {
        var text = program.timeRange
        if program.isOn(at: now) {
            text += " · " + program.remaining(at: now)
        } else if program.start > now {
            if !Calendar.current.isDateInToday(program.start) {
                text = (Calendar.current.isDateInTomorrow(program.start) ? "Tomorrow " : "") + text
            }
            let minutes = Int(program.start.timeIntervalSince(now) / 60)
            text += minutes >= 60 ? " · in \(minutes / 60)h \(minutes % 60)m" : " · in \(max(minutes, 1))m"
        }
        return text
    }

    private func grid(_ channels: [LiveChannel], width: CGFloat) -> some View {
        let channelWidth: CGFloat = width > 760 ? 210 : (width > 520 ? 168 : 128)
        let timelineWidth = max(width - channelWidth, 160)
        let span: Double = timelineWidth > 640 ? 150 : (timelineWidth > 430 ? 120 : 90)
        let perMinute = timelineWidth / CGFloat(span)
        let windowEnd = windowStart.addingTimeInterval(span * 60)
        let nowX = CGFloat(now.timeIntervalSince(windowStart) / 60) * perMinute

        return VStack(alignment: .leading, spacing: 6) {
            // Category and the half hours.
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    if controllerConnected { ButtonGlyph("L1").foregroundStyle(Theme.text.opacity(0.6)) }
                    Text(group.title)
                        .font(.themed(size: 14, weight: .heavy, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if controllerConnected { ButtonGlyph("R1").foregroundStyle(Theme.text.opacity(0.6)) }
                }
                .frame(width: channelWidth, alignment: .leading)
                ZStack(alignment: .topLeading) {
                    ForEach(0..<Int(span / 30), id: \.self) { step in
                        let mark = windowStart.addingTimeInterval(Double(step) * 1800)
                        Text(LiveProgram.clock.string(from: mark))
                            .font(.themed(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.text.opacity(0.7))
                            .offset(x: CGFloat(step * 30) * perMinute + 4)
                    }
                }
                .frame(width: timelineWidth, height: 18, alignment: .topLeading)
                .clipped()
            }

            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(channels.enumerated()), id: \.element.id) { index, channel in
                            let shows = store.programs(for: channel).filter { $0.end > windowStart && $0.start < windowEnd }
                            let isFocusedRow = index == rowFocus && (hasFocus || !controllerConnected)
                            GuideRowView(
                                channel: channel,
                                shows: shows,
                                windowStart: windowStart,
                                windowEnd: windowEnd,
                                perMinute: perMinute,
                                channelWidth: channelWidth,
                                timelineWidth: timelineWidth,
                                rowHeight: Self.rowHeight,
                                rowFocused: isFocusedRow,
                                focusedShow: isFocusedRow ? shows.firstIndex(where: { $0.isOn(at: timeFocus) }) : nil,
                                favorite: store.isFavorite(channel),
                                playing: live.isActive && live.channel?.id == channel.id,
                                loading: store.guideState.isLoading,
                                now: now,
                                onTap: { tapRow(index, channels: channels) }
                            )
                            .id(channel.id)
                            .onAppear { store.requestEPG(for: channel) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .overlay(alignment: .topLeading) {
                    // Now.
                    if nowX >= 0 && nowX <= timelineWidth {
                        Rectangle()
                            .fill(Theme.text.opacity(0.75))
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)
                            .offset(x: channelWidth + nowX)
                            .allowsHitTesting(false)
                    }
                }
                .onAppear {
                    if channels.indices.contains(rowFocus) { proxy.scrollTo(channels[rowFocus].id, anchor: .center) }
                }
                .onChange(of: rowFocus) { _, index in
                    guard channels.indices.contains(index) else { return }
                    withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(channels[index].id, anchor: .center) }
                }
                .onChange(of: group) { _, _ in
                    if channels.indices.contains(rowFocus) { proxy.scrollTo(channels[rowFocus].id, anchor: .center) }
                }
            }
            .overlay {
                if channels.isEmpty {
                    Text(group == .favorites ? "No favorites yet. Press Y on a channel to add it." : "No channels here.")
                        .font(.themed(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.text.opacity(0.75))
                }
            }
        }
        .frame(maxHeight: .infinity)
        .onChange(of: span, initial: true) { _, value in spanMinutes = value }
    }

    @ViewBuilder
    private var hints: some View {
        if controllerConnected {
            HStack(spacing: 16) {
                Hint(glyph: "A", text: "Watch")
                Hint(glyph: "←→", text: "Time")
                Hint(glyph: "Y", text: "Favorite")
                Hint(glyph: "L1 R1", text: "Category")
                Hint(glyph: "B", text: "Now")
            }
            .font(.themed(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text.opacity(0.8))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassEffect(Theme.glass, in: .capsule)
            .padding(.horizontal, Self.side)
            .padding(.bottom, 4)
        }
    }

    // MARK: Data

    private func program(on channel: LiveChannel, at time: Date) -> LiveProgram? {
        store.programs(for: channel).first { $0.isOn(at: time) }
    }

    /// Shows that haven't ended, earliest first.
    private func upcoming(on channel: LiveChannel) -> [LiveProgram] {
        let current = Date()
        return store.programs(for: channel).filter { $0.end > current }
    }

    private func currentChannels() -> [LiveChannel] { store.channels(in: group) }

    private func focusedChannel() -> LiveChannel? {
        let channels = currentChannels()
        return channels.indices.contains(rowFocus) ? channels[rowFocus] : nil
    }

    // MARK: Behaviour

    private func setUp() {
        now = Date()
        nav.backdrop = Backdrop(id: "live-guide", image: nil, url: nil)
        if !didSetUp {
            didSetUp = true
            // Start on Favorites when there are some, on the channel playing if there is one.
            if live.isActive, let channel = live.channel, store.channels(in: live.group).contains(where: { $0.id == channel.id }) {
                group = live.group
            } else if !store.channels(in: .favorites).isEmpty {
                group = .favorites
            }
            if let channel = live.channel, let index = store.channels(in: group).firstIndex(where: { $0.id == channel.id }) {
                rowFocus = index
            }
        }
        jumpToNow()
        if store.needsRefresh {
            Task { await store.refresh() }
        } else {
            Task { await store.loadGuide() }
        }
        startPreview()
    }

    private func tick(_ date: Date) {
        now = date
        if timeFocus < date { timeFocus = date }
        let earliest = Self.halfHour(before: date)
        if windowStart < earliest { windowStart = earliest }
    }

    private func jumpToNow() {
        let current = Date()
        timeFocus = current
        windowStart = Self.halfHour(before: current)
    }

    private func startPreview() {
        let channels = currentChannels()
        guard channels.indices.contains(rowFocus) else { return }
        live.setList(channels, group: group)
        store.requestEPG(for: channels[rowFocus])
        live.preview(channels[rowFocus], owner: Self.owner)
    }

    private func watch(_ channel: LiveChannel) {
        Haptics.launch()
        live.setList(currentChannels(), group: group)
        live.watch(channel)
    }

    private func tapRow(_ index: Int, channels: [LiveChannel]) {
        if index == rowFocus {
            if channels.indices.contains(index) { watch(channels[index]) }
        } else {
            rowFocus = index
            Haptics.tick()
            startPreview()
        }
    }

    /// Keeps the highlighted moment on screen.
    private func ensureVisible() {
        let earliest = Self.halfHour(before: Date())
        let span = spanMinutes * 60
        if timeFocus < windowStart {
            windowStart = max(earliest, Self.halfHour(before: timeFocus))
        } else if timeFocus >= windowStart.addingTimeInterval(span - 20 * 60) {
            windowStart = max(earliest, Self.halfHour(before: timeFocus).addingTimeInterval(-1800))
        }
    }

    /// ←/→: the previous or next show in the highlighted row (or half an hour where there's no
    /// guide). Never before now: there's no catch-up yet.
    private func moveTime(forward: Bool) {
        guard let channel = focusedChannel() else { return }
        let current = Date()
        let shows = upcoming(on: channel)
        let index = shows.firstIndex { $0.isOn(at: timeFocus) }
        var target: Date?
        if forward {
            if let index {
                target = index + 1 < shows.count ? shows[index + 1].start : timeFocus.addingTimeInterval(1800)
            } else if let next = shows.first(where: { $0.start > timeFocus }) {
                target = next.start
            } else {
                target = timeFocus.addingTimeInterval(1800)
            }
            if let value = target, value.timeIntervalSince(current) > Self.horizon { target = nil }
        } else {
            if let index {
                target = index > 0 ? max(shows[index - 1].start, current) : nil
            } else if let previous = shows.last(where: { $0.start < timeFocus }) {
                target = max(previous.start, current)
            } else if timeFocus.timeIntervalSince(current) > 60 {
                target = max(timeFocus.addingTimeInterval(-1800), current)
            }
        }
        guard let destination = target, abs(destination.timeIntervalSince(timeFocus)) > 1 else {
            Haptics.bump()
            return
        }
        timeFocus = destination
        Haptics.tick()
        withAnimation(.easeInOut(duration: 0.2)) { ensureVisible() }
    }

    private func switchGroup(by delta: Int) {
        let groups = store.groups.filter { candidate in
            switch candidate {
            case .favorites, .recents: return !store.channels(in: candidate).isEmpty || candidate == group
            default: return true
            }
        }
        guard groups.count > 1 else {
            Haptics.bump()
            return
        }
        let index = groups.firstIndex(of: group) ?? 0
        let next = groups[((index + delta) % groups.count + groups.count) % groups.count]
        let list = store.channels(in: next)
        rowFocus = live.channel.flatMap { current in list.firstIndex { $0.id == current.id } } ?? 0
        group = next
        Haptics.tick()
        startPreview()
    }

    private func handle(_ button: PadButton) {
        if !store.isConfigured || store.channels.isEmpty || !store.channelsMatchLogin {
            switch button {
            case .a: activateNotReady()
            case .up: onExitTop()
            default: break
            }
            return
        }
        let channels = currentChannels()
        switch button {
        case .up:
            if rowFocus > 0 {
                rowFocus -= 1
                Haptics.tick()
                startPreview()
            } else {
                onExitTop()
            }
        case .down:
            if rowFocus + 1 < channels.count {
                rowFocus += 1
                Haptics.tick()
                startPreview()
            } else {
                Haptics.bump()
            }
        case .left:
            moveTime(forward: false)
        case .right:
            moveTime(forward: true)
        case .l1:
            switchGroup(by: -1)
        case .r1:
            switchGroup(by: 1)
        case .a:
            if channels.indices.contains(rowFocus) { watch(channels[rowFocus]) }
        case .y:
            guard channels.indices.contains(rowFocus) else { return }
            let channel = channels[rowFocus]
            store.toggleFavorite(channel)
            Haptics.select()
            nav.showToast(store.isFavorite(channel) ? "Added \(channel.name) to Favorites" : "Removed \(channel.name) from Favorites")
            if group == .favorites {
                let remaining = store.channels(in: group)
                rowFocus = min(rowFocus, max(remaining.count - 1, 0))
                live.setList(remaining, group: group)
            }
        case .x:
            Task { await store.loadGuide(force: true) }
            nav.showToast("Downloading the TV guide again…")
        case .b:
            if timeFocus.timeIntervalSince(Date()) > 60 {
                Haptics.back()
                withAnimation(.easeInOut(duration: 0.2)) { jumpToNow() }
            } else {
                Haptics.bump()
            }
        default:
            break
        }
    }
}

/// One channel's row in the guide: the channel on the left, its shows across the time window.
private struct GuideRowView: View {
    let channel: LiveChannel
    /// Shows overlapping the window, earliest first.
    let shows: [LiveProgram]
    let windowStart: Date
    let windowEnd: Date
    let perMinute: CGFloat
    let channelWidth: CGFloat
    let timelineWidth: CGFloat
    let rowHeight: CGFloat
    let rowFocused: Bool
    /// Index in `shows` of the highlighted show, if this row has the highlight.
    let focusedShow: Int?
    let favorite: Bool
    let playing: Bool
    let loading: Bool
    let now: Date
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                ChannelLogo(channel: channel, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(channel.name)
                        .font(.themed(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    HStack(spacing: 4) {
                        if let number = channel.number {
                            Text("\(number)")
                                .font(.themed(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(Theme.text.opacity(0.6))
                        }
                        if favorite {
                            Image(systemName: "star.fill").font(.themed(size: 9, weight: .bold))
                        }
                        if playing {
                            Image(systemName: "speaker.wave.2.fill").font(.themed(size: 9, weight: .bold))
                        }
                    }
                    .foregroundStyle(Theme.text.opacity(0.7))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(width: channelWidth - 4, height: rowHeight, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                    .fill(Theme.text.opacity(rowFocused ? 0.16 : 0.05))
            }
            .padding(.trailing, 4)

            ZStack(alignment: .topLeading) {
                if shows.isEmpty {
                    cell(title: loading ? "Loading guide…" : "No guide information", time: nil,
                         width: timelineWidth - 4, focused: rowFocused, onNow: true)
                } else {
                    ForEach(Array(shows.enumerated()), id: \.offset) { index, show in
                        let from = max(show.start, windowStart)
                        let to = min(show.end, windowEnd)
                        let x = CGFloat(from.timeIntervalSince(windowStart) / 60) * perMinute
                        let width = CGFloat(to.timeIntervalSince(from) / 60) * perMinute - 3
                        cell(title: show.title, time: show.start >= windowStart ? LiveProgram.clock.string(from: show.start) : nil,
                             width: max(width, 2), focused: focusedShow == index, onNow: show.isOn(at: now))
                            .offset(x: x)
                    }
                }
            }
            .frame(width: timelineWidth, height: rowHeight, alignment: .topLeading)
            .clipped()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private func cell(title: String, time: String?, width: CGFloat, focused: Bool, onNow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if width > 26 {
                Text(title)
                    .font(.themed(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                if let time, width > 70 {
                    Text(time)
                        .font(.themed(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                        .opacity(0.7)
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(focused ? Theme.inverseText : Theme.text)
        .padding(.horizontal, 8)
        .frame(width: width, height: rowHeight, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous)
                .fill(focused ? Theme.text : Theme.text.opacity(onNow ? 0.13 : 0.06))
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius(10), style: .continuous))
    }
}
