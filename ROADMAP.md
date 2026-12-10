# DuoHome roadmap

Ordered by how easy and certain each item is. Each phase fits in one session.

## Phase 1: Quick wins ✅ Built Dec 10, 2026 (needs testing on the Duo)

- **Fix the Movies & TV scrolling.** As reported: when scrolling down through the categories they don't stay in one spot, and the categories themselves jump around. Likely cause: lazy rows of different heights get re-measured while the focused card scales up, and `scrollTo` fights that. Fix: fixed row heights, the focused card's scale effect drawn as an overlay instead of affecting layout, and iOS 17 `scrollPosition(id:)` with `scrollTargetLayout` so each row snaps into one spot under the hero.
- **Launch by Bundle ID by default (tested: works).** This drops the Shortcuts flash for apps whose bundle ID we know, and Shortcut stays as the fallback.
- **Fit / Fill / Stretch in the video player.** VLC supports this directly: Fit is the default, Fill crops to the screen, and Stretch sets the aspect ratio to the screen's. It gets a button in the player controls plus a controller shortcut.
- **Pick a song inside a playlist or album.** Tapping a playlist or album opens a floating glass window with its track list. You can play from any song or shuffle.

- **Search Movies & TV.** Search by title, actor, director, genre or year, with results updating live as you type in a poster grid. Open it from a Search button at the top of Movies & TV (press up from the first row) or by clicking the right stick.
- **Controller keyboard.** An on-screen glass keyboard you can drive with a controller:
  - The d-pad or stick moves between keys.
  - A types, B deletes (and closes the keyboard when the text is empty), X adds a space, and Y searches.
  - L1/R1 move the cursor, and Menu toggles caps and symbols.
  - Touch and the normal iOS keyboard still work.
  - It's built once and reused later for Apple Music search and App Store search in Phase 4.

_(Search and the keyboard bring Phase 1 to about 1.5–2 units. If usage is tight, split them into their own session.)_

**What to check on the Duo:**

- Movies & TV: hold ↓ through all the rows and back up. Each row should land in the same spot under the hero with nothing jumping. Touch scrolling should snap row by row too.
- A tile set to Bundle ID opens with no Shortcuts flash, and a wrong bundle ID falls back to its shortcut.
- In the player, ↑ cycles Fit → Fill → Stretch (also the button next to Subtitles). Try it on a 2.39:1 movie.
- Music: open a playlist and an album, play from the middle, and try Shuffle.
- Search: right-stick click from Movies & TV, type an actor's name, a genre and a year, then press Y and open a result.

## Phase 2: Look and feel ✅ Built Dec 10, 2026 (needs testing on the Duo)

- **Minimalist, less colorful look.** Monochrome graphite and white, neutral glass with no tints, plain tiles instead of colored gradients, and toned-down background art.
- **Light / Dark / Match System.** A theme setting with all colors moved into one theme file. Liquid Glass adapts on its own.
- **Wallpapers.** Pick one from Photos or use a built-in abstract set, with blur and dim sliders. It shows behind Home whenever a tile has no art, and you can set it per tab or once for everything.

**What to check on the Duo:**

- Settings › Appearance and wallpaper: switch Light, Dark and Match System. With Match System, change the iPhone's appearance in Control Center and come back.
- In Light, check the Home hero text, Movies & TV title logos (they turn into dark silhouettes) and the Guide.
- Pick a built-in wallpaper, then a photo, and drag Blur and Dim. Turn on "One per tab" and give Music a different one. Select a Home tile with no cover art: the wallpaper should show and stay put as you move between art-less tiles.

## Phase 3: Sound ✅ Built Dec 10, 2026 (needs testing on the Duo)

- **UI sounds.** Original short clicks and whooshes for moving, selecting, going back, launching and switching tabs, with an on/off and volume setting. They mix with other audio and follow the silent switch.
- **Background music while Apple Music is idle.** Loops your own track from Files, or a built-in original ambient loop. Copyrighted console menu music can't be bundled, but you can import your own. It fades out when Apple Music starts, a video plays or a game launches, and fades back in on return.

**What to check on the Duo:**

- Settings › Sound › Play the sounds. Move around Home holding the d-pad: the ticks shouldn't stack up or crackle.
- Background music starts on its own (built-in loop). Start Apple Music: it fades out within a couple of seconds. Pause Apple Music: it fades back in.
- Play a video: it fades out, and comes back after you close the player.
- Launch a game: it fades out at once and comes back when you return to DuoHome.
- Import an MP3 or M4A from Files as your own track.
- Flip the silent switch on: both UI sounds and the music go quiet.

## Phase 4: Smarter library (needs a quick test first)

- **Apple Music search.** Apple's official MusicKit search probably won't work in a sideloaded app. The plan is to search Apple's public iTunes catalog for songs, albums and artists, then play results through the Music app by their catalog IDs. Your own library can be searched directly.
- **One-tap adding of apps to Home.** Since Bundle ID launching works:
  1. In-app App Store search (iTunes Search API) returns each app's name, icon **and bundle ID**, so App Store apps become one-tap tiles with no shortcut needed.
  2. To try: a picker of installed apps (private `LSApplicationWorkspace` list plus app icons by bundle ID). If iOS 27 allows it, this covers sideloaded apps too, whose bundle IDs the sideloading tool often changes.
  3. Ruled out: one universal "DuoHome Open" shortcut. Tested, and Open App rejects text input ("no app was specified").
  4. Maybe later, a Share-sheet extension (this costs an extra app ID when sideloading).
- **Cover art and icons for apps and games.** App Store apps get their real icon and name from the App Store search above. Games and sideloaded apps get box art, wide banners, logos and icons from SteamGridDB (needs a free API key) by game name, with a "pick another image" option.

## Phase 5: Game tiles for the apps you already use

Built-in emulators are dropped. The user mostly plays GameCube/Wii, PS2, DS, 3DS and Switch, which need JIT or are too heavy to build in. (DS alone could run without JIT someday, but it isn't worth it for now.)

- **One tile per nx2apple Switch game.** Each build is its own app, so it opens by bundle ID. The installed-app picker from Phase 4 (or typing the bundle ID) adds it, and SteamGridDB fills in box art, a banner and a logo automatically.
- **One tile per RewindBox game (Wii/GC, PS2, DS, 3DS).** First check whether RewindBox (github.com/TarbleFR/RewindBox) can open a specific game from a link, via a URL scheme or a game-ID parameter. If it can, each game becomes its own tile with art. If not, ask the user about patching that into their RewindBox build, since they already build a patched copy.
- **A Games shelf view.** Big box art and the last-played date for games, separate from media apps and tools.

## Test results (Dec 10, 2026)

- Bundle ID launch (`com.apple.mobilesafari`): **works** on the user's iPhone Duo.
- Universal "DuoHome Open" shortcut with Shortcut Input: **fails**. "Open app failed because no app was specified."
- Movies & TV playback and the TMDB library: working.
