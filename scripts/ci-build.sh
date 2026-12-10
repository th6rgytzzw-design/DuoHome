#!/bin/bash
# Builds an unsigned DuoHome.ipa on a GitHub macOS runner.
#
# PATCH_SDK (optional, e.g. 27.1): if the runner's iOS SDK is older than this, the app binary is
# marked as built with that SDK. iPhone Duo decides between the small compatibility window and
# full screen from that number, so this lets an Xcode 26 build fill the inner display.
set -euo pipefail

# Newest non-beta Xcode on the runner
XCODE=$(ls -d /Applications/Xcode_*.app | grep -iv beta | sort -V | tail -1)
echo "Using $XCODE"
sudo xcode-select -s "$XCODE"
XCODE_VER=$(xcodebuild -version | head -1 | awk '{print $2}')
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

# Swift packages (VLCKit) are kept in build/SourcePackages so the workflow can cache them.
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

rm -rf Payload DuoHome.ipa
mkdir -p Payload
cp -R "$APP" Payload/
zip -qry DuoHome.ipa Payload
echo "$INFO" > build-info.txt
echo "Built: $INFO"
