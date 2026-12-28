import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// Use the same budget for the home carousel, detail, playback and lock screen.
enum ArtworkSizing {
    static let posterPixels = 500
    static let homeCoverPixels = posterPixels
    static let recentPixels = 300
    static let tilePixels = 150
    static let cachedSizes = [posterPixels, recentPixels, tilePixels]

    static func pixels(for points: CGFloat, scale: CGFloat) -> Int {
        switch points * scale {
        case ...150: tilePixels
        case ...300: 300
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
            let target = self.pixels(for: CGFloat(pixels), scale: 1)
            let separator = text[width.upperBound]
            func variant(_ size: Int) -> URL? {
                URL(string: text.replacingCharacters(in: dimensions, with: "\(size)\(separator)\(size)"))
            }
            // Never retry a failed thumbnail with an oversized original.
            let fallback = min(original, posterPixels)
            let sizes = target == fallback ? [target] : [target, fallback]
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

/// During a dissolve, leave both visible images intact. At completion only
/// the most recent pending request is eligible for the next dissolve.
struct ArtworkBlend<Image: AnyObject> {
    private(set) var base: Image?
    private(set) var incoming: Image?
    private var latest: Image?
    private var running = false
    private var revision = 0

    init(_ image: Image?) { base = image }

    mutating func select(_ image: Image?, animated: Bool) -> Int? {
        latest = image
        guard animated else {
            revision += 1
            running = false
            base = image
            incoming = nil
            return nil
        }
        guard !running, base !== image else { return nil }
        incoming = image
        running = true
        revision += 1
        return revision
    }

    mutating func finish(_ token: Int) -> Bool {
        guard running, token == revision else { return false }
        base = incoming
        incoming = nil
        running = false
        return true
    }

    mutating func advance() -> Int? { select(latest, animated: true) }
}
