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
# Replace only the external image fetch in this isolated simulator copy.
login = Path("EnjoyMusic/Views/LoginView.swift")
source = login.read_text()
start = source.index("            guard let url", source.index(".task(id: album)"))
end = source.index("            withAnimation", start)
login.write_text(source[:start] + '            let image = UIImage(named: "Gallery")!\n' + source[end:])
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
GALLERY
udid=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
print(next(d["udid"] for key in sorted(devices, reverse=True) if "iOS" in key
           for d in devices[key] if d["name"].startswith("iPhone")))
')
xcrun simctl boot "$udid" || true
cp ../../project.yml .
cp -R ../../UITests .
cat >>project.yml <<'END'
  TouchTests:
    type: bundle.ui-testing
    platform: iOS
    sources: [UITests]
    dependencies:
      - target: EnjoyMusic
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: app.enjoymusic.ios.TouchTests
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_FILE: ""
        ASSETCATALOG_COMPILER_APPICON_NAME: ""
        TEST_TARGET_NAME: EnjoyMusic
schemes:
  DemoGestures:
    build:
      targets:
        EnjoyMusic: all
        TouchTests: [test]
    test:
      targets: [TouchTests]
END
xcodegen generate
xcrun simctl bootstatus "$udid" -b
xcodebuild -scheme DemoGestures -project EnjoyMusic.xcodeproj -destination "platform=iOS Simulator,id=$udid" -derivedDataPath DerivedData -parallel-testing-enabled NO -only-testing:TouchTests/ScreenTests test 2>&1 | grep -E 'error:|failed|Test Case|gesture:|checks:|TEST |Assertion|Executed|Testing failed|Crash|timed out'
