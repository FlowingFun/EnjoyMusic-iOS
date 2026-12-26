#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
gallery="$PWD/build/gallery"
mkdir -p "$gallery/screens"
cp -R EnjoyMusic EnjoyMusic.xcodeproj "$gallery/"
cp scripts/SimulatorGallery.swift "$gallery/EnjoyMusic/EnjoyMusicApp.swift"
cd "$gallery"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for key in sorted(devices, reverse=True) if "iOS" in key
           for d in devices[key] if d["name"].startswith("iPhone")))
')
xcrun simctl boot "$udid"
xcodebuild -quiet -project EnjoyMusic.xcodeproj -scheme EnjoyMusic -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMusic.app
for screen in classic immersive library settings home; do
    SIMCTL_CHILD_GALLERY_SCREEN="$screen" xcrun simctl launch --terminate-running-process "$udid" app.enjoymusic.ios
    sleep 9
    xcrun simctl io "$udid" screenshot "screens/$screen.png"
    xcrun simctl terminate "$udid" app.enjoymusic.ios
done
