import SwiftUI
import UIKit

struct CollectionDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let route: CollectionRoute
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private enum ArtistSubMode: Equatable {
        case allSongs
        case allAlbums
    }

    struct OwnedPlaylist {
        let playlist: UserPlaylist
        let rename: () -> Void
        let delete: () -> Void
    }
    var owned: OwnedPlaylist? = nil

    @State private var remotePage: CatalogPage?
    private var page: CatalogPage? {
        guard let playlist = owned?.playlist else { return remotePage }
        return CatalogPage(
            source: route.source, id: playlist.id, name: playlist.name,
            coverUrl: playlist.tracks.first?.resolvedCoverURL?.absoluteString, bannerUrl: nil,
            releaseDate: nil, description: nil, artists: nil, tracks: playlist.tracks,
            hotTrackIds: nil, albums: nil, albumsFailed: nil, trackCount: playlist.tracks.count,
            coverStyle: nil, portraitReviewed: nil
        )
    }

    @State private var decodedTexture: UIImage?
    @State private var decodedHeroImage: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showDescription = false
    @State private var scrollOffset: CGFloat = 0

    private var isImmersive: Bool {
        route.kind != "chart" && colorScheme == .dark
    }

    private var usesFullBleedPoster: Bool {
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
        return page?.coverUrl.flatMap(URL.init) ?? route.initialCover
    }

    private var avatarFallbackURL: URL? {
        page?.coverUrl.flatMap(URL.init)
    }

    @State private var artistTrackPage: Int? = 0
    @State private var hotArtistTracks: [Track] = []
    @State private var albumMinutes = 0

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

    private func navProgress(posterHeight: CGFloat) -> Double {
        let scrolledDown = max(0, -scrollOffset)
        let threshold: CGFloat = usesFullBleedPoster ? max(160, posterHeight - 120) : 140
        let raw = (scrolledDown - threshold) / 72.0
        return Double(max(0, min(1, raw)))
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(proxy.size.width, 320)
            let safeTop = proxy.safeAreaInsets.top
            let posterHeight = min(fullWidth, 430)
            let pullStretch: CGFloat = usesFullBleedPoster ? max(0, scrollOffset) : 0
            let stickyProgress = navProgress(posterHeight: posterHeight)

            ZStack(alignment: .top) {
                pageBackdrop
                    .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Top scroll tracker
                        Color.clear
                            .frame(height: 0)
                            .background(
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: CollectionScrollOffsetKey.self,
                                        value: geo.frame(in: .named("collectionScroll")).minY
                                    )
                                }
                            )

                        if isLoading && page == nil {
                            loadingState(fullWidth: fullWidth, safeTop: safeTop, posterHeight: posterHeight)
                        } else if let errorMessage, page == nil {
                            errorState(message: errorMessage, fullWidth: fullWidth, safeTop: safeTop)
                        } else if let page {
                            loadedContent(
                                page: page,
                                fullWidth: fullWidth,
                                safeTop: safeTop,
                                posterHeight: posterHeight,
                                pullStretch: pullStretch
                            )
                        }
                    }
                    .frame(width: fullWidth, alignment: .leading)
                    .padding(.bottom, 32)
                    .waveRefresh {
                        if owned == nil { await load(force: true) }
                        else { try? await account.refreshState(force: true) }
                    }
                }
                .clearPosterEdge(usesFullBleedPoster && stickyProgress <= 0.5)
                .coordinateSpace(name: "collectionScroll")
                .onPreferenceChange(CollectionScrollOffsetKey.self) { val in
                    // Once the pinned title is opaque, scrolling the song list
                    // no longer needs to invalidate the poster or navigation.
                    let limit: CGFloat = usesFullBleedPoster ? max(160, posterHeight - 120) + 72 : 212
                    let offset = min(usesFullBleedPoster ? 180 : 0, max(-limit, val))
                    if scrollOffset != offset { scrollOffset = offset }
                }
            }
            .ignoresSafeArea(.container, edges: .top)
            .overlay(alignment: .top) {
                // Stretched artwork covers the scroll view's underlay.
                if usesFullBleedPoster && (pullStretch > 24 || (isLoading && page != nil)) {
                    AudioWaveView(color: EnjoyTheme.ink(colorScheme), height: 18)
                        .frame(width: 45, height: 45)
                        .enjoyGlassCircle(interactive: false)
                        .allowsHitTesting(false)
                }
            }
            // Keep UIKit's navigation controller in charge of the back button,
            // interactive pop and cancellation, even when the poster is full bleed.
            .toolbar(.visible, for: .navigationBar)
            .toolbarBackground(stickyProgress > 0.5 ? Visibility.visible : .hidden, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if stickyProgress > 0 {
                    ToolbarItem(placement: .principal) {
                        Text(displayTitle)
                            .font(EnjoyType.section)
                            .lineLimit(1)
                            .opacity(stickyProgress)
                    }
                }
            }
        }
        .sheet(isPresented: $showDescription) {
            NavigationStack {
                ScrollView {
                    Text(descriptionText)
                        .font(EnjoyType.row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .lineSpacing(6)
                        .padding(22)
                }
                .background { PosterBackground(cover: decodedHeroImage, url: heroImageURL).ignoresSafeArea() }
                .navigationTitle(displayTitle.isEmpty ? "简介" : displayTitle)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showDescription = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .task {
            if page == nil { await load() } else { isLoading = false }
        }
        .task(id: heroImageURL) {
            guard usesFullBleedPoster, let url = heroImageURL else {
                decodedHeroImage = nil
                return
            }
            let preview = await ArtworkStore.shared.cachedImage(url)
            guard !Task.isCancelled else { return }
            decodedHeroImage = preview
            let image = await ArtworkStore.shared.image(url)
            if !Task.isCancelled, let image { decodedHeroImage = image }
        }
    }

    // MARK: - Backdrop

    @ViewBuilder
    private var pageBackdrop: some View {
        if isImmersive {
            let baseHex = page?.coverStyle?.dark?.bottom ?? "#191b23"
            Color(hex: baseHex)
                .overlay {
                    if let tex = decodedTexture {
                        Image(uiImage: tex)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .overlay {
                    // Exact `styles.css` line 1358 dark atmospheric gradient over texture
                    LinearGradient(
                        colors: [
                            Color(red: 14 / 255, green: 16 / 255, blue: 24 / 255).opacity(0.54),
                            Color(red: 10 / 255, green: 12 / 255, blue: 18 / 255).opacity(0.80),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
                .clipped()
        } else {
            EnjoyPageBackground()
        }
    }

    // MARK: - Loading & Error States

    private func loadingState(fullWidth: CGFloat, safeTop: CGFloat, posterHeight: CGFloat) -> some View {
        VStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(Color.primary.opacity(0.065))
                    .overlay {
                        if let decodedHeroImage {
                            Image(uiImage: decodedHeroImage).resizable().scaledToFill()
                        }
                    }
                    .clipped()
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.78),
                                                  .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                if !displayTitle.isEmpty {
                    Text(displayTitle)
                        .font(EnjoyType.detail).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: route.kind == "artist" ? .center : .leading)
                        .padding(18)
                        .enjoyGlass(cornerRadius: 24)
                        .padding(.horizontal, EnjoyLayout.margin)
                }
            }
            .frame(width: fullWidth, height: usesFullBleedPoster ? posterHeight : safeTop + 130)

            if usesFullBleedPoster {
                HStack(spacing: 20) {
                    Circle().frame(width: 52, height: 52)
                    Circle().frame(width: 68, height: 68)
                    Circle().frame(width: 52, height: 52)
                }
                .foregroundStyle(Color.primary.opacity(0.075))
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
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        switch route.kind {
        case "artist":
            artistContent(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight,
                pullStretch: pullStretch
            )
        case "album", "playlist":
            recordContent(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight,
                pullStretch: pullStretch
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
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            fullBleedPosterHeader(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight,
                pullStretch: pullStretch
            )

            // Horizontal 4-row multi-column hot tracks (`mobile.css` lines 416-427)
            if !hotArtistTracks.isEmpty {
                artistHotTracksSection(page: page)
            }

            // Horizontal single-row releases rail ("发行作品")
            if let albums = page.albums, !albums.isEmpty {
                artistReleasesRail(page: page, albums: albums, fullWidth: fullWidth)
            }
        }
    }

    private func artistList(_ mode: ArtistSubMode, page: CatalogPage) -> some View {
        ScrollView {
            artistListContent(mode, page: page)
                .padding(.vertical, 16)
        }
        .background(EnjoyPageBackground())
        .navigationTitle(mode == .allSongs ? "全部歌曲" : "全部专辑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    @ViewBuilder
    private func artistListContent(_ mode: ArtistSubMode, page: CatalogPage) -> some View {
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
            let cols = [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12),
            ]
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

    private func artistHotTracksSection(page: CatalogPage) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(hasHotRanking ? "热门歌曲" : "曲库歌曲")
                    .font(EnjoyType.section)
                    .foregroundStyle(Color.primary)
                Spacer()
                if page.tracks.count > 0 {
                    NavigationLink {
                        artistList(.allSongs, page: page)
                    } label: {
                        SeeAllLabel()
                    }
                    .buttonStyle(EnjoyPressStyle())
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)

            TrackPages(tracks: hotArtistTracks, position: $artistTrackPage, recommendation: false, onDarkSurface: isImmersive,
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
                    NavigationLink {
                        artistList(.allAlbums, page: page)
                    } label: {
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
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        let album = route.kind == "album"
        return VStack(alignment: .leading, spacing: 16) {
            fullBleedPosterHeader(
                page: page, fullWidth: fullWidth,
                posterHeight: posterHeight, pullStretch: pullStretch
            )

            if owned != nil, page.tracks.isEmpty {
                ContentUnavailableView("歌单为空", systemImage: "music.note",
                                       description: Text("在任意歌曲的更多菜单中选择「加入歌单」"))
            } else {
                verticalTrackList(tracks: page.tracks, numbered: album, showCover: !album, onDark: isImmersive)
            }

            if album {
                VStack(alignment: .leading, spacing: 3) {
                    if let date = page.releaseDate, !date.isEmpty { Text(date) }
                    Text("\(page.tracks.count) 首歌曲 · 约 \(albumMinutes) 分钟")
                }
                .font(EnjoyType.metadata)
                .foregroundStyle(.secondary)
                .padding(.horizontal, EnjoyLayout.margin)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - 4. Chart Page (`mobile.css` lines 997-998 & `DESIGN.md` line 104)

    private func chartContent(page: CatalogPage, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        let coverSide = min(fullWidth * 0.27, 132)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 16) {
                CoverImage(url: heroImageURL, cornerRadius: 20)
                    .frame(width: coverSide, height: coverSide)
                VStack(alignment: .leading, spacing: 4) {
                    Text(page.name).font(EnjoyType.detail).lineLimit(2)
                    if let date = page.releaseDate, !date.isEmpty {
                        Text(date).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        playCircleButton(onDark: colorScheme == .dark)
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

    // MARK: - Full-bleed poster

    private func fullBleedPosterHeader(
        page: CatalogPage,
        fullWidth: CGFloat,
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        let stretchedHeight = posterHeight + pullStretch
        let artist = route.kind == "artist"
        return VStack(spacing: 16) {
            ZStack(alignment: .bottom) {
                // Anchor top edge at physical y = 0 even while pulling down (`DESIGN.md` line 110)
                Color.clear
                    .frame(width: fullWidth, height: posterHeight)
                    .overlay(alignment: .bottom) {
                        Group {
                            if isAvatarOnlyArtist {
                                // Reviewed artist without high-res poster -> keep reserved space + circular avatar
                                ZStack {
                                    Color.clear
                                    CoverImage(url: avatarFallbackURL, cornerRadius: min(fullWidth * 0.42, 172) / 2)
                                        .frame(width: min(fullWidth * 0.42, 172), height: min(fullWidth * 0.42, 172))
                                        .clipShape(Circle())
                                        .shadow(color: .black.opacity(0.28), radius: 16, y: 8)
                                }
                                .frame(width: fullWidth, height: stretchedHeight)
                            } else {
                                EnjoyTheme.pageBase(for: colorScheme)
                                    .overlay {
                                        if let hero = decodedHeroImage {
                                            Image(uiImage: hero)
                                                .resizable()
                                                .scaledToFill()
                                        } else if heroImageURL == nil {
                                            BrandMark(side: 72).opacity(0.65)
                                        }
                                    }
                                    .frame(width: fullWidth, height: stretchedHeight)
                                    .overlay(alignment: .top) {
                                        // Contrast for the clock, without blurring or cutting the artwork.
                                        LinearGradient(colors: [(colorScheme == .dark ? Color.black : .white).opacity(0.38), .clear],
                                                       startPoint: .top, endPoint: .bottom)
                                            .frame(height: 112)
                                            .allowsHitTesting(false)
                                    }
                                    .clipped()
                                    // Exact 5-stop Web App feather curve (`mobile.css` line 978: 79%->84%->89%->94%->99%)
                                    .mask(
                                        LinearGradient(
                                            stops: [
                                                .init(color: .black, location: 0.0),
                                                .init(color: .black, location: 0.79),
                                                .init(color: .black.opacity(0.844), location: 0.84),
                                                .init(color: .black.opacity(0.50), location: 0.89),
                                                .init(color: .black.opacity(0.156), location: 0.94),
                                                .init(color: .clear, location: 0.99),
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                        }
                    }

                VStack(alignment: artist ? .center : .leading, spacing: 6) {
                    Text(displayTitle)
                        .font(EnjoyType.detail)
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(artist ? .center : .leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                        .accessibilityAddTraits(.isHeader)

                    if route.kind == "playlist" {
                        Text("共 \(page.trackCount ?? page.tracks.count) 首")
                            .font(EnjoyType.metadata)
                            .foregroundStyle(.secondary)
                    } else if route.kind == "album" {
                        HStack(spacing: 4) {
                            if let artists = page.artists, !artists.isEmpty {
                                ForEach(Array(artists.enumerated()), id: \.offset) { idx, artist in
                                    if idx > 0 {
                                        Text("/")
                                            .foregroundStyle(Color.secondary)
                                    }
                                    if let aid = artist.id, !aid.isEmpty {
                                        Button(artist.name) {
                                            onOpenCollection(.artist(source: page.source, id: aid, title: artist.name))
                                        }
                                        .font(EnjoyType.row)
                                        .foregroundStyle(Color.secondary)
                                        .buttonStyle(EnjoyPressStyle())
                                    } else {
                                        Text(artist.name)
                                            .font(EnjoyType.row)
                                            .foregroundStyle(Color.secondary)
                                    }
                                }
                            }
                            if let date = page.releaseDate, !date.isEmpty {
                                if !(page.artists ?? []).isEmpty {
                                    Text("·")
                                        .foregroundStyle(Color.secondary)
                                }
                                Text(String(date.prefix(4)))
                                    .font(EnjoyType.row)
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                        .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: artist ? .center : .leading)
                .padding(18)
                .enjoyGlass(cornerRadius: 24)
                .padding(.horizontal, EnjoyLayout.margin)
            }
            .frame(width: fullWidth, height: posterHeight)

            HStack(spacing: 20) {
                aboutCircleButton(onDark: isImmersive)
                playCircleButton(onDark: isImmersive)
                if let owned {
                    Menu {
                        Button("重命名歌单", systemImage: "pencil", action: owned.rename)
                        Button("删除歌单", systemImage: "trash", role: .destructive, action: owned.delete)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 21, weight: .semibold, design: .rounded))
                            .foregroundStyle(.primary)
                            .mediaDisc(52, scheme: colorScheme)
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                    .accessibilityLabel("管理歌单")
                } else {
                    favoriteCircleButton(page: page, onDark: isImmersive)
                }
            }
        }
    }

    // MARK: - Shared Action Buttons & Lists

    private var descriptionText: String {
        guard let page else { return route.initialTitle }
        if hasDescription(page), let description = page.description { return description }
        let duration = page.tracks.reduce(Int64(0)) { $0 + max(0, $1.durationMs) }
        var lines = [page.artists?.map(\.name).joined(separator: " / "), page.releaseDate]
            .compactMap { $0 }.filter { !$0.isEmpty }
        lines.append("共 \(page.trackCount ?? page.tracks.count) 首歌曲")
        if duration > 0 { lines.append("总时长约 \(max(1, duration / 60000)) 分钟") }
        return lines.joined(separator: "\n")
    }

    private func hasDescription(_ page: CatalogPage) -> Bool {
        !(page.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func aboutCircleButton(onDark: Bool) -> some View {
        Button {
            showDescription = true
        } label: {
            Image(systemName: "info")
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(onDark ? .white : .primary)
                .mediaDisc(52, scheme: colorScheme)
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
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
                .mediaDisc(68, scheme: colorScheme, primary: true)
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .disabled(primaryPlayTracks.isEmpty)
        .accessibilityLabel("播放")
    }

    private func favoriteCircleButton(page: CatalogPage, onDark: Bool) -> some View {
        Button {
            let item = SavedCollection(
                kind: route.kind,
                source: page.source,
                id: page.id,
                name: page.name,
                coverUrl: page.coverUrl,
                artist: page.artists?.map(\.name).joined(separator: " / ")
            )
            Task { await account.toggleSavedCollection(item) }
        } label: {
            FavoriteHeart(isSaved: isSaved, ink: onDark ? .white : .primary)
                .mediaDisc(52, scheme: colorScheme)
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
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

    private func load(force: Bool = false) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let loaded = try await CatalogCache.shared.page(for: route, force: force)
            guard !Task.isCancelled else { return }
            if route.kind == "artist" { hotArtistTracks = rankedTracks(loaded) }
            remotePage = loaded
            let texture = loaded.coverStyle?.classic?.dark?.background
            let decoded = await Task.detached(priority: .utility) { decodeCSSDataURLImage(texture) }.value
            guard !Task.isCancelled else { return }
            decodedTexture = decoded
            if route.kind == "album" {
                albumMinutes = Int(loaded.tracks.reduce(Int64(0)) { $0 + max(0, $1.durationMs) } / 60000)
            }
        } catch {
            guard !Task.isCancelled else { return }
            if page != nil { account.showToast(error.localizedDescription) }
            else { errorMessage = error.localizedDescription }
        }
    }
}

private struct CollectionScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private extension View {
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
