import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

// CPU and decoded bitmap measurements only. Use Instruments on a device for frame pacing.
// swiftc -swift-version 6 -O EnjoyMusic/Core/{Models,ArtworkSizing}.swift scripts/ScrollBenchmark.swift -o /tmp/scroll
@main
enum ScrollBenchmark {
    static func main() throws {
        let samples: [(CGFloat, CGFloat, Int)] = [
            (45, 3, 192), (64, 3, 192), (88, 3, 384), (112, 2, 384),
            (112, 3, 384), (128, 3, 384), (158, 3, 576), (192, 3, 576), (350, 3, 1440)
        ]
        for (side, scale, pixels) in samples {
            precondition(ArtworkSizing.pixels(for: side, scale: scale) == pixels)
            precondition(CGFloat(pixels) >= side * scale)
        }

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
        for pixels in [576, ArtworkSizing.pixels(for: 112, scale: 3)] {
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
