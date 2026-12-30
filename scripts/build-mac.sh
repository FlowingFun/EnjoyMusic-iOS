#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?marketing version required}"
number="${2:?build number required}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && "$number" =~ ^[0-9]+$ ]] || exit 2
out="$PWD/build"
mkdir -p "$out"
work=$(mktemp -d "$out/mac.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
xcodebuild -quiet -project EnjoyMusic.xcodeproj -scheme EnjoyMusic \
  -configuration Release -destination 'generic/platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath "$work/build" MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$number" \
  ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app="$work/build/Build/Products/Release-maccatalyst/EnjoyMusic.app"
bin="$app/Contents/MacOS/EnjoyMusic"
lipo "$bin" -verify_arch arm64 x86_64
lipo -archs "$bin"
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
test "$(plutil -extract CFBundleVersion raw "$plist")" = "$number"
test -z "$(plutil -extract EnjoyMusicAPIBaseURL raw "$plist")"
plutil -extract LSMinimumSystemVersion raw "$plist" || xcrun vtool -show-build "$bin"
# Ad-hoc distribution for local testing. No private server URL or signing credentials.
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"
mkdir "$work/disk"
ditto "$app" "$work/disk/EnjoyMusic.app"
ln -s /Applications "$work/disk/Applications"
dmg="$out/EnjoyMusic-Mac.dmg"
for attempt in 1 2 3; do
  if hdiutil create -ov -format UDZO -volname "EnjoyMusic $version" -srcfolder "$work/disk" "$dmg"; then break; fi
  sleep 3
done
test -s "$dmg"
hdiutil verify "$dmg"
shasum -a 256 "$dmg"
