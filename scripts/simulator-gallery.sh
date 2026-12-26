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
# Only instrument the temporary simulator copy. Release builds never include fixtures.
python3 - <<'GALLERY'
from pathlib import Path
def seed(file, old, new):
    path = Path("EnjoyMusic") / file
    source = path.read_text()
    assert source.count(old) == 1, file
    path.write_text(source.replace(old, new))
seed("Core/APIClient.swift", "config.waitsForConnectivity = true",
     "config.protocolClasses = [GalleryProtocol.self]")
seed("Views/MainTabView.swift", "self.initialHome = initialHome", """self.initialHome = initialHome
        if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "album" {
            _homeRoutes = State(initialValue: [.album(source: "demo", id: "0", title: "风停以前")])
        }""")
seed("Views/PlayerView.swift", ".onChange(of: player.lyrics.isEmpty)", """.task {
            guard ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "motion" else { return }
            try? await Task.sleep(for: .seconds(3))
            for panel in 0..<3 {
                if panel == 0 { showQueueSheet = true }
                if panel == 1 { showQualitySheet = true }
                if panel == 2 { showMoreSheet = true }
                try? await Task.sleep(for: .seconds(1.7))
                closeSheet()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: player.lyrics.isEmpty)""")
GALLERY
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for key in sorted(devices, reverse=True) if "iOS" in key
           for d in devices[key] if d["name"].startswith("iPhone")))
')
xcrun simctl boot "$udid" || true
cp ../../scripts/GestureTests.swift .
if ! ruby -e 'require "xcodeproj"' 2>/dev/null; then
  gem install --no-document --user-install xcodeproj -v 1.27.0
fi
ruby ../../scripts/gesture-target.rb
sed -i '' 's/\.accessibilityHint("打开播放页")/.accessibilityIdentifier("miniOpen")/' EnjoyMusic/Components/FloatingMiniPlayer.swift
xcodebuild -quiet -project EnjoyMusic.xcodeproj -scheme Gestures -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData \
    -parallel-testing-enabled NO test
