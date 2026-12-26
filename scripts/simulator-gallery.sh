#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
gallery="$PWD/build/gallery"
mkdir -p "$gallery/screens"
cp -R EnjoyMusic EnjoyMusic.xcodeproj "$gallery/"
cp scripts/SimulatorGallery.swift "$gallery/EnjoyMusic/EnjoyMusicApp.swift"
images="$gallery/EnjoyMusic/Assets.xcassets/Gallery.imageset"
mkdir -p "$images"
cp scripts/Gallery.jpg "$images/"
echo '{"images":[{"filename":"Gallery.jpg","idiom":"universal","scale":"1x"}],"info":{"author":"xcode","version":1}}' > "$images/Contents.json"
cd "$gallery"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for key in sorted(devices, reverse=True) if "iOS" in key
           for d in devices[key] if d["name"].startswith("iPhone")))
')
xcrun simctl boot "$udid" || true
xcodebuild -quiet -project EnjoyMusic.xcodeproj -scheme EnjoyMusic -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMusic.app
container=$(xcrun simctl get_app_container "$udid" app.enjoymusic.ios data)
if [[ "$#" == 0 ]]; then set -- launch launch-dark login login-dark home classic lyrics immersive library settings; fi
for screen in "$@"; do
    ready="$container/Documents/ready-$screen"
    rm -f "$ready"
    SIMCTL_CHILD_GALLERY_SCREEN="$screen" xcrun simctl launch --terminate-running-process "$udid" app.enjoymusic.ios
    # Under load the launch screen can still be visible after a fixed delay.
    for attempt in {1..90}; do
        [[ -f "$ready" ]] && break
        sleep 1
    done
    [[ -f "$ready" ]] || { echo "View did not appear: $screen"; exit 1; }
    # Allow the production artwork loader to finish on cold simulator launches.
    if [[ "$screen" == login* ]]; then sleep 12; else sleep 5; fi
    xcrun simctl io "$udid" screenshot "screens/$screen.png"
    xcrun simctl terminate "$udid" app.enjoymusic.ios
done
