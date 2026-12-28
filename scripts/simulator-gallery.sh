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
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.artist(source: "demo", id: "0", title: "林夏")]))
        } else if screen.hasPrefix("playlist") {
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.playlist(source: "demo", id: "0", title: "山海之间")]))
        } else if screen.hasPrefix("album") {
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.album(source: "demo", id: "0", title: "风停以前")]))
        }""")
seed("Views/LibraryView.swift", "struct LibraryView: View {", """struct LibraryView: View {
    @State private var previewReport = false
""")
seed("Views/LibraryView.swift", '        .toolbar(.hidden, for: .navigationBar)', """        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $previewReport) { ListeningReportView() }
        .task { previewReport = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]?.hasPrefix("report") == true }""")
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
            if let scene, scene.hasPrefix("reopen-") {
                let marker = URL.documentsDirectory.appending(path: "closed-" + scene)
                if FileManager.default.fileExists(atPath: marker.path) {
                    guard showFullLyrics == (scene == "reopen-lyrics") else { return }
                    try? Data().write(to: URL.documentsDirectory.appending(path: "restored-" + scene))
                    return
                }
                try? await Task.sleep(for: .seconds(1))
                openFullLyricsIfAvailable()
                try? await Task.sleep(for: .seconds(1))
                guard showFullLyrics else { return }
                if scene == "reopen-cover" {
                    closeFullLyrics()
                    try? await Task.sleep(for: .seconds(1))
                    guard !showFullLyrics else { return }
                }
                // Finish an edge dismissal through the real completion, then
                // use the same presentation flag as the mini player.
                dragDistance = PlayerSwipe.edgeBack.travel(CGSize(width: 120, height: 8))
                requestedExit = .close
                Task { @MainActor [player] in
                    for _ in 0..<100 where player.isPlayerPresented {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    guard !player.isPlayerPresented else { return }
                    try? Data().write(to: marker)
                    if scene == "reopen-changed" {
                        player.currentTrack = GalleryProtocol.tracks[1]
                        player.currentCoverImage = UIImage(data: GalleryProtocol.artwork[1])
                        player.lyrics = []
                    } else {
                        player.activeLyricIndex = 4
                    }
                    try? await Task.sleep(for: .seconds(1))
                    player.isPlayerPresented = true
                }
                return
            }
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
seed("Components/AudioWaveView.swift", "        let next = feedback.next(event)", """        let next = feedback.next(event)
        if next != feedback {
            if next == .ready { captureFrame("held", delay: 0.5) }
            if next == .refreshing {
                for i in 0...11 { captureFrame(String(format: "release-%02d", i), delay: Double(i) * 0.085) }
            }
        }""")
seed("Components/AudioWaveView.swift", "            await onRefresh()", """            logPull("request")
            await onRefresh()""")
seed("Components/AudioWaveView.swift", "        guard next != feedback else { return }", """        guard next != feedback else { return }
        logPull("state-\(next)")""")
seed("Components/AudioWaveView.swift", "                send?(.release(pull))", """                logPull("lift-\(pull)")
                send?(.release(pull))""")
with Path("EnjoyMusic/Components/AudioWaveView.swift").open("a") as output:
    output.write(r"""
@MainActor private func captureFrame(_ name: String, delay: Double) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        guard let window = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow else { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let frame = UIGraphicsImageRenderer(size: CGSize(width: window.bounds.width, height: 380), format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        try? frame.pngData()?.write(to: URL.documentsDirectory.appending(path: name + ".png"))
    }
}
@MainActor private func logPull(_ note: String) {
    let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "unknown"
    let name = "trace-" + screen + "-" + String(ProcessInfo.processInfo.systemUptime) + "-" + note
    try? Data().write(to: URL.documentsDirectory.appending(path: name))
}
""")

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

cp "$container"/Documents/*.png screens/
ls "$container"/Documents/trace-* | sed 's,^.*/,,' | tee screens/traces.txt
python3 - <<'VERIFY'
for tab in ['home']:
    rows=[row.strip().split('-',3) for row in open("screens/traces.txt") if row.startswith("trace-"+tab+"-")]
    events=[r[3] for r in sorted(rows,key=lambda r:float(r[2]))]
    assert events.count('request')==1, events
    assert events.index('state-ready')<events.index('state-refreshing')<events.index('request'),events
    assert events[events.index('state-refreshing')-1].startswith('lift-'),events
    assert events[-1]=='state-idle',events
VERIFY
exit "$status"
