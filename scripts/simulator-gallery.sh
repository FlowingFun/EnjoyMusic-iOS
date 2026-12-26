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
# Verify the live SwiftUI scroll view in the simulator. No gesture substitute
# or mock refresh control: send valueChanged to Apple's installed control.
seed("Components/AudioWaveView.swift", "        var refreshing = false", """        var refreshing = false
        private var checking = false

        private func checkNativeRefresh() {
            guard ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "library", !checking, window != nil else { return }
            checking = true
            Task { @MainActor [weak self] in
                func mark(_ name: String) {
                    try? Data().write(to: URL.documentsDirectory.appending(path: "probe-"+name))
                }
                mark("started")
                for _ in 0..<90 {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard let self, let scroll = self.scroll, scroll.window != nil else { continue }
                    mark("mounted")
                    if scroll.alwaysBounceVertical { mark("bounce") }
                    guard let control = scroll.refreshControl else { continue }
                    mark("control")
                    try? await Task.sleep(for: .seconds(2))
                    guard scroll.window != nil && control === scroll.refreshControl else { continue }
                    scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top - 94), animated: false)
                    control.beginRefreshing()
                    control.sendActions(for: .valueChanged)
                    mark("event")
                    for _ in 0..<90 {
                        try? await Task.sleep(for: .milliseconds(100))
                        guard self.refreshing else { continue }
                        mark("refreshing")
                        if let wave = self.wave, wave.superview === scroll,
                            control.layer.mask === self.spinnerMask, wave.window != nil {
                            mark("system-masked-wave-mounted")
                            let file = URL.documentsDirectory.appending(path: "refresh-observed")
                            try? Data().write(to: file, options: .atomic)
                            scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top - 72), animated: false)
                            return
                        }
                    }
                    return
                }
            }
        }""")
seed("Components/AudioWaveView.swift", "            updateWave()", """            updateWave()
            checkNativeRefresh()""")
seed("Components/AudioWaveView.swift", "        await onRefresh()", """        await onRefresh()
        _ = await Task.detached { try? await Task.sleep(for: .seconds(20)) }.value""")
# The scroll view can replace the first anchor while installing the fixture account.
# Verify from the actually mounted indicator, independently of the first anchor.
seed("Components/AudioWaveView.swift", "        refreshing = true", """        refreshing = true
        try? Data().write(to: URL.documentsDirectory.appending(path: "probe-action"))""")
seed("Components/AudioWaveView.swift", "        view.refreshing = refreshing", """        view.refreshing = refreshing
        if refreshing { try? Data().write(to: URL.documentsDirectory.appending(path: "probe-state")) }""")
seed("Components/AudioWaveView.swift", "            wave = bars", """            wave = bars
            if window != nil, scroll.window != nil, control.layer.mask === spinnerMask, bars.superview === scroll {
                try? Data().write(to: URL.documentsDirectory.appending(path: "probe-nativeMasked"))
                Task { @MainActor [weak scroll, weak bars] in
                    try? await Task.sleep(for: .milliseconds(400))
                    guard let scroll, let bars, bars.window != nil else { return }
                    for _ in 0..<65 {
                        guard bars.window != nil else { return }
                        scroll.setContentOffset(CGPoint(x:0, y: -scroll.adjustedContentInset.top - 60), animated: false)
                        if !bars.bounds.isEmpty {
                            try? Data().write(to: URL.documentsDirectory.appending(path: "refresh-observed"))
                        }
                        try? await Task.sleep(for: .milliseconds(150))
                    }
                }
            }""")
# Compare playlist and playlist-pull at a fixed 96 pt displacement in the simulator.
seed("Views/CollectionDetailView.swift", "// Top scroll tracker", """if ProcessInfo.processInfo.environment["GALLERY_SCREEN"]?.contains("-pull") == true {
                            Color.clear.frame(height: 96)
                        }""")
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
    rm -f "$container/Documents/refresh-observed" "$ready" "$container/Documents/record-motion"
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
    if [[ "$screen" != library ]]; then
        sleep 5
        xcrun simctl io "$udid" screenshot "screens/$screen.png"
        xcrun simctl terminate "$udid" app.enjoymusic.ios
        continue
    fi
    for attempt in {1..32}; do
        [[ -f "$container/Documents/refresh-observed" ]] && break
        sleep 1
    done
    if [[ -f "$container/Documents/refresh-observed" ]]; then
        echo "Native bounce, refresh callback and wave verified: $screen"
    else
        echo "::warning::Refresh marker missing: $screen"
    fi
    ls "$container/Documents" | grep probe || true
    # Allow the production artwork loader to finish on cold simulator launches.
    if [[ "$screen" == login* ]]; then sleep 12; else sleep 1; fi
    xcrun simctl io "$udid" screenshot "screens/$screen.png"
    ls "$container/Documents" | grep probe || true
    xcrun simctl terminate "$udid" app.enjoymusic.ios
done
