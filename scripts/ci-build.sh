#!/bin/bash
# Builds an unsigned DuoHome.ipa on a GitHub macOS runner.
#
# PATCH_SDK (optional, e.g. 27.1): if the runner's iOS SDK is older than this, the app binary is
# marked as built with that SDK. iPhone Duo decides between the small compatibility window and
# full screen from that number, so this lets an Xcode 26 build fill the inner display.
set -euo pipefail

# Newest non-beta Xcode on the runner
XCODE=$(ls -d /Applications/Xcode_*.app 2>/dev/null | grep -iv beta | sort -V | tail -1 || true)
if [ -n "$XCODE" ]; then
  echo "Using $XCODE"
  sudo xcode-select -s "$XCODE"
fi
XCODE_VER=$(xcodebuild -version | awk 'NR==1 {print $2}')
SDK_VER=$(xcrun --sdk iphoneos --show-sdk-version)
echo "Xcode $XCODE_VER, iOS SDK $SDK_VER"

# XcodeGen: the prebuilt release is much faster than Homebrew; fall back to Homebrew if needed.
if curl -fsSL -o /tmp/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip \
   && unzip -q -o /tmp/xcodegen.zip -d /tmp && [ -x /tmp/xcodegen/bin/xcodegen ]; then
  XCODEGEN=/tmp/xcodegen/bin/xcodegen
else
  brew install xcodegen
  XCODEGEN=xcodegen
fi
"$XCODEGEN" generate

# Swift packages (VLCKit, AetherEngine) are kept in build/SourcePackages so the workflow can cache them.
xcodebuild -resolvePackageDependencies \
  -project DuoHome.xcodeproj \
  -scheme DuoHome \
  -derivedDataPath build/DerivedData \
  -clonedSourcePackagesDirPath build/SourcePackages \
  -quiet
# AetherEngine is written for Xcode 27; this gets it through Xcode 26 (see the script).
python3 scripts/patch-aetherengine.py build/SourcePackages/checkouts/AetherEngine

xcodebuild \
  -project DuoHome.xcodeproj \
  -scheme DuoHome \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build/DerivedData \
  -clonedSourcePackagesDirPath build/SourcePackages \
  -skipPackagePluginValidation \
  -quiet \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build

APP=build/DerivedData/Build/Products/Release-iphoneos/DuoHome.app
INFO="Xcode $XCODE_VER, iOS SDK $SDK_VER"

if [ -n "${PATCH_SDK:-}" ] && [ "$SDK_VER" != "$PATCH_SDK" ] \
   && [ "$(printf '%s\n%s\n' "$SDK_VER" "$PATCH_SDK" | sort -V | head -1)" = "$SDK_VER" ]; then
  MIN_OS=$(/usr/libexec/PlistBuddy -c "Print :MinimumOSVersion" "$APP/Info.plist" 2>/dev/null || echo "26.0")
  echo "Marking binary as built with iOS SDK $PATCH_SDK (min iOS $MIN_OS)"
  if xcrun vtool -set-build-version ios "$MIN_OS" "$PATCH_SDK" -replace -output "$APP/DuoHome.patched" "$APP/DuoHome"; then
    mv "$APP/DuoHome.patched" "$APP/DuoHome"
    xcrun vtool -show-build "$APP/DuoHome" || true
    INFO="$INFO, marked as iOS SDK $PATCH_SDK so it fills the iPhone Duo screen"
  else
    echo "vtool failed; leaving the binary as built"
  fi
fi

# The Dolby player is its own framework, and AetherEngine's FFmpeg is several more. Xcode doesn't always
# copy frameworks that only a package framework uses, and the app wouldn't open without one. So copy
# in whatever is linked but missing.
PRODUCTS=$(dirname "$APP")
for PASS in 1 2 3; do
  for BIN in "$APP/DuoHome" "$APP"/Frameworks/*.framework; do
    [ -d "$BIN" ] && BIN="$BIN/$(basename "$BIN" .framework)"
    [ -f "$BIN" ] || continue
    for NEEDED in $(otool -L "$BIN" | awk '/@rpath\/.*\.framework\// {print $1}' | sed -E 's|@rpath/([^/]*\.framework)/.*|\1|' | sort -u); do
      [ -d "$APP/Frameworks/$NEEDED" ] && continue
      FOUND=$(find "$PRODUCTS" -maxdepth 2 -type d -name "$NEEDED" -not -path "$APP/*" | head -1)
      if [ -z "$FOUND" ]; then echo "error: $(basename "$BIN") needs $NEEDED, which wasn't built"; exit 1; fi
      echo "Adding $NEEDED, which $(basename "$BIN") uses"
      mkdir -p "$APP/Frameworks"
      cp -R "$FOUND" "$APP/Frameworks/"
    done
  done
done
# Its few resource files too: it looks for them next to the app's own.
for BUNDLE in "$PRODUCTS"/AetherEngine_*.bundle; do
  NAME=$(basename "$BUNDLE")
  if [ -d "$BUNDLE" ] && [ -z "$(find "$APP" -type d -name "$NAME" | head -1)" ]; then
    echo "Adding $NAME"
    cp -R "$BUNDLE" "$APP/"
  fi
done
ls "$APP/Frameworks"

# VLCKit still ships 32-bit code (armv7, armv7s) next to arm64. No iPhone since iOS 11 can run it, and
# siboot refuses an IPA that contains any, so everything bundled with the app is cut down to arm64.
# AetherEngine's FFmpeg is arm64 only, but in the multi-architecture wrapper, which goes too.
while IFS= read -r -d '' BIN; do
  ARCHS=$(xcrun lipo -archs "$BIN" 2>/dev/null) || continue # not a binary
  xcrun lipo -info "$BIN" | grep -q "in the fat file" || continue # already just one
  echo "Keeping only arm64 in ${BIN#"$APP"/} (was: $ARCHS)"
  xcrun lipo "$BIN" -thin arm64 -output "$BIN.arm64"
  chmod u+w "$BIN"
  cat "$BIN.arm64" > "$BIN" # keeps the file's permissions
  rm "$BIN.arm64"
done < <(find "$APP" -type f -print0)

rm -rf Payload DuoHome.ipa DuoHome-without-HomeKit.ipa
mkdir -p Payload
cp -R "$APP" Payload/

# The same app without a signature, as every build before Phase 11 was: the fallback if a
# sideloading tool refuses the HomeKit entitlement.
zip -qry DuoHome-without-HomeKit.ipa Payload

# DuoHome.ipa: ad-hoc signed with Support/DuoHome.entitlements (HomeKit), so sideloading tools
# that keep an app's entitlements can ask for HomeKit when they re-sign it. Anything nested is
# signed first, then the app.
ENTITLEMENTS=Support/DuoHome.entitlements
if [ -f "$ENTITLEMENTS" ]; then
  if [ -d Payload/DuoHome.app/Frameworks ]; then
    find Payload/DuoHome.app/Frameworks -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -print0 \
      | while IFS= read -r -d '' nested; do codesign --force --sign - --timestamp=none "$nested" || echo "Could not sign $nested"; done
  fi
  if codesign --force --sign - --timestamp=none --entitlements "$ENTITLEMENTS" Payload/DuoHome.app; then
    codesign -d --entitlements - Payload/DuoHome.app || true
    INFO="$INFO, ad-hoc signed with the HomeKit entitlement (DuoHome-without-HomeKit.ipa is unsigned)"
  else
    echo "Ad-hoc signing failed; DuoHome.ipa is unsigned too"
  fi
fi
zip -qry DuoHome.ipa Payload
echo "$INFO" > build-info.txt
echo "Built: $INFO"
