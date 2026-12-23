# DuoHome

All encompassing duo launcher.

A full-screen, controller-first launcher for the iPhone Duo. You get one console-style home for your games, emulators, sideloaded apps, movies, music and the web, and you can drive it all with a controller.

Seven tabs, switched with **L2/R2**: **Home** (what you've been watching, playing and listening to), **Games** (your games and apps, on shelves: All Games, Native, Cloud, Switch, PS2, Wii and GameCube), **Store** (App Store games that work with a controller and Steam games on GeForce NOW, with sales, search and a Wishlist), **Watch** (your TorBox movies and shows, which you can also download for offline, with your Letterboxd ratings, plus live TV, a TV guide and a quad box from your IPTV provider), **Music** (Apple Music), **Smart Home** (your Apple Home's rooms, lights, scenes and cameras) and **Browser**.

**One thing iOS won't allow:** no app can replace the real Home Screen. DuoHome is an app that opens your other apps. A Shortcuts automation can bring you back to it whenever you close a game, which makes it feel like a console.

---

## 1. Build the .ipa (no Mac needed)

1. Create a new repository on GitHub. Private is fine.
2. Upload everything in this folder and keep the folder structure. On your Windows laptop, use **Add file › Upload files** and drag the folder's contents in.
   - Check that `.github/workflows/build.yml` came along, because hidden folders sometimes get skipped. If it's missing, use **Add file › Create new file**, name it `.github/workflows/build.yml`, and paste in the contents.
3. Open the **Actions** tab. **Build IPA** runs on every push. You can also start it with **Run workflow**. It takes about 5 minutes.
4. On your phone, open the repo's **Releases › latest** and download `DuoHome.ipa`. (The same release has `DuoHome-without-HomeKit.ipa`: see "Install it".)

iPhone Duo only fills its inner display for apps built with the iOS 27.1 SDK. GitHub's Xcode 27 machines keep running out of capacity, so the workflow builds on an Intel machine with Xcode 26 and marks the app binary as built with the iOS 27.1 SDK. A build takes about 5 minutes.

**When you have the Mac mini again:** run `brew install xcodegen`, then `xcodegen generate`, then `open DuoHome.xcodeproj`. Pick your Team under Signing & Capabilities and run it on the Duo.

## 2. Install it

Sideload `DuoHome.ipa` the same way you install your other apps (Sideloadly, SideStore, AltStore, and so on).

**Two files in each release (since Phase 11):**

- `DuoHome.ipa` asks for the **HomeKit** entitlement, which the Smart Home tab needs. The build signs it ad hoc with that entitlement, so a sideloading tool that keeps an app's entitlements can ask your Apple ID for HomeKit when it re-signs it. **Settings › Smart Home › HomeKit check** tells you if it worked.
  - **Which tools keep it:** [Impactor](https://github.com/claration/Impactor) (Windows, macOS or Linux, over USB) asks Apple for every capability the app's entitlements name, HomeKit included, and a free Apple ID can have HomeKit. Xcode does too. The first test (Dec 11, 2026) found the tool used then dropped it; SideStore and Sideloadly don't ask for HomeKit.
  - Until HomeKit is there, the **Smart Home tab is hidden**; everything else works.
- `DuoHome-without-HomeKit.ipa` is the same app without that signature, like every build before Phase 11. Use it if your sideloading tool refuses `DuoHome.ipa`. Everything except Smart Home works the same.

## 3. Add your apps and games

Your tiles live in the **Games** tab: a grid of box art (↑/↓/←/→), on shelves you move between with **L1/R1**. The selected game's panel shows its art, when you last played it and your **play time** (with your Steam hours for Cloud games), with **Play** and **Game Page**. **X** opens its **Game Page**: big art, Play, **Manage** (edit the tile), a few facts and more from its shelf. **R3** (or the sort button at the top right) switches the shelves between **Recently played** and **Most played**.

| Shelf | What's on it |
|---|---|
| **All Games** | Everything, most recently played first (or most played, with R3) |
| **Native** | Native iOS games and apps (anything that isn't a cloud game or set to a console) |
| **Cloud** | GeForce NOW games, played in CloudGear (see "Cloud" below) |
| **Switch** | Switch games: RewindBox games set to Switch, and nx2apple games |
| **PS2** | PS2 games (RewindBox) |
| **Wii** / **GameCube** | Wii and GameCube games (RewindBox) |
| **Xbox 360**, **PS3**, **Switch 2**… | Any other console, once you've added a game for it (Phase 18) |

A tile's shelf comes from its console: a RewindBox game goes on the shelf for the console you picked when you added it, and any other game moves to a console's shelf once you set its **Console** (Game Page › Manage). Switch, PS2, Wii and GameCube always have shelves; the other consoles RewindBox runs (Switch 2, PS3, Xbox 360, DS, 3DS, PSP, PS1) get a shelf after the four as soon as they have a game.

Press **Y** on a shelf (or Guide › Add to library) to open the **Add** screen, aimed at that shelf. Type with the controller keyboard or tap the search field for the iOS keyboard, and switch tabs with **L2/R2**:

- **App Store:** search the store and press **A** to add an app. It's added with its real icon and its bundle ID, so it opens instantly with no shortcut. Games get box art automatically (see Artwork).
- **Installed:** every app on your iPhone, sideloaded ones included. Opened from the **Switch** shelf, apps you add here (your nx2apple games) go on Switch. If iOS won't let DuoHome list your apps, this tab says so; use App Store search or add a tile by hand.
- **RewindBox game:** type the game's name as RewindBox's library shows it and pick its console; the tile goes on that console's shelf. Opened from a console shelf, it shows just that console. See "RewindBox games" below.
- **Cloud:** GeForce NOW games for the Cloud shelf. See "Cloud" below.

Press **Y** on a result to change which shelf it goes on (or press and hold it), and **View (⧉)** or the pencil button to add a tile by hand.

Each tile opens its app one of four ways. Change it by editing the tile (Game Page › Manage, or press and hold the tile).

| Method | How it works | Use it for |
|---|---|---|
| **Bundle ID** *(default)* | Opens the app instantly with no Shortcuts flash. If it ever fails, the tile's optional **fallback shortcut** runs instead | Any app whose bundle ID you know (your sideloading app shows it) |
| **Shortcut** | Runs a Shortcut that opens the app. Shortcuts shows up for a split second. | Anything, sideloaded apps included |
| **URL scheme** | Opens the app directly, e.g. `infuse://` | Apps that register a scheme |
| **RewindBox game** | Opens one game straight in RewindBox | Your RewindBox library (needs the patch below) |
| **CloudGear game** | Opens a GeForce NOW game in CloudGear | The Cloud shelf (see "Cloud" below) |

**Finding a bundle ID:** Sideloadly, SideStore and AltStore show each app's bundle ID. Sideloading can change it (for example adding your team ID), so copy it from there rather than guessing. App Store apps keep their usual ID, like `com.firecore.infuse`. Switching an existing Shortcut tile to Bundle ID keeps its shortcut as the fallback.

**Setting up a Shortcut (about 10 seconds per app):** open Shortcuts and tap **+**. Add an **Open App** action, pick the app, and name the shortcut exactly what's typed on the tile.

The sample tiles are already set up this way:

- **RewindBox** uses a shortcut named "Open RewindBox"
- **CloudGear** uses a shortcut named "Open CloudGear"

Kodi and Infuse tiles aren't needed any more, since **Watch** plays everything itself, and Discord lives in the Guide (Menu) rather than on a tile. If you still have those tiles from an older version, press and hold them and choose Remove.

**Switch games built with nx2apple:** each game is its own app, so add each one from **Add › Installed**. It opens by bundle ID and gets box art, a banner and a logo from SteamGridDB. Set its **Console** to Switch in the editor if you like; it shows on the Games shelf.

**RewindBox games:** RewindBox can't open a specific game from a link on its own (still true in 0.0.12), so `Extras/RewindBox` has a small patch that adds `neostation://play?title=…&system=…` links, with instructions. Apply it to RewindBox **0.0.12** when you build it from source on your Mac (the earlier version of the patch no longer applies). With it, quitting a game in RewindBox brings you straight back to DuoHome, with no Shortcuts automation needed (Settings › Come back here after a game can turn that off). Until then, RewindBox game tiles open RewindBox to its library. RewindBox 0.0.12 fills the Duo by itself and shows its own screen on a TV or the glasses, so your own Duo changes to RewindBox aren't needed anymore. Back up RewindBox's saves (Files › On My iPhone › RewindBox) before updating it; DuoHome's backups don't include them.

**Apps you build yourself (Kodi, RewindBox):** add a URL scheme to their Info.plist, for example:

```xml
<key>CFBundleURLTypes</key>
<array><dict>
  <key>CFBundleURLSchemes</key>
  <array><string>kodiduo</string></array>
</dict></array>
```

Then switch the tile to **URL scheme** with `kodiduo://`. The app opens instantly without the Shortcuts flash.

**Artwork:** tiles can have four kinds of art: square tile art, portrait **box art** (on the Games shelf), a wide **banner** (behind the tile when it's selected) and a **logo** (shown instead of the name above Play). Add a free SteamGridDB API key in **Settings › Artwork** (get it at steamgriddb.com › Preferences › API), and new games, emulators and cloud games get all four by name automatically. **Fill in missing art for games** there does your existing tiles. To pick different images, edit a tile and tap **Find art on SteamGridDB**; you can also use a photo for the tile art.

**Games shelf:** big box art with each game's console and when you last played it, most recent first (with Most played, each card shows its play time instead).

## 4. Make it feel like a console

- **Return to DuoHome when you close a game:** open Shortcuts › Automation › **+** › **App**. Select your games and media apps, choose **Is Closed**, and set it to **Run Immediately**. Give it one action: **Open App › DuoHome**.
- **Quick way in:** put DuoHome in your Dock. You can also set Settings › Accessibility › Touch › **Back Tap** to run a "Open DuoHome" shortcut.

## Home

**Home** is a summary of what you've been up to, laid out like a console's home screen:

- **The hero card:** the selected item, big, with its art, what it is ("Continue Playing · Cloud", "Continue Watching · TV Show"), and its buttons: Resume or Play, and More Info (or All Games, Cloud Games, Music).
- **Beside it:** **Friends Online** from Steam (who's online and what they're playing), once your SteamID and Web API key are in Settings › Store and your friends list is public on Steam. Without that, the panel shows what's playing in Apple Music and what's downloading.
- **Continue:** one row of everything recent, newest first: shows and movies you're partway through (with progress bars), a few new titles, games and cloud games you've played, and music you've played. Each tile has its name and a short line on the art.
- **Shortcuts:** **This week** (hours played this week and your three most played; A opens Games sorted by Most played), your last playlist or album (A plays it), Live TV, Downloads, Discord, Settings and the Store. This week shows once DuoHome has counted some play time.

↑/↓ move between the two rows. **A** plays or opens the selected item: it resumes a show, opens a new movie's page, launches a game or starts an album. **Y** plays a movie or show straight away. **X** opens a movie's or show's page (**More Info**); on a game it jumps to Games (on the Cloud shelf for a cloud game), on music to Music. The hint line at the bottom always says what A, X and Y do.

## Cloud (GeForce NOW in CloudGear)

The **Cloud** shelf in Games holds your GeForce NOW games. They play in **CloudGear**, which streams GeForce NOW at its top quality on iPhone (up to 5K/120, AV1, HDR, 7.1), so install CloudGear from the App Store and sign in to GeForce NOW there first.

**Adding games:** press **Y** on the Cloud shelf (or tap **+**) and the Add screen opens on its **Cloud** tab. Type a name: results come from NVIDIA's public list of GeForce NOW games, with the stores each game is on. The last card always adds exactly what you typed. With a SteamGridDB key (Settings › Artwork), each game gets box art, a banner and a logo.

**Your Steam library (Phase 16):** with your SteamID and Steam Web API key in Settings › Store, the Cloud tab's first card (before you type) is **Your Steam library**; it's also in **Settings › Cloud**. It lists every game you own that's on GeForce NOW (matched to NVIDIA's list by Steam app ID, as the Store does), all ticked, with the ones already in Cloud marked. **A** ticks or unticks, **X** ticks all or none, **Y** adds the ticked ones as Cloud tiles on their Steam copy, so they start in one press; art from SteamGridDB fills in afterwards (found by Steam app ID, so it's the right game). Turn on **Settings › Cloud › Keep it in sync** and games you buy later are added once a day, with a message. Cloud games show your **Steam hours** (which count PC play too) next to DuoHome's own play time. Steam only answers if your profile's game details are public.

**Playing:** select a game and press **A**. The background music fades, CloudGear opens and **the game starts straight away** (once it's set up, below), and the game moves to the front of Cloud and of Home's Recent Cloud Games row.

How it works: CloudGear opens web addresses given as `cloudgear://open?url=…`, and GeForce NOW starts a game from an address with the ID of the **store copy** you play (Steam, Epic…) and the game's **game-id**.

- **Store:** the copy you own has to be the one DuoHome launches. It's filled in from NVIDIA's list when you add a game; for a game on several stores, **Settings › Cloud › Store to pick first** decides (Steam by default). To change one game, open its Game Page (**X**) › **Manage** and pick its **Store**. The game's panel and page show which store it uses ("Cloud · Steam").
- **That's enough for most games:** the store copy alone starts the game (tested with a Steam game). A game with its GeForce NOW link pasted in (**X** › "GeForce NOW game link", from the game's page; it has `game-id=` in it) uses the full link instead.
- **Other stores are a work in progress.** Steam games start in one press. EA app games (Apex Legends) and Xbox / PC Game Pass games (Hollow Knight; NVIDIA's list has no Xbox copies) don't start yet. For those, set the game's Quick Launch link (**X**) to `cloudgear://` so it just opens CloudGear, and pick its Quick Launch bookmark there. The roadmap's Work in progress lists what's still to try.
- **Quick Launch link** (in **X**): a `cloudgear://` link or any web address, opened in CloudGear. It wins over the rest.
- The hero under the game's logo says how it will open ("Starts straight away in CloudGear", or what's missing).

**Settings › Cloud** has the link every game uses (with a button to put the direct-launch link back if you change it), where the game IDs came from, a **link tester** with the forms tried while finding it, **Find CloudGear's URL schemes**, **Try a link**, and CloudGear's **bundle ID** (`com.bitwise.CloudGear`).

Cloud games also show in All Games. Press and hold one, or open its Game Page (**X**) › Manage, to edit or remove it.

## Store

The **Store** tab (between Games and Watch) is for finding new games to play with a controller. It has two stores, switched with **L1/R1**: **App Store** (iPhone games that work with a controller) and **Steam on GeForce NOW** (Steam games you can stream in CloudGear). DuoHome doesn't sell anything: buying happens in Apple's App Store sheet or on Steam's site.

The pills along the top are **App Store · Steam on GeForce NOW · Search · Wishlist**; ↑ from the first row reaches them. Each store opens on rows, with the highlighted game (price, rating, marks, a line about it) filling the top. Every row ends with **Show all**.

**App Store rows:** Great With Controllers and Great Games on iPhone Duo (Apple's own picks, 50 each), your Wishlist and Price Drops, Top Free, Top Paid and Top Grossing (100 each), New Games We Love, New Games, Apple Arcade, the rest of Apple's Games page (Must-Play Games, What We're Playing, Indie Games We Love…), then a row per category (Action, Adventure, Board… Word), each loading when you get near it.

- **Controller games only:** Apple doesn't say which games support a controller anywhere it can be asked, so DuoHome reads the top of each game's App Store page once (about 55 KB of it) and keeps the answer for a week. Games in Apple's Great With Controllers list count straight away. Rows show controller games only (Settings › Store can turn that off) and fill in as games are checked; a row's name says "checking N for controller support" while it does, and a row with none disappears once it's checked.
- **Marks:** Controller; **Made for iPhone Duo** (Apple's Great Games on iPhone Duo list, since the App Store has no badge for it) or **Mentions iPhone Duo** (the game's own description or What's New says so); Apple Arcade; on your Wishlist.

**Steam on GeForce NOW rows:** On Sale (biggest discounts first), Top Sellers and New Releases (Steam's lists, keeping the games on GeForce NOW), New on GeForce NOW (games NVIDIA added since DuoHome last looked; empty the first time), your Wishlist, In Your Library (with a Steam account in Settings › Store), Free to Play, Great With a Controller (full support), then a row per genre. The games are NVIDIA's GeForce NOW list (its Steam copies); prices, reviews and controller support come from Steam, read once a day.

**Show all** puts the whole row in a grid. **X** sorts it (chart position, rating, price, newest or name; on Steam, discount, price, reviews, release date or name), **L1/R1** pick a category (a genre on Steam) and **Menu (≡)** opens the filters:

- **App Store:** price (free, paid, under $5, $10 or $20, Apple Arcade), rating (4★ or 4.5★ and up), number of ratings, controller (controller games or everything) and iPhone Duo.
- **Steam:** price (free, under $10, $20 or $40, on sale), reviews (70%, 80% (Very Positive), 90% or 95% and up), controller (full or partial, full only, or everything) and, with a Steam account, your library.

Show all checks the rest of the row's App Store games for a controller; they appear as they're checked.

**Search** (the pill, or click the right stick): App Store games (Apple's search, games only) or Steam games on GeForce NOW (by name, as you type). Every match shows, with its marks; **X** opens the results in a grid with the same sort and filters.

**Game pages** (**A** on any game): big art, the price (a sale price next to the old one), rating or review score, categories, marks, screenshots (**↓**, then **←/→**; **A** shows one full screen) and the description. The right stick scrolls.

- **App Store:** **Get** opens Apple's App Store sheet inside DuoHome, where you buy or download. It's Apple's screen, so it needs touch; **B** closes it. **Add to Games** adds a Native tile that opens by bundle ID, with art from SteamGridDB; once the game is installed the button says **Play**. **App Store page** opens the game's App Store web page in the Browser.
- **Steam:** **Play in CloudGear** (one press, for games you own on Steam), **Add to Cloud** (a Cloud shelf tile with the game's Steam copy) and **Buy on Steam** (the game's Steam page in the Browser).
- **Wishlist** on both (**Y** anywhere).

**Wishlist:** **Y** on any game adds or removes it. The Wishlist pill opens them all (both stores, price drops first), and each store has a Wishlist row too. DuoHome checks their prices once a day; a drop shows as a toast and at the top of the Wishlist. **Price Drops** (App Store) lists games whose price fell since DuoHome last saw them.

**Settings › Store:** the country for prices (the phone's region by default), **Show only controller games**, your SteamID and Steam Web API key (optional: marks games you own, and adds In Your Library and a Library filter), and **Clear the store caches**.

**Limits:** none of these sources is an official API (Apple's web pages and old chart feed, Steam's public store endpoints, NVIDIA's list), so any of them could change. Each store has its own error card, and the other keeps working. Only Steam copies show on the Steam side; GeForce NOW games from Epic, Ubisoft Connect and the EA app could come later. Steam games you don't own can't be played.

## Watch (TorBox + TMDB)

The **Watch** tab (formerly Movies & TV) turns your TorBox files into a Netflix-style library, even though everything sits in one flat folder. It also has live TV (see "Live TV" below).

**Pills along the top:** **For You** (your TorBox library, below) · **Live TV** · **TV Guide**, then **All Movies**, **All Shows** and **Search**. Press ↑ from the top of whatever's showing to reach them, ←/→ to move, A to pick, and ↓ or B to go back down. Watch remembers which one you were on.

1. Open Settings and fill in **Watch**. Keep the server as `https://webdav.torbox.app`, use the username `torbox`, and paste your TorBox API key as the password.
2. Paste a free **TMDB API key**. Get one at themoviedb.org › Settings › API. Either the API key or the longer Read Access Token works.
3. Tap **Scan library now**. The first scan matches every title with TMDB, so a big library can take a few minutes. After that, the app rescans automatically every 6 hours, and you can press X in Watch to refresh.

**How the flat folder gets sorted:** each file name is read for patterns like `S01E02` or `1x02`, which mean an episode. A year (`Dune.Part.Two.2024…`) means a movie. Season-pack folders (`Show.S02…/E05.mkv`) are handled too. Anything that doesn't match TMDB lands in **Other Videos**, and you can still play it.

**What you get:**

- Rows for Continue Watching, Downloads, Recently Added, Movies, TV Shows, every genre and each decade, plus fun ones:
  - **Picks:** Top Rated, Surprise Me (random titles, new each day), Under 90 Minutes, Epic Length (2h 45m+), Binge in a Weekend (shows with one or two seasons), Never Watched, Started, Never Finished and Comfort Rewatches.
  - **Mixes:** Late-Night Scares, Mind-Benders, Feel-Good, True Stories and Grown-Up Animation.
  - **From TMDB keywords:** Time Travel, Heists, Twist Endings, Based on a Video Game, Post-Apocalyptic and Cult Classics. Titles you already had get their keywords in the background after you update, so these rows can take a minute to show up the first time.
  - **People:** "Directed by …" and "Starring …" for anyone with three or more titles in your library.
- The first rows (Continue Watching, Downloads, Recently Added, Movies, TV Shows) always lead. The rest are shuffled once a day, so the page feels different each day but never moves while you're looking at it.
- Each row shows 10 titles and ends with a **Show all** card that opens the whole row in a grid.
- **All Movies** and **All Shows** in the pills at the top (press up from the first row): full-screen poster grids you can sort and filter by genre.
- Detail pages with title art, rating, runtime, genres, the full cast with photos, and the crew. The **right stick** scrolls the page, and ↓ past the last button or episode moves down a screen at a time (↑ comes back).
- Movies in a collection show the rest of it as a row of posters in release order. The ones in your library open their page (B brings you back); the ones you don't have are dimmed and say "Not in your library".
- For shows, a season picker and episode list with stills.
- **Two built-in players.** Movies and shows (streamed or downloaded) start in the **Dolby player**, which plays Dolby Atmos (Dolby Digital Plus and TrueHD), TrueHD and Dolby Vision through Apple's own video and audio. The line under the title says what's playing. If it can't play a file, **VLC** takes over at the same spot; it handles MKV, HEVC, DTS/TrueHD and embedded subtitles, in stereo. **R3** (or the button next to Fit) switches between them for one video, and **Settings › Watch › Dolby player** turns the Dolby player off. Both resume where you left off and move on to the next episode. The Dolby player is on the `dolby-player` branch only for now.
- **Downloads** for watching offline (see "Offline movies and shows" below).

**Search:** press the **Search** pill at the top of Watch (press up from the first row, then → to Search), or click the right stick in For You. Search by title, actor, director, genre or year (`1999`, `90s`), and the poster grid updates as you type. With a controller you type on a glass on-screen keyboard: the d-pad or stick moves between keys, A types, B deletes (and hides the keyboard when the text is empty), X adds a space, Y jumps to the results, L1/R1 move the cursor, and Menu switches between lowercase, caps and symbols. Tap the search field to use the normal iOS keyboard instead.

### Offline movies and shows

Save movies and episodes on the phone and watch them with no connection, in the same player.

- **On a movie's page:** the **Download** button next to Play (it shows the size), or **X** with a controller. While it downloads, the button shows how far along it is; X (or the button) pauses it and carries on. The trash button (or **Y** twice) removes it.
- **On a show's page:** **Download season** next to the season pills downloads every episode of that season (X on the Play button does the same), and X on a highlighted episode downloads just that one. Press and hold an episode to download or remove it by touch. Each episode shows a ring while it downloads and a filled arrow once it's saved.
- **Versions:** when TorBox has more than one copy of a movie, Download saves the one picked in **Settings › Watch › Downloads › Version to download** (best quality or smallest file), and each copy in the page's Versions list has its own download button.
- **The Downloads row** in Watch lists what's saved (or on its way), newest first, and posters everywhere get a small mark: a ring while downloading, a filled arrow once saved.
- Downloads run in the background: they keep going when you switch apps or lock the phone, and pick up where they stopped after a dropped connection (DuoHome tries again a few times, then marks it "Didn't finish"; tap it in Settings or press X on the page to carry on).
- Play uses the downloaded copy whenever there is one, so it works offline. Posters, backdrops, logos and episode stills for downloaded titles are saved with them, so their pages look right offline too, and a title stays in your library even after you remove it from TorBox.
- **In the Guide (Menu):** while something is downloading, a card at the very top shows it with a progress bar, the percentage and about how long is left ("About 12 min left", worked out from the last half minute or so). Two downloads show one under the other, more show "+3 more", and a season shows as "Season 2: 4 of 10". It's one ↑ above Now Playing; **A** opens the title's page (where X pauses or carries on). It disappears when nothing is downloading.
- **Settings › Watch › Downloads:** space used and free, **Wi-Fi only** (on by default), the version to download, every download (tap to pause or carry on, swipe to remove) and **Remove all downloads**.
- Files download at full size, since nothing re-encodes them: a 1080p episode is roughly 1–4 GB and a 4K remux can be 40–80 GB. DuoHome won't start a download that would leave less than 1 GB free. Downloads aren't included in iCloud backups, and reinstalling DuoHome under a different bundle ID loses them, like the rest of its data.

### Your Letterboxd ratings

Movie pages show your own Letterboxd rating next to the TMDB rating in the info line ("★ 8.4 · You ★★★★½ ♥"), with a heart if you liked it, and a line under it with when you last logged it ("Watched Mar 3, 2026 · Letterboxd").

- **Your diary feed:** DuoHome reads `letterboxd.com/<you>/rss/` when it opens and every 3 hours. The feed has your latest 50 or so diary entries, each with the film's TMDB ID, so they match your movies exactly. Everything it has seen is kept, so ratings build up over time.
- **Your export, once, for everything older:** on letterboxd.com go to **Settings › Data › Export your data**, save the ZIP to Files, then in **Settings › Watch › Letterboxd** tap **Import your export** and pick the ZIP (or its unzipped folder, or `ratings.csv` with `diary.csv` and `likes/films.csv`). The export has no TMDB IDs, so films are matched by title and year: first to your library, then with a TMDB search. Settings shows how many matched and lists any TMDB couldn't find.
- Where the feed and the export disagree, whichever is newer wins.
- **Open on Letterboxd:** the button next to Play (or **→** from Play with a controller) opens the film on Letterboxd for its average rating, in DuoHome's Browser (even with the Letterboxd app installed). DuoHome doesn't show the average itself: Letterboxd's API is by application only.
- **Settings › Watch › Letterboxd:** your username (already set to AChawluk), **Read my feed now**, the import and its matching, and how many films have a rating.

**Grids (All Movies, All Shows, Show all):** the d-pad moves, **A** opens the page, **Y** plays, **X** changes the sort (name, date added, release year, rating or length, plus the row's own order for Show all), **L1/R1** pick a genre, **L2/R2** jump a few rows and **B** closes. Touch the Sort button or the genre pills too. Rest on a title for 5 seconds and it grows to show the overview, year, rating, runtime, genres, director and top cast; move on and it shrinks back.

**Player controls:** A pauses, ←/→ skip 10 seconds, L1/R1 skip 30 seconds, X opens the **Audio** list, Y opens **Subtitles**, ↑ switches between **Fit**, **Fill** (crop to the screen) and **Stretch**, and B closes the player. In the Audio or Subtitles list, ↑/↓ move, A chooses, X/Y switch lists and B closes it; you can also scroll and tap. Your Fit / Fill / Stretch choice is remembered.

## Live TV (Xtream Codes)

**Watch › Live TV** plays your IPTV provider's channels in VLC, and **Watch › TV Guide** shows what's on across them.

**Set it up** in **Settings › Live TV**: the server address your provider gave you (usually like `http://example.com:8080`; most providers use plain `http`), your username and your password, then tap **Sign in and load channels**. Or paste your M3U link (`…/get.php?username=…&password=…`) into the server box and DuoHome fills in all three. The password is kept in the iOS Keychain. The Account section shows your plan's status, when it expires and how many streams it allows at once.

**Live TV:** a grid of your provider's categories, with **Favorites**, **Recently Watched** and **All Channels** first. A opens a category: each channel's logo, number, name, what's on now and how far into it it is. The highlighted channel starts playing in the preview at the top left after a short pause (so moving quickly down the list doesn't start every channel on the way), with now and next beside it.

| Button | In a channel list |
|---|---|
| ↑ / ↓ | Move (the preview follows) |
| L1 / R1 | Page up / down |
| ← / → | Previous / next category |
| A | Watch full screen (or tap the highlighted channel or the preview) |
| Y | Add to Favorites, or remove |
| X | Load the channel list again |
| B | Back to the categories |

A channel counts as **Recently Watched** after ten seconds full screen.

**Full screen:** the preview grows to fill the screen on the same stream, so nothing restarts.

| Button | Full-screen live TV |
|---|---|
| ↑ / ↓ or L1 / R1 | Previous / next channel in the list you came from, with a banner showing now and next |
| A | The banner, with **Channels · Quad box · Favorite · Audio · Subtitles · Fit**: ←/→ to pick one, A again to use it |
| X | The channel list over the video: ↑/↓ move, ←/→ change category, A switches, Y favorites, B closes |
| Y | Back to the last channel |
| B | Back to the preview |

**TV Guide:** channels down the side and half-hour columns across, with a line at the current time. The highlighted channel plays in the preview at the top left, next to the highlighted show's time and description.

| Button | In the TV Guide |
|---|---|
| ← / → | The previous / next show in the row (it scrolls through time; there's no catch-up, so it stops at now) |
| ↑ / ↓ | Change channel (the preview follows) |
| L1 / R1 | Change category (the guide opens on the channel playing, or on Favorites when you have some) |
| A | Watch full screen |
| Y | Add to Favorites, or remove |
| B | Back to now |
| X | Download the guide again |

The guide is your provider's XMLTV file (`xmltv.php`). It downloads in the background, keeps your channels from two hours ago to a day and a half ahead, and refreshes every 8 hours. Channels it doesn't cover get now and next from the provider one at a time. If what's on now looks a few hours off, your provider's guide is in another time zone: **Settings › Live TV › Move guide times** by whole hours until it matches.

**Streams at once:** **Settings › Live TV › Streams at once**, 1 to 4 (2 by default; your plan's limit is shown next to it). With 2 or more, the next channel starts behind the one you're watching and swaps in once it plays, so there's no black gap, and the channel list over full-screen video previews the highlighted channel in a small window, so A switches to it at once. If a second stream turns out not to work, DuoHome falls back to one for that change. With 1, DuoHome only ever opens one stream: the preview and full screen share it, and changing channel closes the old stream before opening the new one. Set it to 1 if your plan allows one stream, and to your plan's number for the biggest quad box.

**Quad box (experimental):** up to four live channels on screen at once, for watching several games together. In full screen, press A, then ←/→ to **Quad box** and A. The channel you're watching goes in the first box (without restarting) and the channel list opens for the next box; after each pick it moves on to the next empty one (B stops). Next time, the quad box opens with your last channels. It has as many boxes as **Streams at once** allows (2 gives two boxes).

| Button | In the quad box |
|---|---|
| D-pad | Move between boxes. The highlighted box has a ring, its channel and what's on, and **the only sound**; the others are muted |
| A | The highlighted box full screen; A (or B) again goes back to the quad box. On a box that couldn't play, A tries again |
| X | The channel list for that box: A puts the channel in it (a channel already in another box swaps places with it) |
| L1 / R1 | That box's previous / next channel, skipping channels already in other boxes: the channel shows in the middle of the box and starts once you stop pressing. It steps through the list you came from; if every other channel there is already on screen (a short Favorites list), through the channel's own category, then All Channels |
| Y | Swap that box into the first box (the big one in 1 + 3) |
| R3 | Layout: **2×2**, **1 + 3** (one big box, three small down the side) or **Side by side** (two boxes) |
| B | Leave the quad box for normal full screen on the highlighted channel |
| Menu | Show or hide the names and controls |

Each box keeps 16:9, centered, so the inner display may show thin bars; in portrait the boxes stack. Boxes buffer 3 seconds; a box whose picture freezes for 8 seconds starts again by itself with a 6-second buffer ("Froze: restarted with a longer buffer"). A box that fails says "Couldn't play" without touching the others: that's likely when your plan is at its limit because another device is watching. The status bar shows the layout, how many boxes are playing and the data used (each HD channel is roughly 3–8 Mbps). A warning appears at the top if a box drops frames or stalls, or if the phone gets hot; if four is too many, set Streams at once to 3 or 2 (or press R3 for Side by side).

**Stream format:** Automatic asks for MPEG-TS (`/live/…/<id>.ts`) unless your plan only allows HLS; you can pick either in Settings › Live TV. **If channels show "couldn't be played" but work in other IPTV apps, switch Stream format to HLS (.m3u8)**: some providers' MPEG-TS streams don't play in DuoHome's player.

Live TV lets go of its streams when DuoHome goes to the background and picks the channel (or the whole quad box) up again when you come back.

## Music

The **Music** tab controls the Apple Music app. It shows big artwork for what's playing, along with play/pause, skip, your playlists and your recently added albums. A mini player also appears in the header. Allow access the first time you open the tab. Songs streamed from Apple Music sometimes come without artwork, so DuoHome looks the cover up in Apple's iTunes catalog when that happens.

Tap a playlist or album (or press A) to open its songs in a floating window. Pick any song to play from there, or shuffle the whole thing.

**Controls:** A opens the selected playlist or album, Y pauses, and L1/R1 skip to the previous or next track. In the song window, ↑/↓ move, A plays from the selected song, X shuffles and B closes it.

**From anywhere:** press **Menu** for the Guide. While Apple Music has a song loaded (playing or paused), a Now Playing card sits at the top with the art, the time left and the controls (under the downloads card, while something downloads). Press ↑ to reach it: **A** plays or pauses, and **←/→** or **L1/R1** skip.

**Search:** tap **Search** in the Music tab or click the right stick. The **Apple Music** tab searches Apple's catalog for songs, albums and artists and plays them through the Music app (this needs an Apple Music subscription; albums play in order and artists play their best-known songs). The **Your library** tab searches your playlists, albums, artists and songs. A plays, Y pauses, L2/R2 switch tabs.

## Smart Home (Apple Home)

The **Smart Home** tab (between Music and Browser) shows your Apple Home through HomeKit, driven by the controller. It needs the HomeKit entitlement to survive sideloading (see "Install it"). Where it didn't, the tab is hidden and **Settings › Smart Home › HomeKit check** shows what's missing.

The first time you open it, iOS asks to let DuoHome use your Home data.

- **Pills along the top:** **Scenes**, then each room, then **Cameras**. **L1/R1** move between them.
- **Tiles:** a glass tile per light, switch, outlet, fan, blind, thermostat, lock, garage door and sensor (an accessory with several parts, like a power strip, gets one per part), with its state ("On · 60%", "21°", "Locked", "Motion"). Names lose the room's name, like the Home app ("Bedroom Lamp" in the Bedroom is "Lamp").
- **Controller:** ↑/↓ move, **A** turns a light or switch on or off (opens or closes a blind, runs a scene, watches a camera), **←/→** dim a light by 10% (a fan's speed, a blind's position, a thermostat by half a degree; dimming a light that's off turns it on), **X** reads everything again, **Y** switches homes if you have more than one.
- **The panel beside the tiles** shows the highlighted one bigger, with a slider for touch, the accessories a scene changes, or a camera's latest snapshot.
- **Cameras** (your Scrypted/Blink cameras in Apple Home): **A** opens the camera live and full screen through HomeKit. **←/→** switch cameras, **Y** turns the sound on or off, **B** closes. Background music pauses while one plays.
- Locks and garage doors show their state but don't open from DuoHome; use the Home app for those.

**Movie mode (Settings › Smart Home):** pick a scene to run when a movie or show starts playing in Watch (for example lights dimmed), and another for when it stops. The "stopped" scene waits 6 seconds, so going straight into the next episode doesn't flash the lights. **Live TV full screen counts too** (on by default) includes Live TV and the quad box. Make the scenes in the Home app first.

## Look and feel

DuoHome looks like a game console's home screen (Phase 15): deep navy, frosted glass cards, full-color art inside them, and a white focus ring with a soft halo. One header row has the DuoHome mark, the tabs in one glass pill (L2/R2), the controller, battery and time, and your profile (tap it for the Guide). Each tab has a big hero card for what's selected, with a side panel beside it (friends, Live Now, Recently Played, the Wishlist), and tiles with their names on the art. Behind everything is a soft glow of what's selected, and a plain hint line sits at the bottom. The first look (monochrome, with muted art) is the **Classic** theme. Themes can change all of it.

**Settings › Appearance, themes and wallpaper:**

- **Themes:** Default (the console look) and Classic come with DuoHome. Or describe a look ("rainy neon city", "Game Boy green") and Apple Intelligence makes it on the iPhone, or tap **Surprise me**. A theme sets the colors, how colorful artwork is, the font, weight and text size, how round corners are, the glass (frosted, clear or tinted), how much the focused card grows, and the wallpaper (yours, a built-in pattern in the theme's colors, or a picture made in Image Playground). Preview it, **Try again**, change one thing with another line, or edit every setting by hand. **Try it on** shows it on the real screens for 15 seconds: **A** keeps it, **B** goes back. Text is always kept readable (colors are moved until they pass the WCAG contrast levels). Your themes are saved in a list, and can be shared as `.duotheme` files. **If a theme ever gets in the way, hold B while DuoHome opens** and it starts on the Default theme. Without Apple Intelligence, Make one by hand still works.
- **Light and Dark:** Light, Dark or Match System. Themes made for only Dark or only Light keep DuoHome in that appearance while they're on. Videos always play on black.
- **Wallpaper:** pick one of six built-in abstract wallpapers (Graphite, Silk, Contours, Dunes, Dots, Rays) or a photo from Photos, then set **Blur** and **Dim**. Use one wallpaper for everything, or one per tab. It shows behind Home and Games when there's no cover art, behind Music when nothing is playing, behind Watch until a title's art loads, and around the Browser.

## Outer display, TV and glasses

**The outer display** (Phase 17): close the Duo and DuoHome switches to a compact layout made for the 5.4-inch screen. The tabs move to a glass rail on the leading side, under the camera (icons with their names, your avatar at the bottom for the Guide), with the tab's name and the controller, battery and time along the top. Hero cards are shorter, side panels fold away (friends online become a chip on Home's hero), Home's shortcuts are a row of chips (two columns in portrait), Games shows five box arts across with the selected game in a strip along the bottom (art, last played, play time, **Play** and **Game Page**), and hint lines are shorter. Folding or unfolding is a resize, so the tab, shelf and selection stay where they were. **Settings › Display, TV and glasses › Outer display** can keep the inner display's layout there instead.

**A TV or the XREAL One Pro:** plug a TV into the dock (HDMI), connect the glasses over USB-C, or AirPlay to an Apple TV, and while DuoHome is in front it shows its own screen there, laid out as a 16:9 console screen and scaled up to the display (the same layout on a 1080p TV, a 4K TV or the glasses), not a mirrored copy of the phone with bars. The header says what DuoHome is on ("LG TV · 4K") and shows the iPhone's battery. The controller drives it; movies, shows, Live TV and Music fill the display, and sound goes where iOS sends it (the TV, the glasses or AirPods).

- **The iPhone goes nearly black:** "DuoHome is on LG TV", the controller, the iPhone's battery and the time, in dim gray on black (OLED pixels are off, so it saves battery and heat). The iPhone doesn't auto-lock meanwhile. **Tap it** to bring DuoHome back to the phone (the display then says DuoHome is on the iPhone); the Guide's **Show on LG TV** sends it back. On the display, the Guide's **Show on the iPhone** does the same from the controller.
- **Settings, Manage and Discord open on the iPhone,** since the display can't be touched; **B** still closes them. Apple's App Store sheet (a Store game's Get) does too.
- **Unplugging** brings DuoHome back to the phone, where you were.
- **Opening a game** hands the display to it: a game that supports external displays uses it its own way, anything else is mirrored at the phone's shape. DuoHome takes the display back when you return.
- **Settings › Display, TV and glasses:** what's connected (name, resolution, refresh rate), **Use the display for DuoHome** (off mirrors the iPhone instead), **Size** (Standard, or Larger for a TV across the room) and **Edge margin** (None, Small, Large, for TVs that crop the edges; the glasses don't need one).

## Sound

**Settings › Sound:**

- **UI sounds:** short original clicks and whooshes for moving, hitting the end of a row, selecting, going back, switching tabs and launching. Turn them off or set the volume there.
- **Background music:** plays while Apple Music is idle. Settings › Sound shows what it's doing right now (playing, or why it's paused). Choose the built-in ambient loop, or import your own track from Files (MP3, M4A, WAV or AIFF). Copyrighted console menu music can't come with the app, but you can import your own copy. It fades out when Apple Music or another app starts playing, when a video plays or when you launch a game, and fades back in when you come back.

Both mix with your other audio and follow the silent switch, so with the switch on you won't hear either.

## Browser

The **Browser** tab is a full web browser you can drive with the controller. Pages open in their mobile versions by default.

**Links stay in DuoHome.** Links anywhere in the app (Letterboxd, Steam pages, links in Discord) open in the Browser, never in Safari or another app, and a page stays in the Browser even when an app claims its address (letterboxd.com, store.steampowered.com). App Store links open Apple's App Store sheet inside DuoHome. Links meant for other apps (`steam://`, `letterboxd://`, `mailto:`…) don't open them; a toast says so. What you open on purpose still opens its app: tiles, CloudGear, the Discord app button and **X › Open in Safari**.

To give the page room, the header and tab pills hide in the Browser and the page runs all the way to the bottom of the screen; the toolbar has the time, battery and a Guide button instead. The button hints float over the bottom of the page for a few seconds when you open it (X › Show controls keeps them up), and **X › Full screen** hides the toolbar until you press Y or X.

| Button | In the Browser |
|---|---|
| Left stick | Move the cursor. It moves faster the further you push, and slows down over links. It turns into a ring over anything clickable and a text bar over text boxes. Push past the top or bottom edge to scroll. |
| Right stick | Scroll smoothly (it also scrolls boxes inside a page, like a chat or a sidebar, when the cursor is over them) |
| **L2** or **A** | Click |
| **R2** | Right-click: DuoHome's menu with Open in new tab, Copy link, Copy image address, Back, Forward and Reload (unless the site shows its own menu) |
| L1 / R1 | Back / forward |
| B | Back (when you let go). With no page to go back to, a tab a link opened closes, and otherwise you return to the tab you came from |
| Hold B | Home |
| Y | Address bar: type a web address or a search. ↑ from the top row of keys reaches your bookmarks |
| X | Menu: new tab, tabs, bookmarks, bookmark this page, home page, reload, desktop site, full screen, show controls, make this my home page, open in Safari, close tab |
| D-pad ↑ / ↓ | Scroll about a screen |
| D-pad ← / → | Previous / next tab |
| Right stick click | Reload |
| Left stick click | Home page |
| Menu (≡) | The Guide, for the other tabs (L2/R2 are clicks here) |

**Typing into a page:** click a text box and the controller keyboard opens with whatever's already in it. **Y** types it in and presses Enter (to search or sign in), **R2** types it in without pressing Enter (say, a username before the password), and **L2** cancels. Passwords show as dots. Drop-down menus open as a list you can pick from with ↑/↓ and A.

**Tabs and bookmarks:** links that open a new window open a new tab. X › Tabs lists them (A switches, X closes one). Bookmark a page with the star or X › Bookmark this page; X › Bookmarks opens them, and X there removes one. Your tabs come back the next time you open DuoHome.

**Desktop sites:** X › Request desktop site loads the page again as a Mac would see it and lays it out at desktop width (1280), so sites like Google and Reddit show their desktop layouts, zoomed out to fit. Mobile addresses like `m.youtube.com` switch to `www.`. X › Request mobile site switches back.

**Settings › Browser:** your home page, search engine (Google, DuckDuckGo or Bing), whether new tabs open desktop sites (tabs a page opens keep that page's setting), and clearing history, cookies and sign-ins. The Browser keeps its own sign-ins, separate from the Discord panel.

Touch works as normal; touching the page hides the cursor until you move the stick. Anything playing in the Browser pauses when you switch tabs, and the background music pauses while a page plays sound.

**Limits:** sites see controller clicks as script clicks, not real taps, so the few that insist on a real tap (some sign-in pop-ups, CAPTCHAs) need a touch. Clicks can't reach inside frames from other sites (like an embedded video's own buttons); touch those too.

## Discord

Press **Menu** to open the Guide, then choose **Discord**. It opens Discord's own web client in a full-screen panel. Sign in once and it stays signed in, and press **B** or **Done** to close it.

- Text chat works in the panel, and voice should work there too while DuoHome is open.
- iOS pauses the panel when you switch to a game. **For voice while you play, join the call in the Discord app** (Guide › Open the Discord app), then launch your game from DuoHome. The Discord app keeps voice running in the background.

## Backup and restore

**Settings › Backup and restore** (Phase 16) saves everything in DuoHome in one `.duohome` file: your tiles and their art, every setting, wallpapers and your background music track, Watch's library with its TMDB matches (so nothing has to be matched again) and your watch progress, the Letterboxd import, Live TV favorites, the Store's Wishlist, the Browser's bookmarks, home page and tabs, your themes and your play time.

- **Back up now** makes the file and opens Files' Save sheet (iCloud Drive or On My iPhone), or share it.
- **Keys and passwords** (TorBox, TMDB, SteamGridDB, Live TV, Steam) go in only with **Include keys and passwords** on and a passcode set. They're locked with it (AES-GCM, with the key made from the passcode by PBKDF2), since a backup file can end up anywhere. Without them, a restore keeps the keys already on the phone.
- **Automatic backups:** pick a folder in Files once (iCloud Drive is best). DuoHome writes a backup there when it opens, at most once a day, and keeps the last 5 (files you save there yourself are never removed). This is the one that saves you when a re-sign or a reinstall wipes the app.
- **Restore:** pick a backup and DuoHome shows what's in it (when and where it was made, how many tiles, games with art, Watch titles, Wishlist games, themes, bookmarks, favorites and play sessions, and whether it has keys). Restoring replaces DuoHome's tiles, settings and libraries with it the next time DuoHome opens, before anything loads, so tap **Close DuoHome now** and open it again. Permissions on the phone (Apple Music, the microphone, HomeKit) aren't touched.
- **Left out:** downloaded movies and shows (too big; the backup lists them so you can download them again), caches, the Discord sign-in and Apple Music.
- **Ready for the Mac:** the file is plain JSON plus images, with shared settings kept apart from this device's own (CloudGear, Smart Home, downloads, open tabs), so a backup will restore on the Mac app too, and every tile, watch progress, favorite, Wishlist game, bookmark and theme records when it last changed, for syncing later (Phase 19).

The older tiles-only `.json` library file can still be imported and exported there.

## Play time

DuoHome counts how long you play (Phase 16): it notes when it opens a tile (any game or app, CloudGear included) and when you come back to DuoHome, and the time between is a session. A session over 6 hours counts as 6 (the phone was probably locked mid-game), and one under a minute doesn't count. The **Come back to DuoHome** automation (section 4) makes it accurate.

It shows on the Games panel and game pages ("Play time", with this week's), as a **Most played** sort on Games (**R3**), as **This week** on Home, and in each tile's editor (Game Page › Manage) with **Reset play time**. Cloud games add your Steam hours. Play time is kept as sessions, so backups keep it and hours played on the iPhone and the Mac can add up later.

## Voice search

Press **L3** (click the left stick) on any controller keyboard, or the **mic key** next to the space bar, and speak: Watch, Music, Store and Add search, and the Browser's address bar and text boxes (Phase 16). The mic glows and the words appear in the box as you say them. It stops after a short pause (or press **L3** again) and searches; **B** cancels. In the Browser's text boxes it just types the words, so a form isn't sent by accident.

Recognition happens on the iPhone (iOS 26's SpeechAnalyzer, or Apple's older recognizer set to on-device only), so nothing is sent anywhere. Background music and Apple Music go quiet while it listens. The first time, iOS asks for the microphone and speech recognition, and may download the language once. **Settings › Voice search** turns the mic key and L3 off.

## Controls

| Button | Action |
|---|---|
| D-pad / left stick | Move (hold to scroll) |
| A | Open |
| B | Close menus (in the Browser: back a page, or hold it to go Home) |
| X | A game's page (Games; Manage is there); on Home, a movie's page (More Info) or the game's or album's tab; on a movie or show page, download |
| Y | Add, in Games, aimed at the shelf (App Store, installed apps, emulator games, GeForce NOW games); play, on a movie or show in Home; favorite, on a live channel; Wishlist, in the Store |
| L1 / R1 | Switch shelf in Games: All Games · Native · Cloud · Switch · PS2 · Wii · GameCube (↑/↓ move through the grid); in the Store, App Store · Steam on GeForce NOW; in Smart Home, Scenes · rooms · Cameras |
| L2 / R2 | Switch tabs: Home · Games · Store · Watch · Music · Smart Home (when HomeKit works) · Browser (in the Browser, L2/R2 click; use Menu) |
| ← / → | In Smart Home, dim the highlighted light; on a movie page, → from Play reaches Open on Letterboxd |
| Right stick | Scroll a movie's, show's or Store game's page (and the Browser) |
| Right stick click | Search Watch, Music or the Store; sort Games (Recently played · Most played); change the layout in the quad box |
| Left stick click | Voice search on any controller keyboard (in the Browser's page: Home) |
| ↑ from the top (Store) | The Store pills: App Store · Steam on GeForce NOW · Search · Wishlist |
| ↑ from the top (Watch) | The Watch pills: For You · Live TV · TV Guide · All Movies · All Shows · Search |
| Menu (≡) | Guide: downloads in progress, Now Playing, Steam friends online, tabs, Discord, recently played, add, settings (or tap your profile at the top right) |
| View (⧉) | Settings |

Touch works too: tap to select, tap again to open, and press and hold for Game Page, Manage and Remove.

In Games, the **All** shelf sorts by recently played, so whatever you played last is first when you come back (R3 switches to Most played). Sideloaded apps can get wiped when you reinstall, so turn on automatic backups in **Settings › Backup and restore**.

---

## Project layout

```
project.yml                  XcodeGen spec (bundle ID, Info.plist, icon)
.github/workflows/build.yml  Cloud build → DuoHome.ipa (ad hoc signed with HomeKit) and DuoHome-without-HomeKit.ipa
Support/DuoHome.entitlements The HomeKit entitlement
scripts/ci-build.sh          Build script the workflow runs
DuoHome/
  DuoHomeApp.swift           App entry, hides status bar + home indicator
  RootView.swift             Header, section tabs, Guide, search layer and controller routing
  Home/                      The Home tab: recent movies and TV, games, cloud games and music
  LauncherSection.swift      The Games tab: shelves, tiles and launching
  Cloud/                     CloudGear launching, the GeForce NOW game list, your Steam library (SteamLibrary, SteamLibraryView), Settings › Cloud
  Backup/                    Backup and restore: what goes in (BackupFormat), the archive, automatic backups and restoring (BackupManager), Settings › Backup, and the change ledger for syncing later (SyncLedger)
  PlayTime/                  Play time sessions, totals, this week and the Games sort
  Display/                   Which display DuoHome is on (inner, outer, TV), the shared stores, a TV's or the glasses' window (scene accessory, scaled 16:9 canvas), the iPhone's nearly-black screen and Settings › Display
  Store/                     The Store tab: App Store and Steam sources (AppStoreAPI, SteamAPI), StoreModel (rows, caches, controller checks, Wishlist, price drops), rows, Show all grids, search, game pages, Apple's App Store sheet, Settings › Store
  Browser/                   The Browser tab: tabs, controller cursor, page script, menus, address bar
  Components.swift           Liquid Glass header, shelves, hero details, tiles, hints, backdrop
  Theme.swift                Every color, font, corner, glass and focus zoom (from the active theme), Light / Dark / Match System, pill and button styles
  Console/                   The console look's shared parts (header, hero card, side panel, tiles, shortcuts, hint line, focus), Steam friends, and library game pages
  Themes/                    Themes: the theme model and readability check (ThemeSpec), saved themes, trying one out and the hold-B safe start (ThemeStore), the Apple Intelligence theme maker (ThemeMaker), .duotheme files, the Keep banner and previews, Settings › Themes and the editor
  Wallpaper.swift            Wallpaper settings, built-in abstract wallpapers, blur and dim
  AppearanceSettingsView.swift  Settings › Appearance, themes and wallpaper
  Sound/                     Synthesized UI sounds, background music, Settings › Sound
  Apps/                      Add screen: App Store search, installed apps, RewindBox games, cloud games
  Art/                       SteamGridDB client, art auto-fill and the artwork picker
Extras/RewindBox/            Patch that adds play links to RewindBox, with instructions
  Keyboard/                  Reusable controller keyboard, search field and full-screen search layout, and voice search (VoiceInput)
  Media/                     Watch: the pills (WatchView), TorBox, TMDB, rows (MediaRows), grids, search, detail pages and collections, the player (PlayerView; MoviePlayback picks Dolby or VLC), downloads (Downloads, DownloadViews)
  LiveTV/                    Live TV: Xtream Codes client, channels and favorites, XMLTV guide, the live player (corner preview, full screen and the quad box), TV Guide, Settings › Live TV
  Music/                     Apple Music control, playlists and albums, song window
  Letterboxd/                Your Letterboxd feed and export (CSV and ZIP reading), matching, Settings › Letterboxd
  SmartHome/                 The Smart Home tab: HomeKit homes and tiles, cameras, the HomeKit check, movie mode, Settings › Smart Home
  GuideView.swift            Slide-out Guide panel (Menu button), with the downloads and Now Playing cards
  Discord.swift              Built-in Discord web client panel
  EditorView.swift           Add / edit a tile
  SettingsView.swift         Controls, return-automation help, links to Backup and voice search
  ControllerInput.swift      GameController → button events with key repeat, press-and-hold, and per-frame stick streams
  PageScroller.swift         Lets the right stick and d-pad scroll a SwiftUI page directly
  AppLauncher.swift          Shortcut / URL / bundle-ID launching
  LibraryStore.swift         Saves library.json + cover art in Documents
  Models.swift               Data model, haptics (each paired with a UI sound)
```

## Ideas to vibe-code next

- A grid view for big libraries, plus favorites and folders
- An ultrawide (32:9) layout for the XREAL One Pro, if the glasses offer that mode to the iPhone
- Show each tile's controller layout before you launch it
- iPhone and Mac in sync through iCloud Drive, shared saves included (Phase 19 in the roadmap)
