import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var home: HomeResponse? = nil
    private var page: HomeResponse? { home ?? account.homePage }
    var onOpenProfile: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var featuredID: FeaturedAlbum.ID?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let top = geo.safeAreaInsets.top
            let wide = width > geo.size.height
            let height = wide
                ? top + min(360, max(154, geo.size.height * 0.55))
                : min(width, max(246, geo.size.height * 0.69), 560)
            let fullBleed = !(page?.featuredAlbums.isEmpty ?? (errorMessage != nil))
            ZStack {
                EnjoyPageBackground()

                WaveRefreshScrollView(refreshInset: fullBleed ? top : 0, onRefresh: { await load() }) {
                    // Keep the four shelves and their horizontal positions mounted.
                    // Each shelf still creates only the cards near its viewport.
                    VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                        if !fullBleed { PageHeading(tab: .home, onOpenProfile: onOpenProfile) }
                        if page == nil && errorMessage == nil {
                            CoverPlaceholder()
                                .frame(width: width, height: height)
                                .clipShape(EnjoyLayout.posterShape)
                                .overlay(alignment: .top) { heroHeader(top) }
                            LoadingRows().padding(.horizontal, EnjoyLayout.margin)
                        } else if let errorMessage, page == nil {
                            ContentUnavailableView {
                                Label("首页加载失败", systemImage: "wifi.exclamationmark")
                            } description: {
                                Text(errorMessage)
                            } actions: {
                                Button("重试") { Task { await load() } }
                                    .buttonStyle(EnjoyPressStyle(pill: true))
                            }
                            .padding(.top, 80)
                        } else if let home = page {
                            if !home.featuredAlbums.isEmpty {
                                featuredSection(home.featuredAlbums, width: width, height: height, top: top, wide: wide)
                            }
                            if !account.recent.isEmpty {
                                recentSection
                            }
                            if !home.tracks.isEmpty {
                                recommendedTracksSection(home.tracks)
                            }
                            if !home.playlists.isEmpty {
                                playlistsSection(home.playlists)
                            }
                        }
                    }
                    .playerClearance()
                }
                .clearPosterEdge(fullBleed)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .ignoresSafeArea(.container, edges: fullBleed ? .top : [])
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if page == nil {
                await load()
            }
        }
    }

    private func heroHeader(_ top: CGFloat) -> some View {
        Button(action: onOpenProfile) {
            AccountAvatar(side: EnjoyLayout.avatarSide)
                .background(.thinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.62), lineWidth: 1))
                .enjoyButtonTarget()
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel("个人设置")
        .padding(.trailing, EnjoyLayout.margin - (EnjoyLayout.buttonSide - EnjoyLayout.avatarSide) / 2)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.top, top + 8)
        .shadow(color: .black.opacity(0.28), radius: 5)
        .background(alignment: .top) {
            if top > 0 { PosterStatusContrast().frame(height: top + 16) }
        }
    }

    private func featuredSection(_ albums: [FeaturedAlbum], width: CGFloat, height: CGFloat, top: CGFloat, wide: Bool) -> some View {
        let layout = LandscapeSleeveLayout(width: width, height: height - top,
                                           count: wide ? albums.count : 0)
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(albums) { album in
                    let index = albums.firstIndex(where: { $0.id == album.id }) ?? 0
                    Button { open(album) } label: {
                        FeaturedSleeve(album: album, size: CGSize(width: width, height: height),
                                       index: index, count: albums.count, landscapeTop: wide ? top : nil,
                                       layout: layout)
                    }
                    .buttonStyle(HeroPress())
                    .accessibilityLabel([album.name, album.artist].filter { !$0.isEmpty }.joined(separator: "，"))
                    .accessibilityHint("打开专辑")
                    .overlay(alignment: .trailing) {
                        if layout.previews > 0 {
                            HStack(spacing: 14) {
                                ForEach(0..<layout.previews, id: \.self) { offset in
                                    let next = albums[(index + offset + 1) % albums.count]
                                    preview(next, side: layout.previewSide)
                                }
                            }
                            .padding(.top, top)
                            .padding(.trailing, layout.edge)
                        }
                    }
                    .task(id: album.coverUrl) {
                        // LazyHStack already loads nearby cards. Do not start a
                        // second chain of image downloads for their neighbours.
                        guard album.id == albums.first?.id else { return }
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled else { return }
                        await CatalogCache.shared.warm(.album(source: album.source, id: album.id, title: album.name))
                    }
                }
            }
            .scrollTargetLayout()
        }
        .frame(width: width, height: height)
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $featuredID, anchor: .leading)
        .clipShape(EnjoyLayout.posterShape)
        .overlay(alignment: .top) { heroHeader(top) }
    }

    private func preview(_ album: FeaturedAlbum, side: CGFloat) -> some View {
        Button { open(album) } label: {
            VStack(alignment: .leading, spacing: 8) {
                CoverImage(url: URL(string: album.coverUrl), cornerRadius: side * 0.08, side: side)
                    .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
                Text(album.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .frame(width: side, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityLabel([album.name, album.artist].filter { !$0.isEmpty }.joined(separator: "，"))
        .accessibilityHint("打开专辑")
    }

    private struct HeroPress: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.overlay {
                Color.white.opacity(configuration.isPressed ? 0.09 : 0).allowsHitTesting(false)
            }
        }
    }

    private func open(_ album: FeaturedAlbum) {
        onOpenCollection(.album(source: album.source, id: album.id, title: album.name, cover: album.coverUrl))
    }

    private var recentSection: some View {
        let recent = account.recent
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                ShelfHeading(title: "最近播放")
                Spacer()
                NavigationLink {
                    TrackCollectionListView(title: "最近播放", tracks: recent, showDuration: false,
                                            onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                } label: { SeeAllLabel() }
                .buttonStyle(EnjoyPressStyle(compact: true))
            }.padding(.horizontal, EnjoyLayout.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<min(12, recent.count), id: \.self) { index in
                        let track = recent[index]
                        Button { player.play(tracks: recent, startIndex: index, openPlayer: true) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                CoverImage(url: track.thumbnailCoverURL, cornerRadius: 14, side: 104,
                                           requestPixels: ArtworkSizing.recentPixels).padding(.bottom, 4)
                                Text(track.title).font(EnjoyType.caption).lineLimit(1)
                                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 104, alignment: .leading)
                        }
                        .buttonStyle(EnjoyPressStyle())
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        return VStack(spacing: 4) {
            HStack {
                ShelfHeading(title: "为你推荐")
                Spacer()
                Button {
                    player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").enjoyIcon(.small)
                        Text("播放").font(EnjoyType.caption)
                    }
                    .foregroundStyle(account.accentPreset.color(for: colorScheme))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(account.accentPreset.swatchColor.opacity(0.12), in: Capsule())
                    .enjoyGlass(cornerRadius: 16, interactive: true)
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle(hasGlass: true))
            }
            .padding(.horizontal, EnjoyLayout.margin)

            TrackPages(tracks: tracks, recommendation: true,
                       onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
        }
    }

    private func playlistsSection(_ playlists: [PlaylistSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHeading(title: "推荐歌单").padding(.horizontal, EnjoyLayout.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name, cover: item.coverUrl))
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 20, side: 158)
                                Text(item.name)
                                    .font(EnjoyType.caption)
                                    .lineLimit(2, reservesSpace: true)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 158, alignment: .leading)
                        }
                        .task(id: item.id) {
                            guard item.id == playlists.first?.id else { return }
                            try? await Task.sleep(for: .milliseconds(500))
                            await CatalogCache.shared.warm(.playlist(source: item.source, id: item.id, title: item.name))
                        }
                        .buttonStyle(EnjoyPressStyle())
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            try await account.loadHome()
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            if page == nil { errorMessage = error.localizedDescription }
            else { account.showToast("首页刷新失败，请稍后重试") }
        }
    }
}

private struct LandscapeSleeveLayout {
    let previews: Int
    let previewSide: CGFloat
    let edge: CGFloat
    var trailing: CGFloat { edge + CGFloat(previews) * (previewSide + 14) }

    init(width: CGFloat, height: CGFloat, count: Int) {
        edge = max(70, width * 0.065)
        previewSide = min(148, height * 0.52, width * 0.14)
        // Reserve space for the account button and at least a short title.
        let free = width - edge - min(height * 0.81, width * 0.32) - width * 0.09
        previews = count > 2 && free >= 180 + 2 * (previewSide + 14) ? 2
            : count > 1 && free >= 125 + previewSide + 14 ? 1 : 0
    }
}

private struct FeaturedSleeve: View {
    let album: FeaturedAlbum
    let size: CGSize
    let index: Int
    let count: Int
    let landscapeTop: CGFloat?
    let layout: LandscapeSleeveLayout

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var textSize = CGSize.zero
    @State private var artwork: (url: URL, image: UIImage, glass: CaptionGlass)?

    private var bottom: CGFloat { size.height < 300 ? 10 : 17 }
    private var top: CGFloat { size.height < 300 ? 9 : 14 }

    var body: some View {
        if let landscapeTop {
            landscape(inset: landscapeTop)
        } else {
            portrait
        }
    }

    // Keep the sleeve square. Only the small, pre-blurred backdrop fills the banner.
    private func landscape(inset: CGFloat) -> some View {
        let url = URL(string: album.coverUrl)
        let cover = artwork?.url == url ? artwork?.image : nil
        let image = cover ?? url.flatMap { ArtworkStore.shared.cachedImage($0) }
        let height = size.height - inset
        let side = min(height * 0.81, size.width * 0.32)
        let ink = EnjoyTheme.ink(scheme)
        return HStack(spacing: min(40, size.width * 0.04)) {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    CoverPlaceholder()
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.075, style: .continuous))
            .shadow(color: .black.opacity(0.17), radius: 9, y: 5)
            VStack(alignment: .leading, spacing: 6) {
                Text(album.name)
                    .font(height < 190 ? .title3.bold() : .title.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.78)
                if !album.artist.isEmpty {
                    Text(album.artist).font(.body.weight(.medium)).lineLimit(1)
                        .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                }
                if count > 1 && !typeSize.isAccessibilitySize {
                    pager(ink).padding(.top, height < 190 ? 6 : 13)
                }
            }
            .frame(maxWidth: layout.previews > 0 ? .infinity : 430, alignment: .leading)
            .multilineTextAlignment(.leading)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .foregroundStyle(ink)
        }
        .padding(.leading, max(20, size.width * 0.05))
        .padding(.trailing, layout.trailing)
        .padding(.top, inset)
        .frame(width: size.width, height: size.height)
        .background { PosterBackground(cover: image) }
        .contentShape(Rectangle())
        .task(id: url) {
            guard let url, let bitmap = await ArtworkStore.shared.image(url, pixels: ArtworkSizing.homeCoverPixels),
                  !Task.isCancelled else { return }
            artwork = (url, bitmap, .fallback)
        }
    }

    private var portrait: some View {
        let url = URL(string: album.coverUrl)
        let loaded = artwork?.url == url ? artwork : nil
        let box = CGRect(x: EnjoyLayout.margin, y: size.height - bottom - textSize.height,
                         width: textSize.width, height: textSize.height)
        let request = SleeveRequest(url: url, size: size, text: box, bandHeight: top + bottom + textSize.height)
        Color.clear.frame(width: size.width, height: size.height)
            .overlay {
                if let image = loaded?.image ?? url.flatMap({ ArtworkStore.shared.cachedImage($0) }) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    CoverPlaceholder()
                }
            }
            .overlay(alignment: .bottom) {
                HStack(alignment: .bottom, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(album.name)
                            .font(size.height < 300 ? .headline : .title2.bold())
                            .lineLimit(2)
                            .minimumScaleFactor(0.82)
                        if !album.artist.isEmpty {
                            Text(album.artist).font(.subheadline.weight(.medium)).lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { textSize = $0 }
                    Spacer(minLength: 0)
                    if count > 1 && !typeSize.isAccessibilitySize { pager(.white).padding(.leading, 12).padding(.bottom, 7) }
                }
                .foregroundStyle(.white)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .padding(.horizontal, EnjoyLayout.margin)
                .padding(.top, top)
                .padding(.bottom, bottom)
                .background { captionBand(loaded?.glass ?? .fallback) }
            }
            .clipped()
            .contentShape(Rectangle())
            .task(id: request) {
                guard let url, !box.isEmpty,
                      let result = await ArtworkStore.shared.sleeve(url, request: request),
                      !Task.isCancelled else { return }
                artwork = (url, result.image, result.glass)
            }
    }

    private func pager(_ color: Color) -> some View {
        let start = min(max(0, index - 3), max(0, count - 7))
        return HStack(spacing: 5) {
            ForEach(start..<min(start + 7, count), id: \.self) { i in
                Capsule().fill(color.opacity(i == index ? 1 : (landscapeTop == nil ? 0.52 : 0.28)))
                    .frame(width: i == index ? 14 : 5, height: 5)
            }
        }
        .accessibilityHidden(true)
    }

    private func captionBand(_ glass: CaptionGlass) -> some View {
        let alpha = min(0.9, glass.opacity + (contrast == .increased ? 0.12 : 0))
        let fade = min(108, size.height * 0.25)
        let textStart = fade / (fade + textSize.height + bottom)
        let textEnd = min(1, (EnjoyLayout.margin + textSize.width + 8) / max(1, size.width))
        func tint(_ rgb: CaptionGlass.RGB) -> Color {
            Color(red: rgb.x / 255, green: rgb.y / 255, blue: rgb.z / 255)
        }
        let underTitle = glass.left + (glass.right - glass.left) * Double(textEnd)
        // Keep the sampled contrast through the last letter. A short title
        // shouldn't shade the entire width as strongly as the text itself.
        let colors = LinearGradient(stops: [
            .init(color: tint(glass.left), location: 0),
            .init(color: tint(underTitle), location: textEnd),
            .init(color: tint(glass.right).opacity(opaque || contrast == .increased ? 1 : 0.68), location: 1)
        ], startPoint: .leading, endPoint: .trailing)
        return ZStack {
            if !opaque {
                // Frost only the foreground near the lower edge. Starting
                // the blur later than the tint avoids a straight horizontal seam.
                Rectangle().fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: textStart * 0.45),
                        .init(color: .black.opacity(0.12), location: textStart),
                        .init(color: .black.opacity(0.46), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
            }
            colors.mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .black.opacity(alpha * 0.07), location: textStart * 0.20),
                .init(color: .black.opacity(alpha * 0.40), location: textStart * 0.50),
                .init(color: .black.opacity(alpha * 0.83), location: textStart * 0.80),
                .init(color: .black.opacity(opaque ? 1 : alpha), location: textStart),
                .init(color: .black.opacity(opaque ? 1 : alpha + 0.08), location: 1)
            ], startPoint: .top, endPoint: .bottom))
        }
        .padding(.top, top - fade)
        .allowsHitTesting(false)
    }
}

private struct SleeveRequest: Equatable, Sendable {
    let url: URL?
    let size: CGSize
    let text: CGRect
    let bandHeight: CGFloat
}

private extension ArtworkStore {
    // Sample the same decoded bitmap as the visible cover, once per layout.
    func sleeve(_ url: URL, request: SleeveRequest) async -> (image: UIImage, glass: CaptionGlass)? {
        guard let cover = await image(url, pixels: ArtworkSizing.homeCoverPixels), !Task.isCancelled else { return nil }
        guard let bitmap = cover.cgImage else { return (cover, .fallback) }
        let side = CaptionGlass.side
        let size = request.size
        let scale = max(size.width / CGFloat(bitmap.width), size.height / CGFloat(bitmap.height))
        let crop = CGRect(x: (CGFloat(bitmap.width) - size.width / scale) / 2,
                          y: (CGFloat(bitmap.height) - size.height / scale) / 2,
                          width: size.width / scale, height: size.height / scale)
        guard let visible = bitmap.cropping(to: crop.integral.intersection(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))) else {
            return (cover, .fallback)
        }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let ok = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let ctx = CGContext(data: bytes.baseAddress, width: side, height: side,
                                      bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(visible, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard ok else { return (cover, .fallback) }
        return (cover, CaptionGlass.sample(pixels, size: size, text: request.text, bandHeight: request.bandHeight))
    }
}
