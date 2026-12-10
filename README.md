# DuoHome

All encompassing duo launcher.

A full-screen, controller-first launcher for the iPhone Duo. You get one console-style home for your games, emulators, sideloaded apps and media apps, and you can drive it with a controller.

**One thing iOS won't allow:** no app can replace the real Home Screen. DuoHome is an app that opens your other apps. A Shortcuts automation can bring you back to it whenever you close a game, which makes it feel like a console.

---

## 1. Build the .ipa (no Mac needed)

1. Create a new repository on GitHub. Private is fine.
2. Upload everything in this folder and keep the folder structure. On your Windows laptop, use **Add file › Upload files** and drag the folder's contents in.
   - Check that `.github/workflows/build.yml` came along, because hidden folders sometimes get skipped. If it's missing, use **Add file › Create new file**, name it `.github/workflows/build.yml`, and paste in the contents.
3. Open the **Actions** tab. **Build IPA** runs on every push. You can also start it with **Run workflow**. It takes about 5 minutes.
4. On your phone, open the repo's **Releases › latest** and download `DuoHome.ipa`.

iPhone Duo only fills its inner display for apps built with the iOS 27.1 SDK. GitHub's Xcode 27 machines keep running out of capacity, so the workflow builds on an Intel machine with Xcode 26 and marks the app binary as built with the iOS 27.1 SDK. A build takes about 5 minutes.

**When you have the Mac mini again:** run `brew install xcodegen`, then `xcodegen generate`, then `open DuoHome.xcodeproj`. Pick your Team under Signing & Capabilities and run it on the Duo.

## 2. Install it

Sideload `DuoHome.ipa` the same way you install your other apps (Sideloadly, SideStore, AltStore, and so on).

## 3. Hook up your apps

Each tile opens its app in one of three ways. You choose the way when you add the tile (Y button, or **+**) or edit it (X button, or press and hold the tile). New tiles start on **Bundle ID**.

| Method | How it works | Use it for |
|---|---|---|
| **Bundle ID** *(default)* | Opens the app instantly with no Shortcuts flash. If it ever fails, the tile's optional **fallback shortcut** runs instead | Any app whose bundle ID you know (your sideloading app shows it) |
| **Shortcut** | Runs a Shortcut that opens the app. Shortcuts shows up for a split second. | Anything, sideloaded apps included |
| **URL scheme** | Opens the app directly, e.g. `infuse://` | Apps that register a scheme |

**Finding a bundle ID:** Sideloadly, SideStore and AltStore show each app's bundle ID. Sideloading can change it (for example adding your team ID), so copy it from there rather than guessing. App Store apps keep their usual ID, like `com.firecore.infuse`. Switching an existing Shortcut tile to Bundle ID keeps its shortcut as the fallback.

**Setting up a Shortcut (about 10 seconds per app):** open Shortcuts and tap **+**. Add an **Open App** action, pick the app, and name the shortcut exactly what's typed on the tile.

The sample tiles are already set up this way:

- **Infuse** uses `infuse://`
- **Kodi** uses a shortcut named "Open Kodi"
- **RewindBox** uses a shortcut named "Open RewindBox"
- **CloudGear** uses a shortcut named "Open CloudGear"

**Switch games built with nx2apple:** each game is its own app, so add one tile per game, each with its own "Open …" shortcut.

**Apps you build yourself (Kodi, RewindBox):** add a URL scheme to their Info.plist, for example:

```xml
<key>CFBundleURLTypes</key>
<array><dict>
  <key>CFBundleURLSchemes</key>
  <array><string>kodiduo</string></array>
</dict></array>
```

Then switch the tile to **URL scheme** with `kodiduo://`. The app opens instantly without the Shortcuts flash.

**Cover art:** edit a tile, then tap **Add cover art** and pick any image from Photos.

## 4. Make it feel like a console

- **Return to DuoHome when you close a game:** open Shortcuts › Automation › **+** › **App**. Select your games and media apps, choose **Is Closed**, and set it to **Run Immediately**. Give it one action: **Open App › DuoHome**.
- **Quick way in:** put DuoHome in your Dock. You can also set Settings › Accessibility › Touch › **Back Tap** to run a "Open DuoHome" shortcut.

## Movies & TV (TorBox + TMDB)

The **Movies & TV** tab turns your TorBox files into a Netflix-style library, even though everything sits in one flat folder.

1. Open Settings and fill in **Movies & TV**. Keep the server as `https://webdav.torbox.app`, use the username `torbox`, and paste your TorBox API key as the password.
2. Paste a free **TMDB API key**. Get one at themoviedb.org › Settings › API. Either the API key or the longer Read Access Token works.
3. Tap **Scan library now**. The first scan matches every title with TMDB, so a big library can take a few minutes. After that, the app rescans automatically every 6 hours, and you can press X in Movies & TV to refresh.

**How the flat folder gets sorted:** each file name is read for patterns like `S01E02` or `1x02`, which mean an episode. A year (`Dune.Part.Two.2024…`) means a movie. Season-pack folders (`Show.S02…/E05.mkv`) are handled too. Anything that doesn't match TMDB lands in **Other Videos**, and you can still play it.

**What you get:**

- Rows for Continue Watching, Recently Added, Movies, TV Shows, Top Rated, movie collections, every genre and each decade.
- Detail pages with title art, rating, runtime, genres, the full cast with photos, and the crew.
- For shows, a season picker and episode list with stills.
- A built-in VLC player that handles MKV, HEVC, DTS/TrueHD and embedded subtitles. It resumes where you left off and moves on to the next episode.

**Search:** press the **Search** button at the top of Movies & TV (press up from the first row), or click the right stick. Search by title, actor, director, genre or year (`1999`, `90s`), and the poster grid updates as you type. With a controller you type on a glass on-screen keyboard: the d-pad or stick moves between keys, A types, B deletes (and hides the keyboard when the text is empty), X adds a space, Y jumps to the results, L1/R1 move the cursor, and Menu switches between lowercase, caps and symbols. Tap the search field to use the normal iOS keyboard instead.

**Player controls:** A pauses, ←/→ skip 10 seconds, L1/R1 skip 30 seconds, X changes the audio track, Y changes subtitles, ↑ switches between **Fit**, **Fill** (crop to the screen) and **Stretch**, and B closes the player. Your Fit / Fill / Stretch choice is remembered.

## Music

The **Music** tab controls the Apple Music app. It shows big artwork for what's playing, along with play/pause, skip, your playlists and your recently added albums. A mini player also appears in the header. Allow access the first time you open the tab. Songs streamed from Apple Music sometimes come without artwork, so DuoHome looks the cover up in Apple's iTunes catalog when that happens.

Tap a playlist or album (or press A) to open its songs in a floating window. Pick any song to play from there, or shuffle the whole thing.

**Controls:** A opens the selected playlist or album, Y pauses, and L1/R1 skip to the previous or next track. In the song window, ↑/↓ move, A plays from the selected song, X shuffles and B closes it.

## Look and feel

DuoHome is monochrome: graphite and white in Dark, paper and ink in Light, with neutral Liquid Glass and plain tiles. Cover art, posters and album art keep their color; the big backdrop art behind each tab is toned down so it doesn't compete with the interface.

**Settings › Appearance and wallpaper:**

- **Theme:** Light, Dark or Match System. Videos always play on black.
- **Wallpaper:** pick one of six built-in abstract wallpapers (Graphite, Silk, Contours, Dunes, Dots, Rays) or a photo from Photos, then set **Blur** and **Dim**. Use one wallpaper for everything, or one per tab. It shows behind Home when a tile has no cover art, behind Music when nothing is playing, and behind Movies & TV until a title's art loads.

## Sound

**Settings › Sound:**

- **UI sounds:** short original clicks and whooshes for moving, hitting the end of a row, selecting, going back, switching tabs and launching. Turn them off or set the volume there.
- **Background music:** plays while Apple Music is idle. Choose the built-in ambient loop, or import your own track from Files (MP3, M4A, WAV or AIFF). Copyrighted console menu music can't come with the app, but you can import your own copy. It fades out when Apple Music or another app starts playing, when a video plays or when you launch a game, and fades back in when you come back.

Both mix with your other audio and follow the silent switch, so with the switch on you won't hear either.

## Discord

Press **Menu** to open the Guide, then choose **Discord**. It opens Discord's own web client in a full-screen panel. Sign in once and it stays signed in, and press **B** or **Done** to close it.

- Text chat works in the panel, and voice should work there too while DuoHome is open.
- iOS pauses the panel when you switch to a game. **For voice while you play, join the call in the Discord app** (Guide › Open the Discord app), then launch your game from DuoHome. The Discord app keeps voice running in the background.

## Controls

| Button | Action |
|---|---|
| D-pad / left stick | Move (hold to scroll) |
| A | Open |
| B | Close menus |
| X | Manage selected |
| Y | Add |
| L1 / R1 (or up / down) | Switch shelf: All · Games · Emulators · Media · Apps |
| L2 / R2 | Switch tabs: Home · Movies & TV · Music |
| Right stick click | Search Movies & TV |
| Menu (≡) | Guide: tabs, Discord, recently played, add, settings |
| View (⧉) | Settings |

Touch works too: tap to select, tap again to open, and press and hold to manage.

The **All** shelf sorts by recently played, so whatever you played last is first when you come back. Settings has library backup export and import. Sideloaded apps can get wiped when you reinstall, so export now and then.

---

## Project layout

```
project.yml                  XcodeGen spec (bundle ID, Info.plist, icon)
.github/workflows/build.yml  Cloud build → unsigned DuoHome.ipa
scripts/ci-build.sh          Build script the workflow runs
DuoHome/
  DuoHomeApp.swift           App entry, hides status bar + home indicator
  RootView.swift             Header, section tabs, Guide, search layer and controller routing
  LauncherSection.swift      The Home section: shelves, tiles and launching
  Components.swift           Liquid Glass header, shelves, hero details, tiles, hints, backdrop
  Theme.swift                Every color, Light / Dark / Match System, pill and button styles
  Wallpaper.swift            Wallpaper settings, built-in abstract wallpapers, blur and dim
  AppearanceSettingsView.swift  Settings › Appearance and wallpaper
  Sound/                     Synthesized UI sounds, background music, Settings › Sound
  Keyboard/                  Reusable controller keyboard and search field
  Media/                     Movies & TV: TorBox, TMDB, browse rows, search, detail pages, VLC player
  Music/                     Apple Music control, playlists and albums, song window
  GuideView.swift            Slide-out Guide panel (Menu button)
  Discord.swift              Built-in Discord web client panel
  EditorView.swift           Add / edit a tile
  SettingsView.swift         Controls, return-automation help, backup
  ControllerInput.swift      GameController → button events with key repeat
  AppLauncher.swift          Shortcut / URL / bundle-ID launching
  LibraryStore.swift         Saves library.json + cover art in Documents
  Models.swift               Data model, haptics (each paired with a UI sound)
```

## Ideas to vibe-code next

- Fetch cover art automatically (for example from SteamGridDB, with your own API key)
- A grid view for big libraries, plus favorites and folders
- A different layout for the outer display than for the inner display
- Show each tile's controller layout before you launch it
- iCloud sync of the library
