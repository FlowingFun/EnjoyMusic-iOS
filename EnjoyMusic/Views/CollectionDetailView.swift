import SwiftUI
import UIKit

// Carry the loaded snapshot, but never hash hundreds of songs on navigation.
struct ArtistListRoute: Hashable {
    enum Mode: Hashable { case allSongs, allAlbums }
    let artist: CollectionRoute
    let mode: Mode
    let page: CatalogPage

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.artist == rhs.artist && lhs.mode == rhs.mode
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(artist)
        hasher.combine(mode)
    }
}

struct CollectionDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let route: CollectionRoute
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    var list: ArtistListRoute? = nil

    struct OwnedPlaylist {
        let playlist: UserPlaylist
        let rename: () -> Void
        let delete: () -> Void
    }
    var owned: OwnedPlaylist? = nil

    @State private var remotePage: CatalogPage?
    private var page: CatalogPage? {
        if let list { return list.page }
        guard let playlist = owned?.playlist else { return remotePage }
        return CatalogPage(
            source: route.source, id: playlist.id, name: playlist.name,
            coverUrl: playlist.coverSong?.resolvedCoverURL?.absoluteString, bannerUrl: nil,
            releaseDate: nil, description: nil, artists: nil, tracks: playlist.tracks,
            hotTrackIds: nil, albums: nil, albumsFailed: nil, trackCount: playlist.tracks.count,
            coverStyle: nil, portraitReviewed: nil
        )
    }

    @State private var decodedHeroImage: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showDescription = false
    @State private var showManagement = false
    @State private var chooseArtwork = false
    @State private var pendingManagement: (() -> Void)?
    @State private var showsNavigationTitle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isImmersive: Bool {
        route.kind != "chart" && colorScheme == .dark
    }

    private var usesArtworkHeader: Bool {
        route.kind == "artist" || route.kind == "album" || route.kind == "playlist"
    }

    private var isAvatarOnlyArtist: Bool {
        route.kind == "artist" && (page?.bannerUrl ?? "").isEmpty && (page?.portraitReviewed == true)
    }

    private var heroImageURL: URL? {
        if route.kind == "artist" {
            if let banner = page?.bannerUrl, !banner.isEmpty { return URL(string: banner) }
            if isAvatarOnlyArtist { return nil }
        }
        if let raw = page?.coverUrl, !raw.isEmpty, let url = URL(string: raw) { return url }
        return route.initialCover ?? (route.kind == "playlist" ? page?.tracks.first?.resolvedCoverURL : nil)
    }

    private var avatarFallbackURL: URL? {
        page?.coverUrl.flatMap(URL.init)
    }

    @State private var hotArtistTracks: [Track] = []
    @State private var albumDuration: Int64 = 0
    @Environment(\.dynamicTypeSize) private var typeSize

    private func rankedTracks(_ page: CatalogPage) -> [Track] {
        if let hotIds = page.hotTrackIds, !hotIds.isEmpty {
            let byId = Dictionary(page.tracks.map { ($0.trackId, $0) }, uniquingKeysWith: { first, _ in first })
            let hot = hotIds.compactMap { byId[$0] }
            if !hot.isEmpty { return Array(hot.prefix(30)) }
        }
        return Array(page.tracks.prefix(30))
    }

    private var hasHotRanking: Bool {
        !(page?.hotTrackIds ?? []).isEmpty
    }

    private var primaryPlayTracks: [Track] {
        guard let page else { return [] }
        if route.kind == "artist" {
            return hotArtistTracks.isEmpty ? page.tracks : hotArtistTracks
        }
        return page.tracks
    }

    private var isSaved: Bool {
        account.isCollectionSaved(kind: route.kind, source: route.source, id: route.id)
    }

    private var displayTitle: String {
        let title = page?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? route.initialTitle : title
    }

    var body: some View {
        Group {
            if let list {
                artistList(list.mode, page: list.page)
            } else {
                detail
            }
        }
        #if !targetEnvironment(macCatalyst)
        .environment(\.displayedCollection, route)
        #endif
        .task(id: heroImageURL) {
            guard usesArtworkHeader, let url = heroImageURL else {
                decodedHeroImage = nil
                return
            }
            let preview = ArtworkStore.shared.cachedImage(url)
            guard !Task.isCancelled else { return }
            decodedHeroImage = preview
            let image = await ArtworkStore.shared.image(url)
            if !Task.isCancelled, let image { decodedHeroImage = image }
        }
    }

    private var detail: some View {
        GeometryReader { proxy in
            let fullWidth = max(proxy.size.width, 320)
            let safeTop = proxy.safeAreaInsets.top
            #if targetEnvironment(macCatalyst)
            let posterHeight = min(fullWidth * 0.32, 250) + max(64, safeTop) + 24
            #else
            let portrait = route.kind == "artist"
            let posterHeight = portrait ? min(fullWidth * 0.91, 430) : max(64, safeTop) + 10 + sleeveSide(fullWidth)
            #endif
            let titleOffset: CGFloat = usesArtworkHeader ? max(120, posterHeight - safeTop + 18) : 176

            ZStack(alignment: .top) {
                pageBackdrop
                    .ignoresSafeArea()

                WaveRefreshScrollView(enabled: !usesArtworkHeader, onRefresh: { await load(force: true) }) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Top scroll tracker
                        Color.clear
                            .frame(height: 0)
                            // Only crossing the threshold should invalidate page content.
                            .onGeometryChange(for: Bool.self) { geometry in
                                -geometry.frame(in: .named("collectionScroll")).minY > titleOffset
                            } action: { visible in
                                showsNavigationTitle = visible
                            }

                        if isLoading && page == nil {
                            loadingState(fullWidth: fullWidth, safeTop: safeTop, posterHeight: posterHeight)
                        } else if let errorMessage, page == nil {
                            errorState(message: errorMessage, fullWidth: fullWidth, safeTop: safeTop)
                        } else if let page {
                            loadedContent(
                                page: page,
                                fullWidth: fullWidth,
                                safeTop: safeTop,
                                posterHeight: posterHeight
                            )
                        }
                    }
                    .frame(width: fullWidth, alignment: .leading)
                    .playerClearance()
                }
                .clearPosterEdge(usesArtworkHeader && !showsNavigationTitle)
                .coordinateSpace(name: "collectionScroll")
            }
            .ignoresSafeArea(.container, edges: .top)
            // Keep UIKit's navigation controller in charge of the back button,
            // interactive pop and cancellation, even when the poster is full bleed.
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(showsNavigationTitle ? Visibility.visible : .hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(displayTitle)
                        .font(EnjoyType.section)
                        .lineLimit(1)
                        .opacity(showsNavigationTitle ? 1 : 0)
                        .accessibilityHidden(!showsNavigationTitle)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: showsNavigationTitle)
                }
            }
        }
        .sheet(isPresented: $showManagement, onDismiss: {
            let action = pendingManagement
            pendingManagement = nil
            action?()
        }) {
            if let owned {
                FrostedPanel(title: "管理歌单", cover: decodedHeroImage, coverURL: heroImageURL) {
                    if owned.playlist.coverSong != nil {
                        PanelChoice(title: "选择封面", icon: "photo", selected: false) {
                            pendingManagement = { chooseArtwork = true }
                            showManagement = false
                        }
                    }
                    PanelChoice(title: "重命名歌单", icon: "pencil", selected: false) {
                        pendingManagement = owned.rename
                        showManagement = false
                    }
                    PanelChoice(title: "删除歌单", icon: "trash", selected: false) {
                        pendingManagement = owned.delete
                        showManagement = false
                    }
                }
            }
        }
        .sheet(isPresented: $chooseArtwork) {
            if let list = owned?.playlist {
                FrostedPanel(title: "选择歌单封面", cover: decodedHeroImage, coverURL: heroImageURL) {
                    PlaylistArtPicker(list: list) { id in
                        chooseArtwork = false
                        Task { await account.chooseCover(id, playlist: list.id) }
                    }
                }
            }
        }
        .sheet(isPresented: $showDescription) {
            FrostedPanel(title: displayTitle.isEmpty ? "简介" : displayTitle,
                         cover: decodedHeroImage, coverURL: heroImageURL ?? avatarFallbackURL) {
                Text(page?.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                    .font(EnjoyType.row)
                    .lineSpacing(6)
                    .padding(.horizontal, 4)
                    .textSelection(.enabled)
            }
        }
        .task {
            if page == nil { await load() } else { isLoading = false }
        }
    }

    // MARK: - Backdrop

    @ViewBuilder
    private var pageBackdrop: some View {
        if usesArtworkHeader {
            // Reuse the visible poster, including its cached preview during loading.
            // A reviewed portrait may be the only artwork available for an artist.
            #if targetEnvironment(macCatalyst)
            let placement = PosterBackground.Placement.classic
            #else
            let placement = PosterBackground.Placement.collection
            #endif
            PosterBackground(cover: decodedHeroImage,
                             url: isAvatarOnlyArtist ? avatarFallbackURL : nil,
                             placement: placement)
                .overlay {
                    let paper = EnjoyTheme.pageBase(for: colorScheme)
                    #if targetEnvironment(macCatalyst)
                    LinearGradient(colors: [paper.opacity(0.68), paper, paper], startPoint: .top, endPoint: .bottom)
                    #else
                    let portrait = route.kind == "artist"
                    if route.kind == "album" {
                        LinearGradient(stops: [
                            .init(color: paper.opacity(0.70), location: 0),
                            .init(color: paper, location: 0.46)
                        ], startPoint: .top, endPoint: .bottom)
                    } else {
                        LinearGradient(stops: [
                            .init(color: paper.opacity(0.06), location: 0.18),
                            .init(color: paper.opacity(portrait ? 0.76 : 0.35), location: 0.43),
                            .init(color: paper.opacity(portrait ? 1 : 0.93), location: 0.69)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                    #endif
                }
        } else {
            EnjoyPageBackground()
        }
    }

    // MARK: - Loading & Error States

    private func loadingState(fullWidth: CGFloat, safeTop: CGFloat, posterHeight: CGFloat) -> some View {
        VStack(spacing: 16) {
            if usesArtworkHeader {
                collectionArtwork(fullWidth: fullWidth, height: posterHeight)
                if route.kind == "album" {
                    albumDetails(nil)
                } else {
                    collectionHeading(nil)
                        .padding(.top, route.kind == "artist" ? 0 : 4)
                    HStack(spacing: 20) {
                        Circle().frame(width: 48, height: 48)
                        Circle().frame(width: 68, height: 68)
                        Circle().frame(width: 48, height: 48)
                    }
                    .foregroundStyle(Color.primary.opacity(0.075))
                }
            } else {
                CoverPlaceholder().frame(width: fullWidth, height: safeTop + 130)
            }
            LoadingRows(covers: route.kind != "album").padding(.horizontal, EnjoyLayout.margin)
        }
        .allowsHitTesting(false)
    }

    private func errorState(message: String, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .enjoyIcon(.placeholder)
                .foregroundStyle(isImmersive ? Color.white.opacity(0.75) : Color.secondary)
            Text("详情加载失败")
                .font(EnjoyType.section)
                .foregroundStyle(isImmersive ? .white : .primary)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(isImmersive ? Color.white.opacity(0.72) : Color.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("重试") { Task { await load() } }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 20)
                .frame(height: 40)
                .background(isImmersive ? Color.white.opacity(0.18) : account.accentPreset.color(for: colorScheme).opacity(0.16), in: Capsule())
                .foregroundStyle(isImmersive ? .white : account.accentPreset.color(for: colorScheme))
                .buttonStyle(EnjoyPressStyle())
        }
        .frame(width: fullWidth)
        .padding(.top, safeTop + 140)
    }

    // MARK: - Loaded Content Router

    @ViewBuilder
    private func loadedContent(
        page: CatalogPage,
        fullWidth: CGFloat,
        safeTop: CGFloat,
        posterHeight: CGFloat
    ) -> some View {
        switch route.kind {
        case "artist":
            artistContent(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight
            )
        case "album", "playlist":
            recordContent(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight
            )
        default:
            chartContent(page: page, fullWidth: fullWidth, safeTop: safeTop)
        }
    }

    // MARK: - 1. Artist Page (`DESIGN.md` line 96 & `mobile.css` lines 415-428, 966-989)

    @ViewBuilder
    private func artistContent(
        page: CatalogPage,
        fullWidth: CGFloat,
        posterHeight: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            collectionHeader(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight
            )

            // Horizontal 4-row multi-column hot tracks (`mobile.css` lines 416-427)
            if !hotArtistTracks.isEmpty {
                artistHotTracksSection(page: page, width: fullWidth)
            }

            // Horizontal single-row releases rail ("发行作品")
            if let albums = page.albums, !albums.isEmpty {
                artistReleasesRail(page: page, albums: albums, fullWidth: fullWidth)
            }
            ArtistConnections(page: page, open: onOpenCollection)
                .padding(.horizontal, EnjoyLayout.margin)
        }
    }

    private func artistList(_ mode: ArtistListRoute.Mode, page: CatalogPage) -> some View {
        ScrollView {
            artistListContent(mode, page: page)
                .padding(.vertical, 16)
                .playerClearance()
        }
        .background { pageBackdrop.ignoresSafeArea() }
        .navigationTitle(mode == .allSongs ? "全部歌曲" : "全部专辑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    @ViewBuilder
    private func artistListContent(_ mode: ArtistListRoute.Mode, page: CatalogPage) -> some View {
        switch mode {
        case .allSongs:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(page.name)的歌曲")
                        .font(EnjoyType.section)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("共 \(page.tracks.count) 首")
                        .font(EnjoyType.metadata)
                        .foregroundStyle(Color.secondary)
                }
                .padding(.horizontal, EnjoyLayout.margin)

                verticalTrackList(tracks: page.tracks, numbered: false, showCover: true, onDark: isImmersive)
            }

        case .allAlbums:
            let albums = page.albums ?? []
            #if targetEnvironment(macCatalyst)
            let cols = [GridItem(.adaptive(minimum: 154), spacing: 18)]
            #else
            let cols = [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12),
            ]
            #endif
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(page.name)的专辑")
                        .font(EnjoyType.section)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    Spacer()
                    Text("共 \(albums.count) 张")
                        .font(EnjoyType.metadata)
                        .foregroundStyle(Color.secondary)
                }
                .padding(.horizontal, EnjoyLayout.margin)

                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(albums) { album in
                        releaseCard(album: album, cardWidth: nil)
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    private func artistHotTracksSection(page: CatalogPage, width: CGFloat) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(hasHotRanking ? "热门歌曲" : "曲库歌曲")
                    .font(EnjoyType.section)
                    .foregroundStyle(Color.primary)
                Spacer()
                if page.tracks.count > 4 || page.tracks.count > hotArtistTracks.count {
                    NavigationLink(value: ArtistListRoute(artist: route, mode: .allSongs, page: page)) {
                        SeeAllLabel()
                    }
                    .buttonStyle(EnjoyPressStyle())
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)

            TrackPages(tracks: hotArtistTracks, width: width, recommendation: false, onDarkSurface: isImmersive,
                       onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
        }
    }

    private func artistReleasesRail(page: CatalogPage, albums: [AlbumRef], fullWidth: CGFloat) -> some View {
        let tileWidth = max(128, min(fullWidth * 0.38, 178))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("发行作品")
                    .font(EnjoyType.section)
                    .foregroundStyle(Color.primary)
                Spacer()
                if albums.count > 4 {
                    NavigationLink(value: ArtistListRoute(artist: route, mode: .allAlbums, page: page)) {
                        SeeAllLabel()
                    }
                    .buttonStyle(EnjoyPressStyle())
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(albums.prefix(20)) { album in
                        releaseCard(album: album, cardWidth: tileWidth)
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    // MARK: - Albums and playlists

    private func recordContent(
        page: CatalogPage,
        fullWidth: CGFloat,
        posterHeight: CGFloat
    ) -> some View {
        let album = route.kind == "album"
        #if targetEnvironment(macCatalyst)
        let split = fullWidth >= 820
        let layout = split ? AnyLayout(HStackLayout(alignment: .top, spacing: 0))
                           : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        return layout {
            collectionHeader(page: page, fullWidth: fullWidth, posterHeight: posterHeight)
                .frame(width: split ? min(382, fullWidth * 0.37) : nil)
            recordTracks(page, album: album)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, split ? max(64, posterHeight - min(fullWidth * 0.32, 250)) : 0)
        }
        #else
        return VStack(alignment: .leading, spacing: 16) {
            collectionHeader(
                page: page, fullWidth: fullWidth,
                posterHeight: posterHeight
            )

            recordTracks(page, album: album)
        }
        #endif
    }

    @ViewBuilder
    private func recordTracks(_ page: CatalogPage, album: Bool) -> some View {
        VStack(alignment: .leading, spacing: album ? 6 : 16) {
            #if targetEnvironment(macCatalyst)
            if page.tracks.count > 1 {
                NavigationLink {
                    TrackCollectionListView(title: page.name, tracks: page.tracks, showDuration: true,
                        onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                } label: {
                    Label("搜索与批量整理", systemImage: "text.magnifyingglass").font(.subheadline).frame(minHeight: 45)
                }.buttonStyle(EnjoyPressStyle()).padding(.horizontal, EnjoyLayout.margin)
            }
            #endif
            if owned != nil, page.tracks.isEmpty {
                ContentUnavailableView("歌单为空", systemImage: "music.note",
                                       description: Text("在任意歌曲的更多菜单中选择「加入歌单」"))
            } else {
                if album {
                    Divider().padding(.horizontal, EnjoyLayout.margin)
                }
                if page.tracks.isEmpty {
                    Text("暂无可播放的歌曲")
                        .font(EnjoyType.metadata).foregroundStyle(.secondary)
                        .padding(.horizontal, EnjoyLayout.margin)
                } else {
                    verticalTrackList(tracks: page.tracks, numbered: album && page.tracks.count > 1,
                                      showCover: !album, onDark: isImmersive)
                }
            }
            #if !targetEnvironment(macCatalyst)
            if album && hasDescription(page) {
                DisclosureGroup("专辑简介") {
                    Text(page.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
                        .font(EnjoyType.row).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }
                .font(EnjoyType.title)
                .tint(EnjoyTheme.secondaryInk(colorScheme))
                .padding(.horizontal, EnjoyLayout.margin)
                .frame(minHeight: EnjoyLayout.buttonSide)
            }
            #else
            if album {
                Text(albumMetadata(page)).font(EnjoyType.metadata).foregroundStyle(.secondary)
                    .padding(.horizontal, EnjoyLayout.margin)
            }
            #endif
        }
    }

    // MARK: - 4. Chart Page (`mobile.css` lines 997-998 & `DESIGN.md` line 104)

    private func chartContent(page: CatalogPage, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        let coverSide = min(fullWidth * 0.27, 132)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                CoverImage(url: heroImageURL, cornerRadius: 20, side: coverSide)
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.name).font(EnjoyType.detail).lineLimit(2)
                    if let date = page.releaseDate, !date.isEmpty {
                        Text(date).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        if !page.tracks.isEmpty { playCircleButton(onDark: colorScheme == .dark) }
                        if hasDescription(page) {
                            aboutCircleButton(onDark: colorScheme == .dark)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, safeTop + 16)

            verticalTrackList(tracks: page.tracks, numbered: true, showCover: true, onDark: false)
        }
    }

    // MARK: - Collection artwork

    private func sleeveSide(_ width: CGFloat) -> CGFloat {
        route.kind == "album" ? min(width * 0.53, 232) : min(width * 0.53, 252)
    }

    @ViewBuilder private var posterPixels: some View {
        if let decodedHeroImage {
            Image(uiImage: decodedHeroImage).resizable().scaledToFill()
        } else {
            CoverPlaceholder()
        }
    }

    private func collectionArtwork(fullWidth: CGFloat, height: CGFloat) -> some View {
        let side = sleeveSide(fullWidth)
        return Color.clear
            .frame(width: fullWidth, height: height)
            .overlay(alignment: .bottom) {
                if isAvatarOnlyArtist {
                    CoverImage(url: avatarFallbackURL, isCircle: true, side: min(fullWidth * 0.50, 194))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        .padding(.bottom, 8)
                } else if route.kind == "artist" {
                    // Keep the top of the portrait in view and crop excess below the shoulders.
                    Color.clear.overlay(alignment: .top) { posterPixels }
                        .clipShape(EnjoyLayout.posterShape)
                        .overlay(alignment: .top) { PosterStatusContrast().frame(height: 74) }
                } else if route.kind == "album" {
                    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
                    Color.clear.frame(width: side, height: side)
                        .overlay { posterPixels }
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.14), radius: 12, y: 6)
                } else {
                    playlistSleeves(side: side)
                }
            }
            .posterZoom(enabled: true)
            .accessibilityHidden(true)
    }

    private var companionCovers: [URL] {
        guard let tracks = page?.tracks, let front = heroImageURL else { return [] }
        var used: Set<URL> = [front]
        var result: [URL] = []
        for track in tracks.prefix(40) {
            guard let thumb = track.thumbnailCoverURL else { continue }
            let large = track.resolvedCoverURL ?? thumb
            let duplicate = used.contains(thumb) || used.contains(large)
            used.formUnion([thumb, large])
            if !duplicate { result.append(thumb) }
            if result.count == 2 { break }
        }
        return result
    }

    private func playlistSleeves(side: CGFloat) -> some View {
        let covers = companionCovers
        return ZStack {
            ForEach(covers.indices, id: \.self) { index in
                let direction: CGFloat = index == 0 ? -1 : 1
                CoverImage(url: covers[index], cornerRadius: 13, side: side * 0.83, requestPixels: 300)
                    .rotationEffect(.degrees(Double(direction) * 11))
                    .offset(x: side * direction * 0.36, y: side * 0.025)
                    .shadow(color: .black.opacity(0.15), radius: 10, y: 5)
            }
            Color.clear.frame(width: side, height: side)
                .overlay { posterPixels }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: .black.opacity(0.24), radius: 14, y: 7)
        }
        .offset(x: covers.count == 1 ? side * 0.17 : 0)
    }

    private func collectionHeading(_ page: CatalogPage?) -> some View {
        #if targetEnvironment(macCatalyst)
        let alignment = HorizontalAlignment.leading
        #else
        let alignment = HorizontalAlignment.center
        #endif
        return VStack(alignment: alignment, spacing: 6) {
            Text(displayTitle.isEmpty ? " " : displayTitle)
                .font(.title.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
            #if !targetEnvironment(macCatalyst)
            if let page, route.kind == "artist" {
                ArtistListeningSummary(page: page)
            }
            #endif
            if let page, route.kind == "playlist" {
                HStack(spacing: 6) {
                    if owned != nil, let name = account.user?.displayName {
                        Text(name).lineLimit(1)
                        Text("·")
                    }
                    Text("\(page.trackCount ?? page.tracks.count) 首歌曲").fixedSize()
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else if let page, route.kind == "album" {
                HStack(spacing: 4) {
                    if let artists = page.artists, !artists.isEmpty {
                        ForEach(Array(artists.enumerated()), id: \.offset) { idx, artist in
                            if idx > 0 {
                                Text("/")
                            }
                            if let aid = artist.id, !aid.isEmpty {
                                Button(artist.name) {
                                    onOpenCollection(.artist(source: page.source, id: aid, title: artist.name))
                                }
                                .buttonStyle(EnjoyPressStyle())
                            } else {
                                Text(artist.name)
                            }
                        }
                    }
                    if let date = page.releaseDate, !date.isEmpty {
                        if !(page.artists ?? []).isEmpty {
                            Text("·")
                        }
                        Text(String(date.prefix(4)))
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            } else if page == nil, route.kind != "artist" {
                Text("歌手与专辑").font(.subheadline).redacted(reason: .placeholder)
                    .accessibilityHidden(true)
            }
        }
        #if targetEnvironment(macCatalyst)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        #else
        .multilineTextAlignment(.center)
        .padding(.horizontal, EnjoyLayout.margin)
        .frame(maxWidth: .infinity)
        #endif
    }

    private func collectionHeader(page: CatalogPage, fullWidth: CGFloat, posterHeight: CGFloat) -> some View {
        #if targetEnvironment(macCatalyst)
        let artist = route.kind == "artist"
        let split = !artist && fullWidth >= 820
        let side = split ? min(318, fullWidth * 0.37 - 2 * EnjoyLayout.margin) : min(fullWidth * 0.32, 250)
        let layout = split ? AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                           : AnyLayout(HStackLayout(spacing: 32))
        return layout {
            Group {
                if isAvatarOnlyArtist {
                    CoverImage(url: avatarFallbackURL, cornerRadius: 0, side: side)
                } else { posterPixels }
            }
            .frame(width: artist && !isAvatarOnlyArtist ? side * 1.35 : side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: isAvatarOnlyArtist ? side / 2 : 18, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
            VStack(alignment: .leading, spacing: 14) {
                Text(artist ? "歌手" : route.kind == "album" ? "专辑" : "歌单")
                    .font(.subheadline).foregroundStyle(.secondary)
                collectionHeading(page)
                collectionButtons(page)
            }
        }
        .padding(.horizontal, EnjoyLayout.margin)
        .padding(.top, posterHeight - min(fullWidth * 0.32, 250) - 12)
        .padding(.bottom, 12)
        #else
        VStack(spacing: 16) {
            collectionArtwork(fullWidth: fullWidth, height: posterHeight)
            if route.kind == "album" {
                albumDetails(page)
            } else {
                collectionHeading(page)
                    .padding(.top, route.kind == "artist" ? 0 : 4)
                collectionButtons(page)
            }
        }
        #endif
    }

    private func albumMetadata(_ page: CatalogPage) -> String {
        var parts: [String] = []
        if let date = page.releaseDate?.trimmingCharacters(in: .whitespacesAndNewlines), !date.isEmpty {
            parts.append(date)
        }
        if page.tracks.count > 1 {
            parts.append("\(page.tracks.count) 首")
            if albumDuration > 0 {
                let seconds = albumDuration / 1000
                parts.append(seconds < 60 ? "\(seconds) 秒" : "\(max(1, (seconds + 30) / 60)) 分钟")
            }
        }
        return parts.joined(separator: " · ")
    }

    private func albumDetails(_ page: CatalogPage?) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 5) {
                Text(displayTitle)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let page {
                    if let artists = page.artists, !artists.isEmpty {
                        albumArtists(artists, source: page.source)
                    }
                    let metadata = albumMetadata(page)
                    if !metadata.isEmpty {
                        Text(metadata).font(EnjoyType.metadata)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                    }
                } else {
                    Text("歌手与发行日期").redacted(reason: .placeholder).accessibilityHidden(true)
                }
            }
            .multilineTextAlignment(.center)
            if let page {
                albumButtons(page)
            } else {
                Capsule().fill(.primary.opacity(0.06)).frame(height: 48).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, EnjoyLayout.margin)
        .frame(maxWidth: .infinity)
    }

    // Use inline links so a long list of credits can wrap naturally.
    private func albumArtists(_ artists: [ArtistRef], source: String) -> some View {
        var credits = AttributedString()
        for (index, artist) in artists.enumerated() where !artist.name.isEmpty {
            if !credits.characters.isEmpty { credits += AttributedString(" / ") }
            var name = AttributedString(artist.name)
            if let id = artist.id, !id.isEmpty {
                name.link = URL(string: "enjoy-artist://credit/\(index)")
            }
            credits += name
        }
        return Text(credits).font(.body)
            .tint(EnjoyTheme.ink(colorScheme))
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "enjoy-artist", let index = Int(url.lastPathComponent),
                      artists.indices.contains(index), let id = artists[index].id else { return .discarded }
                onOpenCollection(.artist(source: source, id: id, title: artists[index].name))
                return .handled
            })
    }

    private func albumButtons(_ page: CatalogPage) -> some View {
        let ink = EnjoyTheme.ink(colorScheme)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10))
                                                  : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if !page.tracks.isEmpty {
                Button {
                    player.play(tracks: page.tracks, startIndex: 0, openPlayer: true)
                } label: {
                    Label("播放", systemImage: "play.fill")
                        .foregroundStyle(EnjoyTheme.pageBase(for: colorScheme))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(ink, in: Capsule())
                }
            }
            Button {
                toggleSaved(page)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: isSaved ? "heart.fill" : "heart")
                        .foregroundStyle(isSaved ? EnjoyTheme.favoriteRed : ink)
                    Text(isSaved ? "已收藏" : "收藏")
                }
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(EnjoyTheme.raised(for: colorScheme), in: Capsule())
            }
            .accessibilityLabel(isSaved ? "取消收藏专辑" : "收藏专辑")
        }
        .font(.body.weight(.medium))
        .buttonStyle(EnjoyPressStyle(compact: true))
    }

    private func collectionButtons(_ page: CatalogPage) -> some View {
        HStack(spacing: 20) {
            if hasDescription(page) { aboutCircleButton(onDark: isImmersive) }
            if !primaryPlayTracks.isEmpty { playCircleButton(onDark: isImmersive) }
            if owned != nil {
                Button {
                    showManagement = true
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 21, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                        .mediaDisc(48)
                }
                .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
                .accessibilityLabel("管理歌单")
            } else {
                favoriteCircleButton(page: page, onDark: isImmersive)
            }
        }
    }

    // MARK: - Shared Action Buttons & Lists

    private func hasDescription(_ page: CatalogPage) -> Bool {
        guard let detail = page.description?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !detail.isEmpty && detail != page.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func aboutCircleButton(onDark: Bool) -> some View {
        Button {
            showDescription = true
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(onDark ? .white : .primary)
                .mediaDisc(48)
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
        .accessibilityLabel("查看简介")
    }

    private func playCircleButton(onDark: Bool) -> some View {
        Button {
            guard !primaryPlayTracks.isEmpty else { return }
            player.play(tracks: primaryPlayTracks, startIndex: 0, openPlayer: true)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: 27, weight: .semibold, design: .rounded))
                .foregroundStyle(onDark ? .white : .primary)
                .offset(x: 1.5)
                .mediaDisc(EnjoyLayout.playSide)
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
        .disabled(primaryPlayTracks.isEmpty)
        .accessibilityLabel("播放")
    }

    private func toggleSaved(_ page: CatalogPage) {
        let item = SavedCollection(
            kind: route.kind,
            source: page.source,
            id: page.id,
            name: page.name,
            coverUrl: page.coverUrl,
            artist: page.artists?.map(\.name).joined(separator: " / ")
        )
        Task { await account.toggleSavedCollection(item) }
    }

    private func favoriteCircleButton(page: CatalogPage, onDark: Bool) -> some View {
        Button {
            toggleSaved(page)
        } label: {
            FavoriteHeart(isSaved: isSaved, ink: onDark ? .white : .primary)
                .mediaDisc(48)
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
        .accessibilityLabel(isSaved ? "取消收藏" : "收藏")
    }

    private func verticalTrackList(
        tracks: [Track],
        numbered: Bool,
        showCover: Bool,
        onDark: Bool
    ) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(tracks.indices, id: \.self) { idx in
                let track = tracks[idx]
                TrackRowView(
                    track: track,
                    indexNumber: numbered ? (idx + 1) : nil,
                    showCover: showCover,
                    showDuration: true,
                    onDarkSurface: onDark,
                    onTap: {
                        player.play(tracks: tracks, startIndex: idx, openPlayer: true)
                    },
                    onAddToPlaylist: onAddToPlaylist,
                    onOpenCollection: onOpenCollection,
                    onRemoveFromPlaylist: removalAction(for: track)
                )
            }
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func removalAction(for track: Track) -> (() -> Void)? {
        guard let id = owned?.playlist.id else { return nil }
        return { Task { await account.removeTrack(track, fromPlaylist: id) } }
    }

    private func releaseCard(album: AlbumRef, cardWidth: CGFloat?) -> some View {
        Button {
            onOpenCollection(.album(source: album.source ?? route.source, id: album.id, title: album.name, cover: album.coverUrl))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 18)
                    .aspectRatio(1, contentMode: .fit)
                Text(album.name)
                    .font(EnjoyType.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .padding(.horizontal, 2)
                if let date = album.releaseDate, !date.isEmpty {
                    Text(String(date.prefix(4)))
                        .font(EnjoyType.metadata)
                        .foregroundStyle(Color.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 2)
                }
            }
            .frame(width: cardWidth, alignment: .leading)
        }
        .buttonStyle(EnjoyPressStyle())
    }

    // MARK: - Data Loading

    private func display(_ loaded: CatalogPage) {
        if route.kind == "artist" { hotArtistTracks = rankedTracks(loaded) }
        remotePage = loaded
        if route.kind == "album" {
            albumDuration = loaded.tracks.allSatisfy { $0.durationMs > 0 }
                ? loaded.tracks.reduce(Int64(0)) { $0 + $1.durationMs } : 0
        }
    }

    private func load(force: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        if !force, page == nil, let saved = await CatalogCache.shared.snapshot(for: route) {
            guard !Task.isCancelled else { return }
            display(saved)
        }
        do {
            let loaded = try await CatalogCache.shared.page(for: route, force: force)
            guard !Task.isCancelled else { return }
            if remotePage != loaded { display(loaded) }
        } catch {
            guard !Task.isCancelled else { return }
            if page != nil { account.showToast(error.localizedDescription) }
            else { errorMessage = error.localizedDescription }
        }
    }
}

private extension View {
    // The scroll view supplies the elastic motion. Scaling the cover from its
    // bottom edge cancels the pull at the top without stretching the title.
    func posterZoom(enabled: Bool) -> some View {
        visualEffect { content, geometry in
            let pull = enabled ? max(0, geometry.frame(in: .scrollView(axis: .vertical)).minY) : 0
            let scale = 1 + pull / max(1, geometry.size.height)
            return content.scaleEffect(scale, anchor: .bottom)
        }
    }
}

#if targetEnvironment(macCatalyst)
private struct ArtistConnections: View {
    @Environment(AccountStore.self) private var account
    let page: CatalogPage
    let open: (CollectionRoute) -> Void

    private var collaborators: [ArtistRef] {
        var counts: [ArtistRef: Int] = [:]
        for song in page.tracks {
            for artist in song.resolvedArtists where artist.name != page.name && !(artist.id ?? "").isEmpty && artist.id != page.id {
                counts[artist, default: 0] += 1
            }
        }
        return Array(counts.sorted {
            $0.value == $1.value ? $0.key.name < $1.key.name : $0.value > $1.value
        }.prefix(8).map { $0.key })
    }

    var body: some View {
        let artists = collaborators
        let ids = Set(page.tracks.map(\.id))
        let saved = account.favorites.filter { ids.contains($0.id) }.count
        let recent = account.recent.filter { ids.contains($0.id) }.count
        let releases = (page.albums ?? []).filter { ($0.releaseDate ?? "").count >= 4 }
            .sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
        VStack(alignment: .leading, spacing: 12) {
            if saved + recent > 0 {
                Text("你收藏了 \(saved) 首 · 最近听过 \(recent) 首").foregroundStyle(.secondary)
            }
            if !artists.isEmpty {
                Text("合作歌手").font(EnjoyType.section)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(artists, id: \.self) { artist in
                            Button(artist.name) {
                                if let id = artist.id { open(.artist(source: page.source, id: id, title: artist.name)) }
                            }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                    }
                }
            }
            if releases.count > 1 {
                DisclosureGroup("发行时间线") {
                    ForEach(releases) { album in
                        Button {
                            open(.album(source: album.source ?? page.source, id: album.id, title: album.name, cover: album.coverUrl))
                        } label: {
                            HStack {
                                Text(String((album.releaseDate ?? "").prefix(4))).monospacedDigit().foregroundStyle(.secondary)
                                Text(album.name).lineLimit(1)
                                Spacer()
                            }.frame(minHeight: 45).contentShape(Rectangle())
                        }.foregroundStyle(.primary)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

#else
private struct ArtistListeningSummary: View {
    @Environment(AccountStore.self) private var account
    let page: CatalogPage

    var body: some View {
        let ids = Set(page.tracks.map(\.id))
        let saved = account.favorites.filter { ids.contains($0.id) }.count
        let recent = account.recent.filter { ids.contains($0.id) }.count
        let parts = [saved > 0 ? "已收藏 \(saved) 首" : nil, recent > 0 ? "最近听过 \(recent) 首" : nil]
        if saved + recent > 0 {
            Text(parts.compactMap { $0 }.joined(separator: " · "))
                .font(EnjoyType.metadata).foregroundStyle(.secondary)
        }
    }
}

private struct ArtistConnections: View {
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false
    @State private var columns = 3
    let page: CatalogPage
    let open: (CollectionRoute) -> Void

    // A song can reference a different catalog from the artist page.
    // Resolve by source and artist ID, never by a potentially ambiguous name.
    private var collaborators: [SearchCollection] {
        struct Key: Hashable { let source: String; let id: String }
        var counts: [Key: Int] = [:]
        var names: [Key: String] = [:]
        for song in page.tracks {
            for artist in song.resolvedArtists {
                guard let id = artist.id, !id.isEmpty, !artist.name.isEmpty,
                      artist.name != page.name, song.catalogSource != page.source || id != page.id else { continue }
                let key = Key(source: song.catalogSource, id: id)
                counts[key, default: 0] += 1
                names[key] = artist.name
            }
        }
        return counts.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return (names[$0.key] ?? "") < (names[$1.key] ?? "")
        }.prefix(8).map { key, _ in
            SearchCollection(source: key.source, id: key.id, name: names[key] ?? "",
                             coverUrl: nil, artist: nil, releaseDate: nil)
        }
    }

    var body: some View {
        let people = collaborators
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    ShelfHeading(title: "合作歌手")
                    Spacer()
                    if people.count > columns {
                        Button(expanded ? "收起" : "查看更多") { expanded.toggle() }
                            .font(EnjoyType.caption)
                            .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                            .frame(minHeight: EnjoyLayout.buttonSide)
                            .buttonStyle(EnjoyPressStyle(compact: true))
                    }
                }
                ArtistPortraitGrid(artists: people, all: expanded, fetchProfiles: true,
                                   columnCount: $columns, open: open)
            }
        }
    }
}
#endif

private struct PlaylistArtPicker: View {
    let list: UserPlaylist
    let select: (String?) -> Void

    private var covers: [Track] {
        var seen = Set<URL>()
        return list.tracks.filter {
            guard let url = $0.thumbnailCoverURL else { return false }
            return seen.insert(url).inserted
        }
    }

    var body: some View {
        PanelChoice(title: "跟随首张封面", icon: "arrow.clockwise", selected: list.coverTrack == nil) {
            select(nil)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 10)], spacing: 10) {
            ForEach(covers) { track in
                Button { select(track.id) } label: {
                    CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12)
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            if list.coverSong?.thumbnailCoverURL == track.thumbnailCoverURL {
                                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 3)
                            }
                        }
                }.accessibilityLabel(track.album + " " + track.artist)
            }
        }
    }
}
