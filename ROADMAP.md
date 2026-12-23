# DuoHome roadmap

Phases 1–5 were ordered by how easy and certain each item is. From Phase 6 on, phases are in the order the user chose (Dec 10, 2026): sections and browser, Watch cleanup, Cloud, Live TV, offline, Smart Home, then Letterboxd (added Dec 10, 2026, as a later phase), then the Store (added Dec 11, 2026; the user chose to keep it last, as its own tab). Each phase fits in one session (Phases 7 and 8 were each built in two parts, a and b, in one session; Phase 9's Live TV was built as 9b and 9c in one session). The user added an experimental quad box for Live TV to Phase 10 (Dec 11, 2026), as 10a, before offline downloads (10b). Phases 11 and 12 were built together on the `phase-11` branch (Dec 11, 2026), with downloads in the Guide, and merged the same day; Smart Home stays hidden until HomeKit survives sideloading.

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

## Phase 6: New sections and a controller web browser ✅ Done (merged Dec 10, 2026; desktop-site fix done in Phase 7)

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

## Phase 7: Browser fixes and Watch cleanup ✅ Done (tested on the Duo and merged, Dec 10, 2026)

Built in two parts on the `phase-7` branch: **7a** (the "Fix first" items) and **7b** (Watch cleanup), merged into main as PR #5. Four small fixes found in testing are at the top of Phase 8.

**Fix first (found testing Phase 6, Dec 10, 2026):** ✅ built in 7a. The user asked for these to be built at the start of Phase 7. With the Watch cleanup this is a big phase, so it can be split into 7a (these fixes) and 7b (Watch cleanup) if needed.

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

**What was built (7a, the fixes):**

- **Desktop sites:** in desktop mode every page gets a desktop-width layout (1280) through a script that rewrites or adds the viewport tag and keeps it that way. One script sits in every tab and checks that tab's own user agent, so each tab follows its own mode with nothing to add or remove (this also covers tabs a page opens, which share their opener's scripts). Pages also see `navigator.platform` as a Mac. The content mode is set on each tab's configuration as well as per navigation, and switching loads the page again with the desktop user agent instead of `reloadFromOrigin`. `m.` and `mobile.` hosts switch to `www.`, and `en.m.wikipedia.org` becomes `en.wikipedia.org`. Settings › "Open sites as desktop" applies to new tabs; tabs opened from a tab keep its mode.
- **More room:** in the Browser the header and tab pills hide, and the toolbar gains a Guide button plus a small controller, battery and clock cluster (time only on narrow screens, where forward and the star also leave the toolbar; R1 and the X menu still have them). Page margins dropped from 16 to 6 points. The hint bar shows for about 4.5 seconds when you open the Browser (or connect a controller), then hides; **X › Show controls** keeps it up until **X › Hide controls**. **X › Full screen** hides the toolbar and hints until Y or X; without a controller a small corner button exits it.
- **Hold B for Home:** `ControllerInput` can hold buttons back until release. In the Browser, B is one of them: a short B acts when you let go (back a page, as before), and holding it for 0.6 seconds goes Home. Everywhere else B still acts on press, and inside the Browser's menus and keyboards too.
- **Now Playing in the Guide:** a card on top (under "Now playing") whenever Apple Music has a song loaded, playing or paused. It shows the art, song, artist, a progress bar and the time left. Highlighted, it shows previous, play/pause and next; A plays or pauses (the Guide stays open), ←/→ or L1/R1 skip. The Guide still opens on its first "Go to" row, so muscle memory works; ↑ reaches the card. Tapping the card highlights it.

**What was built (7b, Watch cleanup):**

- **All Movies and All Shows** sit next to Search at the top right of Watch (↑ from the first row, then ←/→). Each opens a full-screen poster grid: X (or the Sort menu) cycles Name, Date added, Release year, Rating and Length; L1/R1 (or the pills) pick a genre; L2/R2 jump three rows; A opens the page, Y plays, B closes.
- **Rows stop at 10 titles** and end with a **Show all** card. Its hero says how many titles the row has, and A opens the row in the same grid, with "Row order" as an extra sort.
- **5-second details:** in any grid, a title highlighted for 5 seconds grows in place to show its overview, year, rating, certification, runtime or seasons, genres, director (creator for shows) and top four cast, with Play and Details buttons. Moving collapses it, B collapses it first, and A still opens the page.
- **Collection rows are gone from the main page.** A movie's page now says "Part of … Collection" and lists the other parts in your library.
- **New rows** (each needs at least 3 titles):
  - Picks: Top Rated, Surprise Me (10 random titles, new each day; libraries of 12+), Under 90 Minutes, Epic Length (2h 45m+), Binge in a Weekend (shows with one or two seasons), Never Watched, Started, Never Finished (untouched for two weeks or more, so it doesn't repeat Continue Watching) and Comfort Rewatches (movies watched to the end; shows with every episode watched).
  - Genre mixes: Late-Night Scares (it replaces the plain Horror row, which would be identical), Mind-Benders, Feel-Good, True Stories (Documentary or History) and Grown-Up Animation (R, NC-17 or TV-MA).
  - Keyword rows: Time Travel, Heists, Twist Endings, Based on a Video Game, Post-Apocalyptic and Cult Classics.
  - People: "Directed by …" (up to 6) and "Starring …" (up to 8, top-billed cast only) for anyone with 3+ titles.
- **Keywords:** new titles get them with the details request. Titles already in the library get them in a one-time background pass after launch (one request at a time with a short pause, saved every 40 titles); any that fail are tried again next launch.
- **Row order:** Continue Watching, Recently Added, Movies and TV Shows always lead. Then the picks, the genres (with the mixes and keyword rows among them) and the people rows are each shuffled with a seed for the day, so the page changes day to day but never while you're on it. Decades (newest first) and Other Videos stay at the end.
- Rows are now built once and cached until the library, watch progress or the day changes, instead of on every redraw.

**What to check on the Duo:**

- Desktop sites: in the Browser, X › Request desktop site on Google and on Reddit. Both should switch to their desktop layouts (zoomed out to fit). Switch back with X › Request mobile site. Try a YouTube bookmark (`m.youtube.com`) in desktop mode: it should go to `www.youtube.com`.
- Settings › Browser › "Open sites as desktop", then X › New tab: the new tab opens desktop sites.
- Browser room: the header and tab pills are hidden and the toolbar shows the time and battery. The hints show for a few seconds, then hide; X › Show controls brings them back. X › Full screen hides the toolbar; Y or X brings it back.
- Hold B: a quick B goes back a page; holding B goes Home without going back first.
- Guide: play a song in Apple Music, then press Menu. The Now Playing card is on top with art and time left. ↑ to it: A pauses and resumes (the Guide stays open), ←/→ and L1/R1 skip. Pause the song, close and reopen the Guide: the card is still there. Quit the song in Music: no card.
- Watch: ↑ from the first row lands on All Movies; ←/→ reach All Shows and Search. Open All Movies: change the sort with X, the genre with L1/R1. Rest on a poster for 5 seconds: it expands; move away and it collapses; A opens the page.
- Rows: each shows 10 titles and a Show all card at the end. A on it opens the row's grid in the row's order.
- New rows: look for Surprise Me, Never Watched, Under 90 Minutes, Late-Night Scares, Directed by …, Starring … and so on. Keyword rows (Time Travel, Heists…) may take a minute to appear the first time while keywords download.
- The main page keeps the same row order while you're in Watch, and should be in a different order tomorrow.
- A movie from a collection (say a Lord of the Rings film) shows "Part of …" on its page.

## Phase 8: Fixes and Cloud ✅ Done (8a tested and merged, Dec 11, 2026); Steam cloud games launch in one press, other stores moved to Work in progress

Built in two parts on the `phase-8` branch, like Phase 7: **8a** (the four "Fix first" items) and **8b** (the Cloud tab). Both build on GitHub Actions; the PR to main waits for testing on the Duo.

**Fix first (found testing Phase 7, Dec 10, 2026):** ✅ built in 8a. The user asked for these to be built at the start of Phase 8.

- **The Browser doesn't reach the bottom of the screen.** There's still a strip of unused space under the page.
  - Likely cause: the app's layout stays inside the bottom safe area (the home-indicator strip), and the Browser adds a little bottom padding of its own on top of the root's 6-point vertical padding.
  - Fix: in the Browser, let the page run into the bottom safe area (`ignoresSafeArea(edges: .bottom)` on the page, with the hint bar floating over it rather than stacked under it), and drop the bottom padding. The toolbar stays where it is.
- **Home: X should open the details page, not jump to Watch.** On a movie or show in Continue Watching & Recently Added, the hero shows "A Resume" and "X Watch", and X switches to the Watch tab.
  - Fix: for movies and shows, X opens the title's page (the same page as A on a new title) and the button reads "Details". A still resumes or plays, and Y still plays straight away. Games and music keep X as "All games" and "Music".
- **Scroll the details page with the right stick.** On a movie's page, focus only reaches the Play button (and on a show, the episodes), so the cast, crew and versions further down can only be reached by touch.
  - Fix: the right stick scrolls the page smoothly, through a right-stick-only stream in `ControllerInput`; d-pad ↓ past the last thing you can focus scrolls a screen at a time, and ↑ comes back. Shows too.
- **Collection posters on a movie's page.** Phase 7 shows "Part of … Collection" as text. Instead, show a row of posters for the other movies in the collection, in release order, each opening that movie's page; B comes back.
  - Decided (Dec 10, 2026): **also show the parts you don't have, dimmed**, with "Not in your library" under them. That needs the collection's TMDB ID (saved for new titles, filled in for existing movies with a background pass like the Phase 7 keywords) and the collection's parts from `/collection/{id}`, cached so pages open instantly.

**Cloud (as planned):** a **Cloud** tab for GeForce NOW games played through CloudGear (the user plays GeForce NOW Ultimate in CloudGear for its maximum quality: 5K/120, AV1, HDR, 7.1). One tile per game with SteamGridDB art, on a shelf like Games (last played, most recent first), a Recent Cloud Games row on Home, an Add › Cloud tab that searches by name, and launching through CloudGear. Playing in DuoHome's own browser isn't the goal: CloudGear is what unlocks GeForce NOW's top quality on iPhone.

**CloudGear launching, what's known (Dec 10, 2026):**

- CloudGear (App Store bundle ID `com.bitwise.CloudGear`, by Bitwise Solutions) has **Quick Launch bookmarks**, saved from its menu while playing (Save quick launch). Its Home Screen widgets (Quick Launch, Quick Launch Grid) open them.
- From the user: game shortcuts made in CloudGear work as widgets and **show up in Spotlight**, but there's no link to copy, and **no CloudGear action in Shortcuts**. CloudGear's support pages name no URL scheme either.
- Spotlight results like that are usually indexed by the app itself, and only it can open them. A widget, though, opens its app through a link, so CloudGear probably has a URL scheme.
- **Tested by the user (Dec 10, 2026): `cloudgear://` opens CloudGear, and `cloudgear://open?url=<encoded address>` opens that address in it.** With a game's GeForce NOW link (new or older form) it shows the game's page, not the game. Chrome-style (`cloudgear://play.geforcenow.com/…`), the whole link after `cloudgear://`, `open-url?url=`, `?url=`, `url?url=`, `x-callback-url/open?url=`, `launch?game-id=`, `geforcenow?game-id=`, `quicklaunch?name=` and `bookmark?name=` all give "unsupported URL".
- GeForce NOW's own apps launch a game directly with a route of `#?cmsId=<store copy ID>&launchSource=External&shortName=&parentGameId=<game-id>` (people use it for desktop and Steam Deck shortcuts). The `cmsId` is per store copy, and NVIDIA's public list has one entry per store copy whose `id` looks like exactly that (Cyberpunk 2077: GOG 100838211, Epic 100856911, Steam 101606111).
- **Tested by the user (Dec 10, 2026): `cloudgear://open?url=` + `https://play.geforcenow.com/mall/#?cmsId=<store copy>&launchSource=External&shortName=&parentGameId=<game-id>` starts the game in CloudGear.** One press from DuoHome.
- **The game-id isn't in any public list.** GeForce NOW's GraphQL catalog (`games.geforce.com/graphql`), which has it, answers `403 FORBIDDEN` to anonymous requests (checked from a GitHub runner, Dec 11, 2026); other projects now sign in to GeForce NOW or pass a region `vpcId` to read it. DuoHome doesn't try to get around that. So the store copy comes from NVIDIA's static public list, and the game-id from the game's GeForce NOW link, pasted in once per game.
- **Tested by the user (Dec 11, 2026): the direct launch works with just the store copy** (`#?cmsId=<store copy>&launchSource=External`, no game-id) for Phasmophobia, owned on Steam. Hollow Knight (owned through Xbox PC Game Pass) and Apex Legends (owned on the EA app) didn't start: NVIDIA's list has only a Steam copy of Hollow Knight (100055211) and Apex under "Origin" (100272911) and Steam (100901811), and DuoHome picked Steam for both, a copy the user doesn't own. The list has no Xbox copies at all (its stores are Steam, Epic, Ubisoft Connect, Origin, GOG and blank).
- **Store choice (after that test):** the store-only link is on by default for games without a game-id. Settings › Cloud has **Store to pick first** (Steam, EA app, Epic, Ubisoft Connect, GOG; Steam by default) for games on several stores, "Origin" shows as "EA app", the Cloud hero shows each game's store, and the tile editor and tester take any store copy ID by hand. The tester gained two "just the game-id" links (`#?cmsId=&…&parentGameId=<game-id>` and `#?launchSource=External&parentGameId=<game-id>`), in case GeForce NOW picks your own copy from the game-id: the hope for Xbox and Game Pass games.
- GeForce NOW's own game links are `https://play.geforcenow.com/games?game-id=<game-id>` (NVIDIA's GeForce NOW SDK docs; the older `/mall/#/deeplink?game-id=` form is still seen). The game-id is a UUID from the game page's address, **not** the number in NVIDIA's public game list, and there's no public list that maps names to it. So a link pattern built on the GeForce NOW link needs each game's link pasted in once.
- Asking Bitwise Solutions for the launch link (or a Shortcuts "Open bookmark" action) is the other route.

**What was built (8a, the fixes):**

- **Browser to the bottom edge:** in the Browser the root no longer pads the bottom, and the page ignores the bottom safe area, so it runs under the home indicator. The page's scroll view gets the home-indicator strip as a bottom inset, so the end of a page can still scroll clear of it. The hint bar floats over the bottom of the page, just above the home indicator, instead of taking room under it.
- **Home X → Details:** on a movie or show, X opens its page and the hero button reads **Details**; A still resumes or plays and Y plays straight away. Games keep "All games" and music "Music". The hint bar follows the focused item (A Resume / Details / Play, Y Play on movies and shows, X Details / All games / Music). Settings › Controls and the README match.
- **Scrolling details pages:** `ControllerInput` has a right-stick-only stream (`rightStick`) next to the Browser's, sharing one display link; the left stick and d-pad keep sending directions. A small `PageScroller` drives the `UIScrollView` behind the page's SwiftUI `ScrollView` directly, so scrolling doesn't redraw the page. On movie and show pages the right stick scrolls (faster the further it's pushed). ↓ past the last focusable thing (Play, the last episode or the collection row) pages a screen at a time and ↑ pages back; ↑ on Play with the page scrolled down goes back to the very top.
- **Collection row:** movies now save their collection's TMDB ID. Movies matched before Phase 8 get it in a background pass after launch (only movies that have a collection; one request each, saved every 40), and then every collection's parts are fetched from `/collection/{id}` and cached in `collections.json`, refreshed monthly. A page opened before the pass gets there fetches its own. The row (named after the collection) sits under the movie's details: the other parts in release order, the ones you don't have dimmed and grey with "Not in your library" (A on one says so in a toast). ↓ from Play reaches it, ←/→ move, A opens a movie's page on top, and B comes back to the poster you were on. Until the parts are cached, the row shows just the parts in your library.

**What was built (8b, Cloud):**

- **Cloud tab** between Games and Watch: **Home · Games · Cloud · Watch · Music · Browser**. Box art like the Games shelf, most recently played first, with the banner as the backdrop and the logo in place of the name. The hero says how the game will open (straight into the game, with your link pattern, or "Opens CloudGear; pick it from Quick Launch"). A plays, X edits the tile, Y adds, L1/R1 jump five. Cloud games have their own tab, so they're not in Games (not even its All shelf). Cloud has its own wallpaper slot (starting from Home's).
- **Add › Cloud** (Y in Cloud opens straight to it): searches NVIDIA's public GeForce NOW list (`static.nvidiagrid.net/…/gfnpc-en-US.json`; checked Dec 10, 2026: about 400 KB, one entry per store copy with `id`, `title`, `store`, `publisher`, `genres`, `status`). Store copies are merged into one result per game showing its stores, cached for a day. It's unofficial, so the last card is always **Add "whatever you typed"**. New cloud games get box art, a banner and a logo from SteamGridDB.
- **Launching:** a new **CloudGear game** launch method. A tile opens, in order: its own **Quick Launch link** (in the tile editor), the **link pattern** from Settings › Cloud filled in for the game (`{name}`, `{id}` = its GeForce NOW ID, `{gfn}` = its GeForce NOW web link `play.geforcenow.com/mall/#/deeplink?game-id=…`, unverified), or **CloudGear itself by bundle ID** (the fallback that works today: pick the Quick Launch bookmark there). Background music fades and the game counts as played either way.
- **Settings › Cloud:** CloudGear's bundle ID, the link pattern (with a "Try it with …" button), **Find CloudGear's URL schemes** (private API, tried several ways: the app's Info.plist, Launch Services, and asking which app handles each scheme iOS knows), a Try button per scheme, and a box to open any link.
- **Link tester** (added after the user found that `cloudgear://` opens the app): paste one game's GeForce NOW link (or its game-id) and Settings › Cloud builds twelve likely `cloudgear://` links for it: Chrome-style `cloudgear://play.geforcenow.com/games?game-id=…`, the whole link after `cloudgear://`, `open?url=`, `open-url?url=`, `?url=`, `url?url=`, `x-callback-url/open?url=`, `open?url=` with the older link, `launch?game-id=`, `geforcenow?game-id=`, `quicklaunch?name=` and `bookmark?name=`, plus the address after any extra scheme the finder turns up. Each has **Try** and **Use for all games** (which makes it the link pattern, and saves the game-id to the cloud game of the same name). Patterns gained `{gfn-raw}`, `{gfn-path}` and `{gfn-old}` next to `{gfn}`, and `{gfn}` now uses NVIDIA's documented link form.
- **A game link per tile:** the tile editor for a cloud game has a "GeForce NOW game link" field with a Paste button; it keeps the game-id from whatever's pasted. Until a game has one, a pattern that needs it can't open that game straight, so the Cloud hero says what's missing and Settings lists which games still need it.
- **Second round, after the first test:** the tester now only builds `cloudgear://open?url=` links. The baseline (the game's link, which shows its page) plus nine GeForce NOW addresses that might start the game: the direct-launch route on `/mall/` (with store copy and game-id, with just the store copy, as External or as GeForceNOW), the same on `/mall/#/streamer`, the route without `/mall/`, the game's link with its store copy, with `action=play`, and the older link with `action=launch`.
  - **Store copies:** Add › Cloud keeps every store copy of a game with its ID, and a cloud tile saves the one you play (Steam first by default). The tile editor and the tester have a **Store** picker; patterns use it as `{cms}`. Tiles from the first builds move the list number they saved into the store field.
  - **`{enc:…}`** in a pattern fills in what's inside and URL-encodes it as a whole, so any address can go after `?url=`.
  - **A web address as a tile's Quick Launch link** opens in CloudGear (wrapped in `cloudgear://open?url=`), for addresses copied from CloudGear itself.
- **Home** gains a **Recent Cloud Games** row (or "Cloud Games" A–Z until one has been played). X there jumps to Cloud.

- **One-press launch (after the tester found the link):** the direct-launch link is the default link pattern (a saved page-only pattern from testing is upgraded to it; clearing the field still means "just open CloudGear"). Store copies come from NVIDIA's static list (12-hour cache) and are filled in by name for games added earlier, at launch and when Cloud opens; game-ids come from a pasted game link. (A build that read GeForce NOW's GraphQL catalog for game-ids was replaced once that catalog turned out to refuse anonymous requests.) The hero reads "Starts straight away in CloudGear", or says what a game is missing. Settings › Cloud has "Use the direct-launch link" if the pattern was changed, the store-only switch, and the tester (direct launch first, marked tested).

**What to check on the Duo:**

- Browser: the page reaches the very bottom of the screen in landscape and portrait, and in full screen (X › Full screen). The hint bar floats just above the home indicator and disappears after a few seconds. Scroll to the end of a long page: the last line can still come up clear of the home indicator.
- Home: on a movie or show, the hero reads "A Resume / X Details" (or "A Details / X Details" for a new title) and X opens its page; B returns to Home. On a game X still reads "All games", on music "Music". The hint bar changes with the focused item.
- Movie page: the right stick scrolls down to the cast, crew and versions and back up. ↓ from Play goes to the collection row (if there is one), then further ↓ pages down a screen at a time; ↑ comes back the same way. A show: ↓ through the episodes, then on down to the cast.
- Collection: open a Lord of the Rings or Harry Potter film (anything in a collection). The row shows the other films in release order, the ones you don't have dimmed with "Not in your library". A on one you have opens its page; B comes back to the same poster. A on a dimmed one shows a note. (Right after updating, older movies may show only the parts you have for a minute while the background pass runs.)
- Cloud tab: L2/R2 reach it between Games and Watch, and the Guide lists it. Y opens Add on its Cloud tab: search "Cyberpunk" or "Fortnite", add a couple, and add one by a typed name. Box art, a banner and a logo arrive (with a SteamGridDB key).
- Play a cloud game: CloudGear opens (background music fades), and back in DuoHome the game is first in Cloud and in Home's Recent Cloud Games row.
- Settings › Cloud › **Find CloudGear's URL schemes**: what does it list (or say)? Any extra scheme (besides `cloudgear`) is worth noting.
- **Apex Legends:** in Cloud, press X on it and set Store to EA app, then play it: does it start? (Or set Settings › Cloud › Store to pick first to EA app before adding EA games.)
- **Hollow Knight (Game Pass):** paste its GeForce NOW link into the tester and Try the two "just the game-id" links. Does either start the Game Pass copy? Then try the first link (game-id plus a store copy) with the Steam copy to see what GeForce NOW does.
- **A Steam game you own** (like Phasmophobia): press A from Cloud and from Home's Recent Cloud Games; it should start with no extra press.
- **One-press launch:** a cloud game with its GeForce NOW link pasted (Cloud › X) starts in CloudGear with no extra press, from Cloud and from Home's Recent Cloud Games. The hero says "Starts straight away in CloudGear".
- A game you own on a store other than Steam: press X, change Store, and play it.

## Phase 9: Games shelves and Live TV

Phase 9 starts with a quick change the user asked for (Dec 11, 2026), **9a**, then Live TV as planned, split in two: **9b** (the provider, channels, corner preview and full-screen player) and **9c** (the TV Guide), both built on the `phase-9b` branch.

### 9a: Games shelves ✅ Done (merged Dec 11, 2026; tested Dec 11: shelves working; adding from a console shelf and nx2apple not tried yet)

**Asked for:** Cloud becomes a sub-category of Games rather than its own tab, and Games gets these shelves, moved between with L1/R1: **All Games** (recently played), **Native** (native iOS games and apps), **Cloud** (all cloud games), **Switch**, **PS2**, **Wii** and **GameCube**. The console shelves are one per console: their games will all run in RewindBox once it's patched (Switch also has nx2apple games).

**First build, then simplified (Dec 11, 2026):** the first 9a build also had separate ARMSX2, MeloNX and Dolphin options and a "Paste a launch link" card. Since all console games will run in RewindBox, those were taken out again; the Add screen is back to RewindBox game, aimed at the shelf's console. (Found while doing it, in case it's ever needed: ARMSX2 2.6+ copies a `armsx2://launch?game=<file name>` link with hold a game › Copy Launch Link; MeloNX's `melonx://game` links aren't documented; DolphiniOS has none.)

**What was built (9a):**

- **Tabs:** Home · Games · Watch · Music · Browser. The Cloud tab is gone; its games are on Games › Cloud (and in All Games), with the same hero line (store, and how it will open).
- **Shelves:** All Games · Native · Cloud · Switch · PS2 · Wii · GameCube. A tile's shelf comes from what it is: a cloud game goes on Cloud, a game set to a console on that console's shelf, anything else on Native. RewindBox games go on their console's shelf; DS, 3DS, PSP and PS3 games only show in All Games. Every shelf is most recently played first. L1/R1 (or ↑/↓) move between them, wrapping around, and the pill row scrolls to keep the current one in view.
- **Looks:** box art on every shelf but Native (app icons). A tile without box art (an app on All Games) shows its icon whole, on a blurred copy of itself, instead of cropped. Empty shelves say how to fill them.
- **Adding, aimed at the shelf:** Y (or +) on Cloud opens Add › Cloud; on a console shelf, Add › **RewindBox game** showing just that console; on All Games and Native, Add › App Store.
  - **RewindBox game:** type the game's name and press A; the tile goes on that console's shelf (from All Games or Native, pick the console: Switch, PS2, Wii and GameCube first). It opens the game straight in RewindBox once your build has the DuoHome patch, until then RewindBox itself.
  - **Installed** from the Switch shelf: apps added there (nx2apple games) are set to Switch.
- **Home:** X on a game opens Games on its shelf (Cloud for a cloud game). The Recent Cloud Games row stays.
- Settings › Controls, the README and Settings › Cloud's wording match. (The Cloud wallpaper slot is kept so saved settings load, but isn't shown.)

**What to check on the Duo (9a):**

- L2/R2: five tabs, no Cloud. In Games, L1/R1 go All Games → Native → Cloud → Switch → PS2 → Wii → GameCube and around; in portrait the pills scroll so the current one shows.
- Each shelf holds what it should: your cloud games on Cloud, nx2apple games on Switch (set their Console to Switch with X if they aren't), apps and native games on Native, everything on All Games.
- On Cloud, the hero still says "GeForce NOW · Steam" and "Starts straight away in CloudGear", and A starts a Steam game.
- On PS2, Wii, GameCube or Switch, press Y: Add should open on RewindBox game with just that console. Type a game's name and press A; the tile should land on that shelf (and open RewindBox).
- Switch: Y, then L2/R2 to Installed, add an nx2apple game; it should land on Switch.
- Home: X on a recently played game opens Games on All Games; on a cloud game, on Cloud.

### 9b and 9c: Live TV (Xtream Codes) ✅ Done (tested on the Duo and merged, Dec 11, 2026; with the user's provider, Stream format must be HLS)

**As planned:**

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

**Asked for when building it (Dec 11, 2026):** the user's provider allows 4 streams at once, but a switch for it was wanted just in case. Its server address starts with `http`.

**What was built (9b: provider, channels, preview, full screen):**

- **Watch pills:** For You · Live TV · TV Guide, then All Movies · All Shows · Search, in a row along the top of Watch (they scroll sideways when they don't fit). ↑ from the top of the view below reaches them; ←/→, A, ↓/B. The library-scan and channel-load status sits beside them. Watch remembers the last pill. For You is the old Watch page (R3 still searches; X still refreshes).
- **Settings › Live TV:** server address, username, password (Keychain). Pasting an M3U or API link (`get.php?username=…&password=…`) fills in all three. **Sign in and load channels** checks the login (`player_api.php`), then loads `get_live_categories` and `get_live_streams` together; the list is cached (`livetv-channels.json`) and reloads twice a day or with X. An Account section shows status, expiry, streams allowed and formats. Also: **More than one stream at once** (on by default), **Stream format** (Automatic, MPEG-TS or HLS; Automatic is `.ts` unless the plan only allows HLS), clear favorites, clear recently watched.
- Xtream panels mix up types (IDs as numbers or strings, categories as strings, numbers or null), so responses are read leniently; `category_ids` lists are honoured as well as `category_id`. Plain `http` needs App Transport Security off: `NSAllowsArbitraryLoads` replaces `NSAllowsArbitraryLoadsInWebContent` (iOS ignores the first when the second is set), which also covers http channel logos and the Browser.
- **Live TV page:** a grid of categories (Favorites, Recently Watched, All Channels, then the provider's, with channel counts). A category opens its channel list: number, logo (or initials), name, what's on now with a progress bar and time left, a star for favorites and a speaker on the channel playing. Rows have a fixed height. ↑/↓, L1/R1 page by 8, ←/→ previous or next category, A watch, Y favorite (toast), X reload, B back to the grid.
- **Now and next** from `get_short_epg` (base64 titles and descriptions decoded; timestamps used, or the server's time zone when there are none), asked for as rows appear: newest first, three at a time, the queue capped, and each channel asked again when its current show ends.
- **Corner preview:** at the top left of the channel list (on top in portrait, in one layout so turning the phone doesn't restart it), the highlighted channel plays 0.8 seconds after you stop on it, with now and next and the description beside it. The live player draws its video over the slot the list reports, in the root view's coordinates.
- **Full screen:** A (or tapping the highlighted channel or the preview) grows the same video view to full screen, so the stream doesn't restart. ↑/↓ or L1/R1 step through the list you came from (wrapping), with a banner: logo, number, name, category, the time, now (with progress and description) and next. A shows the banner with Channels · Favorite · Audio · Subtitles · Fit (←/→, A); the banner hides after 5 seconds. X opens the channel list over the video (←/→ category, A switches, Y favorite). Y is the last channel. B shrinks back to the preview, landing on the channel you ended on. Audio and Subtitles use the Phase 4 track list; Fit / Fill / Stretch is shared with the video player.
- **Two streams (the switch on):** a new channel starts in a second player behind the picture, the old one goes quiet, and they swap once the new one plays; if the second stream fails or takes over 20 seconds, it retries with one. In the full-screen channel list, the highlighted channel previews (muted) in a small window after 0.9 seconds, and A swaps it in at once. **One stream (the switch off):** the old stream stops before the next opens, and the full-screen list has no preview.
- **Recovery:** a stream that drops or doesn't start within 25 seconds gets one quiet retry, then a "couldn't be played" card (A tries again, ↑/↓ another channel, B back). Going to the background stops the stream; coming back starts the same channel again, in the corner or full screen. Background music pauses while live TV plays.
- **Recently Watched:** a channel is added after 10 seconds full screen (up to 30). Favorites keep the order you added them.

**What was built (9c: TV Guide):**

- **The guide:** `xmltv.php` downloads to Caches in the background (gzipped files are unpacked) when it's missing or older than 8 hours, or with X, and is read again after a channel reload. It's read as a stream (`XMLParser` on an `InputStream`), keeping only channels in your list (`epg_channel_id`, matched without case) and shows from two hours ago to 36 hours ahead, descriptions cut at about 420 characters; times are parsed by hand (`20241211193000 +0000`). Now and next everywhere (Live TV lists, the banner, the full-screen list) use it, and `get_short_epg` covers channels it misses. Settings › Live TV shows when it was downloaded, has **Download the guide again**, and **Move guide times** (±12 hours) for guides in the wrong time zone.
- **TV Guide pill:** the corner preview (top left) and the highlighted show's channel, title, time ("in 2h 10m", "Tomorrow"), progress and description along the top; below, channels down the side and half-hour columns across (2½, 2 or 1½ hours wide by screen size) with a line at now. ←/→ move show by show through time (or half an hour where there's no guide), never before now (no catch-up yet), and the grid follows; ↑/↓ change channel and the preview follows; L1/R1 change category (it opens on the channel playing, or on Favorites when there are some); A watches full screen; Y favorites; B jumps back to now; X downloads the guide again.
- The pill reads **TV Guide** rather than "Guide", so it isn't confused with the Guide that Menu opens.
- The corner preview belongs to the view that started it, so switching between Live TV and the TV Guide never stops the new one (SwiftUI can deliver the new view's appear before the old one's disappear).

**What to check on the Duo (9b and 9c):** (with the user's provider, set Stream format to HLS first: MPEG-TS streams don't play, see Test results)

- Settings › Live TV: paste your M3U link into the server box (or type the `http://…` address, username and password), then **Sign in and load channels**. The message should give a channel count, and Account should show Active, the expiry and "Up to 4" streams.
- Watch: ↑ from the top reaches the pills. ←/→ and A switch between For You, Live TV and TV Guide; For You works as before (rows, Show all, R3 search, All Movies and All Shows from the pills).
- Live TV: the grid starts with Favorites, Recently Watched and All Channels. Open a category: logos, what's on now and progress bars (they fill in as you scroll; faster once the TV Guide has downloaded).
- Preview: stop on a channel and it plays at the top left with sound after a moment. Hold ↓ through the list: it shouldn't start each channel on the way. Turn the phone: it keeps playing.
- A: the preview grows to full screen without restarting. ↑/↓ change channel: the old picture should stay until the new one plays, with the banner. Y goes back to the last channel. B shrinks back to the preview, on the channel you ended on.
- In full screen, A then ←/→: Audio, Subtitles, Fit and Favorite all work. X: the channel list over the video; ←/→ change category; stop on a channel and it previews in a small window; A switches to it straight away.
- Y on a channel adds it to Favorites; watch one for 10 seconds full screen and it's in Recently Watched.
- Turn **More than one stream at once** off: changing channel still works (with a short black gap), and the full-screen list has no preview window.
- TV Guide: the guide downloads (status next to the pills), then shows sit in half-hour columns with a line at now. ←/→ through time, ↑/↓ through channels (the preview follows), L1/R1 categories, B back to now, A watches. If what's on now is off by hours, try Settings › Live TV › Move guide times.
- Lock the phone or switch apps while watching, then come back: the same channel starts again.
- A TorBox movie still plays normally, with Fit/Fill/Stretch and the Audio/Subtitles lists (that code was shared with Live TV).

## Phase 10: Quad box and offline movies and shows ✅ Done (tested and merged, Dec 11, 2026): 10b working; 10a working, with two fixes merged before their second test (see "Fixes after the first test")

Two parts, both built on the `phase-10` branch: **10a**, an experimental quad box for Live TV (asked for on Dec 11, 2026, for sports), then **10b**, offline movies and shows. Both build on GitHub Actions; the PR to main waits for testing on the Duo.

### 10a: Quad box (experimental)

**As planned:**

Up to four live channels on screen at once, for watching several games together. The user's plan allows 4 streams.

- **Streams setting:** the **More than one stream at once** switch becomes **Streams at once: 1 to 4**. It defaults to 2 for anyone who had the switch on, and the Account section's number is shown next to it. The quad box gets as many boxes as that allows. Everything 9b does with two streams (the next channel starting behind the picture, the preview in the full-screen channel list) keeps working with 2 or more.
- **Opening it:**
  - **Quad box** in the full-screen banner (A, then ←/→).
  - The channel you're watching goes in the first box, and the channel list opens for the next one.
  - It also reopens your last quad box, with the same channels.
- **Layouts:**
  - **2×2**: four equal boxes.
  - **1 + 3**: one big box with three small ones down the side.
  - **Side by side** for two channels.
  - Each box keeps 16:9, centered, so the inner display may show thin bars.
- **Controls:**
  - The d-pad moves between boxes. The highlighted box has a ring, its channel's name and what's on, and **the only sound**; the others are muted.
  - **A**: that box full screen, and A again back to the quad box.
  - **X**: the channel list to put a channel in that box.
  - **L1/R1**: change that box's channel.
  - **Y**: swap it into the big box (1 + 3).
  - **R3**: change the layout.
  - **B**: leave the quad box for normal full screen on the highlighted channel.
- **Building it:**
  - The live player grows from two VLC players to a pool of four, each with its own video view and its own stream.
  - Small boxes get a shorter buffer and Fit.
  - A box that fails shows "couldn't be played" in place without touching the others. That's likely when the plan is at its limit because another device is watching.
- **Experimental, because:**
  - Four streams decoding at once may be too much. Hardware decoders have limits, and the phone may get hot and the battery drain fast.
  - Data use is about four times one channel, roughly 3–8 Mbps per HD stream.
  - The first build will say in the banner if the phone drops frames or a stream stalls. If 4 is too many, the setting can be turned down to 3 or 2.

**What was built (10a):**

- **Streams at once** (Settings › Live TV › Playback): a 1–4 stepper with "· your plan: N" beside it. The old switch carries over (on → 2, off → 1; 2 for new installs). The footer explains each setting and warns when it's above the plan's limit. Everything that used "two streams" now means "2 or more".
- **The pool:** `LivePlayer` keeps four VLC players. The picture and the stream starting behind it (or the full-screen list's preview) are tracked by index, so after the quad box any two of the four can play those parts.
- **Quad box** in the full-screen banner (Channels · **Quad box** · Favorite · Audio · Subtitles · Fit; on narrow screens the banner's buttons shrink to icons, with the highlighted one named). The channel on screen keeps playing in the first box without reconnecting. The other boxes get the channels from the last quad box (saved with its layout and highlighted box); with none, the channel list opens for box 2, starting just after the channel you were watching, and after each pick it moves on to the next empty box (B stops). With Streams at once at 1, it says the quad box needs 2 or more.
- **Layouts** (R3, or the button at the top right): **2×2** (with 3 streams, a grid of three), **1 + 3** (one big box, the rest a third of its size down the side; with 2 streams, one big and one small) and **Side by side** (two boxes). Every box is 16:9 and the arrangement is centered; in portrait the grid becomes a column and 1 + 3 puts the small boxes underneath. Boxes a smaller layout puts away stop their streams but keep their channels for the next bigger layout. Changes animate; the box's video moves with it.
- **Controls:** the d-pad moves to the nearest box in that direction. The highlighted box has a ring and the sound; captions (speaker, logo, channel, what's on) show on every box for 5 seconds after any press, and on a box whose channel is changing. A on a box: full screen (A or B back), or "try again" on a box that couldn't play, or the channel list on an empty one. X: the channel list for that box (a channel already in another box swaps places instead of opening twice). L1/R1: that box's previous or next channel in the list you came from, skipping channels in other boxes; it starts 0.7 seconds after the last press, so stepping doesn't open a stream for every channel. Y: swap into the first box. B: normal full screen on that channel (the other streams stop). Menu shows or hides the captions. In the box made full screen, ↑/↓ or L1/R1 change its channel and the Fit setting applies. Touch: tap a box to highlight it, tap again for full screen; Layout and Close buttons at the top right.
- **Streams:** boxes use a 1-second buffer (full screen uses 1.5). Changing a box's channel starts the new one behind the old picture when a connection is spare (a two-box layout on a four-stream plan), otherwise stops the old one first. A box that drops or doesn't start within 25 seconds retries twice, 3 then 6 seconds later (at the plan's limit the provider can take a moment to let go of the old stream), then shows "Couldn't play" in place.
- **Warnings and data:** every 2 seconds each box's VLC counters (pictures shown and lost, bytes read) are checked. More than 5% of frames lost reads **Dropping frames**, nothing new on screen for 2 seconds reads **Stalled** (radio channels never do); both stay up 6 seconds and show on the box and in a line at the top ("Box 3 dropping frames · fewer boxes may help (R3)"). The phone's temperature (iOS thermal state) shows in the status bar when warm and at the top when hot. The status bar at the bottom shows the layout, how many boxes are playing and the total Mbps.
- **Background:** going to the background stops every stream; coming back reopens the quad box as it was.
- A channel counts as Recently Watched after 10 seconds with the sound in the quad box.

**First test (Dec 11, 2026):** everything passed except two things. **L1/R1 did nothing** on a box, though ↑/↓ worked in a box made full screen. In the 20-minute run with four boxes, **one or two boxes kept freezing**, with a warning showing, while the rest played. Not tried yet: a fifth stream from another device, and the banner in portrait full screen.

**Fixes after the first test (built on `phase-10`):**

- **L1/R1:** stepping skips channels already in other boxes, so with a short list (four favorites, all on screen) there was nothing to step to, and it did nothing without saying so. Now, when the list you came from has nothing else left, it steps through the box channel's own category, then All Channels. If there's still nothing, it says "No other channel to change to" (or "Press X to pick a channel" on an empty box). The channel you're stepping to now shows as a card in the middle of the box (logo, name, what's on), not just in the small caption.
- **Freezing boxes:** boxes buffer **3 seconds** instead of 1. A box whose picture stands still for 8 seconds starts again by itself with a **6-second** buffer, and says "Froze: restarted with a longer buffer" for a few seconds. A box keeps the longer buffer until its channel changes.

**Second test (10a fixes):**

- On a box, press R1 three times in a row, slowly, then stop: the card in the middle of the box shows each channel, and the last one starts. Then try it with your four favorites in the boxes and the list from Favorites: it should move on to the channel's category instead of doing nothing.
- Run four boxes for 20 minutes again: do boxes still freeze? When one does, does it come back by itself with the "restarted with a longer buffer" note? Do channels take a little longer to start (expected: about 2 seconds more)?

**What to check on the Duo (10a):** (Settings › Live TV: Stream format HLS, then set **Streams at once** to 4)

- Settings › Live TV: Streams at once shows "2 · your plan: 4" after updating (the old switch was on); step it to 4.
- Four sports channels in **2×2**: full screen on a channel, A, → to Quad box, A. The channel keeps playing in box 1 and the channel list opens for box 2; pick three channels in a row (it moves on to box 3 and 4 by itself). Do all four play?
- **1 + 3** (R3): the boxes move without restarting. Y on a small box swaps it into the big one.
- **Sound:** move between boxes with the d-pad; only the highlighted box is heard, and it follows the ring.
- **A** on a box: it goes full screen (others keep playing hidden); A again comes back. B in the quad box: normal full screen on that channel.
- **Changing a box's channel:** L1/R1 a few times quickly, then stop: only the last channel starts. X opens the list for that box.
- **Heat and smoothness:** leave four boxes running for 20 minutes. Does a "dropping frames", "stalled" or "phone is hot" warning appear? How warm does the phone get, and how fast does the battery drop? What does the status bar say for Mbps?
- **A fifth stream:** with four boxes playing, start a channel on another device or app. What happens to the boxes (and to the other device)? Then change a box's channel: does it come back after its retries, or say "Couldn't play"?
- Lock the phone or switch apps, then come back: the quad box reopens with the same channels and layout. Leave it, then open Quad box again later: your last channels come back.
- Portrait: the 2×2 becomes a column, 1 + 3 puts the small boxes underneath.
- Normal Live TV still works with Streams at once at 2 (channel changes swap without a black gap, the full-screen list previews), and at 1 (no quad box; it says so).

### 10b: Offline movies and shows

**As planned:**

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

**What was built (10b):**

- **Downloads** (`Media/Downloads.swift`): one background `URLSession` (`com.duohome.app.downloads`, two files at a time) with the file's WebDAV path on each task, so downloads still running from an earlier launch are found again. The link is the CDN address TorBox redirects to (or the WebDAV address with the login in a header, if it doesn't redirect). Files go to Application Support › DuoHome › Downloads, left out of iCloud backups, and the list is saved in `downloads.json`. An app delegate hands iOS's "background downloads finished" wake-up to the session.
- **Dropped connections:** a download that stops with resume data keeps it and tries again 15, 30, 45, 60 and 60 seconds later, carrying on where it stopped; after five tries it reads "Didn't finish" (X or a tap carries on). A resumed link that has expired (401/403/404/410) starts over with a new link. Downloads cut off while DuoHome wasn't running start again when it opens. Pause keeps the resume data.
- **Space:** a download (or a season) that would leave less than 1 GB free doesn't start, with a message saying how much it needs and how much is free.
- **Movie pages:** **Download · 2.4 GB** next to Play (X with a controller): Waiting → Downloading 34% → Downloaded; X or the button pauses ("Paused 34%") and carries on; a trash button (or Y twice within 3 seconds) removes it. A hint line under the buttons says X Download · Y Y Remove download.
- **Show pages:** **Download season · 12 GB** after the season pills (X on the Play button does the same): the season's episodes that aren't saved start (paused ones carry on); if they're all on their way, X pauses them; the button reads "Downloading 3 of 10 · 34%" or "Season downloaded", and a trash button removes the season's downloads. X on a highlighted episode downloads or pauses just that one; press and hold an episode for Download / Remove by touch. Each episode row shows a ring while downloading, a pause sign, a warning, or a filled arrow once saved.
- **Versions:** Settings › Downloads › **Version to download** (Best quality, the biggest file, by default; or Smallest file) picks the copy Download saves; once one copy is saved or on its way, that's the one. Each copy in the Versions list has its own download button and mark.
- **Playing:** the downloaded copy is used whenever there is one (`playableURL`), so it plays with no connection. Play on a movie picks a downloaded copy first; resuming a version that isn't downloaded switches to the downloaded one at the same point.
- **The Downloads row** in Watch, after Continue Watching: titles with downloads, newest download first. Every poster in the rows gets a small corner mark: a ring with progress while downloading, a filled arrow when everything is saved, a pause sign when paused.
- **Offline art:** downloading saves the title's poster (w342), backdrop (w1280 and w780), logo (w500) and the downloaded episodes' stills (w300). `TMDBImage.url` hands out the saved copy whenever there is one (any size of the same picture if the exact one isn't saved), so every image in the app uses it. Removing a title's last download deletes its art.
- **Leaving TorBox:** a rescan keeps downloaded files (and their titles and episodes) in the library even if they're gone from TorBox.
- **Settings › Watch › Downloads:** space used and free, Wi-Fi only (on by default; applies to downloads that start or carry on after the change), version to download, every download with its progress (tap to pause or carry on, swipe to remove) and Remove all downloads.

**What to check on the Duo (10b):**

- A movie's page shows **Download · size** next to Play. Press X: it reads Downloading with a percentage that goes up. Settings › Watch › Downloads lists it with progress.
- **Background:** switch to another app, then lock the phone for a few minutes. Come back: did it keep going (or finish)?
- **Dropped connection:** turn on Airplane Mode in the middle of a download, wait a bit, turn it off. Does it carry on from where it was (not from 0)?
- **Offline:** once it's downloaded, turn on Airplane Mode and play it from its page and from the Downloads row. The poster, backdrop and logo should all show.
- **A show:** on its page, press X on the Play button: the season downloads (two at a time). X on one episode downloads just that one. Rings on the episodes, then filled arrows. Play an episode offline; the next episode plays too if it's downloaded.
- **Pause and remove:** X on a downloading title pauses it (Paused 34%), X again carries on. Y twice removes it (the first Y says how much space it frees). The trash button asks first.
- **Versions:** on a movie with more than one copy, Settings › Downloads › Version to download › Smallest file, then Download: it should save the smallest. Or use a copy's own download button in Versions.
- **The Downloads row** sits after Continue Watching; posters with downloads have a corner mark everywhere in Watch.
- **Wi-Fi only:** on by default; on cellular, a new download should wait for Wi-Fi.
- **Space:** Settings › Downloads shows space used and free; a 4K remux bigger than your free space should say there isn't room.
- Normal streaming of a title you haven't downloaded still works, with Fit/Fill/Stretch and the Audio/Subtitles lists.

## Phases 11 and 12, built together ✅ Merged (Dec 11, 2026): downloads in the Guide and Letterboxd tested and working; Smart Home waits for HomeKit (hidden until then)

The user chose (Dec 11, 2026) to build Phase 11 (Smart Home) and Phase 12 (Letterboxd) in the same round, plus **downloads in the Guide** (below). Phase 11 starts with its quick HomeKit test; if that test shows sideloading drops the HomeKit entitlement, the Smart Home tab waits and the rest goes ahead. If everything doesn't fit in one session, the order is: downloads in the Guide, then Letterboxd, then Smart Home.

**How it went:** all three were built, in that order, on the `phase-11` branch, and build on GitHub Actions. The HomeKit test can only run on the Duo (no device here), so it ships in the same build as the Smart Home tab instead of before it: **Settings › Smart Home › HomeKit check**. If it shows the entitlement was dropped, the tab only shows that result and the rest of the build is unaffected. To give the entitlement a chance, the build now signs `DuoHome.ipa` ad hoc with it, and publishes the unsigned app as `DuoHome-without-HomeKit.ipa` in case a sideloading tool refuses the first.

**What to check on the Duo (Phases 11 and 12):**

- **Install:** `DuoHome.ipa` from Releases › latest. Does your sideloading tool install it? If it refuses (an error about HomeKit or entitlements), install `DuoHome-without-HomeKit.ipa` instead and note which tool and error.
- **HomeKit check (do this first):** Settings › Smart Home › **Connect to Apple Home**. Allow access when iOS asks. What do the four lines say (Signed with HomeKit, Profile allows HomeKit, HomeKit access, Homes) and the line at the bottom? "HomeKit works: 1 home, N accessories" means the rest of the Smart Home checks can go ahead.
- **Downloads in the Guide:** start a movie download, then press Menu: the card is on top with the poster, title, a moving bar, the percentage and "Working out time left…", then "About N min left" within a few seconds. ↑↓ reach it (the Guide still opens on its first tab row). A opens the movie's page. Download a season: "Season 2: 1 of 10" and so on. With two titles downloading, both show; with three, "+1 more". Pause everything: the card goes away (with the Guide open, the highlight stays on the same row). Airplane Mode in the middle: "Waiting for a connection…" after about 20 seconds.
- **Letterboxd feed:** Settings › Watch › Letterboxd: the username is AChawluk and "Feed last read" is recent ("Read 50 diary entries"). Open a movie you logged recently (Disclosure Day, or The Hunger Games: Sunrise on the Reaping if they're in your library): the info line ends "You ★★★" and the line under it says "Watched Dec 7, 2026 · Letterboxd".
- **Letterboxd export:** export your data on letterboxd.com, save the ZIP to Files, and Import it in Settings › Watch › Letterboxd. The summary gives counts of films, ratings, diary films and likes, then "Matching with TMDB…" counts up and ends with how many matched. Older movies in your library now show your stars, hearts on ones you liked, and their last watched date. Do any look wrong (the wrong film, or a rating that changed later)? The "Not found on TMDB" list shows what didn't match.
- **Open on Letterboxd:** on a movie's page, → from Play highlights the button (and the hint line shows "→ Letterboxd"); A opens the film: in the Letterboxd app if it's installed, otherwise a new Browser tab on the film's page. Touch the button too.
- **Smart Home tab** (if the check worked): L2/R2 reach it between Music and Browser, and the Guide lists it. Pills: Scenes, your rooms, Cameras; L1/R1 move between them. In a room with WiZ bulbs: A turns one on and off, ←/→ dim it in 10% steps (the bar and "On · 60%" follow), dimming an off bulb turns it on. The panel shows the highlighted tile bigger; drag its slider by touch. Do the bulbs answer quickly?
- **Scenes:** A on a scene runs it ("Running …"); the panel lists what it changes.
- **Cameras:** the Cameras pill (Blink cameras through Scrypted): the panel shows a snapshot with its time. A opens it live and full screen; how long until the picture shows? ←/→ switch cameras, Y turns sound on, B closes. Does background music pause and come back?
- **Movie mode:** make two scenes in the Home app (say "Movie": lights dimmed, and "Movie over"). Settings › Smart Home › Movie mode: turn it on and pick them. Play a movie: the first scene runs; close the player: the second runs about 6 seconds later. Play an episode through to the next one: the lights shouldn't change in between. Live TV full screen does the same (turn "Live TV full screen counts too" off to stop that).
- Everything else still works: the Watch rows and pages, downloads, Live TV, the Browser.

**First test on the Duo (Dec 11, 2026):** downloads in the Guide and Letterboxd worked. The HomeKit check said **Signed with HomeKit: No** and **Profile allows HomeKit: No**, with HomeKit access Allowed: the sideloading tool dropped the entitlement, so, as planned, the Smart Home tab waits and the rest goes ahead.

- **What changed after the test:** the Smart Home tab is now hidden (from L2/R2, the tab pills and the Guide) when this copy's signature plainly lacks HomeKit; Settings › Smart Home › HomeKit check stays, and points to Impactor.
- **Next try for HomeKit:** install `DuoHome.ipa` with **Impactor** (github.com/claration/Impactor) from the Windows laptop over USB. Impactor reads the app's entitlements and asks Apple to turn on every capability they name on the App ID, skipping only a short list of ones free accounts can't have (HomeKit isn't on it; checked in its source, `plume_core/src/developer/v1/capabilities.rs`). Apple's capability table lists HomeKit for free Apple Developer accounts too. Then run the HomeKit check again: both lines should say Yes, and the tab appears. SideStore and Sideloadly don't ask for HomeKit (NX2Apple's notes on entitlements say the same for the memory entitlement).
- **If that doesn't work either:** Xcode on the Mac mini with your Apple ID (Personal Team) can sign it with HomeKit. Without HomeKit at all, a later version could reach the WiZ bulbs directly on the local network and run Apple Home scenes through Shortcuts, with no entitlement; cameras would need Scrypted's own web view.

### Downloads in the Guide (asked for Dec 11, 2026)

While a movie or episode is downloading, the Guide (Menu) shows a **current downloads** card at the top, above the Apple Music Now Playing card. It only shows while something is actively downloading; when nothing is, it's gone.

- **What it shows:** the title that's downloading (with the episode, like "Severance · S2:E4"), a **progress bar**, the percentage, and **how much longer** it will take ("About 12 min left"), worked out from the download speed over the last little while (shown as "Working out time left…" until there's enough to go on). With more than one downloading, it shows the first two and "+3 more", or the season ("Season 2: 4 of 10").
- **Where it sits:** first in the Guide, above Now Playing. Like Now Playing, it's one ↑ away from where the Guide opens (the first "Go to" row), so it never gets in the way of moving between tabs.
- **Controller:** A on the card opens the downloading title's page (where X pauses or carries on); with several, the first one's page. Settings › Watch › Downloads has the full list.
- **Building it:** `Downloads` keeps a rolling download speed (bytes over the last ~30 seconds) for each active download and overall, for the time left. A new `GuideRow.downloads` sits before `.nowPlaying`, shown only while any item is `.downloading` (waiting or paused ones don't count); the root keeps the same row highlighted when the card comes or goes, as it does for Now Playing.

**What was built:**

- **Speed:** `Downloads` records (time, bytes) readings for each download as progress comes in (about twice a second) and keeps the last 30 seconds. The speed counts quiet time since the last reading, so a stall slows the estimate instead of freezing it. It needs 5 seconds of readings first ("Working out time left…"); nothing new for 20 seconds reads "Waiting for a connection…".
- **Groups:** a movie is its own line; a show's episodes downloading from one season are one line ("Severance", "Season 2: 4 of 10", counting episodes from that season saved since the batch started), and one episode alone reads "Severance · S2:E4" with the episode's name under it. Time left is the bytes left over the group's combined speed (two files download at a time). Lines are in the order they started; the first two show, then "+N more".
- **The card:** poster, title, detail line, a progress bar, "34% · About 12 min left" (to the nearest 5 minutes past an hour). It ticks every second. Its group header reads "Downloading".
- **The root:** a `downloadsActive` flag, fed from `Downloads.$items` (only when something starts or stops downloading, so progress doesn't redraw the root). When rows come or go with the Guide open, the highlight stays on the same row (or, if the highlighted card went away, the row that took its place); this replaced the Now Playing-only adjustment. A, or tapping the card, closes the Guide and opens the first title's page.

## Phase 11: Smart Home ✅ Built and merged with Phase 12 (Dec 11, 2026); waiting for HomeKit (the first install dropped the entitlement; next: Impactor)

A tab for the apartment's Apple Home setup, driven by the controller. (Needs a name that doesn't clash with the Home tab: "Rooms" or "Smart Home".)

- **Quick test first:** HomeKit needs the `com.apple.developer.homekit` entitlement, and sideloading has to keep it when signing. Build a tiny test that lists homes and accessories before building the tab.
- **Content:**
  - Rooms and accessories as glass tiles. That includes the WiZ bulbs, with A toggling and ←/→ dimming.
  - Scenes, and camera tiles: Scrypted/Blink cameras in Apple Home, through HomeKit's live camera view.
- **Movie mode:** a scene that runs automatically when something starts playing in Watch (for example, dim the lights), and another when it stops. Each can be picked or turned off in Settings.

**Decided when building (Dec 11, 2026):** the tab is named **Smart Home** (the user's choice), between Music and Browser. The quick test is in the same build as the tab, since it can only run on the Duo (see "How it went" above).

**What was built:**

- **Signing:** `Support/DuoHome.entitlements` (HomeKit) is set as the project's entitlements, and `scripts/ci-build.sh` now ad hoc signs the app with it (anything nested first) after the SDK patch: that's `DuoHome.ipa`. The unsigned app, as before, is also zipped as `DuoHome-without-HomeKit.ipa`, and the workflow publishes both. Checked in the build log: the signature carries `com.apple.developer.homekit`. `NSHomeKitUsageDescription` is in the Info.plist.
- **HomeKit check** (Settings › Smart Home): whether the running app's signature has the entitlement (Security's `SecTaskCopyValueForEntitlement`, found at run time), whether the provisioning profile the sideloading tool embedded (`embedded.mobileprovision`) allows it, with the profile's name, team and expiry, HomeKit permission, and each home's rooms, accessories, scenes and cameras, then a one-line verdict. HomeKit isn't started when the signature plainly lacks the entitlement (the tab says why, with a "Try anyway" button).
- **The tab:** HomeKit starts (and iOS asks permission) the first time Smart Home opens. Pills: Scenes (Apple's built-in ones first, automation-owned ones hidden), each room with something in it (the default room last), and Cameras. One tile per supported service: lights, switches, outlets, fans and air purifiers, blinds, thermostats and heater-coolers, locks, garage doors, and temperature, humidity, light, motion, occupancy, contact, leak, smoke, CO and air quality sensors; cameras get their own tile. Accessories with one service use the accessory's name, others each service's name, minus the room's name. Unreachable ones are dimmed ("No response").
- **Controls:** ↑/↓ move, A toggles (power, a fan's Active, a blind 0/100; runs a scene; opens a camera), ←/→ change brightness, fan speed or blind position by a tenth of the range, or a thermostat by half a degree (from the characteristic's own min, max and step). Values show straight away and are written after 0.18 seconds of no presses, so a run of presses is one write. Locks and garage doors are read-only ("Open the Home app…"). X reads every value again; Y switches homes. Every value is read when the home loads and HomeKit notifications keep tiles live.
- **Panel:** the highlighted tile big (icon, name, room and state), a touch slider for anything ←/→ can change, a scene's accessories (from its write actions), or a camera's latest snapshot (a new one asked for at most every 20 seconds).
- **Cameras:** A opens a full-screen live view (`HMCameraView` on the camera's stream), muted to start; ←/→ switch cameras, Y sound, B closes; background music pauses. A stream that stops says why, with Try again.
- **Movie mode** (Settings › Smart Home): on/off, a scene for "starts playing" and one for "stops", and "Live TV full screen counts too" (on by default). The video player and Live TV full screen (or the quad box) report playing; the start scene runs once per stretch of watching, and the stop scene 6 seconds after the last one stops, cancelled if something starts again. If movie mode is set up, HomeKit starts at launch so scenes can run right away.
- **Tabs:** `AppSection.smartHome` keeps the old raw values (it's new at the end) and a custom `allCases` puts it before the Browser. It has its own wallpaper slot, starting from Home's.

## Phase 12: Letterboxd ✅ Done (tested and merged, Dec 11, 2026)

The user rates movies on Letterboxd. Their own rating goes on movie pages, and a button opens the film on Letterboxd for the community average.

- **Your rating on movie pages:** your stars (★★★½) next to the TMDB rating in the info line, and when you last logged it ("Watched Mar 3, 2026"), with a heart if the export says you liked it. Movies only.
- **Where your ratings come from:**
  - **Your RSS feed**, for anything new: `letterboxd.com/<username>/rss/` lists your latest diary entries (about the last 50) with your rating, watched date, rewatch flag and the film's **TMDB ID** (`tmdb:movieId`), so it matches the library exactly. DuoHome reads it on launch and every few hours, and keeps what it has seen, so ratings build up over time.
  - **A one-time import of your Letterboxd export** (letterboxd.com › Settings › Data › Export your data), for everything older. The export is a ZIP; the Files app unzips it, then pick `ratings.csv` (plus `diary.csv` for watch dates and the likes file for hearts) in Settings › Letterboxd. Those files have no TMDB IDs, only name, year and Letterboxd link, so they're matched to the library by title and year (TMDB search for the rest), with a count of any that didn't match.
  - Newer wins: an RSS entry replaces an imported rating for the same film.
- **"Open on Letterboxd"** on movie pages, for the average score: Letterboxd's API is by application only, so DuoHome doesn't fetch the average itself. The button opens `letterboxd.com/tmdb/<TMDB ID>/`, which Letterboxd sends on to the film's page (in the Letterboxd app if it's installed, otherwise in DuoHome's Browser). With a controller, → from Play reaches it.
- **Settings › Letterboxd:** your username, the import, when the feed was last read, and how many films have a rating.
- **Maybe later:** Watch rows from your ratings ("Your 5 Stars", "Liked on Letterboxd", "Rated Below 2½"), and showing the average on the page itself by reading it from the film's public page (no API, so it could break when Letterboxd changes its site).

**Checked when building (Dec 11, 2026):** the user's feed (`letterboxd.com/AChawluk/rss/`) has 50 diary entries, each with `letterboxd:watchedDate`, `letterboxd:rewatch`, `letterboxd:filmTitle`, `letterboxd:filmYear`, `letterboxd:memberRating`, `letterboxd:memberLike` and `tmdb:movieId`, and no lists. `letterboxd.com/tmdb/<TMDB ID>/` goes to the film's page (checked with Disclosure Day, TMDB 1275779), and that page names the Letterboxd app.

**What was built:**

- **The store** (`Letterboxd/Letterboxd.swift`): your feed entries by TMDB ID, the export by title and year, and the export's matches to TMDB IDs, saved in `letterboxd.json`. Each film keeps its rating with when it was set, the last watched day (and rewatch), and the like with when it was set; merging keeps the newer of each, so a feed entry beats an older export rating and the other way round.
- **The feed** is read on launch and every 3 hours while DuoHome is open (Settings › Read my feed now too). The username starts as **AChawluk**. Entries from someone else's feed are only replaced once a different username's feed is actually read, so editing the field loses nothing.
- **The import** takes the export's **ZIP itself** (a small ZIP reader, `ZipReader.swift`, using Apple's Compression), its unzipped folder, or the CSV files: `ratings.csv` (current ratings), `diary.csv` (watched days, rewatches, and a rating for a film missing from ratings.csv) and `likes/films.csv` (hearts). Lists, reviews, watched.csv and deleted entries are skipped. CSV fields with commas, quotes and line breaks are read properly.
- **Matching:** titles are compared lowercased with accents and punctuation dropped and "&" as "and". First your library (the year, or a year either side), then a TMDB search (`/search/movie` with the year), one at a time with a short pause, saved every 25. Settings shows progress, how many matched, a "Not found on TMDB" list, and Match again for any left by a dropped connection.
- **Movie pages:** "You ★★★½ ♥" after the TMDB rating in the info line, and "Watched Mar 3, 2026 (rewatch) · Letterboxd" under it. **Open on Letterboxd** next to Play (shorter label when space is tight): it tries the Letterboxd app (a universal link only), and otherwise opens a new tab in DuoHome's Browser, closing the page and switching to the Browser. With a controller, → from Play reaches it (← back), A opens, and the hint line says "→ Letterboxd".
- **Settings › Watch › Letterboxd:** username, feed status, the import, matching, films with a rating and rated movies in your library, and Clear.

## Phase 13: Store ✅ Done (tested and merged, Dec 12, 2026), with its two follow-ups (bigger art, links stay in DuoHome)

Asked for on Dec 11, 2026: a Store page for finding new games to play with a controller. It covers App Store games that work with controllers and fit the iPhone Duo's screen, and Steam games that play on GeForce NOW. You can browse sections (categories, sales), search, filter and sort each store by genre, rating, price and more, and open a page for each game. DuoHome doesn't sell anything: purchases happen in Apple's App Store screen or on Steam's site.

**How it went:** everything in the plan below was built on the `phase-13` branch, in the plan's order (the tab, App Store, Steam on GeForce NOW, game pages, then Wishlist, Settings and the error cards), and it builds on GitHub Actions. Three more quick checks ran first on the `store-probe` branch (rounds 5 to 7), for the exact shapes the app reads; what they found is in "What changed while building".

**First Duo test (Dec 12, 2026):** everything looked and ran right. Two follow-ups went onto the same branch before merging:

- **Bigger art in the Store:** row cards about 45% bigger (App Store icons a quarter of the screen's height, Steam art a little bigger than Watch's posters), with a shorter hero to make room; bigger cards in Show all and search too.
- **Links stay in DuoHome:** Open on Letterboxd, Buy on Steam, the App Store page button (it was Open in App Store) and links in the Discord panel open in DuoHome's Browser, never Safari or another app. The Browser also stops pages being handed to an app that claims their address (WebKit's "allow without trying app link" policy), sends App Store links to Apple's sheet inside DuoHome, and doesn't open links meant for other apps (`steam://`, `letterboxd://`, `mailto:`), showing a toast instead. Tiles, CloudGear, the Discord app button and Open in Safari still open their apps, since that's what they're for.

**What to check on the Duo (follow-ups):** the Store's rows, Show all and search with the bigger art (in landscape and portrait); Open on Letterboxd with the Letterboxd app installed (it should stay in the Browser); Buy on Steam with the Steam app installed, then a link to another game on that page; a game's App Store page button; a link in Discord to an outside site; an "Open in app" button on Steam's or Letterboxd's site (a toast, nothing opens).

**What to check on the Duo (Phase 13):**

- **The tab:** L2/R2 go Home · Games · **Store** · Watch · Music · Browser, and the Guide lists Store. It opens on App Store; L1/R1 switch to Steam on GeForce NOW and back. ↑ from the first row reaches the pills (App Store · Steam on GeForce NOW · Search · Wishlist).
- **App Store first load:** how long until the rows show ("Reading the App Store…" next to the pills)? Great With Controllers comes first, then Great Games on iPhone Duo, Top Free, Top Paid, Top Grossing, New Games We Love, New Games, Apple Arcade, Apple's other Games-page rows, then the categories.
- **Controller checks:** "Checking N for controllers" next to the pills and "checking N for controller support" by a row's name; the rows fill with controller games as checks finish. How long does a row like Top Paid take? Cards have a controller mark; Duo picks have a phone mark.
- **Category rows:** scroll down to Action, Racing…: each loads as you get near ("Loading…"), then fills. A row with no controller games disappears once it's checked (unless it's the one you're on).
- **Known games:** Asphalt Legends (Controller, Mentions iPhone Duo), Balatro (Controller), Stardew Valley and Genshin Impact (no controller: not in rows; search them and open the page: "Not listed on the App Store page").
- **Show all:** the last card in a row. X sorts, L1/R1 pick a category, ≡ opens Filters (Controller › Everything shows the rest). Price, rating and iPhone Duo filters do what they say?
- **Game page (App Store):** A on a game. Get opens Apple's App Store sheet (touch to buy or download; B closes it, and swiping it down shouldn't leave the controller stuck). Add to Games adds a Native tile with the App Store icon, then box art; once the game is installed the button says Play and opens it. App Store page (in the Browser). ↓ to the screenshots, A shows one full screen.
- **Steam on GeForce NOW:** first load reads 8 batches ("Reading Steam prices… 3 of 8"). On Sale has discounts (biggest first, "-50%" on the card), then Top Sellers, New Releases, Free to Play, Great With a Controller and the genre rows. New on GeForce NOW is empty the first time (it starts counting now).
- **Game page (Steam):** Play in CloudGear on a game you own (Phasmophobia) starts it in one press. Add to Cloud adds a Cloud tile (then "In Cloud"). Buy on Steam opens its Steam page in the Browser. Description and screenshots load.
- **Search:** R3 or the pill. App Store: "balatro"; Steam: "hades" (matches as you type). X opens the results as a grid with filters.
- **Wishlist:** Y on any game ("Added … to your Wishlist"); the pill shows a count and opens both stores' wished games; each store gets a Your Wishlist row. Prices are checked once a day; a drop shows as a toast (hard to test on purpose: look again in a day or two).
- **Settings › Store:** change the country (rows reload with that country's prices), turn off Show only controller games (rows show everything), add your SteamID and a Steam Web API key and tap Check my library ("Found N games"; an In Your Library row and "In your library" marks). Clear the store caches.
- **When a store is down:** Airplane Mode, then Settings › Store › Clear the store caches and open the Store: an error card with Try again, and the other store's card says the same thing independently.
- Everything else still works: Games, Watch, Live TV, Music, the Browser, the Guide.

**What changed while building:**

- **Controller checks read about 55 KB, not the whole 1 MB page.** The product page's info row ("… Developer · Controller · Language · Size") comes early in the page, so the check stops as soon as it sees Controller, or Language or Size without it (checked: Controller at about 51 KB on Asphalt Legends, Language at about 49 KB on Stardew Valley). Pages in another language read on to the page's data (`"key":"controller"`). Three checks run at a time; the focused row goes first.
- **Rows fill as checks come in, and only nearby rows are checked** (the row you're on and the next two, 60 games each); Show all checks the rest of its row. A row with no controller games is hidden once its checks are done.
- **Apple Arcade:** Apple's lookup gives Arcade games no price at all; that's how they're recognized (checked with Sneaky Sasquatch and Crossy Road+).
- **Steam reads every game on GeForce NOW once a day, not just the ones on screen.** On Sale, Free to Play and the filters need every game's price, and `GetItems` takes 150 games a request (200 works, 400 is too long an address), so all 1,143 Steam games on NVIDIA's list are 8 requests, cached for a day. Games NVIDIA adds in between are read on their own.
- **Top Sellers** comes from Steam's search page (top 300 sellers), keeping the ones on GeForce NOW (about 1 in 5); **New Releases** is Steam's front-page list on GeForce NOW, then GeForce NOW games released in the last six months.
- **Category rows** are the category's Top Paid and Top Free charts, taking turns (paid games are likelier to support a controller).
- **Apple's search** only leans toward games when asked for the Games category, so results are filtered to games.
- **Search** shows every match with its marks; X opens the results in a grid with the Show all filters.
- **The Wishlist pill** opens a grid of both stores (price drops first, then newest added); each store also has a Your Wishlist row near the top.
- NVIDIA's list now keeps each Steam copy's app ID (from `steamUrl`), so its cache file changed (`gfn-catalog-v4.json`).

**What was built** (`DuoHome/Store/`):

- `AppStoreAPI.swift`: the chart feed, the iTunes lookup (100 at a time) and search, the Games and Arcade pages' shelves and their See All rooms, and the controller check.
- `SteamAPI.swift`: `GetItems` (prices, discounts, reviews, controller support, tags, release date, art), `appdetails` for a game's page, tag names, Top Sellers, New Releases, and your owned games with a Web API key (a custom profile name is looked up).
- `StoreModel.swift`: both stores' rows, every game seen, controller marks (a week), App Store lookups (a day), Steam data (a day), Apple's lists (6 hours), prices seen (Price Drops), the Wishlist and its daily check, New on GeForce NOW's own dates, and the filters and sorts. Caches are in Caches/Store; the Wishlist and the GeForce NOW dates in Application Support.
- `StoreView.swift` (the tab, its pills, hero and rows), `StoreGridView.swift` (Show all, search results and the Wishlist, with sort, categories and the filters panel), `StoreSearchView.swift`, `StoreGameView.swift`, `StoreProductSheet.swift` (Apple's `SKStoreProductViewController`) and `StoreSettingsView.swift`.
- `AppSection.store` (raw value 6, placed between Games and Watch), its own wallpaper slot (starting from Home's), Settings › Store, and the Store controls in Settings.

- **Where it goes:** its own **Store** tab between Games and Watch (L2/R2), not a Games shelf (the user's choice, Dec 11, 2026). Its pills along the top, like Watch: **App Store** · **Steam on GeForce NOW** · **Search** · **Wishlist**. L1/R1 switch between the two stores, like the Games shelves.
  - Each store opens on rows of sections.
  - Every row ends with **Show all**: a full-screen grid with sort and filters, like All Movies.
  - R3 searches.
- **Quick checks first** (from a GitHub runner, like Phase 8's catalog check), because neither store has an official API for any of this:
  - **Apple's chart feed:** does the old chart feed still answer with game categories? Address: `itunes.apple.com/<country>/rss/topfreeapplications/limit=200/genre=<id>/json`, plus the top-paid and top-grossing versions. The newer marketing-tools feed has no categories.
  - **App Store product pages:** can `apps.apple.com/<country>/app/id<ID>` be read without a browser? Does it say "Controller Supported" in the row under the title? Asphalt Legends' page does. And what does the **Made for iPhone Duo** badge look like there?
  - **Apple's Games page:** can its collections be read, like **Great With Controllers**, **Great Games on iPhone Duo**, the charts and the categories?
  - **Steam:** which public store endpoints answer for many games at once (prices and discounts, review scores), and how fast Steam lets an app ask.

**Quick checks done (Dec 11, 2026)**, from a GitHub runner with a plain request, as the app would make it (the temporary `store-probe` branch, not for main):

- **Apple's old chart feed works** for every game category (`itunes.apple.com/us/rss/<chart>/limit=200/genre=<id>/json`): Top Free, Top Paid and Top Grossing per category. Each entry has the app ID, bundle ID, price and release date. But it returns **100 games, not 200**, and the "new games" charts ignore the category. The newer marketing-tools feed still has no categories.
- **App Store product pages can be read without a browser** (`apps.apple.com/us/app/id<ID>`, about 1 MB each). They hold their data as JSON in the page (`serialized-server-data`), and **"Controller" is a proper field** there: the info row under the title has an item with `key: "controller"`, and the Supports section has `type: "controllers"`. Asphalt Legends, Call of Duty: Mobile and Balatro have it; Genshin Impact, Stardew Valley and Dead Cells don't (Dead Cells only mentions MFi controllers in its description).
- **There is no "Made for iPhone Duo" badge** on product pages. Asphalt Legends only says "now optimized for iPhone Duo" in its own description and What's New.
- **Apple's Games page can be read** (`apps.apple.com/us/iphone/games`, 32 shelves as JSON): **Great With Controllers 🎮** and **Great Games on iPhone Duo** are both there, 15 games each, and their full lists ("See All") are readable at `apps.apple.com/us/iphone/room/<ID>`: **50 games each** (rooms 6756757320 and 6826108546 today; the IDs come from the page, so they can change). Also on the page: Must-Play Games, What We're Playing, New Games We Love, Indie Games We Love, Top Played Games, Upcoming Games We Love, Our Favorite Multiplayer Games, The Best Games to Play Offline and more. The Arcade page (`apps.apple.com/us/iphone/arcade`) has Top Arcade Games, New Games, Recently Updated and its categories.
- **Steam has a batch endpoint that needs no key:** `IStoreBrowseService/GetItems` answers several games in one request with price and discount, the review label and % ("Overwhelmingly Positive · 97%"), controller support (category 28 is full support, 18 partial), tags, release date and art. `appdetails` gives one game in full (description, screenshots), or prices only for many at once. `featuredcategories` has Specials (10), Top Sellers (10, including hardware) and New Releases (30); the search page lists every discounted game, 50 at a time (about 18,000).
- **No throttling seen:** 40 `appdetails` calls in 5 seconds and 15 `GetItems` calls in 2.5 seconds all answered.

**What that changes in the plan:**

- Charts are 100 games each, not 200. New games come from Apple's "New Games We Love" and the new-games chart for all games.
- **Controller** marks come from the product page's JSON field, read once per game and cached for a week (as planned), plus every game in Apple's Great With Controllers list.
- **iPhone Duo** marks can't come from a badge: they come from Apple's **Great Games on iPhone Duo** list (50 games), with a lighter "Mentions iPhone Duo" mark for games whose own description says so.
- Apple's own Games-page rows (Must-Play, What We're Playing, New Games We Love and so on) can be rows in the App Store section.
- Steam data comes from `GetItems` in batches for the games on screen, with `appdetails` only for a game's own page.

**App Store**

- **Sections:**
  - Great With Controllers and Great Games on iPhone Duo: Apple's own picks (readable, 50 games each; see the checks above).
  - Top Free, Top Paid and Top Grossing games, 100 each (the feed's limit).
  - New games, and Apple Arcade.
  - A row per category: Action, Adventure, Board, Card, Casual, Family, Music, Puzzle, Racing, Role Playing, Simulation, Sports, Strategy, Trivia, Word and the rest.
  - Price Drops, and your Wishlist.
- **Game data:** Apple's lookup API, which Add › App Store already uses, gives price, rating and number of ratings, category, screenshots, description, size, age rating and bundle ID. It takes many games per request.
- **Controller and iPhone Duo:** neither is in Apple's APIs.
  - DuoHome reads each game's product page once, caches what it says for a week, and marks games **Controller** and **Made for iPhone Duo**.
  - By default only controller games show; a filter shows everything.
  - Filters on these two fill in as DuoHome checks games.
- **Filters and sort:**
  - Category.
  - Price: Free, Paid, under $5, $10 or $20, Apple Arcade.
  - Rating: 4★ and up or 4.5★ and up, with a minimum number of ratings.
  - Controller, Made for iPhone Duo.
  - Sort by chart position, rating, price, newest or name.
- **Search:** Apple's search API, games only, up to 200 results. The same filters apply.
- **Sales:** the App Store has no list of sales. **Price Drops** lists games whose price fell since DuoHome last saw them: games it has shown you, and everything on your Wishlist.

**Steam on GeForce NOW**

- **The catalog:** NVIDIA's public GeForce NOW list, which Add › Cloud already uses. It keeps the Steam copies marked available and matches each to Steam by the app ID in its `steamUrl`. The list also gives each game's genres.
- **Steam data:** price and discount, review score ("Very Positive · 92%"), release date, genres and tags, controller support (full or partial), header art, screenshots and description. It comes from Steam's public store endpoints and is read for the games on screen. Each game is cached for a day, since Steam limits how fast an app can ask.
- **Sections:**
  - On Sale, biggest discounts first.
  - Top Sellers and New Releases: Steam's front-page lists, keeping only games on GeForce NOW.
  - New on GeForce NOW: games added to NVIDIA's list since DuoHome last looked. The list has no dates, so DuoHome keeps its own.
  - Free to Play, and Great With a Controller (full controller support).
  - A row per genre.
- **Filters and sort:**
  - Genre.
  - Price: Free, under $10, $20 or $40, On sale.
  - Reviews: Very Positive and up, or a minimum %.
  - Controller support: full, or partial too.
  - Sort by discount, price, reviews, release date or name.
- **Search:** by name, instantly, in NVIDIA's list.

**Game pages** (A on any game)

- **Everything on one page:** big art, title, price (the sale price next to the old one), rating or review score, genres, badges (Controller, Made for iPhone Duo, Full controller support), description, and screenshots (←/→).
- **App Store buttons:**
  - **Get**: Apple's App Store sheet inside DuoHome, where you buy or download. It's Apple's screen, so it needs touch.
  - **Open in App Store**.
  - **Add to Games**: a Native tile by bundle ID, with art from SteamGridDB. It turns into **Play** once the game is installed.
- **Steam buttons:**
  - **Play in CloudGear**: Phase 8's one-press launch, for Steam games you own.
  - **Add to Cloud**: a Cloud shelf tile with the game's Steam copy.
  - **Buy on Steam**: the game's Steam page in DuoHome's Browser.

**Also**

- **Wishlist:** DuoHome's own, for both stores; Y on any game adds or removes it. Wishlist games are checked for price drops once a day. A drop shows as a toast and at the top of the Wishlist.
- **Settings › Store:**
  - The country for prices: the phone's region by default.
  - Show only controller games.
  - Clear the store caches.
  - Optionally, your SteamID and Steam Web API key, to mark games you own ("In your library", and a filter).
- **Limits:**
  - These sources are unofficial and could break when Apple, Steam or NVIDIA change them. Each store has its own error card, and the rest of the Store keeps working.
  - Only Steam copies show on the Steam side. GeForce NOW games from Epic, Ubisoft Connect and the EA app could come later.
  - Steam games you don't own can't be played. Buying happens on Steam.

## Phase 14: AI themes ✅ Done (tested and merged, Dec 12, 2026)

Asked for on Dec 12, 2026: describe the theme you want in Settings, and DuoHome makes it. It can change how the whole app looks, and nothing can break. The Duo has Apple Intelligence, so it uses Apple's on-device model. This phase goes ahead of the backup, Steam library, play time and voice search phase, which is now Phase 16 (it moved again for the UI overhaul, Phase 15).

**How it went:** built on the `phase-14` branch from `main` after Phase 13 was merged: 14a (the groundwork) first, then 14b (the theme maker). It builds on GitHub Actions. What's different from the plan is under "What changed while building".

**Duo test (Dec 12, 2026):** the first try of Make it stopped with "An unsupported generation guide was used" (fixed the same day, see below). With the fix, Apple's on-device model works in the sideloaded copy, and the test passed.

**How it works:** Settings › Appearance, themes and wallpaper › Themes. Type what you want ("rainy neon city", "Game Boy green", "cozy cabin at night") and tap **Make it**, or tap **Surprise me** for one of 20 ideas. Apple's on-device model (the Foundation Models framework, with guided generation) fills in a fixed form, and a preview shows a mock of Home: the tabs, a row of tiles with the focused one, the Play button, glass and a progress bar. Then:

- **Try it on:** Settings closes and the theme goes on the real screens, with "Keep [name]? Going back in 15 seconds" at the bottom. **A** (or Keep) keeps it; **B** (or Go back), or waiting, goes back. Everything else on the controller still works, so you can look around first.
- **Try again:** the same description, a new take.
- **Change something:** one more line ("warmer", "rounder", "less blue"), applied to this theme.
- **Edit by hand:** every setting (below), with the preview at the top.
- **Make a wallpaper picture:** Apple's Image Playground sheet, with the theme's picture idea filled in.
- **Make one by hand** starts from a copy of the Default theme, without the model.

**What a theme sets:**

- **Colors:** background, cards and tiles, text, and an accent (the focus ring, the main buttons and progress bars). The model picks those four; DuoHome fills in the other eight (raised surfaces, deep tiles, text on solid fills, the main button's text, the shades over artwork and behind panels). By hand, all twelve can be set, for Light and Dark.
- **Made for:** Light and Dark (following Settings), Dark only or Light only. A theme from the model is made for one; while it's on, DuoHome stays in that appearance (the Light/Dark setting is greyed out and says why). Its other half is worked out from it, for the screens that always show Dark (video).
- **Artwork color:** how colorful posters, box art and backdrops are, from grayscale to full color (the Default is 35%).
- **Text:** rounded, plain, serif or typewriter, or as designed; lighter, as designed or bolder; size from 90% to 110%.
- **Corners:** from nearly square to very round (a scale on every corner in the app).
- **Glass:** frosted (as now), clear, or tinted with the accent.
- **Focus zoom:** how much the focused card grows, from not at all to twice as much.
- **Wallpaper:** your wallpapers from Settings (as now), a built-in pattern drawn in the theme's colors (graphite, silk, contours, dunes, dots, rays), plain, or the theme's picture; with a dim.
- A name and a line about it.

**Nothing breaks:**

- **Only settings:** the model's answer is a Swift type (guided generation): it can only fill in the form's fields, and numbers stay in their ranges. Everything is checked again when it's used (values are brought into range, unreadable colors replaced), and a theme file with missing or unknown values loads with the Default's.
- **Always readable:** the text color is checked against the background, tiles, raised surfaces and the shade over artwork; the text on solid fills, the main button's text, the focus ring and the accent too. Colors that don't pass (4.5:1 for text, 3:1 for the ring and accent, as in the WCAG guidelines) are moved toward white or black until they do. The editor says when it will adjust one.
- **Tried first:** every theme except the Default starts with the 15-second Keep or Go back, even ones picked from the list. If DuoHome closes during those 15 seconds, it opens on the theme from before.
- **Always readable controls:** the Keep banner uses fixed black and white and the plain system font, and Settings uses the system's own colors, so a theme can't make either hard to read.
- **Always a way back:** the Default theme is the first in the list, one tap away. Holding B while DuoHome opens (for up to three seconds) starts it on the Default theme, with a toast saying so.
- **Saved:** your themes, newest first: tap to switch; touch and hold to edit, rename, duplicate, share or delete. Themes are shared as `.duotheme` files (with the wallpaper picture inside); opening one from Files or Messages adds it, and Add a theme from a file does the same from Settings. Phase 16's backups will include them.

**When the model can't:** if the iPhone doesn't support Apple Intelligence, it's turned off, or its model is still downloading, Themes says which and how to fix it, and Make one by hand still works. If the model refuses a description, or is busy, DuoHome says so and suggests describing it another way. A cloud model with your own API key could come later: iOS 27's Foundation Models framework accepts cloud models such as Claude and Gemini, but that needs Xcode 27 and the build uses Xcode 26.6 today. Apple's bigger Private Cloud Compute model is only for App Store apps (the Small Business Program), so not for a sideloaded DuoHome.

**What changed while building:**

- **Fewer colors from the model:** the on-device model is small, so it picks four colors and DuoHome works out the rest (and the other appearance) from them. Hand editing still reaches all twelve.
- **First Duo try (Dec 12, 2026):** Make it stopped with "An unsupported generation guide was used": the on-device model wouldn't take one of the form's limits, most likely the hex-code pattern on the colors. The colors now have no pattern (DuoHome reads them leniently: "#1B2A41", "1b2a41", "Navy (#001F3F)" or a color name), and if the model still turns down a limit, DuoHome asks again at once with a plain form of descriptions only and checks the answer itself.
- **Text size goes to 110%, not 115%:** the Duo's layouts are tight, so the top of the range was lowered to keep titles from being cut off.
- **Not built:** sound sets (DuoHome has one UI sound set, and background music stays the one you chose); a choice of focus ring, glow or zoom (the ring's color and the zoom amount are themed instead); outlines on cards; how strongly the backdrop is shaded; one wallpaper per tab in a theme (a theme has one, or uses yours). Any of these can come in a later phase.
- **How the groundwork went:** a script moved every `.font(.system(size:…))` (459) to `.font(.themed(size:…))`, every fixed corner radius (122) to `Theme.radius(_)`, every `.glassEffect(.regular…)` (77) to `Theme.glass`, and every focus zoom (21) to `Theme.zoom(_)`. With the Default theme each one gives exactly today's value. A new theme redraws the app behind Settings, and where you are stays put.

**What to check on the Duo:**

- **Nothing changed (14a):** on the Default theme, every tab, the Guide, a movie page, the Store and the Browser look exactly as before (colors, fonts, corners, glass, focus zoom).
- **Apple Intelligence:** that Themes offers Make it (the model works in the sideloaded copy), and how long a theme takes.
- **Making one:** Make it, Surprise me, Try again and Change something; the preview; Try it on, then A to keep, B to go back, and waiting 15 seconds.
- **On the real screens:** a dark theme and a light theme on every tab, in landscape and portrait: text readable everywhere, nothing cut off with Typewriter or bolder text, corners and glass changed, focus zoom.
- **Editing:** colors, font, weight, size, corners, glass, focus zoom, art color and wallpaper (a pattern, plain, Your wallpapers), Save and Save and try it on.
- **Wallpaper picture:** Image Playground opens with the idea, the picture becomes the wallpaper, and how it fills the Duo's screens.
- **Safety:** hold B while opening DuoHome (Default theme and a toast); close DuoHome during the 15 seconds (it opens on the theme from before); the Light/Dark setting greyed out on a Dark-only theme.
- **Sharing:** Share a theme to Files, then open the file (it's added), and Add a theme from a file.

<details>
<summary>The plan, as written before building</summary>

Asked for on Dec 12, 2026: describe the theme you want in Settings, and DuoHome makes it. It can change how the whole app looks, and nothing can break. The Duo has Apple Intelligence, so it uses Apple's on-device model. This phase goes ahead of the backup, Steam library, play time and voice search phase, which is now Phase 15.

**How it works:** Settings › Appearance › Themes › Create a theme. You type what you want ("PS2-era deep blue, chunky rounded buttons, a starfield behind everything"; saying it comes with Phase 15's voice search). Apple's on-device model (the Foundation Models framework, with guided generation) fills in a theme, which is a fixed list of settings and never code. You see a preview, then Keep it, Try again, or Adjust it with another line ("warmer", "less glass"). **Surprise me** makes one from nothing, and every setting can be changed by hand afterwards.

**What a theme sets:**

- **Colors:** background, raised surfaces, tiles, text, the focus ring, prominent buttons and the text on them, an accent, progress bars; for Light and Dark, or one of them only (setting Appearance to match).
- **Artwork color:** how colorful posters, box art and backdrops are, from grayscale to full color (today's monochrome look is 35%).
- **Fonts:** rounded, plain, serif or monospaced; lighter, normal or bolder; a size scale from 90% to 115%.
- **Shapes:** how round corners are, from sharp to pill-shaped (a scale on every corner in the app), and a thin outline on cards or none.
- **Glass:** clear, regular, or tinted with the accent, and how strongly the backdrop is shaded.
- **Focus:** a ring, a glow or a zoom, and how much the focused card grows.
- **Wallpapers:** one for every tab or one per tab, made with Image Playground (below), or the ones you have now.
- **Sounds:** a UI sound set and background music from DuoHome's built-in ones, or the ones you have now.
- A name and a line about it.

**Wallpapers with Image Playground:** Apple has discontinued ImageCreator, its API for making images in code; it stops working in iOS 27. Apple's replacement is its Image Playground sheet. So DuoHome opens that sheet with the theme's idea filled in ("starfield, deep blue"). You pick an image there (by touch, in Apple's styles: animation, illustration and sketch, plus an outside provider if you've set one up in Settings), and it becomes the wallpaper. Image Playground has Apple's usage limits. This step can be skipped.

**Nothing breaks:**

- **Only the settings above:** the model's answer is a Swift type (guided generation), so it can't be anything else. Values outside their ranges are brought back into them, and anything missing stays as the default has it.
- **Always readable:** DuoHome checks the contrast of every pair that matters (text on the background, on tiles and on prominent buttons, and the focus ring on both) and moves colors until they pass: 4.5:1 for text and 3:1 for the focus ring, as in the WCAG guidelines.
- **Tried first:** a preview of Home, a row of cards, a button and the Guide; then, once it's applied, "Keep this theme? Going back in 15 seconds", like changing a PC's screen resolution.
- **Always a way back:** Default theme is one press away in Settings › Appearance. Holding B while DuoHome opens starts it on the default theme, and a theme that can't be read is skipped.
- **Saved:** a list of your themes to switch between, rename and delete; themes can be shared as small `.duotheme` files, and Phase 15's backups include them.

**14a: the groundwork (no visible change).** Everything a theme sets has to go through one place first:

- Colors: `Theme`'s colors (already all in `Theme.swift`) become the active theme's, and the app redraws when the theme changes.
- Fonts: the ~460 `.font(.system(size:weight:design:))` calls in 31 files go through `Theme.font(size, weight)`; the ~126 corner radii through `Theme.radius(_)`; glass through one helper; the focus effect through one modifier.
- With the Default theme, everything looks exactly as it does now. That's the first thing to check on the Duo.

**14b: the theme maker,** as above, in Settings › Appearance › Themes.

**When the model can't:** if Apple Intelligence is off, its model is still downloading, or it refuses a description (Apple's forums report more refusals in guided generation since iOS 26.4), DuoHome says so plainly, and the settings can still be set by hand. A cloud model with your own API key could come later: iOS 27's Foundation Models framework accepts cloud models such as Claude and Gemini, but using that needs Xcode 27 and the build uses Xcode 26.6 today. Apple's bigger Private Cloud Compute model is only for App Store apps (the Small Business Program), so not for a sideloaded DuoHome.

**To check when building:**

- That the on-device model works in the sideloaded copy (Apple documents no entitlement for it).
- How long a theme takes on the Duo, and whether the whole theme fits the on-device model's small context in one answer (if not, colors and the rest are made in two steps).
- That Image Playground's images are big enough for the Duo's screens as wallpapers.

</details>

## Phase 15: Console UI overhaul ✅ Done (tested and merged, Dec 12, 2026)

Asked for on Dec 12, 2026: a full UI overhaul before the backup phase, as if Apple made a video game console, "clean and minimalistic". The mockups are on the design canvas (https://claude.ai/artifact/Si1hYo4Ldh1WBrTaiZXEkB, the Console style page): Home (from the user's reference picture), Games, a game page, Watch, Music, Store and the Guide, approved the same day. The backup, Steam library, play time and voice search phase moves to Phase 16. Steam friends come forward into this phase, since the new Home and Guide show them.

**The look:**

- **The Default theme becomes the console look:** deep navy, frosted glass cards, a white focus ring with a soft halo, and full-color art. Light gets a matching light version. The old monochrome look stays as a built-in theme, **Classic**, in Settings › Appearance › Themes. AI themes keep working: they set the same colors, fonts, corners and glass.
- **One header row:** the DuoHome mark, the tabs in one glass pill (L2/R2), then the controller, battery, time and your profile chip. Tapping the chip opens the Guide. The + and ≡ buttons go; Add is in the Guide.
- **Behind everything:** the theme's background with a soft glow of what's selected, instead of full-screen art. The art itself sits in cards.
- **Tiles:** art with the name and a short line on it (bottom shade), and progress bars for movies and shows.
- **Hints:** a plain line at the bottom, with outlined button glyphs.

**Screens:**

- **15a Shell:** the theme colors and Classic, the header, the background, the hints, and the shared parts (hero card, side panel, tile, shortcut tile).
- **15b Home:** a hero card for the focused item (chips, title or logo, A and X buttons) beside a side panel: **Friends Online** from Steam when it's set up, otherwise Now Playing and what's downloading. Under them, one **Continue** row with everything recent (shows, movies, games, cloud games and music, newest first), then a **shortcut** row (your last music, Live TV, Downloads, Discord, Settings, Store).
- **15c Games:** the shelves in one pill bar (L1/R1), a box art grid (four across in landscape), and the selected game's panel (art, name, console, last played, Play, Game page). **A new game page** for library games: a big art card with Play and Manage (the editor), facts (last played, how it opens, its shelf) and more from its shelf. X opens the game page; Manage moves inside it.
- **15d Watch:** a hero card with a **Live Now** panel (your favorite channels' current programs and the TV Guide), the rows as console tiles, and a shortcut row (Movies, Shows, Live TV, Downloads, Your ratings, Search).
- **15e Music:** a Now Playing card with an **Up Next** panel, Recently Played, and shortcuts.
- **15f Store:** the featured game card (Get, Wishlist, and the App Store / Steam on GeForce NOW switch), a **Price Drops** panel, the rows as console tiles, and category shortcuts.
- **15g Guide:** one tall glass panel: your profile, Now Playing, what's downloading, friends, a Go to grid, then Discord and Settings.

**Steam friends** (from Phase 16's plan): `ISteamUser/GetFriendList`, then `GetPlayerSummaries`, with the SteamID and key from Settings › Store, every minute while they're on screen. Online friends first, with what they're playing. Steam only answers if your profile lets your friends list be seen.

**Not in this phase:** play time (Phase 16; until then, last played shows instead), achievements, Discord voice status, and Join buttons (Steam's join links open Steam, which DuoHome keeps links out of). Full-screen pages (search, Show all grids, movie pages, the player, Live TV's guide, Settings) keep their layouts, with the new colors.

**Build order:** 15a and 15b, then 15c and 15g, then 15d, 15e and 15f, building on Actions after each step.

**How it went:** all of 15a to 15g were built on the `phase-15` branch the same day, in that order, and each step built on GitHub Actions on its first try.

**First Duo test (Dec 12, 2026):** everything else looked right. Two fixes went onto the branch:

- **Tab names in the header got cut off sometimes:** the selected tab was drawn bolder and wider, so on some tabs the row ran out of room and squeezed the names. Now every tab has the same font and padding, names never shrink, and when the row is tight the header first drops the controller and battery icons and the profile's name, then puts the tabs on a line of their own.
- **Watch's and the Store's pills were hidden behind the hero card** (For You · Live TV · TV Guide, All Movies · All Shows · Search, App Store · Steam on GeForce NOW…): the Duo's landscape screen is about 1148 × 808 points, a little shorter than the mockups, so the hero card's text and the side panel's rows needed more height than they had. The cards grew and spilled up over the pills and down over the first row's title. Now hero cards and side panels are always exactly the size they're given: the hero shows the longest version of its text that fits (everything; then a smaller title without the extra line; then just the title and buttons), and side panels show as many rows as fit (one to three). The pills also sit in a full-width scroller with room for the focus ring, and their labels never shrink. Watch's hero art falls back to a smaller copy if the big one doesn't load.

**Second Duo test (Dec 12, 2026):** with both fixes (commit 6d4c398), everything worked: the tab names are whole, the hero cards and side panels stay clear of the pills and rows, and the rest of the checklist passed.

**What changed while building:**

- **Home has two rows,** Continue and the shortcuts, as in the mockup, instead of the four rows before (Continue Watching, Recently Played, Cloud and Music are all in Continue now, newest first).
- **Home's side panel without Steam** shows Now Playing and what's downloading, with a line about adding your Steam account. With Steam set up but nobody online, it says so.
- **Buttons don't carry controller glyphs any more;** the hint line at the bottom has them, and glyphs everywhere are outlined, like a console's.
- **Games is a grid now,** so ↑/↓ move through it and only L1/R1 switch shelves (↑/↓ used to switch shelves too). X opens the new game page instead of the editor; Manage is on the game page (and press and hold still has it).
- **The game page's facts** are last played, times played (DuoHome already counted launches), how it opens and its shelf. Play time comes in Phase 16. It has "More on this shelf" instead of screenshots, since library games have no screenshots.
- **Watch's side panel** shows your favorite channels (or the first three) with what's on now, and opens Live TV or the TV Guide. Without a Live TV login it says how to add one.
- **Music's side panel** is Recently Played (Apple Music doesn't give apps its Up Next queue). Search moved onto the Now Playing card.
- **The Store's side panel** is your Wishlist, with price drops first ("Price Drops" when there are any).
- **The Store's main button says Details,** not Get: A opens the game's page, where Get is.
- **No + and ≡ buttons in the header:** Add is in Games (Y) and the Guide; the Guide opens from your profile chip or Menu.
- **Full-screen pages** (Watch's and the Store's grids and searches, movie pages, the player, Live TV, the Browser, Smart Home and Settings) keep their layouts, with the new colors, glyphs and focus. They could get the card treatment in a later phase.

**What to check on the Duo:**

- **The look:** the navy background with a soft glow of what's selected; the header (mark, tab pill, controller, battery, time, profile), with every tab's name whole whichever tab is selected; L2/R2 through every tab; tapping the profile opens the Guide.
- **Watch's and the Store's pills:** whole and unclipped, in landscape and portrait, with the focus ring on them (↑ from the first row).
- **Home:** the hero follows the Continue row; A, X and Y on a show, a movie, a game, a cloud game and music; the side panel with and without Steam (friends online, or Now Playing and downloads); each shortcut.
- **Games:** the grid on every shelf (box art, and icons on Native), ↑/↓/←/→, L1/R1, the selected game's panel, A to play, X for the game page, Y to add, press and hold.
- **Game page:** Play, Manage (the editor opens, B closes it), the facts, ↓ to More on this shelf and A on one, B back to Games.
- **Watch:** the hero card and Live Now (tap a channel, TV Guide), the rows' focus ring, Show all.
- **Music:** the Now Playing card's controls and Search, Recently Played, the shelves and the song window.
- **Store:** the hero card, the Wishlist panel (a game on it, a price drop if there is one), rows, the App Store / Steam switch.
- **Guide:** the panel, icon squares and focus ring, friends online, Now Playing and downloads.
- **Themes:** Classic brings the old colors back (on the new layout); an AI theme still restyles everything; hold B at launch still starts on Default.
- **Portrait:** each tab turned (the side panels hide, the tabs go on a second line).

## Phase 16: Backup, your Steam library, play time, voice search 🔨 Built (Dec 13, 2026), waiting for a test on the Duo

Asked for on Dec 12, 2026, as one phase, from the ideas after Phase 13: backup and restore, your Steam library added to Cloud in one go with Steam friends in the Guide, play time, and voice search. It was planned as Phase 14, then moved after the AI themes (Phase 14) the same day, and again after the UI overhaul (Phase 15). Steam friends moved into Phase 15, since the new Home and Guide show them. It uses the SteamID and Web API key from Settings › Store, so it starts from `main` once Phases 13 and 14 are merged.

**Build order:** 16a backup first (it protects everything else), then 16b Steam library, 16c play time and 16d voice search.

**16a: Backup and restore** (Settings › Backup)

- **What a backup holds:** your tiles, their art and order (`library.json` and `Art/` in Documents); every setting (DuoHome's UserDefaults: shelves, appearance, sounds, Watch, Live TV, Cloud and Store); wallpapers and your background music track; Watch's library and its TMDB matches (`media-library.json`, so nothing has to be matched again), watch progress and the Letterboxd import; Live TV favorites; the Store's Wishlist and New on GeForce NOW dates; the Browser's bookmarks, home page and tabs; your themes (Phase 14); and play time (16c).
- **Keys and passwords** (TorBox, TMDB, SteamGridDB, Xtream, Steam) go in only if you turn on "Include keys and passwords". The backup is then locked with a passcode you choose (AES-GCM, with the key made from the passcode by PBKDF2), since a backup file can end up anywhere.
- **Left out:** downloaded movies and shows (too big; the backup lists them so they can be downloaded again), caches (TMDB images, the Store's caches, GeForce NOW's list), the Discord sign-in and Apple Music (both are your accounts, not DuoHome's).
- **One file:** `DuoHome 2026-12-12.duohome`, an Apple Archive (Apple's `AppleArchive`, built into iOS) of those files with a small manifest (date, app version, what's inside). You save it where you choose in Files (iCloud Drive or On My iPhone).
- **Automatic backups:** pick a folder in Files once, and DuoHome writes a backup there when it opens, at most once a day, keeping the last 5. This is the one that saves you when a re-sign or a reinstall wipes the app.
- **Restore:** pick a backup, and DuoHome shows what's in it (its date, how many tiles, games with art, Watch titles and Wishlist games, and whether it has keys), then replaces its data with it and asks you to close and reopen DuoHome. Permissions on this phone (Apple Music, the microphone, HomeKit) aren't touched.

**16b: Your Steam library in Cloud** (Steam friends are built in Phase 15)

- **Add your Steam library:** in Settings › Cloud, and on the Cloud shelf (Y › Add › Your Steam library), a list of every game you own that's on GeForce NOW (your owned games matched to NVIDIA's list by Steam app ID, as the Store does), all ticked, with the ones already in Cloud marked. One press adds the rest as Cloud tiles on their Steam copy, so they start in one press, with art from SteamGridDB filling in afterwards.
- **Keep it in sync** (a setting, off to start): games you buy later that are on GeForce NOW are added when DuoHome looks at your library (once a day), with a toast.
- **Steam hours:** Cloud tiles show your Steam play time too (`playtime_forever`, which counts PC play), next to DuoHome's own (16c).

**16c: Play time**

- **How it's counted:** DuoHome notes when it opens a tile (any game or app, CloudGear included) and when you come back to DuoHome; the time between is that tile's session. A session over 6 hours counts as 6 (the phone was probably locked mid-game), and one under a minute doesn't count.
- **Where it shows:** the highlighted tile's info ("12 h played · last played yesterday", with Steam's hours for Cloud games), a **Most played** sort on Games, a **This week** card on Home (hours played and your top three), and each tile's editor (its total, with Reset play time).
- It's kept with the tiles, so backups (16a) keep it.

**16d: Voice search**

- **A mic key on the controller keyboard, and L3** (click the left stick) on any keyboard: Watch, Music, Store and Add search, the Browser's address bar and its text boxes.
- While it listens, a mic glows and the words appear in the box as you say them. It stops after a short pause (or press L3 again), then search runs as usual; B cancels.
- Recognition happens on the phone (iOS 26's `SpeechAnalyzer`, or `SFSpeechRecognizer` if that isn't available), so nothing is sent anywhere. Background music and Apple Music go quiet while it listens.
- It needs the speech recognition permission (the microphone one is already there for Discord). A setting turns the mic key off.

**To check when building:**

- That Apple Archive can write into a folder picked in Files (otherwise the archive is made inside DuoHome first, then copied there).
- That on-device speech recognition works in a sideloaded copy. It should: unlike HomeKit, speech recognition needs no entitlement, only the permission.

**Ready for sync with the Mac** (added Dec 13, 2026, for the sync phase, now Phase 19): the backup holds the same data the iPhone and Mac apps will share, so Phase 16 builds it in a way that can be merged later. Nothing syncs yet in Phase 16.

- **Every item has an ID and a last-changed time** (tiles, watch progress, favorites, Wishlist games, bookmarks, themes), so two devices' copies can later be merged item by item, newest change winning.
- **Shared and device-only data are kept apart** in the backup. Device-only: downloads, caches, the Duo's layout, Shortcuts and CloudGear settings, and anything about this phone's permissions.
- **Play time (16c) is kept as sessions** (when, how long, on which device), not one running total, so hours played on the iPhone and the Mac add up.
- **A tile can hold more than one way to start** (one for the iPhone, one for the Mac), even though only the iPhone's is used for now.
- **No iPhone-only types in the backup file** (plain JSON, images as files), so a backup restores on the Mac app too.

**How it went:** all four parts (16a to 16d) and the sync groundwork were built on the `phase-16` branch on Dec 13, 2026, and built on GitHub Actions on the first try. A second commit (78de875, the build in Releases › latest) fixed two things found reading it over: play time missed games that take over before DuoHome's launch call returns (CloudGear, RewindBox and Shortcuts links), and voice search asked iOS for an audio option the recording session doesn't allow. PR to `main`, not merged until it's tested on the Duo.

**What changed while building:**

- **Only the keys and passwords are locked** with the passcode; the rest of the backup is plain JSON and images, so the restore preview can show what's in a backup before you type anything. The passcode is kept on this iPhone (in the Keychain, never in a backup) so automatic backups can include keys too.
- **A restore goes in the next time DuoHome opens,** before the library, settings or anything else loads, instead of replacing files under the running app (whose libraries could write their old copies back before you closed it). The restore screen has **Close DuoHome now**, and Settings › Backup can call off a waiting restore.
- **The archive is always made inside DuoHome first, then copied** to the folder you picked (so "Can Apple Archive write into a folder picked in Files?" never comes up). Automatic backups are named `DuoHome Auto 2026-12-13.duohome`, so pruning to the last 5 only ever touches those; ones you save yourself are `DuoHome 2026-12-13.duohome`.
- **Device-only settings** are CloudGear's bundle ID, link pattern and store-only fallback, Smart Home and movie mode, the downloads settings and the Browser's open tabs. They come back only from a backup made on the same kind of device (iPhone to iPhone).
- **Ready for sync:** tiles carry a last-changed time and a list of other devices' ways to start (`otherStarts`, empty for now); `sync-ledger.json` records when each tile, watch progress, Live TV favorite, Wishlist game, bookmark and theme last changed, with removals kept as marks so a delete can win a merge; play time is sessions with the device on each, and a reset is a date (sessions before it don't count).
- **16b:** Your Steam library is the Cloud tab's first card before you type (and in Settings › Cloud). **Keep it in sync** takes what you own when it's turned on as the starting point, so it only adds games bought after that, never ones you left unticked. Steam's hours refresh once a day. SteamGridDB art is found by Steam app ID for these games, so it's the right game.
- **16c:** **Most played** is **R3** (or the sort button at the top right of Games) and applies to every game shelf; with it, cards show play time instead of when you last played. **This week** is the first card in Home's shortcut row once there's any play time; A opens Games sorted by Most played. A launch where DuoHome is still in front 8 seconds later doesn't start a session. Game pages show **On Steam** for Cloud games with Steam hours, in place of Times played.
- **16d:** the mic key sits between Shift and the space bar (the space bar is a little shorter). A line above the keyboard says Listening… with the mic glowing with your voice. While listening, **L3, A or Y** stop and search, **B** cancels. It gives up after 8 seconds with nothing heard, and stops at 30 seconds. In the Browser's text boxes it only types the words (Enter could send a form). The first time, iOS may download the language for SpeechAnalyzer; if SpeechAnalyzer doesn't support the phone's language, the older recognizer is used, on-device only (it refuses rather than send audio to Apple).

**What to check on the Duo** (the test checklist sheet: https://claude.ai/artifact/C2K5U2gszMbiHoPotvU4Fv):

- **Backup now:** Settings › Backup and restore › Back up now; Files' Save sheet opens; save to iCloud Drive; the file's size looks right (art and wallpapers make it a few MB or more).
- **Keys:** turn on Include keys and passwords, set a passcode, back up again; the restore preview says "Keys and passwords: Yes, locked".
- **Automatic backups:** choose a folder in iCloud Drive; Back up there now; a `DuoHome Auto <date>.duohome` appears; reopening DuoHome the same day doesn't make another.
- **Restore preview:** pick a backup; the date, device and counts (tiles, games with art, Watch titles, Wishlist, themes, bookmarks, favorites, play sessions) match.
- **Restore for real:** change something small (rename a tile, add a bookmark), restore the earlier backup with its keys (passcode), Close DuoHome now, open it: the change is undone, a toast says it was restored, art, wallpapers, theme, Watch library (no re-matching), progress, Letterboxd, Wishlist and Live TV favorites are all there, and the TorBox and Live TV logins still work. A wrong passcode says so.
- **Your Steam library:** Games › Cloud › Y; the first card is Your Steam library; the list shows your GeForce NOW games with Steam hours, ones already in Cloud marked; untick one, Y adds the rest; they land on Cloud, start in one press, and get art.
- **Keep it in sync:** turn it on in Settings › Cloud (nothing is added right away).
- **Steam hours:** a Cloud game's panel and game page show On Steam.
- **Play time:** play a game for a couple of minutes, come back; its panel shows Play time; under a minute doesn't count; R3 sorts by Most played; Home's This week card shows the hours and top three, A opens Games sorted that way; Manage shows Play time, This week, Sessions and Reset play time.
- **Voice search:** in Watch search press L3, allow the microphone and speech recognition, say a title; the words appear as you speak, it searches after a pause; B cancels and puts the old text back; L3 again stops early; the mic key works too; background music and Apple Music go quiet and come back. Also Music, Store and Add search, the Browser's address bar, and a Browser text box (types, doesn't press Enter).
- **Voice search off:** Settings › Voice search off hides the mic key and L3 does nothing.
- **Nothing else broke:** Games shelves, Home, Watch, Live TV, the Store and the Browser as before.

## Phase 17: Outer display and external displays 🔨 Built (Dec 15, 2026), waiting for a test on the Duo

Asked for on Dec 15, 2026: a separate layout for the iPhone Duo's outer display, and DuoHome on an external display: the TV (through the dock) or the XREAL One Pro glasses. Chosen the same day:

- The outer display gets **the full app in a compact layout**, not a separate quick launcher.
- While DuoHome is on a TV or the glasses, **the iPhone's own screen goes nearly black**.
- **Built on top of Phase 16** (branch `phase-17` from `phase-16`, since Phase 16 isn't tested yet), so iPhone and Mac sync moves to Phase 18 (then to Phase 19 on Dec 23, when the RewindBox 0.0.12 phase went first).
- **Mockups first:** https://claude.ai/artifact/AQ9HGMgUfF7TvNSQZt9juM (outer display Home and Games in landscape, Home in portrait, the TV and glasses Home at 1920×1080, and the iPhone while DuoHome is on the TV). Approved on Dec 15, 2026.

**How the iPhone Duo's displays work** (from Apple's iPhone Duo guidance):

- **Outer display:** 5.4-inch, 1398×2034, compact width like other iPhones (compact both ways in landscape). iOS puts tab bars on the side there, and the camera sits in a corner.
- **Inner display:** 7.6-inch, 1878×2670, regular both ways. It doesn't follow an app's supported orientations.
- **Folding and unfolding is a resize, not a relaunch:** the app keeps running and keeps its state. So DuoHome picks its layout from the size it's given (and the size class), never from the device or the orientation.

**17a Outer display: the compact layout**

- When DuoHome's window is the outer display's size, every tab switches to a compact layout; unfolding switches back. The tab, shelf, selection and anything open stay as they were.
- **Tabs move to a rail on the leading side** (icons with short names, your profile at the bottom), under the camera, as iOS does on the outer display. The controller, battery and time sit at the top right, the tab's name at the top left.
- **Home:** a shorter hero card (friends become a "3 friends playing" chip on it), the Continue row with smaller tiles, and the shortcuts as one row of chips (two columns in portrait). No side panel.
- **Games:** five box arts across (two or three in portrait), the shelf pills and the sort at the top, and the selected game in a strip along the bottom (art, last played, play time, Play and Game Page) in place of the side panel.
- **Watch, Music, Store and the Browser:** the same rail; hero cards and side panels shrink the same way (Live Now and Recently Played become a row), and Show all grids, search and pages use fewer columns. The Guide gets narrower and the controller keyboard's keys smaller.
- **Hint lines** get fewer, shorter hints.
- **Settings › Display:** Outer display: Compact layout (to start) or Same as the inner display.

**17b External displays: a TV and the XREAL One Pro**

- **Connect a display** (a TV over HDMI through the dock, the XREAL One Pro over USB-C, or AirPlay to the Apple TV): while DuoHome is in front, it shows its own screen there at the display's resolution (1920×1080 at up to 120 Hz on the glasses, up to 4K on a TV), not a mirrored copy of the phone with bars.
- **A TV layout:** the console layout at 16:9 with bigger type, tiles and focus ring for the distance, and a safe margin for TVs that crop the edges. Settings › Display has the margin and a size (Standard or Larger).
- **The controller drives it** (a display can't be touched). Movies, shows, Live TV (the quad box too) and Music's Now Playing fill the display. Sound goes where iOS sends it: the TV, the glasses' speakers or AirPods.
- **The iPhone goes nearly black:** one line ("DuoHome is on LG TV", then the controller, the iPhone's battery and the time) and "Tap to show DuoHome here instead". Black pixels are off on OLED, so it saves battery and heat. The phone doesn't auto-lock while DuoHome is on a display.
- **Unplugging** brings DuoHome back to the phone, where you were.
- **Opening a game:** iOS gives the display to whatever is in front. A game or app that supports external displays uses it its own way; anything else is mirrored at the phone's shape, with bars. DuoHome takes the display back when you come back.
- **Settings › Display** shows what's connected (name, resolution, refresh rate), with Use the display for DuoHome (on) and Phone while on a display: Nearly black or Mirror.

**How it works**

- **iOS 27 needs a scene accessory:** an app's own content goes to a connected display only after it registers one (`UISceneAccessory`, external noninteractive) from a view controller; before iOS 27 the system connected the display's scene by itself. DuoHome is built with Xcode 26 (the iOS 26.5 SDK) and marked as built with iOS 27.1 so it fills the Duo, so that call isn't in its SDK. It's made through the Objective-C runtime when the class is there, with the older scene setup kept as the fallback. If GitHub's Xcode 27 machines are available when this is built, the build moves to them and calls it directly.
- **One app, two windows:** the display's scene gets a window with the same DuoHome screen (the same library, settings and players). The phone's window switches to the nearly-black screen, so only one copy of DuoHome's screen answers the controller.
- **One place decides the layout:** inner, outer or TV comes from the window's size and size class, in `ConsoleLayout` plus a display kind every tab reads.

**How it went:** 17a and 17b were built on the `phase-17` branch (from `phase-16`) on Dec 15, 2026, and built on GitHub Actions on the first try, with no new warnings. PR to `main`, stacked on Phase 16 (merge Phase 16 first), not merged until it's tested on the Duo.

**What changed while building:**

- **Outer display detection:** compact width or compact height (the size classes), so it follows the fold, never the device or orientation. RootView keeps one structure for both layouts (the rail and the header are optional parts of it), so folding keeps the tab's own state too: the Games shelf, the selected tile, Home's row.
- **Outer display, tab by tab:** Home's hero shows "N friends online" when there's no side panel (inner portrait gets it too); Home's shortcuts are chips with This week as "This week · 6 h"; in portrait ↑/↓ move between the chips' rows. Games shows five box arts (six icons on Native) and three in portrait, with the strip's Game Page button dropping first when it's tight. Watch and the Store drop the side panel and use their short hero; Music stacks Now Playing over the shelves (as in portrait). The Guide is narrower. Hint lines drop L2/R2 (the rail shows the tabs) and keep at most five (the first four and the Guide), at a smaller size, and touch hints keep their first part.
- **Mirror** isn't a second "Phone while on a display" choice: **Use the display for DuoHome** off is the mirror, since a live copy of DuoHome on the iPhone as well would answer the controller twice.
- **Screens that need touch** (Settings, Manage, Discord, Apple's App Store sheet) open on the iPhone while DuoHome is on a display; B still closes them. Discord opens as a sheet there (a full-screen cover would take the iPhone's main screen away, and iOS gives the display back to mirroring while it's gone).
- **Moving DuoHome between the iPhone and the display:** tap the iPhone, or the Guide's **Show on the iPhone** (on the display) and **Show on LG TV** (on the iPhone), or Settings › Display. While it's on the iPhone the display shows a card saying so. It's handed over one side at a time (the window giving it up first, the other a fifth of a second later), so the Browser's page and Live TV's video are never in two windows at once.
- **The TV layout** is the inner display's console layout on a 16:9 screen 720 points tall (600 with Larger), scaled up to the display and drawn at its pixel density, so text should stay sharp. The edge margin is safe area, so backdrops and video still reach the edges. Movie pages and the player are drawn inside that screen on a TV (a full-screen cover would come up at the display's raw size). The header shows a "LG TV · 4K" chip and labels the battery as the iPhone's. With no controller, the hint line says to connect one.
- **The display's name** comes from where the sound goes (HDMI TVs report their own name, AirPlay the Apple TV's), "your display" otherwise.
- **The jobs that run once at launch** (automatic backup, the Steam library check, Wishlist prices, the Watch scan, Letterboxd, Downloads, HomeKit for movie mode) and the app-wide hooks moved from RootView to the iPhone window's root, so moving DuoHome to a display and back doesn't run them again. The shared stores are made once (`AppObjects`) instead of belonging to the iPhone's window.
- **iOS 27's scene accessory** is registered from the iPhone window's root view controller through the Objective-C runtime (`UISceneAccessory` `externalNonInteractiveSceneAccessoryWithConfiguration:`, then `registerSceneAccessory:`), with DuoHome's scene delegate set in code. On iOS 26 the AppDelegate hands the display's scene to the same delegate.
- **Display settings stay on this device** in a backup.

**Still to check on the Duo** (nothing here can be tried without the hardware):

- That the scene accessory call works through the runtime in a build from the iOS 26.5 SDK marked as 27.1 (if not, iOS just mirrors).
- That the XREAL One Pro shows up as 1920×1080 at 120 Hz on the Duo, and what it reports in its ultrawide mode.
- What CloudGear and RewindBox do with a connected display: use it, or mirror. (RewindBox 0.0.12 registers iOS 27's scene accessory itself, so it should use it: see Phase 18.)
- That closing the Duo while DuoHome is on a display keeps it there.
- That the dock passes video through to the Duo.
- That the compact layout switches when the Duo closes and opens, and not at other times (if the inner display ever reports a compact size class, set Outer display to Same as the inner display and say so).
- That text on the TV is sharp. The Browser's page and VLC video are drawn at DuoHome's layout size and scaled, so they may look a little soft on the TV.

**Known limits:** plugging in a display mid-movie closes the player on the iPhone and opens the movie's page on the display, picking up from the last saved spot. The display can't be touched, so with no controller there's nothing to do there but tap the iPhone.

**What to check on the Duo** (the test checklist sheet: https://claude.ai/artifact/Lo7KMJCvD5pY5Sv2WXhZX2):

- **Outer display:** close the Duo on Home: the rail is on the leading side clear of the camera, the tab's name and status are along the top, the hero is shorter, the shortcuts are chips; open it again: the regular layout, same tab and selection.
- **Outer display tabs:** Games (five across, the strip with Play and Game Page, the same shelf after folding), Watch, Music, the Store and the Browser all fit; the Guide is narrower; hint lines are shorter; in portrait Home's shortcuts are two columns and ↑/↓ move through them.
- **Same as the inner display:** Settings › Display › Outer display › Same as the inner display gives the regular layout on the outer display.
- **TV:** plug the dock into the TV: DuoHome fills it (no bars), the header says the TV's name and resolution, the iPhone says DuoHome is on the TV and doesn't lock; the controller drives everything; a movie, Live TV (and the quad box) and Music's Now Playing play on the TV with sound there.
- **Touch screens:** open Settings from the Guide on the TV: it opens on the iPhone, B closes it; the same for Manage (Games › X › Manage) and Discord.
- **Moving it:** tap the iPhone: DuoHome comes back to it and the TV says so; the Guide's Show on the TV sends it back; the TV's Guide › Show on the iPhone; unplug: back on the iPhone where you were.
- **A game:** open a game from the TV; see what the TV shows; come back to DuoHome: it's on the TV again.
- **XREAL One Pro:** the same on the glasses; Settings › Display shows what they report; set Edge margin to None.
- **Size and margin:** Larger makes everything bigger; Edge margin None, Small and Large move things in from the edges.
- **Use the display for DuoHome off:** the TV mirrors the iPhone; on again: DuoHome's own screen comes back.
- **Nothing else broke:** the inner display looks as before, in landscape and portrait.

**Later ideas:** an ultrawide layout for the glasses (32:9), if they offer that mode to the iPhone.

## Phase 18: RewindBox 0.0.12 🔨 Built (Dec 23, 2026), waiting for a test on the Duo

Asked for on Dec 23, 2026, the day RewindBox 0.0.12 (Build 968) came out. The user also asked whether it would make more sense to fork RewindBox and build Watch (TorBox), Live TV (Xtream) and a GeForce NOW section into it. They chose to keep DuoHome as the hub and RewindBox as the engine it opens. A fork would mean rewriting DuoHome in Flutter, building with Xcode 27 and RewindBox's own engine workflows, and merging every RewindBox update (0.0.12 touched nearly everything). Video, web views and Live TV would also share memory with the emulators, and GeForce NOW would still go through CloudGear. They also asked whether to move off Swift once they have the Mac mini: no. DuoHome is mostly Apple-only features that Swift reaches directly, and the Mac app shares its Swift code; the Mac changes the workflow (fast local builds, the Simulator, the iOS 27 SDK), not the language.

**What RewindBox 0.0.12 changes for DuoHome:**

- **It fills the Duo by itself:** built with the iOS 27.1 SDK and `UIRequiresFullScreen = false`, with hinge-aware layouts, so the user's own Duo changes to RewindBox aren't needed. Its notes say it hasn't been tested on a physical Duo yet.
- **Its own screen on a TV or the glasses:** it registers iOS 27's scene accessory itself, with its menu on the TV and the game in Fit, Fill or Original (or off, to mirror). So a RewindBox game opened from DuoHome on a display should show RewindBox's own screen, not a mirror. That answers Phase 17's question for RewindBox, still to check on the Duo.
- **Every pause menu works with a controller,** and the screen stays awake while you play with one.
- **New consoles:** Xbox 360 (XeniOS), Switch 2 (experimental, iPhone 16 Pro Max and newer) and RewindBox's own PS1, DS and 3DS engines.
- **Still no play links of its own:** `neostation://` only takes RetroArch's library callback, so DuoHome's RewindBox tiles still need the patch. The bundle ID and scheme are unchanged, so existing tiles keep working.
- **Back up RewindBox's saves before updating:** its notes warn that re-signing can reset its container, and DuoHome's backups don't include them.

**What Phase 18 does:**

- **The play-link patch is rebased onto 0.0.12** (`Extras/RewindBox`): the 0.0.11 version failed on one line, an import 0.0.12 added in the same block. Checked with `git apply` against a clean 0.0.12 checkout; everything the patch calls (the game lookup, `launchGameWithDialog`, the gamepad manager) is unchanged.
- **Back to DuoHome when the game closes:** DuoHome's play links add `return=duohome://`, and the patch opens it when the game closes, so RewindBox games no longer need a Shortcuts automation, and play time is counted right away. Only a `duohome://` link is accepted. A game that fails to start stays in RewindBox, so its error can be read. **Settings › Come back here after a game › Back to DuoHome after RewindBox games** turns it off.
- **Xbox 360, Switch 2 and PS1** are consoles in DuoHome (Add › RewindBox game, a tile's Console), with RewindBox's ids (`xbox360`, `switch2`, `ps1`), so play links reach them.
- **A shelf for any other console with games:** Switch, PS2, Wii and GameCube always have shelves; Xbox 360, PS3, Switch 2, DS, 3DS, PSP and PS1 get one after them once they have a game, and it goes away with the last one.
- **iPhone and Mac sync moves to Phase 19.**

**How it went:** built on the `phase-18` branch (from `phase-17`, since Phases 16 and 17 aren't tested yet) on Dec 23, 2026, and built on GitHub Actions on the first try (commit 8fa197b, in Releases › latest), with no new warnings. The RewindBox patch can't be compiled here (no Flutter), so its first compile is the first build on the Mac. PR to `main`, stacked on Phase 17 (merge Phases 16 and 17 first), not merged until it's tested on the Duo.

**What to check on the Duo** (the test checklist sheet: https://claude.ai/artifact/NMgK7Mpk9Zv1jGV5v7MsVM):

- **DuoHome:** install it; RewindBox tiles still open RewindBox (to its library until the patched build is installed).
- **RewindBox 0.0.12:** back up its saves, update it; it fills both displays (note whether the status bar pill is gone), and its pause menus work with the DualSense.
- **New consoles:** add an Xbox 360 game (Add › RewindBox game › Xbox 360): an Xbox 360 shelf appears after GameCube, L1/R1 reach it, Y there opens Add on Xbox 360; remove the game and the shelf goes. Switch 2 and PS1 are in the console list.
- **With the patched RewindBox** (on the Mac): a tile opens its game; quitting the game comes back to DuoHome, and the game's play time counts; with Back to DuoHome after RewindBox games off, it stays in RewindBox; a name RewindBox doesn't have opens RewindBox's library.
- **On the TV:** a RewindBox game opened from DuoHome while docked shows RewindBox's own screen; quitting brings DuoHome's screen back.

## Phase 19: iPhone and Mac in sync (planned, after Phases 17 and 18 and the Mac 1 test)

Asked for on Dec 13, 2026 (as Phase 17; it became Phase 18 on Dec 15, when the outer display and external displays phase went first, then Phase 19 on Dec 23, for the RewindBox 0.0.12 phase): make the iPhone and Mac apps work seamlessly together, shared saves included. Apple's own sync (iCloud and CloudKit) and Handoff need both apps signed by the same paid Apple developer account. Sideloaded and ad-hoc signed copies don't have one (the same reason HomeKit doesn't work), so DuoHome syncs through a folder in iCloud Drive instead. The Mac app is built in its own phases (Mac 1 is PR #14, waiting for a test on the Mac). This phase needs both devices to test.

**A shared DuoHome folder in iCloud Drive**

- **Settings › Sync:** pick a folder in iCloud Drive once on each device. Any app can use a folder picked in Files, with no entitlement needed. The Mac app isn't sandboxed and reads it directly.
- Each app writes what's shareable there and merges in the other's changes. Where both changed the same item, the newest change wins.
- **Limits:** it isn't live (iCloud Drive takes seconds to a minute), and both devices need the same Apple ID.
- **Shared:** keys and passwords (locked with the backup passcode), shared settings, watch progress and watched marks, the Watch library's matches (so the Mac doesn't redo them), Live TV favorites, the Letterboxd import, the Store's Wishlist, Browser bookmarks, themes, wallpapers, play time and last played.
- **Per device:** downloads, caches and device-only settings (full screen on the Mac, the Duo's layout, Shortcuts and CloudGear).
- **One tile, a way to start on each device.** Cloud games work on both as they are (CloudGear on the iPhone, the GeForce NOW app on the Mac). A Wii game is a RewindBox link on the iPhone and a game file in Dolphin on the Mac. A tile with no way to start on a device is hidden there, until one is added from that device.
- **Continue where you left off:** Home's Continue row shows what was paused on the other device ("Paused on iPhone · 38 min left") and resumes from there.

**Shared saves**

- **Cloud and Steam games: nothing to build.** Saves live with GeForce NOW and Steam Cloud. A game played on the Mac (natively or through NotProton) and through GeForce NOW on the iPhone shares Steam Cloud saves, where the game uses Steam Cloud.
- **App Store games on both:** the game's own iCloud saves, where it has them.
- **Emulated games:** in-game saves (memory cards, Wii saves, battery saves) can be shared where both emulators use the same format. Save states can't, since they only load in the emulator build that made them. RewindBox runs GameCube and Wii on Dolphin (DolphiniOS) and PS2 on ARMSX2 (built from PCSX2), the same emulators as the Mac's. DS and 3DS run on Libretro cores.
  - **GameCube:** memory cards (Dolphin's `.raw` cards or GCI folders).
  - **Wii:** the game's save in Dolphin's Wii NAND.
  - **PS2:** PCSX2 memory cards (`.ps2`).
  - **DS:** the battery save (Libretro's `.srm` and melonDS's `.sav`, probably just a rename).
  - **3DS:** the game's save folder (Libretro's Citra core and Azahar).
  - **Switch:** nx2apple games and Ryujinx, unknown.
  - **How:** DuoHome starts the games, so it knows when they start and stop. When a game quits, its save is copied into the sync folder; before a game starts, the newest save is copied back. If a game was played on both devices with no sync in between, both saves are kept and DuoHome asks which to use.
  - **iPhone:** RewindBox's folder shows in Files (On My iPhone › RewindBox), so DuoHome can be given access to it once. **Mac:** the emulators' save folders are ordinary folders, and Mac 4's emulator settings know where they are.

**To check when building:**

- Where RewindBox keeps each console's saves, and in which format.
- That RewindBox isn't still holding the old save in memory when DuoHome copies a new one in. It sits suspended in the background after a game, so it may need to be closed first.
- The DS and 3DS save formats, and nx2apple's saves.

**Later ideas:** Trakt for watch progress (Infuse on the Apple TV can sync with Trakt too, so all three would stay in step), and the iPhone as a remote for the Mac on the same Wi-Fi (send a movie, channel or game to the Mac on the TV).

## Dolby player test (Dec 23, 2026), on the `dolby-player` branch

Asked for on Dec 23, 2026: Dolby Atmos, Dolby Vision and TrueHD for the TorBox movies and shows, not Live TV. VLC on iOS decodes to plain sound (stereo on AirPods) and shows Dolby Vision as HDR10 or SDR, so movies and shows get a second engine, [AetherEngine](https://github.com/superuser404notfound/AetherEngine) 7.85.0 (LGPL-3.0), which plays through Apple's own video and audio.

- **What plays how:** Dolby Digital Plus Atmos goes to iOS untouched. TrueHD Atmos becomes a 7.1.4 speaker layout that iOS plays as Spatial Audio. TrueHD without Atmos plays as 5.1. Dolby Vision profile 7 (Blu-ray rips) plays as 8.1.
- **VLC stays:** it takes over at the same spot when the Dolby player fails, has no playable sound, or shows no picture in 45 seconds. Live TV doesn't use the new player.
- **Its own framework** (`Packages/TheaterEngine`): VLCKit exports FFmpeg's function names, so AetherEngine linked straight into the app could end up calling VLC's FFmpeg.
- **Test builds** come from `.github/workflows/build-dolby.yml`, only on this branch, with the IPA attached to the run instead of Releases › latest. AetherEngine supports Xcode 27, so `scripts/patch-aetherengine.py` rewrites the two lines Xcode 26 rejects (both in a benchmark the app never runs). It built with both on Dec 23, 2026; the workflow stays on Xcode 26, because GitHub often has no Xcode 27 machine free.
- **Licensing:** AetherEngine leaves TrueHD Atmos off by default because it may need a patent licence. Keep that in mind before publishing these builds in a public release.

**What to check on the Duo:**

- A 4K Dolby Vision movie: "Dolby Vision" under the title, and the colors look right.
- A Dolby Digital Plus Atmos show and a TrueHD Atmos movie on AirPods: the line under the title says Atmos, and holding the volume slider in Control Center shows Dolby Atmos or Multichannel.
- Skipping, the scrubber, pausing, resuming, the next episode, audio and subtitle lists (text and Blu-ray picture subtitles).
- Fit, Fill and Stretch on both displays, a downloaded movie, and leaving the app and coming back.
- R3 switches to VLC and back at the same spot. Live TV works as before, also right after a movie.
- Not known yet: Atmos on the TV through the dock.

## Work in progress

- **Cloud games from stores other than Steam** (moved here from Phase 8, Dec 11, 2026): Steam games start in one press (Phasmophobia, store copy only). Apex Legends (owned on the EA app, set to its "Origin"/EA app copy) and Hollow Knight (owned through Xbox PC Game Pass; NVIDIA's list only has its Steam copy) don't start with the store-only link. Still to try, in Settings › Cloud's tester with the game's GeForce NOW link pasted:
  - the full direct launch (game-id plus the EA app copy) for Apex;
  - the two "just the game-id" links for Hollow Knight, in case GeForce NOW picks your own copy;
  - for Game Pass, the Xbox copy's ID if it can be found (a streaming page address with `cmsId=` in it, for example), typed into Cloud › X › "Or another store copy ID".
  - Other leads: GeForce NOW may need the EA or Xbox account linked first (it is, if the games play when started inside CloudGear); asking Bitwise Solutions how CloudGear's Quick Launch starts non-Steam games.
  - **Workaround for now:** set the game's Quick Launch link (Cloud › X) to `cloudgear://`. Its own link wins, so it just opens CloudGear, where you pick its Quick Launch bookmark.
- **Discord in the Guide:** a more seamless integration when you press Menu, rather than a separate tile or full-screen panel. Ideas to explore: a Discord row in the Guide with unread counts and your voice channel, and the web client as a side panel next to the current tab. Details to be decided.

## Test results (Dec 10, 2026)

- Phase 13 (Dec 12, 2026): the Store looked and ran right on the Duo. Two follow-ups went onto the branch: bigger Store art, and links that stay in DuoHome (Browser, not other apps). Both checked out ("all good to go"). Merged.
- Phase 14 (Dec 12, 2026): AI themes. The first Make it failed ("An unsupported generation guide was used"); with the fix (no hex-code pattern on colors, a plain form as a fallback), Apple's on-device model works in the sideloaded copy and the test passed. Merged.

- Phases 11 and 12 (Dec 11, 2026): downloads in the Guide and Letterboxd worked on the Duo. HomeKit check: signed with HomeKit No, profile allows HomeKit No, HomeKit access Allowed. The sideloading tool dropped the entitlement; Smart Home waits (next: install with Impactor).

- Bundle ID launch (`com.apple.mobilesafari`): **works** on the user's iPhone Duo.
- Universal "DuoHome Open" shortcut with Shortcut Input: **fails**. "Open app failed because no app was specified."
- Movies & TV playback and the TMDB library: working.
- Phase 1 (steady rows, Bundle ID launch, Fit/Fill/Stretch, song picker, search, controller keyboard): working.
- Phase 2 (monochrome look, Light/Dark/Match System, wallpapers): working.
- Phase 3 UI sounds: working. Background music: **doesn't play**. Player Audio/Subtitles menus: **can't scroll or select**. Both moved to Phase 4.
- Phases 4 and 5: working, including the background music and track-list fixes. nx2apple game tiles are untested (no nx2apple games on hand yet).
- Phase 6: the Browser works. Requesting desktop sites **doesn't** (Google and Reddit stay mobile); the fix is listed at the top of Phase 7.
- Phase 7: **working** (desktop sites, the roomier Browser, hold B, Now Playing in the Guide, the Watch grids, Show all, 5-second details and the new rows). Four fixes found, listed at the top of Phase 8: space left under the Browser, X on Home should open details, the details page needs right-stick scrolling, and collection movies should show as posters (with the missing ones dimmed).
- Phase 8: 8a **working** (Browser to the bottom edge, Home X → Details, right-stick scrolling, collection posters; Dec 11, 2026). Cloud: Steam games start in one press; other stores moved to Work in progress. Merged.
- Cloud store test (Dec 11, 2026): the store-copy-only direct launch **starts** Phasmophobia (Steam). It **doesn't** start Apex Legends (EA app copy) or Hollow Knight (Game Pass; Steam copy only in NVIDIA's list). The game-id links weren't tried. Moved to Work in progress.
- Phase 10 (Dec 11, 2026): **10b (downloads) passed every check**: background, Airplane Mode in the middle, swiped away, offline play with art, seasons, episodes, versions, Wi-Fi only, space, removing. **10a (quad box) passed** opening, filling, 2×2, sound, captions, layouts, Y, full screen per box, the X list, leaving, reopening, the background, portrait, touch, and Streams at once at 1 and 2. Two fixes (L1/R1 did nothing; one or two boxes kept freezing in the 20-minute run) are listed under Phase 10. The 9a Games shelves checks passed (tabs, shelves, what's on each, the Cloud shelf, Home X); adding from a console shelf and nx2apple weren't tried.
- Phase 9b/9c, first look (Dec 11, 2026): the layout looks good, and Live TV and the TV Guide fill in from the user's provider. With the default stream format (Automatic, which means MPEG-TS `.ts`), **no channel played**: three channels failed in DuoHome, and the same three played in the UHF app. Switching **Settings › Live TV › Stream format to HLS (.m3u8) fixed it**. With HLS, the rest of the 9b/9c checks **passed** ("everything looks good"). Merged.
- CloudGear links (Dec 10, 2026): `cloudgear://` opens CloudGear; `cloudgear://open?url=<game's GeForce NOW link>` shows the game's page; `cloudgear://open?url=` + GeForce NOW's direct-launch address (store copy + game-id) **starts the game**. Every other form tried is "unsupported URL".
