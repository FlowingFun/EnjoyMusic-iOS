import CoreImage
import SwiftUI

// NSCache synchronizes lookup and insertion. Only immutable UIImages cross
// this boundary. No download, decoding or image processing in a view body.
private final class ArtworkMemory: @unchecked Sendable {
    private let tiles = NSCache<NSString, UIImage>()
    private let posters = NSCache<NSString, UIImage>()

    init() {
        // Paging through a few full-size posters must not evict the song list.
        tiles.totalCostLimit = 18 * 1024 * 1024
        tiles.countLimit = 192
        posters.totalCostLimit = 30 * 1024 * 1024
        posters.countLimit = 24
    }

    private func cache(_ pixels: Int) -> NSCache<NSString, UIImage> {
        pixels < ArtworkSizing.posterPixels ? tiles : posters
    }

    func image(_ url: URL, pixels: Int) -> UIImage? {
        cache(pixels).object(forKey: "\(pixels):\(url.absoluteString)" as NSString)
    }

    func insert(_ image: UIImage, url: URL, pixels: Int, cost: Int) {
        cache(pixels).setObject(image, forKey: "\(pixels):\(url.absoluteString)" as NSString, cost: cost)
    }
}

actor ArtworkStore {
    static let shared = ArtworkStore()
    private nonisolated let memory = ArtworkMemory()
    private var downloads: [URL: Task<Data?, Never>] = [:]

    // Keep reusable public covers separate from streams and account API traffic.
    // URLCache respects the origin's freshness and no-store directives.
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024,
                                   diskCapacity: 96 * 1024 * 1024, diskPath: "CoverArt")
        return URLSession(configuration: config)
    }()

    private lazy var blurContext = CIContext(options: [.cacheIntermediates: false])
    private weak var posterSource: UIImage?
    private var lastPoster: UIImage?

    struct SleeveColors: Sendable, Equatable {
        let edge: Color
        let body: Color
        static let fallback = SleeveColors(edge: Color(red: 0.30, green: 0.34, blue: 0.40),
                                           body: Color(red: 0.13, green: 0.16, blue: 0.21))
    }

    // One 8 × 8 sample of the already decoded sleeve, off the main actor.
    func sleeveColors(_ image: UIImage, bannerSize: CGSize? = nil) -> SleeveColors {
        guard let bitmap = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                                      bytesPerRow: 32, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                          CGBitmapInfo.byteOrder32Big.rawValue),
              let bytes = context.data?.assumingMemoryBound(to: UInt8.self) else { return .fallback }
        context.interpolationQuality = .high
        var target = CGRect(x: 0, y: 0, width: 8, height: 8)
        if let size = bannerSize, size.width > 0, size.height > 0 {
            // Match the banner's center crop before sampling its lower half.
            let width = CGFloat(bitmap.width), height = CGFloat(bitmap.height)
            let scale = max(size.width / width, size.height / height)
            let w = 8 * scale * width / size.width, h = 8 * scale * height / size.height
            target = CGRect(x: (8 - w) / 2, y: (8 - h) / 2, width: w, height: h)
        }
        context.draw(bitmap, in: target)
        func sample(_ rows: Range<Int>) -> Color {
            var sum = [Double](repeating: 0, count: 3)
            var alpha = 0.0
            for i in (rows.lowerBound * 8)..<(rows.upperBound * 8) {
                for c in 0..<3 { sum[c] += Double(bytes[i * 4 + c]) }
                alpha += Double(bytes[i * 4 + 3])
            }
            guard alpha > 0 else { return SleeveColors.fallback.body }
            let mid = sum.reduce(0, +) / (3 * alpha)
            // Keep the hue visible on very dark and very pale sleeves without
            // pushing the list background too close to the secondary text.
            let center = bannerSize == nil ? mid : min(0.65, max(0.46, mid))
            let rgb = sum.map { min(1, max(0, center + 1.75 * ($0 / alpha - mid))) }
            return Color(.sRGB, red: rgb[0], green: rgb[1], blue: rgb[2])
        }
        if bannerSize != nil {
            return SleeveColors(edge: sample(4..<7), body: sample(2..<6))
        }
        return SleeveColors(edge: sample(6..<8), body: sample(1..<5))
    }

    // Blur once on the artwork actor. Keep a tiny output and share it across panels.
    func blurredPoster(_ cover: UIImage) -> UIImage? {
        if posterSource === cover { return lastPoster }
        guard let image = renderPoster(cover, side: 144, sigma: 6.5) else { return nil }
        posterSource = cover
        lastPoster = image
        return image
    }

    #if targetEnvironment(macCatalyst)
    private weak var desktopSource: UIImage?
    private var desktopPoster: UIImage?

    // The Mac stage spans a window. Keep broad silhouettes and the horizon,
    // and reuse these pixels when the window resizes or lyrics advance.
    func desktopBackdrop(_ cover: UIImage) -> UIImage? {
        if desktopSource === cover { return desktopPoster }
        guard let image = renderPoster(cover, side: 256, sigma: 5.8) else { return nil }
        desktopSource = cover
        desktopPoster = image
        return image
    }
    #endif

    private func renderPoster(_ cover: UIImage, side: CGFloat, sigma: Double) -> UIImage? {
        guard let bitmap = cover.cgImage else { return nil }
        let scale = side / CGFloat(max(bitmap.width, bitmap.height))
        let input = CIImage(cgImage: bitmap).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let output = input.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: input.extent)
        guard let result = blurContext.createCGImage(output, from: input.extent) else { return nil }
        return UIImage(cgImage: result)
    }

    private init() {}

    nonisolated func cachedImage(_ url: URL, pixels: Int) -> UIImage? {
        memory.image(url, pixels: pixels)
    }

    nonisolated func cachedImage(_ url: URL) -> UIImage? {
        for pixels in ArtworkSizing.cachedSizes {
            if let hit = cachedImage(url, pixels: pixels) { return hit }
        }
        return nil
    }

    // Different display sizes share the same transfer, but still decode
    // their own thumbnails. Release the original bytes after the transfer.
    private func download(_ url: URL) async -> Data? {
        if let task = downloads[url] { return await task.value }
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await session.data(from: url),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else { return nil }
            return data
        }
        downloads[url] = task
        defer { downloads[url] = nil }
        return await task.value
    }

    // Only look up a release after the track artwork is absent or undecodable.
    // CatalogCache coalesces requests from rows on the same album.
    func image(_ url: URL?, album: CollectionRoute?, pixels: Int = ArtworkSizing.posterPixels) async -> UIImage? {
        if let url, let image = await image(url, pixels: pixels) { return image }
        guard !Task.isCancelled, let album, album.kind == "album" else { return nil }
        let page = try? await CatalogCache.shared.page(for: album)
        guard !Task.isCancelled, let page, page.source == album.source, page.id == album.id,
              let raw = page.coverUrl, let fallback = URL(string: raw), fallback.scheme == "https",
              fallback != url else { return nil }
        return await image(fallback, pixels: pixels)
    }

    func image(_ url: URL, pixels: Int = ArtworkSizing.posterPixels) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        if let hit = cachedImage(url, pixels: pixels) { return hit }
        // A poster or grid tile already in memory can supply a smaller row
        // without another transfer or retaining the large bitmap in the cell.
        if pixels < ArtworkSizing.posterPixels, let larger = cachedImage(url),
           let bitmap = larger.cgImage, max(bitmap.width, bitmap.height) > pixels,
           let scaled = larger.preparingThumbnail(of: CGSize(width: pixels, height: pixels)),
           let small = scaled.cgImage {
            memory.insert(scaled, url: url, pixels: pixels, cost: small.bytesPerRow * small.height)
            return scaled
        }
        for source in ArtworkSizing.sources(url, pixels: pixels) {
            guard !Task.isCancelled else { return nil }
            guard let data = await download(source) else { continue }
            guard !Task.isCancelled else { return nil }
            // A second consumer may have completed while we awaited the transfer.
            if let hit = cachedImage(url, pixels: pixels) { return hit }
            guard let bitmap = ArtworkSizing.thumbnail(data, pixels: pixels) else { continue }
            let image = UIImage(cgImage: bitmap)
            memory.insert(image, url: url, pixels: pixels, cost: bitmap.bytesPerRow * bitmap.height)
            return image
        }
        return nil
    }
}

struct CoverImage: View {
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let url: URL?
    var album: CollectionRoute? = nil
    var cornerRadius: CGFloat = 11
    var isCircle = false
    var side: CGFloat? = nil
    // Moving covers keep one decode size while their visible bounds change.
    var requestPixels: Int? = nil

    private struct Request: Hashable {
        let url: URL?
        let album: CollectionRoute?
        let pixels: Int
    }

    @State private var loaded: (request: Request, image: UIImage)?

    var body: some View {
        Group {
            if cornerRadius == 0 && !isCircle {
                content // Parent clips the artwork and caption together.
            } else {
                content.clipShape(RoundedRectangle(cornerRadius: isCircle ? 999 : cornerRadius,
                                                  style: isCircle ? .circular : .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        if let side {
            bitmap(side).frame(width: side, height: side)
        } else {
            // Only adaptive grids need a layout probe.
            Color.clear.aspectRatio(1, contentMode: .fit).overlay {
                GeometryReader { geometry in
                    bitmap(geometry.size.width)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                }
            }
        }
    }

    @ViewBuilder
    private func bitmap(_ width: CGFloat) -> some View {
        let request = Request(url: width > 0 ? url : nil, album: width > 0 ? album : nil, pixels: requestPixels ?? ArtworkSizing.pixels(for: width, scale: scale))
        if let loaded, loaded.request == request {
            Image(uiImage: loaded.image).resizable().scaledToFill()
        } else if let url = request.url, let hit = ArtworkStore.shared.cachedImage(url, pixels: request.pixels) {
            Image(uiImage: hit).resizable().scaledToFill()
        } else {
            Group {
                if request.pixels >= ArtworkSizing.recentPixels, let url = request.url,
                   let preview = ArtworkStore.shared.cachedImage(url) {
                    Image(uiImage: preview).resizable().scaledToFill()
                } else {
                    CoverPlaceholder()
                }
            }
            .task(id: request) {
                guard let image = await ArtworkStore.shared.image(request.url, album: request.album, pixels: request.pixels),
                      !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                    loaded = (request, image)
                }
            }
        }
    }
}

// Match the mini program cover-art disc, including the 16% and 43% insets.
struct CoverPlaceholder: View {
    @Environment(AccountStore.self) private var account: AccountStore?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let accent = account?.accentPreset ?? EnjoyTheme.accentPresets[0]
        let dark = scheme == .dark
        let raised = Color(hex: dark ? "#30343c" : "#eaeef3")
        let line = Color(hex: dark ? "#b7c9f5" : "#465b8e").opacity(dark ? 0.15 : 0.16)
        let tint = accent.swatchColor
        LinearGradient(stops: [
            .init(color: tint.opacity(dark ? 0.14 : 0.11), location: 0),
            .init(color: .clear, location: 0.55),
            .init(color: line, location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
        .background(tint.opacity(0.08))
        .background(raised)
        .overlay {
            Canvas { context, size in
                let diameter = min(size.width, size.height) * 0.56
                let disc = CGRect(x: (size.width - diameter) / 2, y: (size.height - diameter) / 2,
                                  width: diameter, height: diameter)
                for fraction: CGFloat in [0, 0.16, 0.43] {
                    let inset = diameter * fraction
                    let ring = Path(ellipseIn: disc.insetBy(dx: inset, dy: inset))
                    if fraction == 0.43 { context.fill(ring, with: .color(line)) }
                    context.stroke(ring, with: .color(line), lineWidth: 1)
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

/// The base stays opaque. Only the incoming pixels change opacity, never the
/// frame, mask or glass above them. This also avoids fading through the page.
struct ArtworkDissolve<Placeholder: View>: View {
    let image: UIImage?
    let duration: Double
    let placeholder: () -> Placeholder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blend: ArtworkBlend<UIImage>
    @State private var opacity = 0.0

    init(image: UIImage?, duration: Double, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.image = image
        self.duration = duration
        self.placeholder = placeholder
        _blend = State(initialValue: ArtworkBlend(image))
    }

    var body: some View {
        Color.clear
            .overlay { layer(blend.base) }
            .overlay {
                Color.clear.overlay { layer(blend.incoming) }
                    .opacity(opacity)
            }
            .clipped()
            .onChange(of: image) { _, next in select(next) }
            .onChange(of: reduceMotion) { _, reduced in
                if reduced { select(image) }
            }
    }

    @ViewBuilder private func layer(_ value: UIImage?) -> some View {
        if let value {
            Image(uiImage: value).resizable().interpolation(.high).scaledToFill()
        } else {
            placeholder()
        }
    }

    private func select(_ next: UIImage?) {
        let token = blend.select(next, animated: !reduceMotion)
        if reduceMotion { opacity = 0 }
        if let token { fade(token) }
    }

    private func fade(_ token: Int) {
        withAnimation(.easeInOut(duration: duration), completionCriteria: .removed) {
            opacity = 1
        } completion: {
            guard blend.finish(token) else { return }
            opacity = 0
            // Commit the opaque layer before starting another fade.
            Task { @MainActor in
                await Task.yield()
                if let next = blend.advance() { fade(next) }
            }
        }
    }
}

/// A readable wash of the selected artwork, shared by player and system sheets.
struct PosterBackground: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var poster: UIImage?

    enum Placement { case panel, classic, lyrics }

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
        let wash = placement == .lyrics ? 0.19 : 0
        let extra = (stronger ? 0.14 : 0) + wash
        ZStack {
            EnjoyTheme.cardSurface(for: scheme)
            if !opaque && (placement != .panel || poster != nil) {
                ArtworkDissolve(image: poster, duration: placement == .panel ? 0.36 : 1.1) {
                    EnjoyTheme.cardSurface(for: scheme)
                }
                .saturation(placement == .panel ? 1.24 : 1.40)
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
                        .init(color: paper.opacity(base + extra + (wash > 0 ? 0.05 : -0.09)), location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
        }
        .task(id: source) {
            guard !opaque else { poster = nil; return }
            var image = cover
            if image == nil, let url {
                image = await ArtworkStore.shared.image(url, pixels: ArtworkSizing.tilePixels)
            }
            guard !Task.isCancelled else { return }
            let next: UIImage?
            if let image {
                next = await ArtworkStore.shared.blurredPoster(image)
            } else {
                next = nil
            }
            guard !Task.isCancelled else { return }
            poster = next
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension EnjoyLayout {
    static var posterShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22, style: .continuous)
    }
}

/// Only the clock and signal areas need a contrast lift. Keep the photo sharp.
struct PosterStatusContrast: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tone = scheme == .dark ? Color.black : Color.white
        LinearGradient(stops: [
            .init(color: tone.opacity(0.43), location: 0),
            .init(color: tone.opacity(0.39), location: 0.40),
            .init(color: .clear, location: 1)
        ], startPoint: .top, endPoint: .bottom)
        .mask {
            LinearGradient(colors: [.black, .black, .clear, .black, .black],
                           startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    @ViewBuilder
    func clearPosterEdge(_ hidden: Bool) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(hidden, for: .top)
        } else {
            self
        }
        #else
        self
        #endif
    }
}
