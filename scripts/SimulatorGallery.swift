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
        APIClient.shared.baseURL = "https://gallery.invalid"
        account = AccountStore()
        player = PlaybackEngine()
        account.user = UserProfile(id: 1, username: "demo", role: "user", nickname: "小满")
        account.recent = GalleryProtocol.tracks
        account.settings.playerAppearance = screen == "classic" ? "classic" : "immersive"
        player.currentTrack = GalleryProtocol.tracks[0]
        player.queue = GalleryProtocol.tracks
        player.currentTime = 83
        player.duration = 215
        player.currentCoverImage = UIImage(data: GalleryProtocol.artwork)
        player.isPlayerPresented = ["classic", "immersive"].contains(screen)
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch screen {
                case "library":
                    NavigationStack {
                        LibraryView(isInSubpage: .constant(false), onAddToPlaylist: { _ in }, onOpenCollection: { _ in })
                    }
                case "settings":
                    NavigationStack { SettingsView() }
                default: MainTabView()
                }
            }
            .environment(account)
            .environment(player)
            .preferredColorScheme(screen == "library" ? .dark : .light)
        }
    }
}

private final class GalleryProtocol: URLProtocol, @unchecked Sendable {
    static let tracks = ["云层之上", "薄荷海岸", "从窗外经过", "漫游"].enumerated().map { index, title in
        Track(source: "demo", trackId: String(index), title: title, artist: "六月来信",
              artists: nil, album: "晴空", albumId: nil, coverUrl: "https://gallery.invalid/art",
              coverUrlLarge: nil, durationMs: 215000, rank: nil, catalog: nil)
    }

    static let artwork: Data = {
        let bounds = CGRect(x: 0, y: 0, width: 640, height: 640)
        return UIGraphicsImageRenderer(bounds: bounds).pngData { renderer in
            let context = renderer.cgContext
            let colors = [UIColor(red: 0.22, green: 0.63, blue: 0.9, alpha: 1).cgColor,
                          UIColor(red: 0.88, green: 1, blue: 0.92, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors as CFArray, locations: nil)!
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 320, y: 560), options: [.drawsAfterEndLocation])
            context.setFillColor(UIColor.white.cgColor)
            context.fillEllipse(in: CGRect(x: 347, y: 100, width: 130, height: 130))
            for n in 0..<5 {
                context.setFillColor(UIColor(red: 0.02, green: 0.51, blue: 0.53, alpha: 0.36).cgColor)
                context.fillEllipse(in: CGRect(x: -470 + n % 2 * 380, y: 280 + n * 65, width: 1150, height: 940))
            }
        }
    }()

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "gallery.invalid" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url else { return }
        let albums = ["晴空", "山色"].map {
            FeaturedAlbum(source: "demo", id: $0, name: $0, artist: "六月来信", coverUrl: "https://gallery.invalid/art")
        }
        let home = HomeResponse(tracks: Self.tracks, featuredAlbums: albums, playlists: [])
        let data = url.path == "/art" ? Self.artwork : (try! JSONEncoder().encode(home))
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}
