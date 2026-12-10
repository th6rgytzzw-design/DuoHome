# RewindBox play links (for DuoHome game tiles)

RewindBox can't open a specific game from a link on its own. This patch adds one, so each
RewindBox game can be its own tile on DuoHome's Games shelf:

```
neostation://play?title=Super%20Mario%20Galaxy&system=wii
neostation://play?file=Super%20Mario%20Galaxy%20(USA).rvz
```

(RewindBox still uses its original `neostation` URL scheme and bundle ID, `com.neogamelab.neostation`.)

- `title` matches the name RewindBox's library shows, or the ROM's own title. Case, punctuation
  and tags like "(USA)" don't matter. If nothing matches exactly, the first title that contains
  it is used.
- `file` matches the ROM file name exactly (ignoring case).
- `system` is optional and narrows the search to one console: `gc`, `wii`, `ps2`, `ds`, `3ds`,
  `switch`, `ps3` or `psp`.
- If no game matches, RewindBox just opens normally. A link that cold-starts RewindBox waits for
  the library to load, then opens the game.

The patch adds one file, `lib/services/play_link_service.dart`, and two lines to `lib/main.dart`
that pass incoming links to it before RetroArch's library callback. It opens games through
RewindBox's own launch flow (`launchGameWithDialog`), the same one its Search screen uses.

## Applying it

It applies cleanly to the **0.0.11** release and to `main` as of December 10, 2026. On your Mac:

```bash
git clone https://github.com/TarbleFR/RewindBox.git
cd RewindBox
git checkout 0.0.11
git apply /path/to/rewindbox-play-links.patch
```

Then build RewindBox the way its README describes ("Build from source"; Flutter 3.47.2 and
Xcode 26.3), and apply your iPhone Duo changes as before.

**Not yet compiled.** It was written against RewindBox's source and checked to apply, but this
environment has no Flutter toolchain, so the first build on your Mac is its first compile. If
Flutter reports an error in `play_link_service.dart`, it'll be a small one: paste it into a chat.

## In DuoHome

Add a tile from **Add › RewindBox game**: type the game's name as RewindBox shows it, then pick
its console. Or edit any tile and set **Open with** to **RewindBox game**. Without the patch,
these tiles open RewindBox to its library.
