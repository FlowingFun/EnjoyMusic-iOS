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

    // A complete row ends at the trailing margin. Longer rows reveal part
    // of the following sleeve even on the narrowest phone.
    static func shelfSide(width: CGFloat, count: Int, margin: CGFloat, gap: CGFloat,
                          columns: Int) -> CGFloat {
        let slots = max(1, columns)
        let end = count > slots ? min(42, width * 0.10) + gap : margin
        return max(1, (width - margin - end - gap * CGFloat(slots - 1)) / CGFloat(slots))
    }

    /// Rows read left to right, matching the order of the playback queue.
    struct RecommendationGrid {
        let gap: CGFloat = 16
        let pageGap: CGFloat
        let columns: Int
        let capacity: Int
        let pages: Int
        let itemWidth: CGFloat
        let trailing: CGFloat
        private let count: Int

        init(width: CGFloat, count: Int, margin: CGFloat, largeType: Bool, rows: Int) {
            self.count = count
            // A full margin between pages keeps the previous disc off the left edge.
            pageGap = max(margin, gap)
            columns = largeType ? max(1, Int(width / 340)) : max(2, Int(width / 174))
            capacity = columns * max(1, rows)
            pages = (count + capacity - 1) / capacity
            // Align the columns with the playlist shelf below.
            itemWidth = ArtworkSizing.shelfSide(width: width, count: pages > 1 ? columns + 1 : columns,
                                                margin: margin, gap: gap, columns: columns)
            trailing = pages > 1 ? min(42, width * 0.10) + gap : margin
        }

        func usedColumns(page: Int) -> Int {
            let rows = capacity / columns
            return min(columns, (max(0, count - page * capacity) + rows - 1) / rows)
        }

        func indices(page: Int, row: Int) -> Range<Int> {
            let columns = usedColumns(page: page)
            let start = min(count, page * capacity + row * columns)
            return start..<min(count, start + columns)
        }
    }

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

/// The same local two-colour glass as the small-screen featured gallery.
/// RGB samples are premultiplied sRGB, in the visible aspect-fill crop.
struct CaptionGlass: Sendable {
    typealias RGB = SIMD3<Double>
    static let side = 64
    static let fallback = CaptionGlass(left: RGB(16, 20, 28), right: RGB(16, 20, 28), opacity: 0.65)
    let left: RGB
    let right: RGB
    let opacity: Double

    private static let linear = (0...255).map { i -> Double in
        let v = Double(i) / 255
        return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ rgb: RGB) -> Double {
        let r = linear[Int(rgb.x.rounded())], g = linear[Int(rgb.y.rounded())], b = linear[Int(rgb.z.rounded())]
        return 0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    static func sample(_ pixels: [UInt8], size: CGSize, text: CGRect, bandHeight: CGFloat) -> Self {
        guard pixels.count == side * side * 4, size.width > 0, size.height > 0, bandHeight > 0,
              !text.isEmpty else { return fallback }
        let scaleX = CGFloat(side) / size.width, scaleY = CGFloat(side) / size.height
        let area = CGRect(x: text.minX * scaleX, y: text.minY * scaleY, width: text.width * scaleX, height: text.height * scaleY).integral
        let start = max(0, min(side - 1, Int((size.height - bandHeight) * scaleY)))
        func color(_ x: Int, _ y: Int) -> RGB {
            let i = (y * side + x) * 4
            return RGB(Double(pixels[i]), Double(pixels[i+1]), Double(pixels[i+2])) + Double(255 - pixels[i+3])
        }
        func tint(_ range: Range<Int>) -> RGB {
            var sum = RGB.zero
            for y in start..<side {
                for x in range { sum += color(x, y) }
            }
            let mean = sum / Double((side - start) * range.count)
            // A white/grey sleeve border should pick up the hue of the photo above it.
            if mean.max() - mean.min() < 14, start > 8 {
                var weighted = RGB.zero, total = 0.0, count = 0
                let end = min(start, 44)
                for y in 6..<end {
                    for x in range where x >= 4 && x < side - 4 {
                        let c = color(x, y)
                        let weight = c.max() - c.min()
                        if weight < 16 { continue }
                        weighted += c * weight
                        total += weight
                        count += 1
                    }
                }
                if count >= max(64, (end - 6) * range.count * 18 / 100) {
                    let c = weighted / total
                    let base = c.min() * 0.18
                    return (c - c.min()) * min(1, (66 - base) / max(1, c.max() - c.min())) + base
                }
            }
            return mean * 0.26
        }
        let left = tint(0..<32), right = tint(32..<64)
        // Raise opacity only for bright patches behind actual text. The two
        // endpoints bound the luminance of every intermediate colour.
        var alpha = 0.15
        for y in start..<side {
            for x in 0..<side where area.contains(CGPoint(x: x, y: y)) {
                let c = color(x, y)
                for shade in [left, right] {
                    while alpha < 0.78 && luminance(c * (1 - alpha) + shade * alpha) > 0.165 {
                        alpha = min(0.78, alpha + 0.02)
                    }
                }
            }
        }
        return Self(left: left, right: right, opacity: alpha)
    }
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
