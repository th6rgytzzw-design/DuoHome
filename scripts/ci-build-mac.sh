#!/bin/bash
# Builds DuoHome for Mac on a GitHub macOS runner: one app for both Apple silicon and Intel Macs,
# signed ad hoc (no Apple developer account needed), zipped as DuoHome-Mac.zip.
#
# Compile errors are also collected in build/mac-errors.txt, which the workflow uploads.
set -euo pipefail

# Newest non-beta Xcode on the runner
XCODE=$(ls -d /Applications/Xcode_*.app | grep -iv beta | sort -V | tail -1)
echo "Using $XCODE"
sudo xcode-select -s "$XCODE"
XCODE_VER=$(xcodebuild -version | awk 'NR==1 {print $2}')
SDK_VER=$(xcrun --sdk macosx --show-sdk-version)
echo "Xcode $XCODE_VER, macOS SDK $SDK_VER"

# XcodeGen: the prebuilt release is much faster than Homebrew; fall back to Homebrew if needed.
if curl -fsSL -o /tmp/xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/latest/download/xcodegen.zip \
   && unzip -q -o /tmp/xcodegen.zip -d /tmp && [ -x /tmp/xcodegen/bin/xcodegen ]; then
  XCODEGEN=/tmp/xcodegen/bin/xcodegen
else
  brew install xcodegen
  XCODEGEN=xcodegen
fi
"$XCODEGEN" generate

mkdir -p build
set +e
xcodebuild \
  -project DuoHome.xcodeproj \
  -scheme DuoHomeMac \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData \
  -clonedSourcePackagesDirPath build/SourcePackages \
  -skipPackagePluginValidation \
  -quiet \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  build 2>&1 | tee build/xcodebuild-mac.log
STATUS=${PIPESTATUS[0]}
set -e

# Every distinct compile error, file and line first, for fixing in one go.
grep -E "(error|fatal error):" build/xcodebuild-mac.log | sed -E 's#^.*/DuoHome(Mac)?/#\1/#' | sort -u > build/mac-errors.txt || true
if [ "$STATUS" -ne 0 ]; then
  echo "::group::Compile errors ($(wc -l < build/mac-errors.txt | tr -d ' '))"
  cat build/mac-errors.txt
  echo "::endgroup::"
  exit "$STATUS"
fi

APP=build/DerivedData/Build/Products/Release/DuoHome.app
INFO="Xcode $XCODE_VER, macOS SDK $SDK_VER, Apple silicon and Intel"

# Ad hoc signature: everything nested first, then the app. macOS runs ad hoc signed apps once you
# allow them in System Settings › Privacy & Security (Open Anyway).
if [ -d "$APP/Contents/Frameworks" ]; then
  find "$APP/Contents/Frameworks" -maxdepth 1 \( -name "*.framework" -o -name "*.dylib" \) -print0 \
    | while IFS= read -r -d '' nested; do codesign --force --sign - --timestamp=none "$nested" || echo "Could not sign $nested"; done
fi
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP" && echo "Signature OK"
lipo -info "$APP/Contents/MacOS/DuoHome" || true

rm -f DuoHome-Mac.zip
ditto -c -k --sequesterRsrc --keepParent "$APP" DuoHome-Mac.zip
echo "$INFO, ad-hoc signed" > build-info-mac.txt
echo "Built: $(cat build-info-mac.txt)"
