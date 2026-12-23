#!/bin/bash
# Looks inside a finished IPA for what would stop it installing or opening:
#   - binaries that aren't plain arm64 (siboot refuses 32-bit code)
#   - frameworks that are linked but missing, or without the Info.plist that re-signing needs
#   - AetherEngine's resource bundle (the Dolby player crashes without it)
#   - AetherEngine calling VLC's copy of FFmpeg instead of its own
# macOS only. Usage: check-ipa.sh DuoHome.ipa
set -euo pipefail

IPA="$1"
DIR=$(mktemp -d)
unzip -q "$IPA" -d "$DIR"
APP=$(echo "$DIR"/Payload/*.app)
BAD=0
problem() { echo "error: $*"; BAD=1; }

echo "== $(basename "$IPA"): $(stat -f %z "$IPA") bytes"
for PART in "$APP" "$APP"/Frameworks/*.framework; do
  NAME=$(basename "$PART"); NAME=${NAME%.*}
  BIN="$PART/$NAME"
  [ -f "$PART/Info.plist" ] || problem "$NAME has no Info.plist"
  ID=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$PART/Info.plist" 2>/dev/null || true)
  EXE=$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$PART/Info.plist" 2>/dev/null || true)
  [ -n "$ID" ] || problem "$NAME has no bundle identifier"
  [ "$EXE" = "$NAME" ] || problem "$NAME names '$EXE' as its executable"
  if [ ! -f "$BIN" ]; then problem "$NAME has no binary"; continue; fi
  BUILD=$(xcrun vtool -show-build "$BIN" | awk '/platform|minos| sdk/ {printf "%s %s  ", $1, $2}')
  echo "$NAME  $ID  [$(lipo -archs "$BIN")]  $BUILD"
  for NEEDED in $(otool -L "$BIN" | awk '/@rpath\// {print $1}' | sort -u); do
    case "$NEEDED" in @rpath/libswift*) continue ;; esac
    [ -e "$APP/Frameworks/${NEEDED#@rpath/}" ] || problem "$NAME needs $NEEDED, which isn't in the app"
  done
done

echo "== Binaries that aren't plain arm64"
while IFS= read -r FILE; do
  if file -b "$FILE" | grep -q "Mach-O"; then
    ARCHS=$(lipo -archs "$FILE")
    if [ "$ARCHS" != "arm64" ] || file -b "$FILE" | grep -q universal; then problem "${FILE#"$APP"/} is [$ARCHS]"; fi
  fi
done < <(find "$APP" -type f)

if [ -d "$APP/Frameworks/TheaterEngine.framework" ]; then
  echo "== Dolby player"
  otool -l "$APP/Frameworks/TheaterEngine.framework/TheaterEngine" | awk '/LC_RPATH/ {getline; getline; print "TheaterEngine rpath", $2}'
  otool -l "$APP/DuoHome" | awk '/LC_RPATH/ {getline; getline; print "DuoHome rpath", $2}'
  find "$APP" -name "*.bundle" -print | sed "s|$APP/||"
  find "$APP" -name "silent-atmos.mp4" -print | sed "s|$APP/||"
  if [ ! -f "$APP/AetherEngine_AetherEngine.bundle/silent-atmos.mp4" ] \
     && [ ! -f "$APP/Frameworks/TheaterEngine.framework/AetherEngine_AetherEngine.bundle/silent-atmos.mp4" ]; then
    problem "AetherEngine's resource bundle isn't where it looks for it"
  fi
  # Which library each FFmpeg call is tied to.
  xcrun dyld_info -fixups "$APP/Frameworks/TheaterEngine.framework/TheaterEngine" \
    | grep -oE "[A-Za-z0-9]+/_(av|sws|swr)[a-z0-9]*_[a-z0-9_]+" | sort -u > "$DIR/calls"
  echo "TheaterEngine's FFmpeg calls, by library:"
  cut -d/ -f1 "$DIR/calls" | sort | uniq -c
  [ -s "$DIR/calls" ] || problem "found no FFmpeg calls in TheaterEngine"
  if grep -q "^MobileVLCKit/" "$DIR/calls"; then problem "TheaterEngine calls VLC's FFmpeg"; fi
  if otool -L "$APP/DuoHome" | grep -q AetherLib; then echo "note: DuoHome itself links AetherEngine's FFmpeg"; fi
  echo "TrueHD Atmos code: $(nm "$APP/Frameworks/TheaterEngine.framework/TheaterEngine" 2>/dev/null | grep -ciE "truehd" || true) symbols, $(strings -a "$APP/Frameworks/TheaterEngine.framework/TheaterEngine" | grep -ciE "truehd" || true) strings"
fi

rm -rf "$DIR"
[ "$BAD" = 0 ] && echo "All good"
exit "$BAD"
