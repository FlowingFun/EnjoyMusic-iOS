import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    #if targetEnvironment(macCatalyst)
    @Environment(\.openMacSearch) private var search
    #endif
    var home: HomeResponse? = nil
    private var page: HomeResponse? { home ?? account.homePage }
    var onOpenProfile: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var featuredID: FeaturedAlbum.ID?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            #if targetEnvironment(macCatalyst)
            let wide = true
            #else
            let wide = width > geo.size.height || width >= 700
            #endif
            let featuredWidth = wide ? width : max(1, width - 2 * EnjoyLayout.margin)
            let height = wide
                ? min(298, max(typeSize.isAccessibilitySize ? 218 : 156, geo.size.height * 0.48))
                : min(featuredWidth, max(246, geo.size.height * 0.69), 560)
            ZStack {
                EnjoyTabBackground()

                WaveRefreshScrollView(onRefresh: { await load() }) {
                    // Keep the four shelves and their horizontal positions mounted.
                    // Each shelf still creates only the cards near its viewport.
                    VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                        #if targetEnvironment(macCatalyst)
                        PageHeading(tab: .home)
                            .overlay(alignment: .trailing) {
                                HStack(spacing: 12) {
                                    if let albums = page?.featuredAlbums, albums.count >= desktopColumns(width: width, height: height) {
                                        desktopPaging(albums)
                                    }
                                    desktopSearchButton
                                }.padding(.trailing, EnjoyLayout.margin).padding(.top, 8)
                            }
                        #else
                        PageHeading(tab: .home, onOpenProfile: onOpenProfile)
                        #endif
                        if page == nil && errorMessage == nil {
                            #if targetEnvironment(macCatalyst)
                            let count = desktopColumns(width: width, height: height)
                            HStack(spacing: 20) {
                                ForEach(0..<count, id: \.self) { _ in
                                    Color.clear.aspectRatio(1, contentMode: .fit)
                                        .overlay { CoverPlaceholder() }
                                        .clipShape(RoundedRectangle(cornerRadius: 16))
                                }
                            }.padding(.horizontal, EnjoyLayout.margin).padding(.bottom, 54)
                            #else
                            if wide {
                                let side = LandscapeAlbumCard.width(in: width, height: height)
                                HStack(spacing: 12) {
                                    ForEach(0..<3, id: \.self) { index in
                                        CoverPlaceholder()
                                            .frame(width: side, height: height)
                                            .clipShape(RoundedRectangle(cornerRadius: 20))
                                            .scaleEffect(index == 1 ? 1 : 0.9)
                                    }
                                }
                                .frame(width: width, height: height)
                                .clipped()
                            } else {
                                CoverPlaceholder()
                                    .frame(width: featuredWidth, height: height)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .frame(maxWidth: .infinity)
                            }
                            #endif
                            LoadingRows().padding(.horizontal, EnjoyLayout.margin)
                        } else if let errorMessage, page == nil {
                            ContentUnavailableView {
                                Label("推荐加载失败", systemImage: "wifi.exclamationmark")
                            } description: {
                                Text(errorMessage)
                            } actions: {
                                RetryButton { Task { await load() } }
                            }
                            .padding(.top, 80)
                        } else if let home = page {
                            if !home.featuredAlbums.isEmpty {
                                featuredSection(home.featuredAlbums, width: featuredWidth, height: height, wide: wide)
                            }
                            let filters = account.discovery
                            let picks = home.tracks.filter { filters.allows($0) }
                            if !account.recent.isEmpty && !filters.hideRecent {
                                #if targetEnvironment(macCatalyst)
                                recentSection(side: desktopTile(width))
                                #else
                                let slots = typeSize.isAccessibilitySize ? max(2, Int(width / 158)) : max(3, Int(width / 120))
                                recentSection(side: ArtworkSizing.shelfSide(width: width, count: min(12, account.recent.count),
                                    margin: EnjoyLayout.margin, gap: 12, columns: slots))
                                #endif
                            }
                            if !home.tracks.isEmpty { recommendedTracksSection(picks, width: width) }
                            if !home.playlists.isEmpty && !filters.hideLists {
                                playlistsSection(home.playlists, width: width)
                            }
                        }
                    }
                    .playerClearance()
                }
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if page == nil {
                await load()
            }
        }
    }

    private func featuredSection(_ albums: [FeaturedAlbum], width: CGFloat, height: CGFloat, wide: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        return desktopSpotlight(albums, width: width, height: height)
        #else
        let gap: CGFloat = wide ? 10 : 12
        let cardWidth = wide ? LandscapeAlbumCard.width(in: width, height: height) : width
        let inset = (width - cardWidth) / 2
        let size = CGSize(width: cardWidth, height: height)
        let current = albums.first(where: { $0.id == featuredID })?.id ?? albums.first?.id
        return ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: gap) {
                ForEach(albums) { album in
                    let focused = !wide || album.id == current
                    Button {
                        if focused { open(album) } else { focus(album) }
                    } label: {
                        if wide {
                            GeometryReader { proxy in
                                let center = proxy.frame(in: .named("home-sleeves")).midX
                                let distance = (center - width / 2) / (cardWidth + gap)
                                LandscapeAlbumCard(album: album, size: size, phase: max(-1, min(1, distance)))
                            }
                            .frame(width: cardWidth, height: height)
                        } else {
                            FeaturedSleeve(album: album, size: size,
                                           index: albums.firstIndex(where: { $0.id == album.id }) ?? 0, count: albums.count)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                    }
                    .buttonStyle(HeroPress(radius: wide ? 20 : 22))
                    .accessibilityLabel([album.name, album.artist].filter { !$0.isEmpty }.joined(separator: "，"))
                    .accessibilityHint(focused ? "打开专辑" : "移到中间")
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
            // Keep the first and last stops centered. The two side previews
            // are outside the scroll targets, with no duplicate album IDs.
            .overlay(alignment: .leading) {
                if wide, albums.count > 1, let last = albums.last {
                    edgePreview(last, size: size, direction: -1, gap: gap)
                }
            }
            .overlay(alignment: .trailing) {
                if wide, albums.count > 1, let first = albums.first {
                    edgePreview(first, size: size, direction: 1, gap: gap)
                }
            }
        }
        .safeAreaPadding(.horizontal, inset)
        .frame(width: width, height: height)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollPosition(id: $featuredID, anchor: .center)
        .coordinateSpace(name: "home-sleeves")
        .background {
            if !wide {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(EnjoyTheme.cardSurface(for: colorScheme))
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.32 : 0.13), radius: 11, y: 5)
            }
        }
        .frame(maxWidth: .infinity)
        #endif
    }

    private func focus(_ album: FeaturedAlbum) {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.32)) { featuredID = album.id }
    }

    private func edgePreview(_ album: FeaturedAlbum, size: CGSize, direction: CGFloat, gap: CGFloat) -> some View {
        Button { featuredID = album.id } label: {
            LandscapeAlbumCard(album: album, size: size, phase: direction)
        }
        .buttonStyle(HeroPress(radius: 20))
        .offset(x: direction * (size.width + gap))
        .accessibilityHidden(true)
    }

    private struct HeroPress: ButtonStyle {
        let radius: CGFloat
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.white.opacity(configuration.isPressed ? 0.09 : 0)).allowsHitTesting(false)
            }
        }
    }

    private func open(_ album: FeaturedAlbum) {
        onOpenCollection(.album(source: album.source, id: album.id, title: album.name, cover: album.coverUrl))
    }

    private func recentSection(side: CGFloat) -> some View {
        let recent = account.recent
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                ShelfHeading(title: "最近播放")
                Spacer()
                if recent.count > 3 {
                    NavigationLink {
                        TrackCollectionListView(title: "最近播放", tracks: recent, showDuration: false,
                                                onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                    } label: { SeeAllLabel() }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                }
            }.padding(.horizontal, EnjoyLayout.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<min(12, recent.count), id: \.self) { index in
                        let track = recent[index]
                        Button { player.play(tracks: recent, startIndex: index, openPlayer: true) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                CoverImage(url: track.thumbnailCoverURL, album: track.artworkAlbum, cornerRadius: 14, side: side,
                                           requestPixels: ArtworkSizing.recentPixels).padding(.bottom, 4)
                                #if targetEnvironment(macCatalyst)
                                Text(track.title).font(.system(size: 15, weight: .medium)).lineLimit(1)
                                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                #else
                                CoverCaption(title: track.title, credit: track.artist, artistSlotEnabled: true,
                                             titleColor: track.matches(player.currentTrack) ? account.accentPreset.color(for: colorScheme) : nil)
                                #endif
                            }
                            .frame(width: side, alignment: .leading)
                        }
                        .buttonStyle(EnjoyPressStyle())
                        .artistOverlay(track, color: EnjoyTheme.secondaryInk(colorScheme),
                                       lines: typeSize.isAccessibilitySize ? 2 : 1, open: onOpenCollection)
                    }
                }
                #if !targetEnvironment(macCatalyst)
                .scrollTargetLayout()
                #endif
            }
            #if targetEnvironment(macCatalyst)
            .padding(.horizontal, EnjoyLayout.margin)
            #else
            .contentMargins(.horizontal, EnjoyLayout.margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            #endif
        }
    }

    @ViewBuilder private var recommendationActions: some View {
        @Bindable var store = account
        Button("今日私人精选") { player.startMix("daily") }
        Button("私人漫游") { player.startMix("radio") }
        Button("熟悉歌手的非热门作品") { player.startMix("hidden") }
        Divider()
        Toggle("隐藏现场版", isOn: $store.discovery.excludeLive)
        Toggle("隐藏最近播放", isOn: $store.discovery.hideRecent)
        Toggle("隐藏推荐歌单", isOn: $store.discovery.hideLists)
        Button("恢复所有推荐") { account.discovery = DiscoveryFilters() }
    }

    private func recommendedTracksSection(_ tracks: [Track], width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                #if targetEnvironment(macCatalyst)
                ShelfHeading(title: "为你推荐")
                Menu { recommendationActions } label: {
                    Image(systemName: "slider.horizontal.3").enjoyButtonTarget()
                }.accessibilityLabel("推荐偏好")
                #else
                ShelfHeading(title: "为你推荐")
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    .contentShape(Rectangle())
                    .contextMenu { recommendationActions }
                    .accessibilityHint("长按调整推荐偏好")
                #endif
                Spacer()
                if tracks.isEmpty {
                    Button { account.discovery = DiscoveryFilters() } label: {
                        ShelfActionLabel(title: "恢复所有推荐")
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                } else {
                    Button {
                        player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                    } label: {
                        #if targetEnvironment(macCatalyst)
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
                        #else
                        ShelfActionLabel(title: "播放全部")
                        #endif
                    }
                    #if targetEnvironment(macCatalyst)
                    .buttonStyle(EnjoyPressStyle(hasGlass: true))
                    #else
                    .buttonStyle(EnjoyPressStyle(compact: true))
                    .accessibilityLabel("播放全部推荐歌曲")
                    #endif
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)

            if !tracks.isEmpty {
                #if targetEnvironment(macCatalyst)
                TrackPages(tracks: tracks, width: width, recommendation: true,
                           onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                #else
                RecommendationShelf(count: tracks.count, firstID: tracks.first?.id, width: width,
                                    rows: width >= 700 && !typeSize.isAccessibilitySize ? 1 : 2) { index, side in
                    SongSleeve(track: tracks[index], width: side, viewport: width, play: {
                        player.play(tracks: tracks, startIndex: index, openPlayer: true)
                    }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                }
                #endif
            }
        }
    }

    private func playlistsSection(_ playlists: [PlaylistSummary], width: CGFloat) -> some View {
        #if targetEnvironment(macCatalyst)
        let side: CGFloat = 158
        #endif
        return VStack(alignment: .leading, spacing: 12) {
            ShelfHeading(title: "推荐歌单").padding(.horizontal, EnjoyLayout.margin)
            #if targetEnvironment(macCatalyst)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name, cover: item.coverUrl))
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 20, side: side)
                                CoverCaption(title: item.name, lines: 2, reserveLines: true)
                            }
                            .frame(width: side, alignment: .leading)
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
            #else
            RecommendationShelf(count: playlists.count, firstID: playlists.first?.id, width: width, rows: 2) { index, side in
                PlaylistSleeveStack(item: playlists[index], width: side, viewport: width, open: onOpenCollection)
                    .id(playlists[index])
            }
            #endif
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
            else { account.showToast("推荐刷新失败，请稍后重试") }
        }
    }
}

#if !targetEnvironment(macCatalyst)
private struct PlaylistSleeveStack: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = false
    @State private var images: [UIImage] = []
    let item: PlaylistSummary
    let width: CGFloat
    let viewport: CGFloat
    let open: (CollectionRoute) -> Void

    private var route: CollectionRoute {
        .playlist(source: item.source, id: item.id, title: item.name, cover: item.coverUrl)
    }

    var body: some View {
        Button { open(route) } label: {
            VStack(alignment: .leading, spacing: 8) {
                artwork.accessibilityHidden(true)
                CoverCaption(title: item.name, lines: 2)
                    .visualEffect { content, proxy in
                        let x = proxy.frame(in: .scrollView(axis: .horizontal)).midX
                        return content.opacity(Double(min(1, max(0, (viewport - x) / 24))))
                    }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityLabel(item.name)
        .accessibilityHint("打开歌单")
        .onGeometryChange(for: Bool.self) { proxy in
            let tile = proxy.frame(in: .local)
            for axis in [Axis.vertical, .horizontal] {
                if let bounds = proxy.bounds(of: .scrollView(axis: axis)),
                   !bounds.intersects(tile) { return false }
            }
            return true
        } action: { visible = $0 }
        .task(id: visible) {
            guard visible else { return }
            // Let a fast swipe pass without starting catalog requests.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let page = try? await CatalogCache.shared.page(for: route)
            if let page {
                await display(page.tracks)
            } else if !Task.isCancelled, images.isEmpty, let saved = await CatalogCache.shared.snapshot(for: route) {
                await display(saved.tracks)
            }
        }
    }

    private var artwork: some View {
        let side = width * 0.78
        let radius = side * 0.085
        return ZStack(alignment: .leading) {
            // Keep the front sleeve aligned with the single covers above.
            // The two rear edges step down in height without cropping the lead artwork.
            if images.count >= 3 {
                sleeve(images[2], side: side * 0.8)
                    .offset(x: width - side * 0.8)
            }
            if images.count >= 2 {
                sleeve(images[1], side: side * 0.9)
                    .offset(x: width * (images.count == 2 ? 0.96 : 0.89) - side * 0.9)
            }
            if let front = images.first {
                sleeve(front, side: side)
            } else {
                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: radius, side: side,
                           requestPixels: ArtworkSizing.recentPixels)
                    .shadow(color: .black.opacity(0.15), radius: 3, x: 1, y: 2)
            }
        }
        .frame(width: width, height: side, alignment: .leading)
    }

    private func sleeve(_ image: UIImage, side: CGFloat) -> some View {
        Image(uiImage: image).resizable().scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.085, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: side * 0.085, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.18), radius: 3, x: 1, y: 2)
    }

    private func display(_ tracks: [Track]) async {
        var seen = Set<URL>()
        var photos: [UIImage] = []
        for track in tracks {
            guard !Task.isCancelled else { return }
            guard let url = track.thumbnailCoverURL, seen.insert(url).inserted else { continue }
            let pixels = photos.isEmpty ? ArtworkSizing.recentPixels : ArtworkSizing.tilePixels
            if let image = await ArtworkStore.shared.image(url, album: track.artworkAlbum, pixels: pixels) { photos.append(image) }
            if photos.count == 3 || seen.count == 5 { break }
        }
        guard !Task.isCancelled, !photos.isEmpty else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { images = photos }
    }
}

private struct RecommendationShelf<Tile: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var position: Int? = 0
    let count: Int
    let firstID: String?
    let width: CGFloat
    let rows: Int
    @ViewBuilder let tile: (Int, CGFloat) -> Tile

    var body: some View {
        let grid = ArtworkSizing.RecommendationGrid(width: width, count: count,
                                                   margin: EnjoyLayout.margin, largeType: typeSize.isAccessibilitySize, rows: rows)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: grid.pageGap) {
                ForEach(0..<grid.pages, id: \.self) { page in
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(0..<(grid.capacity / grid.columns), id: \.self) { row in
                            let indices = grid.indices(page: page, row: row)
                            if !indices.isEmpty {
                                HStack(alignment: .top, spacing: grid.gap) {
                                    ForEach(indices, id: \.self) { index in
                                        tile(index, grid.itemWidth)
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: CGFloat(grid.columns) * (grid.itemWidth + grid.gap) - grid.gap, alignment: .leading)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("第 \(page + 1) 组，共 \(grid.pages) 组")
                    .id(page)
                }
            }
            .scrollTargetLayout()
        }
        .safeAreaPadding(.leading, EnjoyLayout.margin)
        .safeAreaPadding(.trailing, grid.trailing)
        .scrollPosition(id: $position, anchor: .leading)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollDisabled(grid.pages <= 1)
        .onChange(of: firstID) { position = 0 }
        .onChange(of: grid.pages) {
            if (position ?? 0) >= grid.pages { position = max(0, grid.pages - 1) }
        }
    }
}

private struct SongSleeve: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    let track: Track
    let width: CGFloat
    let viewport: CGFloat
    let play: () -> Void
    let onAddToPlaylist: (Track) -> Void
    let onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let current = track.matches(player.currentTrack)
        let layout = large ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        Button(action: play) {
            layout {
                artwork(width: large ? min(100, width * 0.3) : width, current: current)
                CoverCaption(title: track.title, credit: track.artist, artistSlotEnabled: true,
                             titleColor: current ? account.accentPreset.color(for: scheme) : nil)
                    .padding(.trailing, EnjoyLayout.buttonSide - 8)
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    // The preview at the edge shows only artwork, never half a title.
                    .visualEffect { content, proxy in
                        let x = proxy.frame(in: .scrollView(axis: .horizontal)).midX
                        return content.opacity(Double(min(1, max(0, (viewport - x) / 24))))
                    }
            }
            .frame(width: width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityLabel(track.title + "，" + track.artist)
        .accessibilityHint("播放歌曲")
        .artistOverlay(track, color: EnjoyTheme.secondaryInk(scheme), lines: large ? 2 : 1, viewport: viewport, open: onOpenCollection)
        .overlay(alignment: large ? .trailing : .bottomTrailing) {
            TrackOptionsButton(track: track, color: EnjoyTheme.secondaryInk(scheme), recommendation: true,
                               onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                .offset(x: 8)
        }
    }

    private func artwork(width: CGFloat, current: Bool) -> some View {
        let side = width * 0.82
        return ZStack(alignment: .leading) {
            VinylDisc(lifted: scheme == .dark)
                .frame(width: side * 0.94, height: side * 0.94)
                .offset(x: width - side * 0.94)
                .accessibilityHidden(true)
            CoverImage(url: track.thumbnailCoverURL, album: track.artworkAlbum, cornerRadius: side * 0.085, side: side)
                .shadow(color: .black.opacity(0.13), radius: 3, x: 1, y: 2)
                .overlay(alignment: .bottomLeading) {
                    if current && (player.isPlaying || player.isLoading) {
                        AudioWaveView(color: .white, height: 12)
                            .frame(width: 28, height: 28)
                            .background(.black.opacity(0.58), in: Circle())
                            .padding(7)
                            .accessibilityHidden(true)
                    }
                }
        }
        .frame(width: width, alignment: .leading)
    }
}
#endif

private struct LandscapeAlbumCard: View {
    static func width(in viewport: CGFloat, height: CGFloat) -> CGFloat {
        max(1, min(viewport * 0.46, height * 2.12))
    }

    let album: FeaturedAlbum
    let size: CGSize
    let phase: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var artwork: (url: URL, image: UIImage)?

    var body: some View {
        let url = URL(string: album.coverUrl)
        let loaded = artwork?.url == url ? artwork?.image : nil
        let image = loaded ?? url.flatMap { ArtworkStore.shared.cachedImage($0) }
        let distance = abs(phase)
        let side = min(size.height * 0.78, size.width * 0.4)
        let inset = min(20, size.width * 0.04)
        let reveal = min(side * 0.4, max(16, size.width - side - 3 * inset - 106))
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        HStack(spacing: inset + reveal) {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    CoverPlaceholder()
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.08, style: .continuous))
            .shadow(color: .black.opacity(0.14), radius: 6, y: 3)
            .background {
                if let image {
                    VinylDisc()
                        .frame(width: side * 0.94, height: side * 0.94)
                        .overlay {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: side * 0.39, height: side * 0.39)
                                .clipShape(Circle())
                        }
                        .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
                        .offset(x: side * 0.03 + reveal * (1 - distance))
                        .opacity(max(0, 1 - Double(distance) * 2.4))
                        .allowsHitTesting(false)
                }
            }
            .scaleEffect(1 - distance * 0.14)
            .offset(x: max(0, -phase) * (size.width - 2 * inset - side),
                    y: distance * max(0, 58 - (size.height - side * 0.8) / 2))
            .zIndex(1)

            VStack(alignment: .leading, spacing: 0) {
                Text(album.name)
                    .font(size.width < 330 ? .headline : .title3.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if !album.artist.isEmpty {
                    Text(album.artist)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                        .lineLimit(1)
                        .padding(.top, 5)
                }
            }
            .opacity(max(0, 1 - Double(distance) * 2.4))
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, inset)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(EnjoyTheme.ink(scheme))
        .background { PosterBackground(cover: image) }
        .clipShape(shape)
        .contentShape(shape)
        .scaleEffect(reduceMotion ? 1 : 1 - distance * 0.10)
        .rotation3DEffect(.degrees(reduceMotion ? 0 : -13 * Double(phase)),
                          axis: (x: 0, y: 1, z: 0), perspective: 0.38)
        .opacity(1 - Double(distance) * 0.12)
        .task(id: url) {
            guard let url, let bitmap = await ArtworkStore.shared.image(url, pixels: ArtworkSizing.homeCoverPixels),
                  !Task.isCancelled else { return }
            artwork = (url, bitmap)
        }
    }
}

private struct FeaturedSleeve: View {
    let album: FeaturedAlbum
    let size: CGSize
    let index: Int
    let count: Int

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var textSize = CGSize.zero
    @State private var artwork: (url: URL, image: UIImage, glass: CaptionGlass)?

    private var bottom: CGFloat { size.height < 300 ? 10 : 17 }
    private var top: CGFloat { size.height < 300 ? 9 : 14 }

    var body: some View {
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
                    if count > 1 && !typeSize.isAccessibilitySize { pager.padding(.leading, 12) }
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

    private var pager: some View {
        let start = min(max(0, index - 3), max(0, count - 7))
        return HStack(spacing: 5) {
            ForEach(start..<min(start + 7, count), id: \.self) { i in
                Capsule().fill(.white.opacity(i == index ? 1 : 0.52))
                    .frame(width: i == index ? 14 : 5, height: 5)
            }
        }
        .padding(.bottom, 7)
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

#if targetEnvironment(macCatalyst)
private extension HomeView {
    func desktopTile(_ width: CGFloat) -> CGFloat {
        let usable = max(1, width - 2 * EnjoyLayout.margin)
        let count = max(2, floor((usable + 12) / 166))
        return (usable + 12) / count - 12
    }

    var desktopSearchButton: some View {
        Button(action: search) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                Text("搜索歌曲、歌手或专辑")
                Spacer()
                Text("⌘ F")
            }.font(.system(size: 13)).foregroundStyle(.secondary)
                .padding(.horizontal, 14).frame(width: 234, height: 34)
                .background(.primary.opacity(0.045), in: Capsule())
        }
        .buttonStyle(DesktopPress(radius: 17))
    }

    func desktopPaging(_ albums: [FeaturedAlbum]) -> some View {
        let index = albums.firstIndex(where: { $0.id == featuredID }) ?? 0
        return HStack(spacing: 6) {
            ForEach([-1, 1], id: \.self) { step in
                Button { focus(albums[(index + step + albums.count) % albums.count]) } label: {
                    Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                        .font(.system(size: 12, weight: .semibold)).mediaDisc(30)
                }
                .buttonStyle(DesktopPress(radius: 15))
                .help(step < 0 ? "上一张专辑" : "下一张专辑")
                .accessibilityLabel(step < 0 ? "上一张专辑" : "下一张专辑")
            }
        }
    }

    // Keep a square sleeve, including the artist's original cover typography.
    // Short windows fit another column instead of cropping off the top and bottom.
    func desktopColumns(width: CGFloat, height: CGFloat) -> Int {
        let usable = max(0, width - 2 * EnjoyLayout.margin)
        let target: CGFloat = height < 270 ? 225 : 310
        return max(2, Int(((usable + 20) / (target + 20)).rounded()))
    }

    @ViewBuilder func desktopSpotlight(_ albums: [FeaturedAlbum], width: CGFloat, height: CGFloat) -> some View {
        let columns = desktopColumns(width: width, height: height)
        let visible = min(columns - 1, albums.count)
        let index = albums.firstIndex(where: { $0.id == featuredID }) ?? 0
        let mix = Array((page?.tracks ?? []).prefix(12).compactMap(\.thumbnailCoverURL).prefix(4))
        if visible > 0 {
            HStack(alignment: .top, spacing: 20) {
                ForEach(0..<visible, id: \.self) { offset in
                    let album = albums[(index + offset) % albums.count]
                    Button { open(album) } label: {
                        VStack(alignment: .leading, spacing: 11) {
                            CoverImage(url: URL(string: album.coverUrl), cornerRadius: 16,
                                       requestPixels: ArtworkSizing.posterPixels)
                            desktopCaption(album.name, detail: album.artist)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(DesktopPress(radius: 16))
                    .help(album.name + " · " + album.artist)
                    .accessibilityHint("打开专辑")
                }
                Button { player.startMix("radio") } label: {
                    VStack(alignment: .leading, spacing: 11) {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if mix.count == 4 {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible())], spacing: 0) {
                                        ForEach(mix.indices, id: \.self) { i in
                                            CoverImage(url: mix[i], cornerRadius: 0)
                                        }
                                    }
                                } else {
                                    CoverImage(url: mix.first ?? URL(string: albums[index].coverUrl), cornerRadius: 0)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                Image(systemName: "play.fill").font(.system(size: 22))
                                    .foregroundStyle(EnjoyTheme.ink(colorScheme)).mediaDisc(54)
                            }
                        desktopCaption("私人漫游", detail: "从喜欢的歌出发")
                    }.contentShape(Rectangle())
                }
                .buttonStyle(DesktopPress(radius: 16))
                .accessibilityLabel("播放私人漫游")
            }
            .padding(.horizontal, EnjoyLayout.margin)
        }
    }

    private func desktopCaption(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 18, weight: .semibold)).lineLimit(1)
            Text(detail).font(.system(size: 14)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
