# DuoHome roadmap

Phases 1–5 were ordered by how easy and certain each item is. From Phase 6 on, phases are in the order the user chose (Dec 10, 2026): sections and browser, Watch cleanup, Cloud, Live TV, offline, Smart Home. Each phase fits in one session.

## Phase 1: Quick wins ✅ Done (tested on the Duo, Dec 10, 2026)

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

## Phase 2: Look and feel ✅ Done (tested on the Duo, Dec 10, 2026)

- **Minimalist, less colorful look.** Monochrome graphite and white, neutral glass with no tints, plain tiles instead of colored gradients, and toned-down background art.
- **Light / Dark / Match System.** A theme setting with all colors moved into one theme file. Liquid Glass adapts on its own.
- **Wallpapers.** Pick one from Photos or use a built-in abstract set, with blur and dim sliders. It shows behind Home whenever a tile has no art, and you can set it per tab or once for everything.

## Phase 3: Sound ✅ Done (background music fixed in Phase 4)

- **UI sounds.** Original short clicks and whooshes for moving, selecting, going back, launching and switching tabs, with an on/off and volume setting. They mix with other audio and follow the silent switch.
- **Background music while Apple Music is idle.** Loops your own track from Files, or a built-in original ambient loop. Copyrighted console menu music can't be bundled, but you can import your own. It fades out when Apple Music starts, a video plays or a game launches, and fades back in on return.

## Phase 4: Smarter library ✅ Done (tested on the Duo, Dec 10, 2026)

**Fix first (found in testing, Dec 10, 2026):** ✅ both fixed in this build.

- **Background music doesn't play.** UI sounds work, so the audio session itself is fine. Check, in order:
  1. Whether the built-in loop gets generated and the player starts (add a status line in Settings › Sound).
  2. Whether something keeps it hushed: `secondaryAudioShouldBeSilencedHint`, Apple Music's playing state, or the launch/video flags not clearing.
  3. The fade-in from volume 0 with `setVolume(_:fadeDuration:)`.

  Once it plays, re-check the fades: Apple Music starting and pausing, a video, a game launch, importing your own track, and the silent switch.
- **Audio and Subtitles menus in the video player can't be used.** The list opens, but you can't scroll it or select anything. Likely the player's full-screen tap gesture and the controls hiding after 4 seconds are fighting the menu. Plan: replace the system menu with a glass track list that pauses the auto-hide and works with the controller too.

- **Apple Music search.** Apple's official MusicKit search probably won't work in a sideloaded app. The plan is to search Apple's public iTunes catalog for songs, albums and artists, then play results through the Music app by their catalog IDs. Your own library can be searched directly.
- **One-tap adding of apps to Home.** Since Bundle ID launching works:
  1. In-app App Store search (iTunes Search API) returns each app's name, icon **and bundle ID**, so App Store apps become one-tap tiles with no shortcut needed.
  2. To try: a picker of installed apps (private `LSApplicationWorkspace` list plus app icons by bundle ID). If iOS 27 allows it, this covers sideloaded apps too, whose bundle IDs the sideloading tool often changes.
  3. Ruled out: one universal "DuoHome Open" shortcut. Tested, and Open App rejects text input ("no app was specified").
  4. Maybe later, a Share-sheet extension (this costs an extra app ID when sideloading).
- **Cover art and icons for apps and games.** App Store apps get their real icon and name from the App Store search above. Games and sideloaded apps get box art, wide banners, logos and icons from SteamGridDB (needs a free API key) by game name, with a "pick another image" option.

**What was built:**

- Background music: a manual fade replaces AVAudioPlayer's (which can leave a just-started player silent), Apple Music is detected with iOS's "other audio" signal instead of the Music app's play state, and Settings › Sound shows a status line ("Playing", or why it's paused).
- Player: a glass Audio / Subtitles list replaces the system menu. X and Y open it.
- The **Add** screen (Y, +, Guide) with App Store, Installed and RewindBox game tabs, on the controller keyboard.
- Apple Music search (Search button or R3 in Music) with Apple Music and Your library tabs.
- Four kinds of art per tile, SteamGridDB auto-fill for new games, Settings › Artwork (key and "fill in missing art"), and Find art in the tile editor.

**What to check on the Duo:**

- Background music: does Settings › Sound say "Playing"? If not, what does it say? Then start and pause Apple Music, play a video, and launch a game.
- Player: X opens Audio and Y opens Subtitles. Scroll the list by touch, pick one, and try it with the controller.
- Add › App Store: search "Infuse" and add it. It should arrive with its real icon and open instantly.
- Add › Installed: does the list show your apps, nx2apple games included? (This uses a private API iOS may block; the tab says so if it does.) Do the icons load?
- Settings › Artwork: add a SteamGridDB key, add a game, and see box art, a banner and a logo arrive. Edit the tile › Find art and pick different images.
- Music › Search: find a song in Apple Music and play it, then an album and an artist. Try Your library.

## Phase 5: Game tiles for the apps you already use ✅ Done (tested Dec 10, 2026; nx2apple tiles not tested yet)

Built-in emulators are dropped. The user mostly plays GameCube/Wii, PS2, DS, 3DS and Switch, which need JIT or are too heavy to build in. (DS alone could run without JIT someday, but it isn't worth it for now.)

- **One tile per nx2apple Switch game.** Each build is its own app, so it opens by bundle ID. The installed-app picker from Phase 4 (or typing the bundle ID) adds it, and SteamGridDB fills in box art, a banner and a logo automatically.
- **One tile per RewindBox game (Wii/GC, PS2, DS, 3DS).** First check whether RewindBox (github.com/TarbleFR/RewindBox) can open a specific game from a link, via a URL scheme or a game-ID parameter. If it can, each game becomes its own tile with art. If not, ask the user about patching that into their RewindBox build, since they already build a patched copy.
- **A Games shelf view.** Big box art and the last-played date for games, separate from media apps and tools.

**What was built:**

- nx2apple games: add each from **Add › Installed** (opens by bundle ID; art from SteamGridDB). A **Console** field labels it Switch.
- RewindBox can't open a game from a link (checked Dec 10, 2026: it only handles `neostation://retroarch?games=…` for RetroArch's library). The user chose a patch: `Extras/RewindBox/rewindbox-play-links.patch` adds `neostation://play?title=…&system=…`, applies cleanly to RewindBox 0.0.11 and `main`, and isn't compiled yet (no Flutter here). DuoHome has a **RewindBox game** launch method and an Add tab for it; without the patch those tiles open RewindBox.
- The Games shelf: portrait box art, console and last-played date, most recent first. Banners fill the backdrop and logos replace the name above Play.

**What to check on the Duo:**

- Games shelf: big box art, console and "last played" under each, and the most recently played first.
- Select a game with a banner: it fills the background. With a logo: it replaces the name.
- Add an nx2apple game from Installed and launch it.
- Add a RewindBox game: before the patch it opens RewindBox. After building RewindBox with the patch, it should open the game.

## Phase 6: New sections and a controller web browser ✅ Done (merged Dec 10, 2026; desktop-site fix moved to Phase 7)

6a and 6b were built together and merged into main (PR #4). The Browser was tested on the Duo and works, except for requesting desktop sites, which is the first fix in Phase 7. The rest of the "what to check" list below can be ticked off while testing Phase 7.

**6a. Sections: Home · Games · Watch · Music · Browser** (Movies & TV is renamed Watch here.)

- **Home becomes a summary page** with three rows: recent movies and TV (Continue Watching and recently added, from `MediaLibrary`), recently played games (launcher tiles by `lastLaunched`), and recent music (recently played albums and playlists, using `MPMediaItem.lastPlayedDate`). A opens or plays the focused item in place; ↑/↓ move between rows.
- **A new Games section** takes over today's launcher (`LauncherSection`): the shelves, the Games shelf view, the Add screen and the tile editor.
- `AppSection` gains `games` and `browser`. L2/R2 still cycle the tabs everywhere except the Browser (see below). The Guide lists all five.
- Decided: Kodi and Infuse tiles aren't needed now that Movies & TV plays everything, so drop them from the sample library (existing tiles can just be removed). Discord moves out of the tiles into the Guide (see Work in progress).

**6b. Browser**

- A `WKWebView` tab, kept alive like the Discord panel. Mobile pages by default, with a desktop-site toggle.
- **Cursor:** the left stick moves an opaque dot, faster the further it's pushed. The dot changes shape when it's over something clickable. That's checked through JavaScript at the dot's position: `elementFromPoint`, then the closest link, button, input or `[role=button]`, or `cursor: pointer`.
  - `ControllerInput` needs a continuous analog stream for this (stick values every frame) alongside today's direction presses.
- **Clicks:** L2 is a left click: the page gets mouse and pointer events at the dot, then `click()`. Clicking a text field opens the controller keyboard and types into the field. R2 is a right click: the page gets a `contextmenu` event, and DuoHome shows its own small menu (open in new tab, copy link).
- **Right stick scrolls** the page, smoothly. The d-pad could scroll by a screen at a time.
- **Address bar:** type a web address or a search with the controller keyboard (the same one as the other search screens). It also has bookmarks and a home page.
- **Buttons in the Browser:**
  - L1/R1 go back and forward. B also goes back, and closes the panel when there's no page history.
  - Menu opens the Guide, which is how you leave the Browser, since L2/R2 are clicks there. (Approved.)
  - Touch works as normal.

**What was built:**

- **Tabs:** Home · Games · Watch · Music · Browser. L2/R2 cycle them everywhere except the Browser, and the Guide lists all five. Wallpapers gained Games and Browser slots; with one wallpaper per tab, both start from Home's.
- **Home** has up to three rows of fixed height under a hero: Continue Watching & Recently Added (wide stills with progress), Recently Played games (box art; all games A–Z until one has been played) and Recently Played Music (albums from your most recently played songs, plus playlists by their latest played song; smart and Genius playlists are skipped). A plays or opens in place (resumes, opens a new title's page, launches a game, plays an album), Y plays a movie or show straight away, X jumps to that tab. With nothing to show yet, a welcome card points to Games, Watch and Music.
- **Games** is the old launcher, unchanged. The sample library is now RewindBox and CloudGear only.
- **Watch** is Movies & TV renamed.
- **Browser:**
  - Each tab keeps its own `WKWebView` alive, so leaving and coming back doesn't reload. Open tabs come back after a relaunch (each loads when first shown).
  - The cursor is drawn in UIKit and moved every frame from a new per-frame stick stream in `ControllerInput`; while it's active, the left stick stops sending direction presses. It slows to 60% over clickable things, and pushing past the top or bottom edge scrolls.
  - Hover checks run about 14 times a second through an injected script in its own content world (`elementFromPoint` through same-origin frames and shadow roots, then the closest link, button, input or `[role]`, or `cursor: pointer`). They also send mouseover/enter/leave/move events, so hover menus open.
  - L2 or A clicks (pointer and mouse down/up, focus, then `click`). Links that open a new window become a new tab. R2 sends `contextmenu`; if the page doesn't handle it, DuoHome's menu opens next to the cursor.
  - Text boxes open the controller keyboard prefilled: Y types and presses Enter, R2 types without Enter, L2 cancels; passwords are masked. `<select>` drop-downs open as a glass list.
  - The right stick scrolls the page natively, or the scrolling box under the cursor through script when there is one. D-pad ↑/↓ scroll a screen, ←/→ switch tabs, R3 reloads, L3 goes to the home page.
  - Y opens the address bar (bookmarks as chips above the keys), X the menu (tabs, bookmarks, bookmark this page, home page, reload, desktop site, make home page, open in Safari, close tab).
  - Settings › Browser: home page, search engine, desktop sites for new tabs, clear history and website data. The Browser has its own website data store, so it doesn't share or clear the Discord panel's sign-in.
  - Leaving the tab pauses anything playing, and background music pauses while a page plays sound. `http://` pages are allowed (App Transport Security exception for web content).

**What to check on the Duo:**

- Tabs: L2/R2 go Home → Games → Watch → Music → Browser and around; in the Browser they click instead, and Menu › Guide gets you out. The Guide lists all five.
- Home: the three rows show the right things (something half-watched first, your last-played game first, an album you just played). ↑/↓ and ←/→ move without the page jumping. A resumes a show, opens a new movie's page, launches a game and plays an album; X jumps to the matching tab.
- Games: everything from the old Home tab works the same (shelves, Add, editor, launching).
- Browser cursor: it moves smoothly, faster the further you push, turns into a ring over links and a bar over text boxes, and slows over links. Pushing against the bottom edge scrolls. Touching the page hides it; moving the stick brings it back.
- Clicks: links, buttons, checkboxes and a site's hover menu. A link that opens a new tab (for example an outside link on Reddit or Wikipedia) opens one; B closes it and returns.
- Typing: click Google's search box, type with the controller and press Y. Try a sign-in form: R2 on the username, then the password (dots), then Y.
- Right stick scrolls normal pages and boxes inside pages (a Reddit comment thread, a sidebar). R2 on a link shows the menu; Copy link and Open in new tab work.
- Address bar (Y): type a site name like `wikipedia.org` and a search; ↑ reaches the bookmark chips. X › Tabs, Bookmarks, desktop site and Close tab.
- Leave the Browser while a YouTube video plays: it should pause. Background music should pause while a page plays sound and come back after.
- Relaunch DuoHome: the Browser's tabs come back.

## Phase 7: Watch cleanup (planned)

**Fix first (found testing Phase 6, Dec 10, 2026):** the user asked for these to be built at the start of Phase 7. With the Watch cleanup this is a big phase, so it can be split into 7a (these fixes) and 7b (Watch cleanup) if needed.

- **Desktop sites don't work.** X › Request desktop site still shows the mobile Google and Reddit.
  - Likely cause: the toggle only swaps the user agent and WebKit's content mode, then reloads. Responsive sites still lay out to the phone-width viewport their `<meta name="viewport" content="width=device-width">` asks for, so they look mobile whatever the user agent says.
  - Fix:
    - In desktop mode, a document-start script rewrites (or adds) the viewport tag to a desktop width (about 1280) and keeps it that way with a MutationObserver. Each tab gets its own script, added or removed when its mode changes.
    - Set the content mode on the tab's configuration (`defaultWebpagePreferences`) as well as per navigation.
    - Load the current address again with the desktop user agent, rather than `reloadFromOrigin`. Mobile-only hosts (`m.youtube.com`, `m.reddit.com` and other `m.` hosts) switch to `www.`.
    - Check that "Open sites as desktop" in Settings applies to new tabs.
  - To check: Google and Reddit show their desktop layouts, and switching back to mobile works.
- **More room for the Browser:**
  - While the Browser is showing, the header (profile, status, + and Guide buttons) and the tab pills hide. The Browser's toolbar gets a small clock and battery, so nothing important goes missing.
  - The page runs nearly edge to edge, with smaller margins.
  - The button-hint bar shows for a few seconds when you open the Browser, then hides. It comes back from X › Show controls.
  - An X › Full screen option also hides the toolbar until you press Y or X.
- **Press and hold B to leave the Browser:**
  - Holding B for about 0.6 seconds goes to Home.
  - In the Browser, a short B now acts when you let go, so a hold doesn't also go back a page first.
  - `ControllerInput` needs hold detection for this (B press and release, with a hold event).
- **Apple Music controls in the Guide:**
  - A Now Playing card at the top of the Guide, above "Go to", whenever Apple Music has a song loaded (playing or paused, so a paused song can be resumed). It shows the album art, song and artist, a progress bar with the time remaining, and play/pause, previous and next.
  - The card is a row like the others, and its controls show only while it's highlighted. There, A plays or pauses, and ←/→ (or L1/R1) skip back and forward.
  - When nothing is loaded, the card isn't shown.

- **All Movies and All Shows at the top:** two entries above the rows (↑ from the first row, like Search) that open a full-screen poster grid.
  - Sort by name, date added, release year, rating or runtime.
  - Filter by genre, using a row of genre pills or a picker on a controller button.
- **Rows stop after about 10 titles** and end with a **Show all** card. Show all opens that row's titles in the same full-screen grid, scrolling up and down.
- **In the grids, a title highlighted for 5 seconds expands to show everything about it:** overview, year, runtime, rating, genres, director and top cast, without opening the page. Moving on collapses it. A still opens the full page.
- **Collection rows ("The Lord of the Rings Collection") leave the main page.** A movie's collection can still show on its detail page.
- **Fun genre rows alongside the regular genres,** built from data the library already has:
  - **By length:** "Under 90 Minutes" and "Epic Length" (2h 45m+).
  - **Watch history:** "Never Watched", "Started, Never Finished" and "Comfort Rewatches" (finished at least once).
  - **Shows:** "Binge in a Weekend" (shows with one or two seasons).
  - **Genre mixes:** "Late-Night Scares" (Horror), "Mind-Benders" (Sci-Fi with Mystery or Thriller), "Feel-Good" (Comedy with Romance or Family), "True Stories" (Documentary and History) and "Grown-Up Animation" (Animation rated R / TV-MA).
  - **People rows:** "Directed by …" and "Starring …" whenever a director or actor has 3+ titles in the library.
  - **Extra:** a "Surprise Me" pick of something random.
  - **Odder ones** ("Time Travel", "Heists", "Twist Endings", "Based on a Video Game", "Post-Apocalyptic", "Cult Classics") need TMDB keywords. Those come with the existing details request (`append_to_response=keywords`), plus a one-time background pass for titles already in the library.
- Rows are shuffled within each group so the main page feels different day to day, while staying put during a visit (the fixed-order rule from Phase 1 still applies).

## Phase 8: Cloud (planned)

A **Cloud** tab for GeForce NOW games played through CloudGear (the user plays GeForce NOW Ultimate in CloudGear for its maximum quality: 5K/120, AV1, HDR, 7.1).

- **One tile per game,** with box art, banner and logo from SteamGridDB, on a grid like the Games shelf (last played, most recent first). A Recent Cloud Games row joins Home.
- **Adding games:** an Add › Cloud tab that searches by name.
  - It could use NVIDIA's public supported-games list, so only GeForce NOW titles show up. That needs checking: it's an unofficial JSON file.
  - You can also type any name.
- **Launching:** CloudGear has **Quick Launch bookmarks**, made from a game's page (Share › Save quick launch) or during play, that go straight into a game. Its Home Screen widgets launch them from outside the app.
  - Its documentation names no URL scheme or Shortcuts action for other apps, but the widgets show the app can be opened straight into a bookmark.
  - **Step 1 (quick test):** find how. DuoHome can list the URL schemes an installed app registers through the same private API as Add › Installed, or ask CloudGear's developer (Bitwise Solutions) for a launch link or a Shortcuts "Open bookmark" action.
  - **If there's a link:** each tile goes straight into its game in one press.
  - **Fallback that works today:** the tile opens CloudGear by bundle ID, with the background music faded and the game marked as played. You pick the matching Quick Launch bookmark there (one extra press).
- Playing in DuoHome's own browser isn't the goal: CloudGear is what unlocks GeForce NOW's top quality on iPhone.

## Phase 9: Live TV (Xtream Codes) (planned)

Watch gains two more pills along the top, so it reads: For You (today's rows) · Live TV · Guide · All Movies · All Shows.

- **Your provider:**
  - Add the provider's server address, username and password in Settings. The password goes in the Keychain.
  - DuoHome reads it through the standard Xtream Codes API (`player_api.php`):
    - `get_live_categories` and `get_live_streams` for channels
    - `get_short_epg` for now and next
    - `xmltv.php` for the full guide
  - Streams play from `/live/<user>/<pass>/<id>.m3u8` (or `.ts`) in the same VLC player.
  - Most Xtream servers are plain `http`, so the app needs an App Transport Security exception for its API calls. That's fine for a sideloaded app.
- **Live TV (categories):** a grid of the provider's categories. Each opens a channel list with logos and what's on now, plus a progress bar for the current show. Favorites and Recently Watched sit at the top.
- **Guide:** a scrolling grid with channels down the side and half-hour columns across.
  - ←/→ move through time, ↑/↓ change channel and A tunes in.
  - Show titles and descriptions come base64-encoded from the API, so they're decoded.
  - The XMLTV guide can be large, so it's parsed in the background, cached, and refreshed a few times a day. `get_short_epg` covers channels it misses.
- **Corner preview:** while you move through channels or the guide, a small live window in the corner plays the highlighted channel after a short pause, so fast scrolling doesn't thrash. A makes it full screen.
  - Many providers allow only one stream at a time, so the preview and full screen use the same player and connection; full screen just enlarges the preview.
- **Full-screen live player:**
  - ↑/↓ or L1/R1 change channel, and a banner shows now and next.
  - Y jumps back to the last channel and X opens the channel list over the video.
  - Audio and Subtitles use the Phase 4 track list.
- **Later:**
  - Catch-up for channels that have it (`tv_archive`).
  - The provider's own movies and series, folded into All Movies and All Shows.
  - A Recent Channels row on Home.

## Phase 10: Offline movies and shows (planned)

- **Downloads:**
  - A Download button on movie pages, on each episode, and for a whole season.
  - It saves the original file from TorBox with a background download, which keeps going when you switch apps or lock the phone and resumes after a dropped connection.
  - Plays in the same VLC player with no connection.
- **A Downloads row** in Watch, with progress, and delete from the detail page.
- **Settings:** storage used and free space, Wi-Fi only, and a choice of version when a title has more than one (a smaller file saves space).
- **Offline metadata:** posters, backdrops, logos and episode stills for downloaded titles are saved alongside them, so pages look right offline. (Watch progress is already stored on the phone.)
- **Limits:**
  - Files download at full size, since nothing re-encodes them: a 1080p episode is roughly 1–4 GB and a 4K remux can be 40–80 GB.
  - Reinstalling DuoHome under a different bundle ID would lose downloads, like the rest of its data.

## Phase 11: Smart Home (planned; needs a quick test first)

A tab for the apartment's Apple Home setup, driven by the controller. (Needs a name that doesn't clash with the Home tab: "Rooms" or "Smart Home".)

- **Quick test first:** HomeKit needs the `com.apple.developer.homekit` entitlement, and sideloading has to keep it when signing. Build a tiny test that lists homes and accessories before building the tab.
- **Content:**
  - Rooms and accessories as glass tiles. That includes the WiZ bulbs, with A toggling and ←/→ dimming.
  - Scenes, and camera tiles: Scrypted/Blink cameras in Apple Home, through HomeKit's live camera view.
- **Movie mode:** a scene that runs automatically when something starts playing in Watch (for example, dim the lights), and another when it stops. Each can be picked or turned off in Settings.

## Work in progress

- **Discord in the Guide:** a more seamless integration when you press Menu, rather than a separate tile or full-screen panel. Ideas to explore: a Discord row in the Guide with unread counts and your voice channel, and the web client as a side panel next to the current tab. Details to be decided.

## Test results (Dec 10, 2026)

- Bundle ID launch (`com.apple.mobilesafari`): **works** on the user's iPhone Duo.
- Universal "DuoHome Open" shortcut with Shortcut Input: **fails**. "Open app failed because no app was specified."
- Movies & TV playback and the TMDB library: working.
- Phase 1 (steady rows, Bundle ID launch, Fit/Fill/Stretch, song picker, search, controller keyboard): working.
- Phase 2 (monochrome look, Light/Dark/Match System, wallpapers): working.
- Phase 3 UI sounds: working. Background music: **doesn't play**. Player Audio/Subtitles menus: **can't scroll or select**. Both moved to Phase 4.
- Phases 4 and 5: working, including the background music and track-list fixes. nx2apple game tiles are untested (no nx2apple games on hand yet).
- Phase 6: the Browser works. Requesting desktop sites **doesn't** (Google and Reddit stay mobile); the fix is listed at the top of Phase 7.
