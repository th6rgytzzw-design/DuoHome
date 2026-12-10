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

The workflow uses GitHub's `xcode-27` runner, so the app is built with the iOS 27 SDK. The app also has a proper launch screen and uses the scene lifecycle, which together should make it run at native resolution on the inner display instead of letterboxed.

**When you have the Mac mini again:** run `brew install xcodegen`, then `xcodegen generate`, then `open DuoHome.xcodeproj`. Pick your Team under Signing & Capabilities and run it on the Duo.

## 2. Install it

Sideload `DuoHome.ipa` the same way you install your other apps (Sideloadly, SideStore, AltStore, and so on).

## 3. Hook up your apps

Each tile opens its app in one of three ways. You choose the way when you add the tile (Y button, or **+**) or edit it (X button, or press and hold the tile).

| Method | How it works | Use it for |
|---|---|---|
| **Shortcut** | Runs a Shortcut that opens the app. Shortcuts shows up for a split second. | Anything, sideloaded apps included |
| **URL scheme** | Opens the app directly, e.g. `infuse://` | Apps that register a scheme |
| **Bundle ID** *(experimental)* | Private iOS API that only sideloaded apps can call | Try it with the **Test it** button. If iOS 27 blocks it, use Shortcut |

**Setting up the Shortcut method (about 10 seconds per app):** open Shortcuts and tap **+**. Add an **Open App** action, pick the app, and name the shortcut exactly what's typed on the tile.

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

## Controls

| Button | Action |
|---|---|
| D-pad / left stick | Move (hold to scroll) |
| A | Open |
| B | Close menus |
| X | Edit selected |
| Y | Add |
| L1 / R1 (or up / down) | Switch shelf: All · Games · Emulators · Media · Apps |
| L2 / R2 | Jump 5 |
| Menu | Settings |

Touch works too: tap to select, tap again to open, and press and hold to edit.

The **All** shelf sorts by recently played, so whatever you played last is first when you come back. Settings has library backup export and import. Sideloaded apps can get wiped when you reinstall, so export now and then.

---

## Project layout

```
project.yml                  XcodeGen spec (bundle ID, Info.plist, icon)
.github/workflows/build.yml  Cloud build → unsigned DuoHome.ipa
DuoHome/
  DuoHomeApp.swift           App entry, hides status bar + home indicator
  HomeView.swift             The console home: shelves, carousel, input handling, launching
  Components.swift           Tiles, top bar, clock/battery, hints, backdrop
  EditorView.swift           Add / edit a tile
  SettingsView.swift         Controls, return-automation help, backup
  ControllerInput.swift      GameController → button events with key repeat
  AppLauncher.swift          Shortcut / URL / bundle-ID launching
  LibraryStore.swift         Saves library.json + cover art in Documents
  Models.swift               Data model, colors, haptics
```

## Ideas to vibe-code next

- Fetch cover art automatically (for example from SteamGridDB, with your own API key)
- UI sounds and optional background music
- A grid view for big libraries, plus favorites and folders
- A different layout for the outer display than for the inner display
- Show each tile's controller layout before you launch it
- iCloud sync of the library
