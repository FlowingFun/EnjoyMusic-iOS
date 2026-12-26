import ImageIO
import SwiftUI

/// Decode only the pixels the view can display. Sharing tasks avoids duplicate
/// downloads when the player, detail page and lock screen need the same image.
actor ArtworkStore {
    static let shared = ArtworkStore()
    private let cache = NSCache<NSString, UIImage>()
    private var pending: [String: Task<UIImage?, Never>] = [:]

    private init() {
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 200
    }

    func image(_ url: URL, pixels: Int = 1440) async -> UIImage? {
        let key = "\(pixels):\(url.absoluteString)"
        if let hit = cache.object(forKey: key as NSString) { return hit }
        if let task = pending[key] { return await task.value }
        guard !Task.isCancelled else { return nil }

        let task = Task<UIImage?, Never> {
            guard let (data, response) = try? await URLSession.shared.data(from: url),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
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
                            LinearGradient(colors: [.mint.opacity(0.22), .accentColor.opacity(0.14)],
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
