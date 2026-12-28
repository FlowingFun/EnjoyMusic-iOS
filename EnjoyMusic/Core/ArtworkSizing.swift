import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// Launch and the home carousel share one tile. Detail and playback request
/// a separate poster only when that larger surface needs it.
enum ArtworkSizing {
    static let homeCoverPixels = 500
    static let recentPixels = 300
    static let posterPixels = 1440

    static let tilePixels = 150
    static let largestTile = 800
    static let cachedSizes = [posterPixels, 1200, largestTile, 500, 300, tilePixels]

    static func pixels(for points: CGFloat, scale: CGFloat) -> Int {
        switch points * scale {
        case ...150: tilePixels
        case ...300: 300
        case ...500: 500
        case ...800: largestTile
        default: posterPixels
        }
    }

    // QQ rejects arbitrary dimensions such as 192 and 384. Only change
    // the size field of known unsigned square formats, never a signed URL.
    private static let formats = [
        #"^https://y\.gtimg\.cn/music/photo_new/T00[12]R(([0-9]+)x\2)M000[A-Za-z0-9_-]+\.jpg$"#,
        #"^https://is[0-9]+-ssl\.mzstatic\.com/image/thumb/[^?#]+/(([0-9]+)x\2)bb\.jpg$"#,
        #"^https://[a-z0-9]+\.music\.126\.net/[^?#]+\?param=(([0-9]+)y\2)$"#
    ].map { try! NSRegularExpression(pattern: $0) }

    static func sources(_ url: URL, pixels: Int) -> [URL] {
        let text = url.absoluteString
        let range = NSRange(text.startIndex..., in: text)
        for format in formats {
            guard let match = format.firstMatch(in: text, range: range),
                  let dimensions = Range(match.range(at: 1), in: text),
                  let width = Range(match.range(at: 2), in: text),
                  let original = Int(text[width]) else { continue }
            let target = min(1200, self.pixels(for: CGFloat(pixels), scale: 1))
            let separator = text[width.upperBound]
            func variant(_ size: Int) -> URL? {
                URL(string: text.replacingCharacters(in: dimensions, with: "\(size)\(separator)\(size)"))
            }
            var sizes = [target]
            if target == 1200 { sizes.append(800) }
            if !sizes.contains(original) { sizes.append(original) }
            if original > 800 && target == 1200 { sizes.append(500) }
            return sizes.compactMap { $0 == original ? url : variant($0) }
        }
        return [url]
    }

    #if canImport(ImageIO)
    static func thumbnail(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
    #endif
}
