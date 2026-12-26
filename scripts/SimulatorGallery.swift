// Alternate entry point for a disposable simulator build only. No login,
// production backend, microphone, audio streams or account writes.
import SwiftUI

@main
struct SimulatorGallery: App {
    let account: AccountStore
    let player: PlaybackEngine
    let screen = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] ?? "home"

    init() {
        URLProtocol.registerClass(GalleryProtocol.self)
        account = AccountStore()
        player = PlaybackEngine()
        if screen.hasPrefix("login") { return }
        account.user = UserProfile(id: 1, username: "demo", role: "user", nickname: "小满")
        if screen == "home" {
            account.avatarImage = UIImage(data: GalleryProtocol.artwork[2])
        }
        account.recent = Array(GalleryProtocol.tracks.dropFirst())
        account.settings.playerAppearance = screen == "classic" ? "classic" : "immersive"
        player.currentTrack = screen == "home" ? nil : GalleryProtocol.tracks[0]
        player.queue = GalleryProtocol.tracks
        player.currentTime = 83
        player.duration = 215
        player.currentCoverImage = UIImage(data: GalleryProtocol.artwork[0])
        player.lyrics = ["山坡上有风", "你回过头", "那年夏天很慢", "白衬衫晾在窗边", "我们坐到日落", "听潮声漫过海岸"].enumerated().map {
            LyricLine(timeMs: Int64(76000 + 3000 * $0.offset), text: $0.element)
        }
        player.activeLyricIndex = 2
        player.isPlayerPresented = ["classic", "immersive", "lyrics"].contains(screen)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if screen.hasPrefix("launch") {
                    LaunchBrandView().ignoresSafeArea()
                } else if screen.hasPrefix("login") {
                    LoginView(initialAlbum: screen == "login-jj" ? .jj : nil).environment(account)
                } else {
                    MainTabView(initialTab: MainTab(rawValue: screen) ?? .home,
                                initialHome: GalleryProtocol.home)
                        .environment(account)
                        .environment(player)
                }
            }
                .preferredColorScheme(["library", "launch-dark", "login-dark"].contains(screen) ? .dark : .light)
                .onAppear {
                    let ready = URL.documentsDirectory.appending(path: "ready-" + screen)
                    try? Data().write(to: ready, options: .atomic)
                }
        }
    }
}

private final class GalleryProtocol: URLProtocol, @unchecked Sendable {
    static let tracks = ["风停以前", "红色日记", "落日以后", "白色花园"].enumerated().map { index, title in
        Track(source: "demo", trackId: String(index), title: title, artist: "林夏",
              artists: nil, album: "风停以前", albumId: nil, coverUrl: "https://gallery.invalid/\(index)",
              coverUrlLarge: nil, durationMs: 215000, rank: nil, catalog: nil)
    }

    // A 2x2 sheet of original demo sleeves, only bundled in the disposable target.
    static let artwork: [Data] = {
        let atlas = UIImage(named: "Gallery")!.cgImage!
        let side = atlas.width / 2
        return (0..<4).map { index in
            let tile = CGRect(x: (index % 2) * side, y: (index / 2) * side, width: side, height: side)
            return UIImage(cgImage: atlas.cropping(to: tile)!).jpegData(compressionQuality: 0.95)!
        }
    }()

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "gallery.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    static let home: HomeResponse = {
        let albums = ["风停以前", "山色"].map {
            FeaturedAlbum(source: "demo", id: $0, name: $0, artist: "林夏", coverUrl: "https://gallery.invalid/0")
        }
        return HomeResponse(tracks: GalleryProtocol.tracks, featuredAlbums: albums, playlists: [])
    }()

    override func startLoading() {
        guard let url = request.url else { return }
        let data = Self.artwork[Int(url.lastPathComponent) ?? 0]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
