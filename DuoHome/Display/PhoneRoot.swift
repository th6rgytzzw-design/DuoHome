import SwiftUI
import UIKit

// Phase 17b: the iPhone's window and a TV's window. Exactly one of them shows RootView at a
// time, since RootView is what answers the controller.

/// The iPhone's window: DuoHome itself, or the nearly-black screen while DuoHome is on a TV or
/// the glasses. App-wide jobs (lifecycle hooks and the jobs that run once at launch) live here,
/// so moving DuoHome to a display and back doesn't run them again.
struct PhoneRoot: View {
    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var media: MediaLibrary
    @ObservedObject private var external = ExternalDisplay.shared
    @ObservedObject private var themes = ThemeStore.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // No animation between the two: RootView has to be gone before the display's window
        // takes it (ExternalDisplay hands it over).
        ZStack {
            if external.phoneShowsDuoHome {
                RootView()
            } else {
                PhoneOnDisplayView()
            }
        }
        // iOS 27 connects a display's scene only for an app that registered for one.
        .background { SceneAccessoryHost().frame(width: 1, height: 1).accessibilityHidden(true) }
        .modifier(AppLifecycleHooks())
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { @MainActor in
                // At most once a day; quick to check.
                await BackupManager.shared.autoBackupIfDue(downloads: BackupDownload.current(media: media))
            }
        }
        .task {
            // Holding B while DuoHome opens starts it on the Default theme.
            themes.watchForSafeStart {
                nav.showToast("B was held, so DuoHome started on the Default theme. Your themes are still in Settings.")
            }
        }
        .task {
            // Cloud games added before the catalog had game-ids get them (no-op otherwise).
            await CloudGear.fillMissingIDs(in: store)
        }
        .task {
            // Downloads still running from before carry on; ones that were cut off start again.
            await Downloads.shared.reconnect()
        }
        .task {
            // Your Letterboxd diary feed: now, then every few hours while DuoHome is open.
            Letterboxd.shared.media = media
            await Letterboxd.shared.keepFeedFresh()
        }
        .task {
            // Movie mode runs scenes as soon as something plays, so HomeKit starts at launch when
            // it's set up (otherwise only when Smart Home opens).
            SmartHome.shared.startForMovieModeIfNeeded()
        }
        .task {
            // A backup restored at launch says so.
            if let notice = BackupManager.shared.takeRestoreNotice() {
                try? await Task.sleep(nanoseconds: 800_000_000)
                nav.showToast(notice)
            }
            // Automatic backup (Settings › Backup): when DuoHome opens, at most once a day.
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            await BackupManager.shared.autoBackupIfDue(downloads: BackupDownload.current(media: media))
        }
        .task {
            // Your Steam library (Cloud): Steam's hours once a day, and with Keep it in sync, games
            // bought since last time are added.
            try? await Task.sleep(nanoseconds: 9_000_000_000)
            let added = await SteamLibrary.shared.dailyCheck(store: store)
            if let first = added.first {
                nav.showToast(added.count == 1 ? "Added \(first) from your Steam library to Cloud."
                              : "Added \(added.count) games from your Steam library to Cloud.")
            }
        }
        .task {
            // Store: the Wishlist's prices, once a day; a drop shows as a toast.
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            let drops = await StoreModel.shared.checkWishlistIfDue()
            if let first = drops.first {
                nav.showToast(drops.count > 1 ? "\(first), and \(drops.count - 1) more on your Wishlist" : first)
            }
        }
        .task {
            if media.isConfigured && media.needsRefresh {
                await media.scan()
            } else if media.isConfigured {
                await media.runBackgroundPasses()
            }
        }
    }
}

/// The iPhone while DuoHome is on a TV or the glasses: black (OLED pixels off, so it saves
/// battery and heat), one line saying where DuoHome is, the controller, battery and time, and a
/// tap to bring DuoHome back to the phone. Screens that need touch (Settings, Manage, Discord)
/// open here.
struct PhoneOnDisplayView: View {
    @EnvironmentObject private var controller: ControllerInput
    @ObservedObject private var external = ExternalDisplay.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: external.info?.symbol ?? "tv")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Color(white: 0.55))
                    .accessibilityHidden(true)
                Text("DuoHome is on \(external.displayName)")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color(white: 0.66))
                TimelineView(.everyMinute) { context in
                    Text(statusLine(context.date))
                        .font(.system(size: 15, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(Color(white: 0.52))
                }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            VStack {
                Spacer()
                Text("Tap to show DuoHome here instead")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(Color(white: 0.48))
                    .padding(.bottom, 34)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { external.showOnPhone() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Shows DuoHome on the iPhone instead")
        // Discord as a sheet here: a full-screen cover would take the iPhone's main screen away,
        // and iOS gives the display back to mirroring while that's gone.
        .modifier(TouchSheets(enabled: true, discordAsSheet: true))
    }

    private func statusLine(_ date: Date) -> String {
        var parts: [String] = []
        if let name = controller.controllerName {
            let short = name
                .replacingOccurrences(of: "DualSense Wireless Controller", with: "DualSense")
                .replacingOccurrences(of: "Wireless Controller", with: "Controller")
            parts.append("\(short) connected")
        } else {
            parts.append("No controller")
        }
        let level = UIDevice.current.batteryLevel
        if level >= 0 { parts.append("iPhone \(Int((level * 100).rounded()))%") }
        parts.append(date.formatted(date: .omitted, time: .shortened))
        return parts.joined(separator: " · ")
    }
}

/// Settings, a tile's Manage screen and Discord: screens that need touch.
struct TouchSheets: ViewModifier {
    let enabled: Bool
    var discordAsSheet = false

    @EnvironmentObject private var store: LibraryStore
    @EnvironmentObject private var controller: ControllerInput
    @EnvironmentObject private var discord: DiscordWeb
    @EnvironmentObject private var nav: NavState
    @EnvironmentObject private var media: MediaLibrary
    @EnvironmentObject private var music: MusicController
    @EnvironmentObject private var browser: BrowserModel
    @EnvironmentObject private var liveTV: LiveTVStore

    func body(content: Content) -> some View {
        content
            .sheet(item: enabled ? $nav.editing : .constant(nil)) { item in
                EditorView(item: item, isNew: !store.contains(item.id), initialArt: store.art(for: item))
                    .environmentObject(store)
            }
            .sheet(isPresented: enabled ? $nav.showSettings : .constant(false)) {
                SettingsView()
                    .environmentObject(store)
                    .environmentObject(controller)
                    .environmentObject(media)
                    .environmentObject(music)
                    .environmentObject(browser)
                    .environmentObject(liveTV)
            }
            .fullScreenCover(isPresented: (enabled && !discordAsSheet) ? $nav.showDiscord : .constant(false)) {
                DiscordPanel()
                    .environmentObject(discord)
            }
            .sheet(isPresented: (enabled && discordAsSheet) ? $nav.showDiscord : .constant(false)) {
                DiscordPanel()
                    .environmentObject(discord)
            }
    }
}

// MARK: - The display's window

/// What a TV or the glasses show: DuoHome's screen (or, while it's on the iPhone, a card saying
/// so), laid out as a 16:9 console screen and scaled up to the display.
struct ExternalRoot: View {
    @ObservedObject private var external = ExternalDisplay.shared

    var body: some View {
        TVCanvas {
            if external.displayShowsDuoHome {
                RootView()
            } else if external.onPhoneInstead {
                DisplayIdleView(name: external.displayName)
            } else {
                // A moment while the iPhone lets go of DuoHome.
                ZStack {
                    HeroBackdrop(backdrop: Backdrop(id: "display-idle", image: nil, url: nil))
                    DuoMark(size: 54)
                }
            }
        }
        .environment(\.displayKind, .tv)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
    }
}

/// Lays its content out on a 16:9 screen 720 points tall (600 with Larger) and scales it to fill
/// the display, so a 1080p TV, a 4K TV and the glasses all get the same, readable layout. The
/// edge margin goes in as safe area, so backdrops and video still reach the edges.
struct TVCanvas<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @AppStorage(TVSize.storageKey) private var sizeRaw = TVSize.standard.rawValue
    @AppStorage(TVMargin.storageKey) private var marginRaw = TVMargin.small.rawValue
    @Environment(\.displayScale) private var screenScale

    var body: some View {
        GeometryReader { geo in
            let tvSize = TVSize(rawValue: sizeRaw) ?? .standard
            let margin = TVMargin(rawValue: marginRaw) ?? .small
            let factor = max(1, geo.size.height / tvSize.logicalHeight)
            let logical = CGSize(width: geo.size.width / factor, height: geo.size.height / factor)
            let edge = (logical.height * margin.fraction).rounded()

            content()
                .safeAreaPadding(.horizontal, edge * 1.4)
                .safeAreaPadding(.vertical, edge)
                .frame(width: logical.width, height: logical.height)
                .clipped()
                // Drawn at the display's real pixel density, then scaled up, so text stays sharp.
                .environment(\.displayScale, screenScale * factor)
                .scaleEffect(factor, anchor: .topLeading)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .background(Color.black)
        .ignoresSafeArea()
    }
}

/// The display while DuoHome is on the iPhone.
struct DisplayIdleView: View {
    let name: String

    var body: some View {
        ZStack {
            HeroBackdrop(backdrop: Backdrop(id: "display-idle", image: nil, url: nil))
            VStack(spacing: 16) {
                DuoMark(size: 54)
                Text("DuoHome is on the iPhone")
                    .font(.themed(size: 30, weight: .semibold))
                Text("To bring it back to \(name), open the Guide on the iPhone and choose Show on \(name).")
                    .font(.themed(size: 17, weight: .medium))
                    .opacity(0.72)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }
            .foregroundStyle(Theme.text)
        }
    }
}
