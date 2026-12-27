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
seed("Core/PlaybackEngine.swift", "var wantOriginal = (quality == .original)", """
        if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "remote" {
            try? await Task.sleep(for: .milliseconds(350))
            guard gen == playGeneration else { return }
            mountAVPlayer(url: URL.documentsDirectory.appending(path: "silent.wav"), gen: gen, wasOriginal: false, track: track)
            return
        }
        var wantOriginal = (quality == .original)""")
seed("Core/PlaybackEngine.swift", "guard currentTrack?.id == track.id else { return }\n        let generation = metadataGeneration", """guard currentTrack?.id == track.id else { return }
        if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "remote" { return }
        let generation = metadataGeneration""")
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
GALLERY
cat ../../scripts/RemoteProbe.swift >>EnjoyMusic/Core/PlaybackEngine.swift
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
    if [[ "$screen" == reopen-* ]]; then
        ready="$container/Documents/restored-$screen"
        rm -f "$ready" "$container/Documents/closed-$screen"
    fi
    if [[ "$screen" == remote ]]; then
        ready="$container/Documents/passed-remote"
        rm -f "$ready" "$container/Documents/remote-checks.txt"
        python3 - "$container/Documents/silent.wav" <<'AUDIO'
import sys, wave
with wave.open(sys.argv[1], 'wb') as out:
    out.setparams((1, 2, 16000, 0, 'NONE', 'not compressed'))
    out.writeframes(bytes(16000*2*30))
AUDIO
    fi
    SIMCTL_CHILD_GALLERY_SCREEN="$screen" xcrun simctl launch --terminate-running-process "$udid" app.enjoymusic.ios
    # Under load the launch screen can still be visible after a fixed delay.
    for attempt in {1..90}; do
        [[ -f "$ready" ]] && break
        sleep 1
    done
    [[ -f "$ready" ]] || { echo "View did not appear: $screen"; exit 1; }
    if [[ "$screen" == remote ]]; then
        cp "$container/Documents/remote-checks.txt" screens/
        cat screens/remote-checks.txt
        continue
    fi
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
