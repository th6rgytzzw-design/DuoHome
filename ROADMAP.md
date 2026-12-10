# DuoHome roadmap

Ordered by how easy and certain each item is. Each phase fits in one session.

## Phase 1: Quick wins (straightforward)

- **Fix the Movies & TV scrolling.** As reported: when scrolling down through the categories they don't stay in one spot, and the categories themselves jump around. Likely cause: lazy rows of different heights get re-measured while the focused card scales up, and `scrollTo` fights that. Fix: fixed row heights, the focused card's scale effect drawn as an overlay instead of affecting layout, and iOS 17 `scrollPosition(id:)` with `scrollTargetLayout` so each row snaps into one spot under the hero.
- **Launch by Bundle ID by default (tested: works).** This drops the Shortcuts flash for apps whose bundle ID we know, and Shortcut stays as the fallback.
- **Fit / Fill / Stretch in the video player.** VLC supports this directly: Fit is the default, Fill crops to the screen, and Stretch sets the aspect ratio to the screen's. It gets a button in the player controls plus a controller shortcut.
- **Pick a song inside a playlist or album.** Tapping a playlist or album opens a floating glass window with its track list. You can play from any song or shuffle.

## Phase 2: Design pass (do both together, since both touch every color)

- **Minimalist, less colorful look.** Monochrome graphite and white, neutral glass with no tints, plain tiles instead of colored gradients, and toned-down background art.
- **Light / Dark / Match System.** A theme setting with all colors moved into one theme file. Liquid Glass adapts on its own.

## Phase 3: Needs a quick test first

- **Apple Music search.** Apple's official MusicKit search probably won't work in a sideloaded app. The plan is to search Apple's public iTunes catalog for songs, albums and artists, then play results through the Music app by their catalog IDs. Your own library can be searched directly.
- **One-tap adding of apps to Home.** Since Bundle ID launching works:
  1. In-app App Store search (iTunes Search API) returns each app's name, icon **and bundle ID**, so App Store apps become one-tap tiles with no shortcut needed.
  2. To try: a picker of installed apps (private `LSApplicationWorkspace` list plus app icons by bundle ID). If iOS 27 allows it, this covers sideloaded apps too, whose bundle IDs the sideloading tool often changes.
  3. Ruled out: one universal "DuoHome Open" shortcut. Tested, and Open App rejects text input ("no app was specified").
  4. Maybe later, a Share-sheet extension (this costs an extra app ID when sideloading).

## Test results (Dec 10, 2026)

- Bundle ID launch (`com.apple.mobilesafari`): **works** on the user's iPhone Duo.
- Universal "DuoHome Open" shortcut with Shortcut Input: **fails**. "Open app failed because no app was specified."
- Movies & TV playback and the TMDB library: working.
