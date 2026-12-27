import Foundation
#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif

/// Share a few resolutions between cells. Keep hero artwork at the same
/// resolution as the player and the launch prefetch.
enum ArtworkSizing {
    static let posterPixels = 1440

    static func pixels(for points: CGFloat, scale: CGFloat) -> Int {
        switch points * scale {
        case ...192: 192
        case ...384: 384
        case ...576: 576
        default: posterPixels
        }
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
