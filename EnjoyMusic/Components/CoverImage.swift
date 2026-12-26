import CoreImage
import ImageIO
import SwiftUI

/// Decode only the pixels the view can display. Sharing tasks avoids duplicate
/// downloads when the player, detail page and lock screen need the same image.
actor ArtworkStore {
    static let shared = ArtworkStore()
    private let cache = NSCache<NSString, UIImage>()
    private var downloads: [URL: Task<Data?, Never>] = [:]
    private var pending: [String: Task<UIImage?, Never>] = [:]

    private lazy var blurContext = CIContext(options: [.cacheIntermediates: false])
    private weak var posterSource: UIImage?
    private var lastPoster: UIImage?

    // Blur once on the artwork actor. Keep a tiny output and share it across panels.
    func blurredPoster(_ cover: UIImage) -> UIImage? {
        if posterSource === cover { return lastPoster }
        guard let bitmap = cover.cgImage else { return nil }
        let scale = 144 / CGFloat(max(bitmap.width, bitmap.height))
        let input = CIImage(cgImage: bitmap).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: 6.5).cropped(to: input.extent)
        guard let result = blurContext.createCGImage(output, from: input.extent) else { return nil }
        let image = UIImage(cgImage: result)
        posterSource = cover
        lastPoster = image
        return image
    }

    private init() {
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 200
    }

    func cachedImage(_ url: URL) -> UIImage? {
        for pixels in [1440, 576, 192] {
            if let hit = cache.object(forKey: "\(pixels):\(url.absoluteString)" as NSString) { return hit }
        }
        return nil
    }

    // Different display sizes share the same transfer, but still decode
    // their own thumbnails. Release the original bytes after the transfer.
    private func download(_ url: URL) async -> Data? {
        if let task = downloads[url] { return await task.value }
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return data
        }
        downloads[url] = task
        defer { downloads[url] = nil }
        return await task.value
    }

    func image(_ url: URL, pixels: Int = 1440) async -> UIImage? {
        let key = "\(pixels):\(url.absoluteString)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let task = pending[key] { return await task.value }
        guard !Task.isCancelled else { return nil }

        let task = Task<UIImage?, Never> {
            guard let data = await self.download(url),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }

            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ]
            guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { return nil }
            return UIImage(cgImage: bitmap)
        }
        pending[key] = task
        let image = await task.value
        pending[key] = nil
        if let image, let bitmap = image.cgImage {
            cache.setObject(image, forKey: key as NSString, cost: bitmap.bytesPerRow * bitmap.height)
        }
        return image
    }
}

struct CoverImage: View {
    @Environment(\.displayScale) private var scale
    let url: URL?
    var cornerRadius: CGFloat = 11
    var isCircle = false

    private struct Request: Hashable {
        let url: URL?
        let pixels: Int
    }

    @State private var loaded: (request: Request, image: UIImage)?

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let width = geometry.size.width * scale
                    let request = Request(url: width > 0 ? url : nil, pixels: width <= 192 ? 192 : width <= 576 ? 576 : 1440)
                    ZStack {
                        if let loaded, loaded.request == request {
                            Image(uiImage: loaded.image).resizable().scaledToFill()
                        } else {
                            LinearGradient(colors: [.primary.opacity(0.04), .primary.opacity(0.09)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
                            Image(systemName: "opticaldisc")
                                .resizable().scaledToFit()
                                .foregroundStyle(.secondary.opacity(0.4))
                                .frame(width: geometry.size.width * 0.42)
                        }
                    }
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .task(id: request) {
                        guard let url, width > 0, loaded?.request != request,
                              let image = await ArtworkStore.shared.image(url, pixels: request.pixels),
                              !Task.isCancelled else { return }
                        loaded = (request, image)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: isCircle ? 999 : cornerRadius,
                                        style: isCircle ? .circular : .continuous))
            .accessibilityHidden(true)
    }
}

/// A readable wash of the selected artwork, shared by player and system sheets.
struct PosterBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var poster: UIImage?

    enum Placement { case panel, immersive, classic, lyrics, mini }

    var cover: UIImage? = nil
    var url: URL? = nil
    var placement: Placement = .panel

    private struct Source: Equatable {
        let cover: UIImage?
        let url: URL?
        let opaque: Bool
    }

    var body: some View {
        let source = Source(cover: cover, url: url, opaque: opaque)
        let paper = EnjoyTheme.pageBase(for: scheme)
        let darkness = scheme == .dark
        let stronger = contrast == .increased
        let base = darkness ? 0.49 : 0.53
        let extra = (stronger ? 0.14 : 0) + (placement == .lyrics ? 0.13 : 0)
        ZStack {
            EnjoyTheme.cardSurface(for: scheme)
            if !opaque, let poster {
                GeometryReader { proxy in
                    let size = proxy.size
                    // On the full-bleed player show the *whole* blurred sleeve
                    // behind the controls, including its midtones and highlights.
                    let lower = placement == .immersive && size.height > size.width
                    let height = lower ? max(size.width, size.height * 0.64) : size.height
                    Image(uiImage: poster)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(placement == .mini ? size.width / max(1, height) : nil, contentMode: .fill)
                        .frame(width: size.width, height: height)
                        .clipped()
                        .saturation(placement == .panel ? 1.24 : 1.40)
                        .mask {
                            if lower {
                                LinearGradient(stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black, location: 0.13)
                                ], startPoint: .top, endPoint: .bottom)
                            } else {
                                Rectangle()
                            }
                        }
                        .frame(width: size.width, height: size.height, alignment: .bottom)
                        .id(ObjectIdentifier(poster))
                        .transition(.opacity)
                }
                if placement == .panel {
                    LinearGradient(colors: [
                        paper.opacity((darkness ? 0.54 : 0.58) + extra),
                        paper.opacity((darkness ? 0.68 : 0.74) + extra)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    // A thin scrim keeps the original light and shadow visible.
                    LinearGradient(stops: [
                        .init(color: paper.opacity(base + extra), location: 0),
                        .init(color: paper.opacity(base + extra + 0.04), location: 0.64),
                        .init(color: paper.opacity(base + extra - 0.09), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .task(id: source) {
            guard !opaque else { poster = nil; return }
            var image = cover
            if image == nil, let url {
                image = await ArtworkStore.shared.image(url, pixels: 192)
            }
            guard !Task.isCancelled else { return }
            let next: UIImage?
            if let image {
                next = await ArtworkStore.shared.blurredPoster(image)
            } else {
                next = nil
            }
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.36)) { poster = next }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
