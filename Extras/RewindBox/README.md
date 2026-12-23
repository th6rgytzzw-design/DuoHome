# RewindBox play links (for DuoHome game tiles)

RewindBox can't open a specific game from a link on its own: its `neostation://` scheme only
takes RetroArch's library callback (still true in 0.0.12). This patch adds a play link, so each
RewindBox game can be its own tile on DuoHome's Games shelves, and quitting the game brings you
back to DuoHome:

```
neostation://play?title=Super%20Mario%20Galaxy&system=wii&return=duohome://
neostation://play?file=Super%20Mario%20Galaxy%20(USA).rvz
```

(RewindBox still uses its original `neostation` URL scheme and bundle ID, `com.neogamelab.neostation`.)

- `title` matches the name RewindBox's library shows, or the ROM's own title. Case, punctuation
  and tags like "(USA)" don't matter. If nothing matches exactly, the first title that contains
  it is used.
- `file` matches the ROM file name exactly (ignoring case).
- `system` is optional and narrows the search to one console: `gc`, `wii`, `ps2`, `ds`, `3ds`,
  `switch`, `switch2`, `ps3`, `xbox360`, `psp` or `ps1`.
- `return` is optional: when the game closes, RewindBox opens it. Only a `duohome://` link is
  accepted, so a link can't send RewindBox anywhere else. DuoHome adds `return=duohome://` to
  its tiles unless Settings › Come back here after a game › Back to DuoHome after RewindBox games
  is off. A game that fails to start stays in RewindBox, so you can read why.
- If no game matches, RewindBox just opens normally. A link that cold-starts RewindBox waits for
  the library to load, then opens the game.

The patch adds one file, `lib/services/play_link_service.dart`, and two lines to `lib/main.dart`
that pass incoming links to it before RetroArch's library callback. It opens games through
RewindBox's own launch flow (`launchGameWithDialog`), the same one its Search screen uses, and
goes back with `url_launcher`, which RewindBox already uses.

## Applying it

It applies cleanly to the **0.0.12** release (Build 968, Dec 23, 2026). The 0.0.11 version of
this patch no longer applies to 0.0.12: 0.0.12 added an import where the patch adds its own.
On your Mac:

```bash
git clone https://github.com/TarbleFR/RewindBox.git
cd RewindBox
git checkout 0.0.12
git apply /path/to/rewindbox-play-links.patch
```

Then build RewindBox the way its README describes ("Build from source"; Flutter 3.47.2 and
Xcode 27.1 with the iOS 27.1 SDK for 0.0.12).

**You no longer need your own iPhone Duo changes.** 0.0.12 is built with the iOS 27.1 SDK and
`UIRequiresFullScreen = false`, with hinge-aware layouts, so it fills the Duo by itself
(RewindBox's notes say it hasn't been tested on a physical Duo yet). It also shows its own
screen on a TV or the XREAL One Pro (iOS 27's scene accessory), and its pause menus all work with
a controller.

**Back up your RewindBox saves first** (Files › On My iPhone › RewindBox): RewindBox's notes warn
that re-signing can reset its container. DuoHome's backups don't include RewindBox's saves.

**Not yet compiled.** It was written against RewindBox's source and checked to apply to 0.0.12,
but this environment has no Flutter toolchain, so the first build on your Mac is its first
compile. If Flutter reports an error in `play_link_service.dart`, it'll be a small one: paste it
into a chat.

## In DuoHome

Add a tile from **Add › RewindBox game**: type the game's name as RewindBox shows it, then pick
its console (Xbox 360, Switch 2 and PS1 are there since Phase 18). Or edit any tile and set
**Open with** to **RewindBox game**. A console without its own shelf (anything but Switch, PS2,
Wii and GameCube) gets one on Games once it has a game. Without the patch, these tiles open
RewindBox to its library.
