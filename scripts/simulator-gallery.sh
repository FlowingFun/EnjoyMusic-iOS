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
seed("Views/LibraryView.swift", "struct LibraryView: View {", """struct LibraryView: View {
    @State private var previewReport = false
""")
seed("Views/LibraryView.swift", '        .toolbar(.hidden, for: .navigationBar)', """        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $previewReport) { ListeningReportView() }
        .task { previewReport = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "report" }""")
seed("Views/SettingsView.swift", "cacheLimitMB = await AudioCacheManager.shared.limitMB", """let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
            if let screen {
                if screen.hasSuffix("-wide") { try? await Task.sleep(for: .seconds(1)) }
                panel = Panel(rawValue: screen.components(separatedBy: "-").first ?? "")
            }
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
            if scene == "queue" { panel = .queue }
            if scene == "quality-dark" { panel = .quality }
            if scene == "more" { panel = .more }
            guard scene == "motion" else { return }
            let marker = URL.documentsDirectory.appending(path: "record-motion")
            for _ in 0..<180 {
                if FileManager.default.fileExists(atPath: marker.path) { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            try? await Task.sleep(for: .seconds(1))
            for index in 0..<3 {
                if index == 0 { panel = .queue }
                if index == 1 { panel = .quality }
                if index == 2 { panel = .more }
                try? await Task.sleep(for: .seconds(1.7))
                panel = nil
                try? await Task.sleep(for: .seconds(1))
            }
        }
        .onChange(of: player.lyrics.isEmpty)""")

# Trace the actual indicator attached to the scroll view, leaving the app's pan,
# geometry, system trigger, styling and refresh lifetime untouched.
seed("Components/AudioWaveView.swift", "            if feedback.opacity == 0,", """            defer {
                let pull = -scroll.contentOffset.y - scroll.adjustedContentInset.top
                let moving = scroll.panGestureRecognizer.state == .changed
                if moving && pull > 4 && pull <= 52 && !refreshing {
                    record(wave == nil ? "light" : "unexpected")
                }
                if let wave, wave.alpha > 0, wave.superview === scroll {
                    if control.layer.mask !== spinnerMask { record("unexpected") }
                    record(animating ? (refreshing ? "active" : "unexpected") : "hint")
                }
            }
            if feedback.opacity == 0,""")
seed("Components/AudioWaveView.swift", "        private func resetControl()", """        private var recorded = Set<String>()
        private func record(_ state: String) {
            guard recorded.insert(state).inserted else { return }
            let tab = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "unknown"
            let file = URL.documentsDirectory.appending(path: "wave-" + tab + "-" + state + ".txt")
            try? Data(state.utf8).write(to: file, options: .atomic)
        }

        private func resetControl()""")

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
sed -i '' 's/\.accessibilityHint("查看歌手")/.accessibilityIdentifier("artistLink")/' EnjoyMusic/Views/PlayerView.swift
set +e
xcodebuild -project EnjoyMusic.xcodeproj -scheme Gestures -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData \
    -resultBundlePath Swipe.xcresult -parallel-testing-enabled NO test
status=$?
container=$(xcrun simctl get_app_container "$udid" app.enjoymusic.ios data)
set -e
cp "$container"/Documents/wave-*.txt screens/
ls -lha screens/
for tab in home explore library; do
    test -f "screens/wave-$tab-light.txt"
    test -f "screens/wave-$tab-hint.txt"
    test -f "screens/wave-$tab-active.txt"
    test ! -f "screens/wave-$tab-unexpected.txt"
done
exit "$status"
