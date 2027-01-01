// Alternate entry point for a disposable simulator build only. No login,
// production backend, microphone, audio streams or account writes.
import SwiftUI

@MainActor
enum GalleryTabSwitch {
    static func run(labels: [String], selection: Binding<Int>) async {
        let steps: [Int]
        switch (ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "", labels.first ?? "") {
        case ("report-switch", "今日"): steps = [0, 1, 3, 4, 0, 1, 2]
        case ("library-playlists-switch", "我的歌单"): steps = [2, 0, 2, 1, 0, 2, 0]
        case ("library-songs-switch", "收藏歌曲"): steps = [1, 0, 1, 0]
        default: return
        }
        let marker = URL.documentsDirectory.appending(path: "record-motion")
        do {
            while !FileManager.default.fileExists(atPath: marker.path) {
                try await Task.sleep(for: .milliseconds(100))
            }
            for (index, value) in steps.enumerated() {
                try await Task.sleep(for: .milliseconds(index >= 5 ? 150 : 1700))
                selection.wrappedValue = value
            }
            try await Task.sleep(for: .seconds(3))
            try Data().write(to: URL.documentsDirectory.appending(path: "switch-finished"), options: .atomic)
        } catch { return }
    }
}

@main
struct SimulatorGallery: App {
    let account: AccountStore
    let player: PlaybackEngine
    let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "home"

    private static func verifyAudioStorage() throws {
        let file = URL.temporaryDirectory.appending(path: "fixture.qna")
        defer { try? FileManager.default.removeItem(at: file) }
        let clear = Data((0..<280000).map { UInt8(truncatingIfNeeded: $0) })
        try AudioVault.write(clear, to: file)
        var encrypted = try Data(contentsOf: file)
        precondition(!encrypted.starts(with: clear.prefix(128)))
        let key = try KeychainStore.audioKey()
        let reader = AudioVault.LocalReader(encrypted, file, key)
        for start in [0, 131008, 260000, 278000] {
            let range = try reader.read(start, 8000)
            precondition(range == clear.subdata(in: start..<min(start + 8000, clear.count)))
        }
        encrypted[48] ^= 1
        let corrupt = AudioVault.LocalReader(encrypted, file, key)
        precondition((try? corrupt.read(0, 10)) == nil)
    }

    // Exercise the same indexed moves as the queue sheet, including a
    // duplicate song and a shuffle order unrelated to the storage order.
    private static func verifyQueueActions(_ player: PlaybackEngine) {
        let tracks = GalleryProtocol.tracks + [GalleryProtocol.tracks[0]]
        for mode in PlayMode.allCases {
            for current in tracks.indices {
                for source in tracks.indices {
                    let order = PlaybackOrder(mode: mode, count: tracks.count, current: current, saved: [2, 4, 1, 0, 3])
                    player.replaceQueue(tracks, startIndex: current, restored: order)
                    player.currentTrack = tracks[current]
                    player.currentTime = 83
                    let target = player.nextQueueTarget(for: source)
                    if source == current {
                        precondition(target == nil)
                        player.removeFromQueue(at: current)
                        precondition(player.queue == tracks)
                        continue
                    }
                    var expected = order.indices.filter { $0 != source }
                    expected.insert(source, at: expected.firstIndex(of: current)! + 1)
                    precondition((target == nil) == (expected == order.indices))
                    if let target { player.moveQueue(source, to: target) }
                    precondition(player.queueIndices.map { player.queue[$0] } == expected.map { tracks[$0] })
                    if mode == .shuffle { precondition(player.queueIndices == expected) }
                    precondition(player.currentIndex == (mode == .shuffle ? current : expected.firstIndex(of: current)!))
                    let moved = player.queueIndices[expected.firstIndex(of: source)!]
                    player.moveQueue(moved, to: player.queueIndices.last!)
                    precondition(player.queue[player.queueIndices.last!] == tracks[source])
                    player.removeFromQueue(at: player.queueIndices.last!)
                    precondition(player.queueIndices.map { player.queue[$0] } == order.indices.filter { $0 != source }.map { tracks[$0] })
                    precondition(player.queue[player.currentIndex] == tracks[current] && player.currentTime == 83)
                }
            }
        }
        player.replaceQueue([], startIndex: 0, restored: PlaybackOrder())
    }

    init() {
        if screen == "timing" {
            do { try Self.verifyAudioStorage() } catch { fatalError("Local audio check failed: \(error)") }
        }
        URLProtocol.registerClass(GalleryProtocol.self)
        account = AccountStore()
        player = PlaybackEngine()
        if screen == "queue" { Self.verifyQueueActions(player) }
        account.settings.accentColor = (screen == "home" || screen.hasPrefix("report") || (screen.hasPrefix("settings") && screen.hasSuffix("-dark"))) ? "blue" : "imac_purple"
        if screen.hasPrefix("login") { return }
        if screen.hasPrefix("invites") {
            KeychainStore.saveInviteCodes(["A3kveX": "Demo_Invite_For_Previews"], scope: "gallery")
        }
        APIClient.shared.baseURL = "https://gallery.invalid"
        account.user = UserProfile(id: 1, username: "demo", role: screen == "settings" || screen.hasPrefix("invites") ? "superadmin" : "user", nickname: "小满")
        if screen.hasPrefix("home") || screen.hasPrefix("recommend") || screen == "settings-account" {
            account.avatarImage = UIImage(data: GalleryProtocol.artwork[2])
        }
        if ["explore", "explore-dark", "explore-edit", "explore-large"].contains(screen) { account.searchHistory = ["林夏", "风停以前", "落日以后"] }
        account.recent = (screen.hasPrefix("recommend") || screen == "library-empty") ? [] : Array(GalleryProtocol.tracks.dropFirst())
        if screen == "recommend-flow" {
            account.recent = Array(GalleryProtocol.charts.charts[0].tracks.prefix(5))
            account.settings.accentColor = "blue"
        }
        account.settings.playerAppearance = screen.hasPrefix("classic") ? "classic" : "immersive"
        if screen.contains("-saved") { account.favorites = [GalleryProtocol.tracks[0]] }
        // The theme picker should look identical over two different tracks.
        let trackIndex: Int
        switch screen {
        case "accent-red": trackIndex = 1
        case "immersive-white": trackIndex = 3
        default: trackIndex = screen.hasPrefix("report-ink") ? 3 : 0
        }
        if ["library-history", "library-history-large", "home-history"].contains(screen) {
            account.recent = GalleryProtocol.charts.charts[0].tracks
        }
        if screen.hasPrefix("library-offline") || screen == "library-songs-switch" || screen == "library-history" {
            player.access = AudioAccess(id: 1, name: "小满", limit: 30, original: false, used: 4, bytes: 0)
            if screen != "library-offline-empty" {
                player.downloads = GalleryProtocol.charts.charts[0].tracks.enumerated().map { index, track in
                    OfflineLibrary.Entry(track: track, offset: 0, originalAvailable: false,
                                         bytes: Int64(7540000 + index * 591000), saved: .now)
                }
            }
        }
        player.currentTrack = GalleryProtocol.tracks[trackIndex]
        player.isLoading = screen == "recommend-dark"
        player.isPlaying = screen == "recommend" || screen == "immersive" || screen == "immersive-saved"
        player.replaceQueue(GalleryProtocol.tracks, startIndex: trackIndex)
        player.currentTime = 83
        player.duration = 215
        player.currentCoverImage = UIImage(data: GalleryProtocol.artwork[trackIndex])
        player.lyrics = ["山坡上有风", "你回过头", "那年夏天很慢", "白衬衫晾在窗边", "我们坐到日落", "听潮声漫过海岸"].enumerated().map {
            LyricLine(timeMs: Int64(76000 + 3000 * $0.offset), text: $0.element)
        }
        player.activeLyricIndex = 2
        if screen == "lyrics" {
            player.lyrics[2].words = [LyricWord(timeMs: 82000, text: "那年"), LyricWord(timeMs: 82500, text: "夏天"), LyricWord(timeMs: 84000, text: "很慢")]
            player.lyrics[2].translation = "That summer, time moved slowly."
        }
        let previewCount = screen == "five-dark" ? 5 : (screen == "hidden" ? 0 : PlayerPreview.defaultCount)
        UserDefaults.standard.set(previewCount, forKey: PlayerPreview.key)
        if screen == "five-dark" || screen == "immersive" { player.originalAvailable = true }
        if screen == "instrumental" {
            player.lyrics = []
            player.activeLyricIndex = -1
            player.currentCoverImage = UIImage(data: GalleryProtocol.artwork[2])
        }
        if screen == "long-title" || screen == "player-large" {
            let long = Track(source: "demo", trackId: "1",
                             title: "沿着海岸走到日落以后 (Acoustic Session)",
                             artist: "林夏 / 海边的演奏家与合唱团", artists: nil,
                             album: "风停以前", albumId: nil, coverUrl: "https://gallery.invalid/1",
                             coverUrlLarge: nil, durationMs: 215000, rank: nil, catalog: nil)
            player.currentTrack = long
            player.currentCoverImage = UIImage(data: GalleryProtocol.artwork[1])
            player.originalAvailable = true
        }
        player.stageArtwork = player.currentCoverImage
        if screen.hasPrefix("library") && screen != "library-empty" {
            account.favorites = screen == "library-single" ? [GalleryProtocol.tracks[1]] : GalleryProtocol.tracks
            if screen == "library-long" { account.favorites = GalleryProtocol.charts.charts[0].tracks }
            account.library.playlists = [UserPlaylist(id: "list", name: "山海之间", tracks: account.recent)]
            account.library.collections = ["artist", "album", "artist", "playlist"].enumerated().map { i, kind in
                SavedCollection(kind: kind, source: "demo", id: String(i), name: "林夏",
                                coverUrl: kind == "artist" ? "https://gallery.invalid/portraits/\(i + 1)" : GalleryProtocol.tracks[i].coverUrl,
                                artist: nil)
            }
        }
        player.isPlayerPresented = screen.hasPrefix("reopen-") || screen.hasPrefix("queue-") || ["five-dark", "hidden", "instrumental", "long-title", "player-large", "classic", "classic-dark", "immersive", "immersive-white", "immersive-dark", "immersive-saved", "immersive-saved-dark", "lyrics", "motion", "queue", "quality-dark", "more", "timing"].contains(screen)
    }

    private var previewHome: HomeResponse {
        if screen.hasPrefix("recommend-lists") {
            let names = ["雨后的城市", "午夜电台 · 慢一点", "公路旅行的背景音乐", "那些年反复听的华语现场", "夏日来信", "低音与鼓点", "岛屿漫游", "安静的下午"]
            let items = names.enumerated().map { index, name in
                PlaylistSummary(source: "demo", id: String(10 + index), name: name,
                                coverUrl: GalleryProtocol.tracks[index % 4].coverUrl)
            }
            let songs = screen == "recommend-lists-flow" ? Array(GalleryProtocol.tracks.prefix(2)) : []
            return HomeResponse(tracks: songs, featuredAlbums: [], playlists: items)
        }
        if screen == "recommend-recovery-dark" {
            let songs = GalleryProtocol.tracks.enumerated().map { i, song in
                guard i == 0 else { return song }
                return Track(source: song.source, trackId: song.trackId, title: song.title, artist: song.artist,
                             artists: song.artists, album: song.album, albumId: song.albumId,
                             coverUrl: "https://gallery.invalid/missing", coverUrlLarge: nil,
                             durationMs: song.durationMs, rank: song.rank, catalog: song.catalog)
            }
            return HomeResponse(tracks: songs, featuredAlbums: [], playlists: GalleryProtocol.recommendations.playlists)
        }
        if screen == "recommend-pair" {
            return HomeResponse(tracks: Array(GalleryProtocol.tracks.prefix(2)), featuredAlbums: [],
                                playlists: GalleryProtocol.recommendations.playlists)
        }
        if screen == "recommend-large" {
            let long = GalleryProtocol.single.tracks[0]
            return HomeResponse(tracks: [long] + GalleryProtocol.tracks, featuredAlbums: [],
                                playlists: GalleryProtocol.recommendations.playlists)
        }
        if screen == "recommend-options" {
            return HomeResponse(tracks: GalleryProtocol.tracks, featuredAlbums: [], playlists: [])
        }
        if screen.hasPrefix("home") && screen.hasSuffix("-wide") {
            let first = screen == "home-wide" ? "风停以前" : "风停以前 / Before the Wind Falls Silent"
            let names = [first, "红色日记", "落日以后", "白色花园"]
            let albums = names.enumerated().map { index, name in
                FeaturedAlbum(source: "demo", id: String(index), name: name, artist: "林夏",
                              coverUrl: "https://gallery.invalid/\(index)")
            }
            return HomeResponse(tracks: GalleryProtocol.tracks, featuredAlbums: albums, playlists: [])
        }
        if screen.hasPrefix("home-long") || screen.hasPrefix("home-large") || screen.hasPrefix("home-dark") {
            let cover = screen.hasPrefix("home-dark") ? 3 : 2
            let first = FeaturedAlbum(source: "demo", id: "0", name: "风停以前 / Before the Wind Falls Silent",
                                      artist: "林夏", coverUrl: "https://gallery.invalid/\(cover)")
            let albums = [first] + Array(GalleryProtocol.home.featuredAlbums.dropFirst())
            return HomeResponse(tracks: GalleryProtocol.tracks, featuredAlbums: albums, playlists: [])
        }
        return screen.hasPrefix("recommend") ? GalleryProtocol.recommendations : GalleryProtocol.home
    }

    private var initialTab: MainTab {
        if screen.hasPrefix("search-") || screen.hasPrefix("explore-") { return .explore }
        if screen.hasPrefix("library") || screen.hasPrefix("report") { return .library }
        let panel = screen.components(separatedBy: "-").first ?? ""
        if ["password", "nickname", "accent", "appearance", "cache", "logout", "settings"].contains(panel) {
            return .settings
        }
        return MainTab(rawValue: screen) ?? .home
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if screen.hasPrefix("launch") {
                    LaunchBrandView().ignoresSafeArea()
                } else if screen.hasPrefix("invites") {
                    NavigationStack { InviteManagementView(scope: "gallery") }.environment(account)
                } else if screen.hasPrefix("login") {
                    LoginView(initialAlbum: screen == "login-jj" ? .jj : nil).environment(account)
                } else {
                    MainTabView(initialTab: initialTab, initialHome: previewHome)
                        .environment(account)
                        .environment(player)
                }
            }
                .dynamicTypeSize(screen.contains("-large") ? .accessibility1 : .large)
                .preferredColorScheme((screen == "library" || screen.contains("-dark")) ? .dark : .light)
                .task {
                    if screen.hasSuffix("-wide"), let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene {
                        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
                    }
                    // The report signals from its own load task once the request finishes.
                    if screen.hasPrefix("report") { return }
                    // Wait for the first render pass before signalling the shell.
                    if screen.hasPrefix("settings") {
                        try? await Task.sleep(for: .seconds(2))
                    }
                    let ready = URL.documentsDirectory.appending(path: "ready-" + screen)
                    try? Data().write(to: ready, options: .atomic)
                }
        }
    }
}

final class GalleryProtocol: URLProtocol, @unchecked Sendable {
    static let tracks = ["风停以前", "红色日记", "落日以后", "白色花园"].enumerated().map { index, title in
        Track(source: "demo", trackId: String(index), title: title, artist: "林夏",
              artists: [ArtistRef(id: "0", name: "林夏")], album: "往夏天去", albumId: "0", coverUrl: "https://gallery.invalid/\(index)",
              coverUrlLarge: nil, durationMs: 215000, rank: nil, catalog: nil)
    }

    // Demo sleeves and fictional portraits are only bundled in the disposable target.
    static let artwork = tiles("Gallery")
    static let portraits = tiles("GalleryArtists")

    private static func tiles(_ name: String) -> [Data] {
        let atlas = UIImage(named: name)!.cgImage!
        let side = atlas.width / 2
        return (0..<4).map { index in
            let tile = CGRect(x: (index % 2) * side, y: (index / 2) * side, width: side, height: side)
            return UIImage(cgImage: atlas.cropping(to: tile)!).jpegData(compressionQuality: 0.95)!
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "gallery.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    static let home: HomeResponse = {
        let albums = ["风停以前", "山色"].enumerated().map { index, name in
            FeaturedAlbum(source: "demo", id: String(index), name: name, artist: "林夏", coverUrl: "https://gallery.invalid/0")
        }
        return HomeResponse(tracks: GalleryProtocol.tracks, featuredAlbums: albums, playlists: [])
    }()

    static let recommendations = HomeResponse(
        tracks: tracks + Array(charts.charts[0].tracks.suffix(4)),
        featuredAlbums: [],
        playlists: tracks.map { PlaylistSummary(source: "demo", id: $0.trackId, name: $0.title, coverUrl: $0.coverUrl) }
    )

    static func page(name: String, index: Int, songs: [Track]) -> CatalogPage {
        CatalogPage(source: "demo", id: String(index), name: name,
                    coverUrl: "https://gallery.invalid/\(index)", bannerUrl: nil,
                    releaseDate: "2026-05-20", description: "关于海风和夏天的四首歌。",
                    artists: [ArtistRef(id: "demo", name: "林夏")], tracks: songs,
                    hotTrackIds: nil, albums: nil, albumsFailed: nil, trackCount: songs.count,
                    coverStyle: nil, portraitReviewed: nil)
    }

    static let artistPage: CatalogPage = {
        let partners = ["陆宁", "周雨", "陈一川", "小北"]
        let songs = tracks.enumerated().map { index, track in
            let partner = partners[index]
            return Track(source: "demo", trackId: track.trackId, title: track.title,
                         artist: "林夏 / " + partner, artists: [ArtistRef(id: "0", name: "林夏"),
                           ArtistRef(id: String(index + 1), name: partner)], album: track.album,
                         albumId: "0", coverUrl: track.coverUrl, coverUrlLarge: nil,
                         durationMs: 215000, rank: nil, catalog: nil)
        }
        let albums = tracks.enumerated().map { i, track in
            AlbumRef(source: "demo", id: String(i), name: track.title, coverUrl: track.coverUrl,
                     releaseDate: "\(2026 - i)-05-20")
        }
        return CatalogPage(source: "demo", id: "0", name: "林夏", coverUrl: tracks[0].coverUrl,
                           bannerUrl: nil, releaseDate: nil, description: nil, artists: nil,
                           tracks: songs + Array(charts.charts[0].tracks.suffix(4)),
                           hotTrackIds: nil, albums: albums, albumsFailed: nil, trackCount: 8,
                           coverStyle: nil, portraitReviewed: nil)
    }()

    static let album = page(name: "风停以前", index: 0, songs: tracks)
    static let single: CatalogPage = {
        let title = "沿着海岸走到日落以后 · 现场 第 3 期"
        let credits = [ArtistRef(id: "0", name: "林夏"), ArtistRef(id: "1", name: "苏泽")]
        let song = Track(source: "demo", trackId: "single", title: "落日以后 (Live)", artist: "林夏 / 苏泽",
                         artists: credits, album: title, albumId: "single", coverUrl: "https://gallery.invalid/2",
                         coverUrlLarge: nil, durationMs: 291000, rank: nil, catalog: nil)
        return CatalogPage(source: "demo", id: "single", name: title, coverUrl: song.coverUrl, bannerUrl: nil,
                           releaseDate: "2026-05-20", description: nil, artists: credits, tracks: [song],
                           hotTrackIds: nil, albums: nil, albumsFailed: nil, trackCount: 1,
                           coverStyle: nil, portraitReviewed: nil)
    }()
    // Keep more entries than the discovery preview to exercise its cutoff.
    static let charts: ChartsResponse = {
        let extra = ["回声", "夜航", "六月来信", "蓝色海岸", "远行", "晴天以后"].enumerated().map { i, title in
            Track(source: "demo", trackId: String(i + tracks.count), title: title, artist: "林夏",
                  artists: nil, album: "山色", albumId: "1", coverUrl: tracks[i % tracks.count].coverUrl,
                  coverUrlLarge: nil, durationMs: 215000, rank: nil, catalog: nil)
        }
        return ChartsResponse(charts: [
            page(name: "新歌榜", index: 2, songs: [tracks[2], tracks[0], tracks[3], tracks[1]] + extra),
            page(name: "热歌榜", index: 1, songs: [tracks[1], tracks[3], tracks[0], tracks[2]] + extra),
            page(name: "飙升榜", index: 3, songs: [tracks[3], tracks[1], tracks[2], tracks[0]] + extra)
        ], partial: false)
    }()

    override func startLoading() {
        guard let url = request.url else { return }
        let data: Data
        let type: String
        switch url.path {
        case "/api/account/listening":
            let scene = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            if scene == "report-error" {
                client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
                return
            }
            let period = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "period" }?.value
            let empty = scene.hasPrefix("report-empty") || (scene == "report-switch" && period == "today")
            let minutes: [Int64] = [22, 17, 13, 8]
            let ranks = Self.tracks.enumerated().map { index, track in
                let plays = 8 - index * 2
                return ListeningRank(name: track.title, artist: track.artist, ms: minutes[index] * 60_000,
                                     plays: plays, completed: plays - 1, skipped: 1)
            }
            data = try! JSONEncoder().encode(ListeningReportResponse(
                config: ListeningConfig(revision: 1, enabled: !scene.contains("-paused")),
                totals: empty ? ListeningTotals(ms: 0, plays: 0, completed: 0, skipped: 0)
                              : ListeningTotals(ms: 3600000, plays: 20, completed: 16, skipped: 4),
                days: empty ? 0 : 4, tracks: empty ? [] : ranks, artists: [], albums: [], months: []))
            type = "application/json"
        case "/api/account/invites":
            let now = Int64(Date().timeIntervalSince1970)
            let records = [InviteRecord.Status.active, .used, .revoked, .expired].enumerated().map { i, state in
                InviteRecord(id: ["A3kveX", "Mbg79j", "K289CX", "71uStY"][i],
                             createdAt: now - Int64(i * 259200), expiresAt: now + Int64(604800 - i * 259200),
                             usedAt: i == 1 ? now - 86400 : nil, usedBy: i == 1 ? "summer" : nil, status: state)
            }
            data = try! JSONEncoder().encode(InviteHistory(invites: records))
            type = "application/json"
        case "/api/search":
            let artist = SearchCollection(source: "demo", id: "0", name: "林夏",
                                          coverUrl: Self.tracks[0].coverUrl, artist: nil, releaseDate: nil)
            let album = SearchCollection(source: "demo", id: "0", name: "风停以前",
                                         coverUrl: Self.tracks[1].coverUrl, artist: "林夏", releaseDate: nil)
            let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            var matches = screen == "search-empty-artists" ? [] : [artist]
            if ["search-many", "search-artists"].contains(screen) {
                for (i, name) in ["林星", "林海", "林间乐队", "林小满"].enumerated() {
                    matches.append(SearchCollection(source: "demo", id: String(i + 1), name: name,
                        coverUrl: Self.tracks[(i + 1) % Self.tracks.count].coverUrl, artist: nil, releaseDate: nil))
                }
            }
            data = try! JSONEncoder().encode(CatalogSearchResponse(tracks: Self.tracks, artists: matches,
                                                                  albums: [album], failedSources: nil))
            type = "application/json"
        case "/api/charts":
            let scene = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? ""
            var charts = Self.charts.charts
            if scene.hasPrefix("explore-red") { charts.swapAt(0, 1) }
            if scene.hasPrefix("explore-ink") { charts.swapAt(0, 2) }
            data = try! JSONEncoder().encode(ChartsResponse(charts: charts, partial: Self.charts.partial))
            type = "application/json"
        case let path where path.hasPrefix("/api/artists/demo/") && path.hasSuffix("/profile"):
            let id = url.deletingLastPathComponent().lastPathComponent
            data = try! JSONEncoder().encode(["coverUrl": "https://gallery.invalid/portraits/\(id)"])
            type = "application/json"
        case let path where path.hasPrefix("/portraits/"):
            guard let index = Int(url.lastPathComponent), (1...4).contains(index) else {
                client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
                return
            }
            data = Self.portraits[index - 1]
            type = "image/jpeg"
        case "/api/catalog/artist/demo/0":
            data = try! JSONEncoder().encode(Self.artistPage)
            type = "application/json"
        case let path where path.hasPrefix("/api/catalog/playlist/demo/1") && (10...17).contains(Int(url.lastPathComponent) ?? 0):
            let index = (Int(url.lastPathComponent) ?? 10) - 10
            let order = [[2,2,0,3], [1,3,2], [0,2,1], [3,0,1], [2,1], [0,0], [1,2,3], []]
            let songs = order[index].map { Self.tracks[$0] }
            data = try! JSONEncoder().encode(Self.page(name: "歌单", index: index % 4, songs: songs))
            type = "application/json"
        case "/api/catalog/playlist/demo/0":
            data = try! JSONEncoder().encode(Self.page(name: "山海之间", index: 2, songs: Self.tracks))
            type = "application/json"
        case "/api/catalog/album/demo/single":
            data = try! JSONEncoder().encode(Self.single)
            type = "application/json"
        case "/api/catalog/album/demo/long":
            let songs = Self.charts.charts[0].tracks
            let album = CatalogPage(source: "demo", id: "long", name: "往夏天去", coverUrl: Self.tracks[3].coverUrl,
                                    bannerUrl: nil, releaseDate: "2026-05-20", description: nil,
                                    artists: [ArtistRef(id: "0", name: "林夏")], tracks: songs,
                                    hotTrackIds: nil, albums: nil, albumsFailed: nil, trackCount: songs.count,
                                    coverStyle: nil, portraitReviewed: nil)
            data = try! JSONEncoder().encode(album)
            type = "application/json"
        case "/api/catalog/album/demo/0":
            data = try! JSONEncoder().encode(Self.album)
            type = "application/json"
        default:
            guard let i = Int(url.lastPathComponent), Self.artwork.indices.contains(i) else {
                client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
                return
            }
            data = Self.artwork[i]
            type = "image/jpeg"
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": type])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

// The initial scroll anchor precedes the artist response. Position the real
// vertical scroller once the shelves have been mounted in the simulator.
struct GalleryArtistScroll: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"]
        guard screen == "artist-tracks" || screen == "artist-footer" else { return view }
        Task { @MainActor [weak view] in
            for _ in 0..<12 {
                try? await Task.sleep(for: .milliseconds(180))
                guard let view else { return }
                var ancestor = view.superview
                while let node = ancestor, !(node is UIScrollView) { ancestor = node.superview }
                guard let scroll = ancestor as? UIScrollView else { continue }
                let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
                guard end > 0 else { continue }
                let y = screen == "artist-footer" ? end : end * 0.62
                scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            }
        }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
