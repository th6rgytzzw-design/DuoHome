# DuoHome roadmap

Ordered by how easy and certain each item is. Each phase fits in one session.

## Phase 1: Quick wins (straightforward)

- **Fix the Movies & TV scrolling.** Rows jump around when moving between sections. Switch the rows to iOS 17's scroll-position tracking with fixed row heights, so the focused row snaps cleanly into place under the hero.
- **Fit / Fill / Stretch in the video player.** VLC supports this directly: Fit is the default, Fill crops to the screen, and Stretch sets the aspect ratio to the screen's. It gets a button in the player controls plus a controller shortcut.
- **Pick a song inside a playlist or album.** Tapping a playlist or album opens a floating glass window with its track list. You can play from any song or shuffle.

## Phase 2: Design pass (do both together, since both touch every color)

- **Minimalist, less colorful look.** Monochrome graphite and white, neutral glass with no tints, plain tiles instead of colored gradients, and toned-down background art.
- **Light / Dark / Match System.** A theme setting with all colors moved into one theme file. Liquid Glass adapts on its own.

## Phase 3: Needs a quick test first

- **Apple Music search.** Apple's official MusicKit search probably won't work in a sideloaded app. The plan is to search Apple's public iTunes catalog for songs, albums and artists, then play results through the Music app by their catalog IDs. Your own library can be searched directly.
- **One-tap adding of apps to Home.** iOS doesn't let apps see what's installed, so the plan is:
  1. In-app App Store search fills in the name and real icon automatically.
  2. One universal "DuoHome Open" shortcut that takes the app name, so there's no more one-shortcut-per-app.
  3. If the experimental Bundle ID launch works on iOS 27, try a picker of installed apps.
  4. Maybe later, a Share-sheet extension (this costs an extra app ID when sideloading).

## Tests to run before Phase 3

- **Bundle ID launch:** edit any tile, set Open with to Bundle ID (experimental), enter `com.apple.mobilesafari`, and tap Test it. Note whether Safari opens.
- **Universal shortcut:** in Shortcuts, make a shortcut named "DuoHome Open" with one Open App action. Long-press the app field and choose Shortcut Input. Then set a tile to Shortcut, with "DuoHome Open" as the name and the app's name as the text input. Note whether the right app opens.
