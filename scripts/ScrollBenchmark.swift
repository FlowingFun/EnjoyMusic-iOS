import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

// CPU and decoded bitmap measurements only. Use Instruments on a device for frame pacing.
// swiftc -swift-version 6 -O EnjoyMusic/Core/{Models,ArtworkSizing}.swift scripts/ScrollBenchmark.swift -o /tmp/scroll
@main
enum ScrollBenchmark {
    // Use the same bright/dark, split-colour and local-highlight fixtures as
    // the small-screen gallery. A bright edge outside the title should stay local.
    static func checkCaptionGlass() {
        let size = CGSize(width: 320, height: 320)
        let short = CGRect(x: 20, y: 250, width: 90, height: 55)
        let full = CGRect(x: 0, y: 240, width: 320, height: 80)
        var pixels = [UInt8](repeating: 255, count: 64 * 64 * 4)
        func sample(_ text: CGRect) -> CaptionGlass {
            CaptionGlass.sample(pixels, size: size, text: text, bandHeight: 80)
        }
        func checkWhiteType(_ glass: CaptionGlass, on background: CaptionGlass.RGB) {
            for tint in [glass.left, glass.right] {
                let composite = background * (1 - glass.opacity) + tint * glass.opacity
                precondition(1.05 / (CaptionGlass.luminance(composite) + 0.05) >= 4.5)
            }
        }
        checkWhiteType(sample(short), on: .init(repeating: 255))
        for y in 48..<64 {
            for x in 0..<63 {
                let offset = (y * 64 + x) * 4
                pixels.replaceSubrange(offset..<(offset+4), with: x < 32 ? [150,24,25,255] : [24,32,130,255])
            }
        }
        let split = sample(short)
        precondition(split.left.x > split.left.z && split.right.z > split.right.x)
        precondition(split.opacity == 0.15 && sample(full).opacity > split.opacity)
        checkWhiteType(sample(full), on: .init(repeating: 255))
        for y in 0..<64 {
            for x in 0..<64 {
                let offset = (y * 64 + x) * 4
                pixels.replaceSubrange(offset..<(offset+4), with: y < 48 ? [105,142,176,255] : [211,210,205,255])
            }
        }
        let light = sample(short)
        precondition(light.left.z > light.left.y && light.left.y > light.left.x)
        checkWhiteType(light, on: .init(211,210,205))
        precondition(sample(.zero).opacity == CaptionGlass.fallback.opacity)
        print("Caption sample, tint, local highlights and white text contrast passed")
    }

    static func checkPlaylistArtwork() {
        func track(_ small: String, _ big: String) -> Track {
            Track(source: "demo", trackId: small, title: "", artist: "", artists: nil, album: "",
                  albumId: nil, coverUrl: small, coverUrlLarge: big, durationMs: 0, rank: nil, catalog: nil)
        }
        let tracks = [track("a", "A"), track("b", "B"), track("c", "B"), track("d", "D")]
        let art = PlaylistArtwork(cover: URL(string: "A"), tracks: tracks)
        precondition(art.companions.map(\.absoluteString) == ["b", "d"])
        precondition(PlaylistArtwork(cover: nil, tracks: tracks) == art)
        let route = CollectionRoute.playlist(source: "demo", id: "1", title: nil, artwork: art)
        precondition(route.playlistArtwork == art)
        let pair = ArtworkSizing.RecommendationGrid(width: 390, count: 10, margin: 20, largeType: false, rows: 2)
        precondition(pair.indices(page: 2, row: 0) == 8..<9 && pair.indices(page: 2, row: 1) == 9..<10)
    }

    static func main() throws {
        checkPlaylistArtwork()
        let widths: [CGFloat] = [320, 375, 390, 402, 430, 768, 1024]
        for width in widths {
            for largeType in [false, true] {
                for count in 0...31 {
                    for lineCount in [1, 2] {
                        let grid = ArtworkSizing.RecommendationGrid(width: width, count: count, margin: 20, largeType: largeType, rows: lineCount)
                        let rows = grid.capacity / grid.columns
                        precondition(rows == lineCount)
                        let order = (0..<grid.pages).flatMap { page in
                            (0..<rows).flatMap { grid.indices(page: page, row: $0) }
                        }
                        precondition(order == Array(0..<count))
                        let edge = 20 + CGFloat(grid.columns) * grid.itemWidth + CGFloat(grid.columns - 1) * grid.gap
                        precondition(abs(width - edge - grid.trailing) < 0.001)
                        precondition(grid.itemWidth >= (largeType ? 250 : 116))
                        precondition(grid.pageGap >= 20)
                        precondition(grid.pages > 1 ? grid.trailing - grid.pageGap >= 28 : grid.trailing == 20)
                    }
                }
            }
            for (slots, gap) in [(max(3, Int(width / 120)), CGFloat(12)), (max(2, Int(width / 174)), CGFloat(16))] {
                for count in [slots, slots + 1] {
                    let side = ArtworkSizing.shelfSide(width: width, count: count, margin: 20, gap: gap, columns: slots)
                    let edge = 20 + CGFloat(slots) * side + CGFloat(slots - 1) * gap
                    let space = count == slots ? 20 : gap + min(42, width * 0.10)
                    precondition(side >= 76 && abs(width - edge - space) < 0.001)
                }
            }
        }
        print("Home shelf margins and trailing artwork checks passed")
        checkCaptionGlass()
        let first = NSObject(), second = NSObject(), skipped = NSObject(), last = NSObject()
        var blend = ArtworkBlend(first)
        precondition(blend.select(first, animated: true) == nil)
        let token = blend.select(second, animated: true)!
        precondition(blend.base === first && blend.incoming === second)
        precondition(blend.select(skipped, animated: true) == nil)
        precondition(blend.select(last, animated: true) == nil)
        precondition(blend.finish(token) && blend.base === second)
        let newest = blend.advance()!
        precondition(blend.incoming === last && !blend.finish(token))
        precondition(blend.finish(newest) && blend.base === last)
        precondition(blend.advance() == nil)
        let failure = blend.select(nil, animated: true)!
        precondition(blend.base === last && blend.finish(failure) && blend.base == nil)
        let interrupted = blend.select(first, animated: true)!
        precondition(blend.select(second, animated: false) == nil)
        precondition(!blend.finish(interrupted) && blend.base === second && blend.incoming == nil)
        print("Artwork dissolve, rapid skips, fallback and reduced motion passed")

        let samples: [(CGFloat, CGFloat, Int)] = [
            (45, 3, 150), (64, 3, 300), (88, 3, 300), (112, 2, 300),
            (112, 3, 500), (128, 3, 500), (158, 3, 500), (192, 3, 500), (212, 3, 500), (350, 3, 500)
        ]
        for (side, scale, pixels) in samples {
            precondition(ArtworkSizing.pixels(for: side, scale: scale) == pixels)
            precondition(CGFloat(pixels) >= min(500, side * scale))
        }

        precondition(ArtworkSizing.posterPixels == 500 && ArtworkSizing.homeCoverPixels == 500)
        let qq = "https://y.gtimg.cn/music/photo_new/T002R500x500M000abc_12.jpg"
        let artist = qq.replacingOccurrences(of: "T002", with: "T001")
        let apple = "https://is1-ssl.mzstatic.com/image/thumb/Artist/a/500x500bb.jpg"
        let netease = "https://p3.music.126.net/a==/42.jpg?param=500y500"
        for raw in [qq, artist, apple, netease] {
            let url = URL(string: raw)!
            for (pixels, sizes) in [(150, [150, 500]), (300, [300, 500]), (500, [500]),
                                    (600, [500])] {
                let expected = sizes.map { raw.replacingOccurrences(of: "500", with: String($0)) }
                precondition(ArtworkSizing.sources(url, pixels: pixels).map(\.absoluteString) == expected)
            }
        }
        let large = qq.replacingOccurrences(of: "500", with: "1200")
        // Home must not try a poster before the inline cover, even when
        // the response contains a high-resolution URL.
        for raw in [qq, large] {
            let url = URL(string: raw)!
            let hero = ArtworkSizing.sources(url, pixels: ArtworkSizing.homeCoverPixels)
            precondition(hero.first?.absoluteString == qq)
            let recent = ArtworkSizing.sources(url, pixels: ArtworkSizing.recentPixels)
            precondition(recent.first?.absoluteString == qq.replacingOccurrences(of: "500", with: "300"))
        }
        for raw in [qq, artist, apple, netease] {
            let high = URL(string: raw.replacingOccurrences(of: "500", with: "1200"))!
            let expected = raw
            for pixels in [ArtworkSizing.homeCoverPixels, ArtworkSizing.posterPixels, 800, 1440] {
                precondition(ArtworkSizing.sources(high, pixels: pixels).map(\.absoluteString) == [expected])
            }
            precondition(ArtworkSizing.sources(high, pixels: 150).last?.absoluteString == expected)
        }
        for raw in [qq + "?sign=x", netease + "&sign=x", apple + "#test",
                    qq.replacingOccurrences(of: "500x", with: "640x"),
                    "https://example.org/500x500.jpg"] {
            let url = URL(string: raw)!
            precondition(ArtworkSizing.sources(url, pixels: 150) == [url])
        }

        let duet = Track(source: "demo", trackId: "1", title: "歌曲", artist: "甲 / 乙 / 未知",
                         artists: [ArtistRef(id: "2", name: "乙"), ArtistRef(id: "1", name: "甲")],
                         album: "甲", albumId: nil, coverUrl: nil, coverUrlLarge: nil,
                         durationMs: 0, rank: nil, catalog: nil)
        let caption = duet.artist + " · " + duet.album
        let credits = duet.creditLinks(in: caption, excluding: nil)!
        precondition(String(credits.characters) == caption)
        precondition(credits.runs.compactMap { $0.link?.lastPathComponent } == ["1", "0"])
        let current = CollectionRoute.artist(source: "demo", id: "1", title: "甲")
        let other = duet.creditLinks(in: caption, excluding: current)!
        precondition(other.runs.compactMap { $0.link?.lastPathComponent } == ["0"])
        precondition(duet.creditLinks(in: "其他歌手", excluding: nil) == nil)

        let tracks = (0..<1_000).map { i in
            Track(source: i < 500 ? "local" : "other", trackId: "song-\(i % 500)", title: "歌曲",
                  artist: "歌手", artists: nil, album: "", albumId: nil, coverUrl: nil, coverUrlLarge: nil,
                  durationMs: Int64(i * 1000), rank: nil, catalog: nil)
        }
        let playing = tracks[547]
        precondition(!playing.matches(nil) && !playing.matches(tracks[47]))
        precondition(Track.formatSeconds(0) == "0:00" && Track.formatSeconds(-1) == "0:00")
        precondition(Track.formatSeconds(7201.9) == "120:01" && Track.formatTime(ms: 0) == "—")
        for track in tracks {
            precondition(track.matches(playing) == (track.id == playing.id))
            precondition(track.formattedDuration == oldDuration(track))
        }

        // One equality check and one duration label per song, same inputs in both loops.
        let old = measure("rows old (100k)") {
            tracks.reduce(0) { $0 + ($1.id == playing.id ? 1 : 0) + oldDuration($1).utf8.count }
        }
        let new = measure("rows new (100k)") {
            tracks.reduce(0) { $0 + ($1.matches(playing) ? 1 : 0) + $1.formattedDuration.utf8.count }
        }
        precondition(old == new)

        #if canImport(ImageIO)
        let data = try Data(contentsOf: URL(fileURLWithPath: "scripts/Gallery.jpg"))
        for pixels in [150, 300, ArtworkSizing.pixels(for: 112, scale: 3)] {
            let image = ArtworkSizing.thumbnail(data, pixels: pixels)!
            precondition(image.width == pixels && image.height == pixels)
            print("Thumbnail \(pixels)px, decoded bytes per image \(image.bytesPerRow * image.height)")
            _ = measure("ImageIO \(pixels)px (12 decodes)", repeats: 12) {
                autoreleasepool { ArtworkSizing.thumbnail(data, pixels: pixels)!.bytesPerRow }
            }
        }
        #endif
    }

    static func oldDuration(_ track: Track) -> String {
        let seconds = Int(track.durationMs / 1000)
        return seconds > 0 ? String(format: "%d:%02d", seconds / 60, seconds % 60) : "—"
    }

    static func measure(_ label: String, repeats: Int = 100, _ body: () -> Int) -> Int {
        var times = [Duration]()
        let expected = body()
        for _ in 0..<5 {
            let start = ContinuousClock.now
            var checksum = 0
            for _ in 0..<repeats { checksum += body() }
            times.append(start.duration(to: .now))
            precondition(checksum == expected * repeats)
        }
        print("\(label) median \(times.sorted()[2])")
        return expected
    }
}
