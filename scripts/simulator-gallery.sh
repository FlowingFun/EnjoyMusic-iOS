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
# Only the gallery copy forces the queue button into its pressed visual state.
seed("Core/Theme.swift", "struct EnjoyPressStyle: ButtonStyle {", """struct EnjoyPressStyle: ButtonStyle {
    var galleryQueue = false""")
seed("Core/Theme.swift", "enabled && configuration.isPressed",
     'enabled && (configuration.isPressed || (galleryQueue && ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "press"))')
seed("Views/PlayerView.swift", """.buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel(label)""", """.buttonStyle(EnjoyPressStyle(galleryQueue: symbol == "list.bullet", compact: true))
        .accessibilityLabel(label)""")
seed("Core/AccountStore.swift", "private(set) var favorites:", "var favorites:")
seed("Core/APIClient.swift", "config.waitsForConnectivity = true",
     "config.protocolClasses = [GalleryProtocol.self]")
seed("Views/MainTabView.swift", "self.initialHome = initialHome", """self.initialHome = initialHome
        let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
        if screen.hasPrefix("artist") {
            _homeRoutes = State(initialValue: [.artist(source: "demo", id: "0", title: "林夏")])
        } else if screen.hasPrefix("playlist") {
            _homeRoutes = State(initialValue: [.playlist(source: "demo", id: "0", title: "山海之间")])
        } else if screen.hasPrefix("album") {
            _homeRoutes = State(initialValue: [.album(source: "demo", id: "0", title: "风停以前")])
        }""")
seed("Views/SettingsView.swift", "cacheLimitMB = await AudioCacheManager.shared.limitMB", """let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
            if screen == "password" { showPasswordSheet = true }
            if screen == "nickname" { showNicknameSheet = true }
            cacheLimitMB = await AudioCacheManager.shared.limitMB""")
seed("Views/LoginView.swift", ".sheet(isPresented: $showServerSettings)", """.task {
            if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "login-server" {
                try? await Task.sleep(for: .seconds(2))
                showServerSettings = true
            }
        }
        .sheet(isPresented: $showServerSettings)""")
seed("Components/TrackRowView.swift", ".accessibilityLabel(\"更多操作\")", """.accessibilityLabel("更多操作")
            .task {
                if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "recommend-options",
                   recommendation, track.trackId == "1", track.title == "红色日记" {
                    showingOptions = true
                }
            }""")
seed("Views/MainTabView.swift", ".sheet(item: $playlistPickerTrack)", """.task {
            if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "picker" {
                playlistPickerTrack = GalleryProtocol.tracks.first
            }
        }
        .sheet(item: $playlistPickerTrack)""")
seed("Views/PlayerView.swift", ".onChange(of: player.lyrics.isEmpty)", """.task {
            let scene = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
            if scene == "queue" { showQueueSheet = true }
            if scene == "quality-dark" { showQualitySheet = true }
            if scene == "more" { showMoreSheet = true }
            guard scene == "motion" else { return }
            let marker = URL.documentsDirectory.appending(path: "record-motion")
            for _ in 0..<180 {
                if FileManager.default.fileExists(atPath: marker.path) { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            try? await Task.sleep(for: .seconds(1))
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
xcodebuild -quiet -project EnjoyMusic.xcodeproj -scheme EnjoyMusic -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData build
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMusic.app
container=$(xcrun simctl get_app_container "$udid" app.enjoymusic.ios data)
if [[ "$#" == 0 ]]; then set -- launch launch-dark login login-dark home classic lyrics immersive library settings; fi
for screen in "$@"; do
    ready="$container/Documents/ready-$screen"
    rm -f "$ready" "$container/Documents/record-motion"
    SIMCTL_CHILD_GALLERY_SCREEN="$screen" xcrun simctl launch --terminate-running-process "$udid" app.enjoymusic.ios
    # Under load the launch screen can still be visible after a fixed delay.
    for attempt in {1..90}; do
        [[ -f "$ready" ]] && break
        sleep 1
    done
    [[ -f "$ready" ]] || { echo "View did not appear: $screen"; exit 1; }
    if [[ "$screen" == motion ]]; then
        xcrun simctl io "$udid" recordVideo --codec=h264 "screens/motion.mp4" &
        recorder=$!
        # Wait for the recorder to warm up before triggering the panels.
        sleep 9
        touch "$container/Documents/record-motion"
        sleep 15
        kill -INT "$recorder"
        wait "$recorder" || true
        xcrun simctl terminate "$udid" app.enjoymusic.ios
        continue
    fi
    # Allow the production artwork loader to finish on cold simulator launches.
    if [[ "$screen" == login* ]]; then sleep 12; else sleep 5; fi
    xcrun simctl io "$udid" screenshot "screens/$screen.png"
    xcrun simctl terminate "$udid" app.enjoymusic.ios
done
