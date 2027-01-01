#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
gallery="$PWD/build/gallery"
# A stalled simulator service must not consume the whole job.
run_simulator_command() {
    python3 - "$@" <<'SIM'
import subprocess,sys
args=sys.argv[1:]
try:
    sys.exit(subprocess.call(["xcrun", "simctl", *args], timeout=150))
except subprocess.TimeoutExpired:
    print("Timed out waiting for simctl " + args[0], file=sys.stderr)
    sys.exit(124)
SIM
}
if [[ "${RESUME_GALLERY:-0}" == 1 ]]; then
    cd "$gallery"
    udid=$(cat simulator-id)
else
mkdir -p "$gallery/screens"
cp -R EnjoyMusic EnjoyMusic.xcodeproj "$gallery/"
cp scripts/SimulatorGallery.swift "$gallery/EnjoyMusic/EnjoyMusicApp.swift"
for asset in Gallery GalleryArtists; do
    images="$gallery/EnjoyMusic/Assets.xcassets/$asset.imageset"
    mkdir -p "$images"
    cp "scripts/$asset.jpg" "$images/"
    printf '{"images":[{"filename":"%s.jpg","idiom":"universal","scale":"1x"}],"info":{"author":"xcode","version":1}}\n' "$asset" > "$images/Contents.json"
done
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
seed("Views/CollectionDetailView.swift", "ArtistConnections(page: page, open: onOpenCollection)",
     "ArtistConnections(page: page, open: onOpenCollection).background(GalleryArtistScroll())")
seed("Views/CollectionDetailView.swift", "        remotePage = loaded", """        remotePage = loaded
        if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "album-info" {
            showDescription = true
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
        } else if screen.hasPrefix("album-single") {
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.album(source: "demo", id: "single", title: GalleryProtocol.single.name)]))
        } else if screen == "album-long" {
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.album(source: "demo", id: "long", title: "往夏天去")]))
        } else if screen.hasPrefix("album") {
            _homeRoutes = State(initialValue: NavigationPath([CollectionRoute.album(source: "demo", id: "0", title: "风停以前")]))
        }""")
seed("Views/LibraryView.swift", "struct LibraryView: View {", """struct LibraryView: View {
    @State private var previewReport = false
    @State private var previewDestination: Destination?
""")
seed("Views/LibraryView.swift", '        .toolbar(.hidden, for: .navigationBar)', """        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $previewReport) { ListeningReportView() }
        .navigationDestination(item: $previewDestination) { libraryPage($0) }
        .task {
            let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            if screen.hasPrefix("library-smart") || screen.hasPrefix("library-playlists") || screen == "library-saved" {
                previewDestination = .playlists
            }
            if screen.hasPrefix("library-offline") || ["library-songs-switch", "library-single", "library-favorites", "library-long", "library-selected"].contains(screen) {
                previewDestination = .songs
            }
            previewReport = screen.hasPrefix("report")
        }""")
seed("Views/LibraryView.swift", "@State private var selecting = false",
     '@State private var selecting = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "library-selected"')
seed("Views/LibraryView.swift", '@State private var selected: Set<String> = []',
     '@State private var selected: Set<String> = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "library-selected" ? [GalleryProtocol.tracks[0].id] : []')
seed("Views/HomeView.swift", "@State private var position: Int? = 0",
     '@State private var position: Int? = ["recommend-page", "recommend-lists-page"].contains(ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "") ? 1 : 0')
# Drive the live tab binding, including rapid changes during a slow request.
seed("Core/Theme.swift", "    }\n\n    private var options: some View {", """        .task {
            await GalleryTabSwitch.run(labels: labels, selection: $selection)
        }
    }

    private var options: some View {""")
seed("Views/ListeningReportView.swift", "            let res = try await APIClient.shared.fetchListeningReport(period: requestedPeriod)", """            if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "report-switch" {
                try await Task.sleep(for: .milliseconds(700))
                if requestedPeriod == "week" { throw APIError.network(URLError(.notConnectedToInternet)) }
            }
            let res = try await APIClient.shared.fetchListeningReport(period: requestedPeriod)""")
seed("Views/ListeningReportView.swift", "@State private var periodIndex = 2",
     '@State private var periodIndex = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "report-year" ? 3 : 2')
seed("Views/ListeningReportView.swift", "            errorMessage = error.localizedDescription\n        }", """            errorMessage = error.localizedDescription
        }
        if let name = ProcessInfo.processInfo.environment["GALLERY_SCREEN"], name.hasPrefix("report") {
            try? Data().write(to: URL.documentsDirectory.appending(path: "ready-" + name), options: .atomic)
        }""")
seed("Views/ListeningReportView.swift", "            loaded = (requestedPeriod, res)", """            loaded = (requestedPeriod, res)
            let scene = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
            if scene == "report-share" || scene == "report-clear" {
                try? await Task.sleep(for: .milliseconds(700))
                if scene == "report-share" { makeCard(res) }
                if scene == "report-clear" { showClearConfirm = true }
            }""")
seed("Views/LibraryView.swift", "@State private var songsTab = 0",
     '@State private var songsTab = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]?.hasPrefix("library-offline") == true ? 1 : 0')
seed("Views/LibraryView.swift", "@State private var tab = 0", """@State private var tab = { () -> Int in
        let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
        return screen.hasPrefix("library-smart") ? 2 : (screen == "library-saved" ? 1 : 0)
    }()""")
seed("Core/PlaybackEngine.swift", "private(set) var downloads:", "var downloads:")
seed("Core/PlaybackEngine.swift", "private(set) var access:", "var access:")
seed("Views/LibraryView.swift", '        .sheet(item: $editing) { rule in', """        .task {
            let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            guard screen.hasPrefix("library-smart") else { return }
            try? await Task.sleep(for: .milliseconds(650))
            if screen == "library-smart-edit" { editing = rules.last }
            if screen == "library-smart-new" { editing = ListeningRule() }
            if screen == "library-smart-empty" { rules = [] }
            if screen == "library-smart-unmatched" { rules.append(ListeningRule(name: "离线精选", downloadsOnly: true)) }
        }
        .sheet(item: $editing) { rule in""")
seed("Views/LibraryView.swift", '        .sheet(isPresented: $showingInfo) {', """        .task {
            let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            try? await Task.sleep(for: .milliseconds(650))
            if screen == "library-offline-delete" { removing = player.downloads.first?.track }
            if screen == "library-offline-info" { showingInfo = true }
        }
        .sheet(isPresented: $showingInfo) {""")
seed("Views/ExploreView.swift", '@State private var query = ""', '''@State private var query = { () -> String in
        let scene = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
        if scene == "search-dark" { return "林夏" }
        return scene.hasPrefix("search-") ? "林" : ""
    }()''')
seed("Views/ExploreView.swift", '@State private var isEditingHistory = false', '@State private var isEditingHistory = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "explore-edit"')
seed("Views/ExploreView.swift", '@State private var filter = 0', '@State private var filter = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "search-artists" ? 1 : 0')
seed("Views/ExploreView.swift", "if charts.isEmpty {\n", """if !trimmedQuery.isEmpty { runSearch(trimmedQuery, immediate: true) }
            if charts.isEmpty {\n""")
seed("Views/SettingsView.swift", "        .toolbar(.hidden, for: .navigationBar)", """        .defaultScrollAnchor(ProcessInfo.processInfo.environment["GALLERY_SCREEN"]?.hasPrefix("settings-bottom") == true ? .bottom : .top)
        .toolbar(.hidden, for: .navigationBar)""")
seed("Views/SettingsView.swift", "cacheLimitMB = await AudioCacheManager.shared.limitMB", """let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
            if let screen {
                if screen.hasSuffix("-wide") { try? await Task.sleep(for: .seconds(1)) }
                if screen.hasPrefix("settings-bottom") {
                    cacheUsedBytes = 31457280
                    return
                }
                managingAccount = screen == "settings-account"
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
                if ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "album-single-options",
                   track.trackId == "single" {
                    showingOptions = true
                }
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
seed("Core/PlaybackEngine.swift", "private(set) var stageArtwork:", "var stageArtwork:")
seed("Components/CoverImage.swift", "let config = URLSessionConfiguration.default", """let config = URLSessionConfiguration.default
        config.protocolClasses = [GalleryProtocol.self]""")
seed("Views/PlayerBackdropAndControls.swift", "@State private var subPage: SubPage = .root",
     '@State private var subPage: SubPage = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "timing" ? .timing : .root')
seed("Views/PlayerBackdropAndControls.swift", "            .overlay(alignment: .bottom) {\n                if let toast = account.toastMessage", """            .task {
                let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
                guard screen == "queue-actions" || screen == "queue-current" else { return }
                let index = screen == "queue-actions" ? 2 : player.currentIndex
                selection = Selection(index: index, track: player.queue[index])
            }
            .overlay(alignment: .bottom) {
                if let toast = account.toastMessage""")
seed("Views/PlayerView.swift", ".task(id: track?.id) {", """.task {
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
                        player.stageArtwork = player.currentCoverImage
                        player.lyrics = []
                    } else {
                        player.activeLyricIndex = 4
                    }
                    try? await Task.sleep(for: .seconds(1))
                    player.isPlayerPresented = true
                }
                return
            }
            if scene?.hasPrefix("queue") == true { panel = .queue }
            if scene == "quality-dark" { panel = .quality }
            if scene == "more" || scene == "timing" { panel = .more }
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
        .task(id: track?.id) {""")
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
app=DerivedData/Build/Products/Debug-iphonesimulator/EnjoyMusic.app
if ! run_simulator_command bootstatus "$udid" -b || ! run_simulator_command install "$udid" "$app"; then
    echo "Restarting the simulator after an incomplete installation"
    run_simulator_command shutdown "$udid" || true
    run_simulator_command bootstatus "$udid" -b
    run_simulator_command install "$udid" "$app"
fi
printf '%s' "$udid" > simulator-id
fi
container=$(run_simulator_command get_app_container "$udid" app.enjoymusic.ios data)
if [[ "$#" == 0 ]]; then
    swiftc -swift-version 6 EnjoyMusic/Views/PlayerSwipe.swift ../../scripts/PlayerSwipeTests.swift -o swipe-tests
    ./swipe-tests
    swiftc -swift-version 6 EnjoyMusic/Core/Models.swift ../../scripts/LyricTimelineTests.swift -o lyric-tests
    ./lyric-tests
    set -- library-light library library-empty library-large explore settings settings-dark home home-wide recommend recommend-large recommend-wide \
        artist-tracks artist-footer album album-dark album-info album-long album-single album-single-options album-single-large playlist library-single library-favorites library-long \
        classic classic-dark lyrics immersive immersive-white long-title queue queue-actions queue-current reopen-lyrics reopen-cover \
        launch launch-dark login login-dark
fi
for screen in "$@"; do
    echo "Capturing $screen"
    ready="$container/Documents/ready-$screen"
    rm -f "$ready" "$container/Documents/record-motion" "$container/Documents/switch-finished"
    if [[ "$screen" == reopen-* ]]; then
        ready="$container/Documents/restored-$screen"
        rm -f "$ready" "$container/Documents/closed-$screen"
    fi
    if ! SIMCTL_CHILD_GALLERY_SCREEN="$screen" run_simulator_command launch --terminate-running-process "$udid" app.enjoymusic.ios; then
        run_simulator_command shutdown "$udid" || true
        run_simulator_command bootstatus "$udid" -b
        SIMCTL_CHILD_GALLERY_SCREEN="$screen" run_simulator_command launch --terminate-running-process "$udid" app.enjoymusic.ios
    fi
    # Under load the launch screen can still be visible after a fixed delay.
    for attempt in {1..90}; do
        [[ -f "$ready" ]] && break
        sleep 1
    done
    [[ -f "$ready" ]] || { echo "View did not appear: $screen"; exit 1; }
    if [[ "$screen" == motion || "$screen" == *-switch ]]; then
        xcrun simctl io "$udid" recordVideo --codec=h264 "screens/$screen.mp4" &
        recorder=$!
        # Wait for the recorder to warm up before triggering the panels.
        sleep 9
        touch "$container/Documents/record-motion"
        if [[ "$screen" == *-switch ]]; then
            # A busy simulator can take much longer than wall time to run the sequence.
            for attempt in {1..90}; do
                [[ -f "$container/Documents/switch-finished" ]] && break
                sleep 1
            done
        else
            sleep 15
        fi
        kill -INT "$recorder"
        wait "$recorder" || true
        test -s "screens/$screen.mp4"
        [[ "$screen" == motion || -f "$container/Documents/switch-finished" ]]
        run_simulator_command terminate "$udid" app.enjoymusic.ios
        continue
    fi
    # Allow the production artwork loader to finish on cold simulator launches.
    if [[ "$screen" == recommend-lists* || "$screen" == login* || "$screen" == *-wide || "$screen" == timing || "$screen" == settings* || "$screen" == explore* ]]; then
        sleep 12
    else
        sleep 5
    fi
    run_simulator_command io "$udid" screenshot "screens/$screen.png"
    # A cold launch can still be showing the nearly empty launch screen.
    if [[ "$screen" != launch* && $(stat -f%z "screens/$screen.png") -lt 200000 ]]; then
        sleep 8
        run_simulator_command io "$udid" screenshot "screens/$screen.png"
    fi
    run_simulator_command terminate "$udid" app.enjoymusic.ios
done
