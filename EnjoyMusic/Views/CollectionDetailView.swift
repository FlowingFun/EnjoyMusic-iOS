import SwiftUI
import UIKit

/// 1:1 native SwiftUI replica of Web App collection detail pages (`frontend/mobile.css`, `frontend/styles.css`,
/// `frontend/catalog.js`, `DESIGN.md` lines 96-113):
/// - Artist: full-bleed pull-to-zoom poster (or avatar fallback), 52/64/52 actions, 4-row horizontal hot-tracks grid,
///   horizontal releases rail, and dedicated "全部歌曲" / "全部专辑" sub-views.
/// - Album: full-bleed pull-to-zoom square poster, inline `歌手 · 年份`, 52/64/52 actions, numbered track list & footer meta.
/// - Playlist: centered 26pt rounded glass card header (54%->100% cover fade), `共 xx 首` + frosted `播放` pill bar.
/// - Chart: theme-aware non-immersive card header with centered cover, rank-numbered track list.
/// - All immersive pages share the server-precomputed blurred texture backdrop + scroll-fading sticky glass nav bar.
struct CollectionDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    let route: CollectionRoute
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private enum ArtistSubMode: Equatable {
        case overview
        case allSongs
        case allAlbums
    }

    @State private var page: CatalogPage?
    @State private var decodedTexture: UIImage?
    @State private var decodedHeroImage: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var artistSubMode: ArtistSubMode = .overview
    @State private var showDescription = false
    @State private var scrollOffset: CGFloat = 0

    private var isImmersive: Bool {
        route.kind != "chart"
    }

    private var usesFullBleedPoster: Bool {
        (route.kind == "artist" && artistSubMode == .overview) || route.kind == "album"
    }

    private var isAvatarOnlyArtist: Bool {
        route.kind == "artist" && (page?.bannerUrl ?? "").isEmpty && (page?.portraitReviewed == true)
    }

    private var heroImageURL: URL? {
        if route.kind == "artist" {
            if let banner = page?.bannerUrl, !banner.isEmpty { return URL(string: banner) }
            if isAvatarOnlyArtist { return nil }
        }
        return page?.coverUrl.flatMap(URL.init)
    }

    private var avatarFallbackURL: URL? {
        page?.coverUrl.flatMap(URL.init)
    }

    private var hotArtistTracks: [Track] {
        guard let page else { return [] }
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
        if route.kind == "artist" && artistSubMode == .overview {
            return hotArtistTracks.isEmpty ? page.tracks : hotArtistTracks
        }
        return page.tracks
    }

    private var isSaved: Bool {
        account.isCollectionSaved(kind: route.kind, source: route.source, id: route.id)
    }

    private var navTitle: String {
        if route.kind == "artist" {
            switch artistSubMode {
            case .overview: return page?.name ?? route.initialTitle
            case .allSongs: return "全部歌曲"
            case .allAlbums: return "全部专辑"
            }
        }
        return page?.name ?? route.initialTitle
    }

    private func navProgress(posterHeight: CGFloat) -> Double {
        if route.kind == "artist" && artistSubMode != .overview { return 1.0 }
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
                            loadingState(fullWidth: fullWidth, safeTop: safeTop)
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
                    .padding(.bottom, player.currentTrack != nil ? 116 : 42)
                }
                .coordinateSpace(name: "collectionScroll")
                .onPreferenceChange(CollectionScrollOffsetKey.self) { val in
                    scrollOffset = val
                }
                .ignoresSafeArea(edges: .top)

                // Scroll-fading sticky frosted glass nav bar (`mobile.css` lines 853-885)
                stickyNavigationBar(safeTop: safeTop, progress: stickyProgress)

                // Frosted glass editorial description sheet (`DESIGN.md` lines 185, 197)
                if showDescription, let page {
                    CollectionDescriptionSheet(
                        title: page.name,
                        text: page.description ?? "暂无简介",
                        coverImage: decodedHeroImage,
                        onClose: {
                            withAnimation(.easeOut(duration: 0.24)) { showDescription = false }
                        }
                    )
                    .zIndex(30)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await load()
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
                            .blur(radius: 32)
                    } else if let hero = decodedHeroImage {
                        Image(uiImage: hero)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 40)
                            .saturation(1.18)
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
            EnjoyPageBackground(accent: account.accentPreset.color(for: colorScheme))
        }
    }

    // MARK: - Sticky Navigation Bar

    private func stickyNavigationBar(safeTop: CGFloat, progress: Double) -> some View {
        let onDark = isImmersive || colorScheme == .dark
        return ZStack(alignment: .bottom) {
            // Feathered frosted glass layer (`mobile.css` lines 859-875)
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    isImmersive
                        ? Color(red: 12 / 255, green: 14 / 255, blue: 22 / 255).opacity(0.28)
                        : EnjoyTheme.pageBase(for: colorScheme).opacity(0.35)
                )
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .black, location: 0.0),
                            .init(color: .black, location: 0.78),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .opacity(progress)
                .allowsHitTesting(false)

            HStack {
                Button {
                    if route.kind == "artist" && artistSubMode != .overview {
                        withAnimation(.easeOut(duration: 0.24)) { artistSubMode = .overview }
                    } else {
                        dismiss()
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(onDark ? .white : .primary)
                        .frame(width: 36, height: 36)
                        .modifier(PlayerGlassDisc(isLightTone: !onDark))
                        .frame(width: 46, height: 46)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")

                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .overlay(alignment: .center) {
                Text(navTitle)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(onDark ? .white : .primary)
                    .lineLimit(1)
                    .padding(.horizontal, 66)
                    .padding(.bottom, 6)
                    .opacity(progress)
                    .offset(y: CGFloat(1.0 - progress) * 4.0)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: safeTop + 56)
        .ignoresSafeArea(edges: .top)
    }

    // MARK: - Loading & Error States

    private func loadingState(fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        let onDark = isImmersive || colorScheme == .dark
        return VStack(spacing: 14) {
            AudioWaveView(color: onDark ? .white : account.accentPreset.color(for: colorScheme), height: 22)
            Text("正在加载…")
                .font(.subheadline)
                .foregroundStyle(onDark ? Color.white.opacity(0.74) : Color.secondary)
        }
        .frame(width: fullWidth)
        .padding(.top, safeTop + 180)
    }

    private func errorState(message: String, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 30))
                .foregroundStyle(isImmersive ? Color.white.opacity(0.75) : Color.secondary)
            Text("详情加载失败")
                .font(.headline)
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
                .buttonStyle(.plain)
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
                safeTop: safeTop,
                posterHeight: posterHeight,
                pullStretch: pullStretch
            )
        case "album":
            albumContent(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight,
                pullStretch: pullStretch
            )
        case "playlist":
            playlistContent(page: page, fullWidth: fullWidth, safeTop: safeTop)
        default:
            chartContent(page: page, fullWidth: fullWidth, safeTop: safeTop)
        }
    }

    // MARK: - 1. Artist Page (`DESIGN.md` line 96 & `mobile.css` lines 415-428, 966-989)

    @ViewBuilder
    private func artistContent(
        page: CatalogPage,
        fullWidth: CGFloat,
        safeTop: CGFloat,
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        switch artistSubMode {
        case .overview:
            VStack(alignment: .leading, spacing: 18) {
                fullBleedPosterHeader(
                    page: page,
                    fullWidth: fullWidth,
                    posterHeight: posterHeight,
                    pullStretch: pullStretch,
                    showSubtitle: false
                )

                // Horizontal 4-row multi-column hot tracks (`mobile.css` lines 416-427)
                if !hotArtistTracks.isEmpty {
                    artistHotTracksSection(page: page, fullWidth: fullWidth)
                }

                // Horizontal single-row releases rail ("发行作品")
                if let albums = page.albums, !albums.isEmpty {
                    artistReleasesRail(albums: albums, fullWidth: fullWidth)
                }
            }

        case .allSongs:
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(page.name)的歌曲")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                        .lineLimit(1)
                    Spacer()
                    Text("共 \(page.tracks.count) 首")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.8))
                }
                .padding(.horizontal, 18)
                .padding(.top, safeTop + 62)

                verticalTrackList(tracks: page.tracks, numbered: false, showCover: true, onDark: true)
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
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                        .lineLimit(1)
                    Spacer()
                    Text("共 \(albums.count) 张")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.8))
                }
                .padding(.horizontal, 18)
                .padding(.top, safeTop + 62)

                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(albums) { album in
                        releaseCard(album: album, cardWidth: nil)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func artistHotTracksSection(page: CatalogPage, fullWidth: CGFloat) -> some View {
        let hot = hotArtistTracks
        let rowCount = min(4, max(1, hot.count))
        let colCount = (hot.count + rowCount - 1) / rowCount
        let colWidth = min(fullWidth * 0.84, 356)

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(hasHotRanking ? "热门歌曲" : "曲库歌曲")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(hex: "#f3f6ff"))
                Spacer()
                if page.tracks.count > 0 {
                    Button {
                        withAnimation(.easeOut(duration: 0.24)) { artistSubMode = .allSongs }
                    } label: {
                        HStack(spacing: 3) {
                            Text("查看全部")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: "#c7daff"))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(0..<colCount, id: \.self) { col in
                        let start = col * rowCount
                        let end = min(hot.count, start + rowCount)
                        VStack(spacing: 0) {
                            ForEach(start..<end, id: \.self) { idx in
                                TrackRowView(
                                    track: hot[idx],
                                    indexNumber: nil,
                                    showCover: true,
                                    showDuration: false,
                                    onDarkSurface: true,
                                    onTap: {
                                        player.play(tracks: hot, startIndex: idx, openPlayer: true)
                                    },
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection
                                )
                            }
                        }
                        .frame(width: colWidth, alignment: .leading)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func artistReleasesRail(albums: [AlbumRef], fullWidth: CGFloat) -> some View {
        let tileWidth = max(128, min(fullWidth * 0.38, 178))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("发行作品")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color(hex: "#f3f6ff"))
                Spacer()
                if albums.count > 4 {
                    Button {
                        withAnimation(.easeOut(duration: 0.24)) { artistSubMode = .allAlbums }
                    } label: {
                        HStack(spacing: 3) {
                            Text("查看全部")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: "#c7daff"))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(albums.prefix(20)) { album in
                        releaseCard(album: album, cardWidth: tileWidth)
                    }
                }
                .padding(.horizontal, 18)
            }
        }
    }

    // MARK: - 2. Album Page (`DESIGN.md` line 97 & `mobile.css` lines 892-904, 966-979)

    private func albumContent(
        page: CatalogPage,
        fullWidth: CGFloat,
        posterHeight: CGFloat,
        pullStretch: CGFloat
    ) -> some View {
        let totalMs: Int64 = page.tracks.reduce(0) { $0 + max(0, $1.durationMs) }
        let mins = Int(totalMs / 60000)

        return VStack(alignment: .leading, spacing: 14) {
            fullBleedPosterHeader(
                page: page,
                fullWidth: fullWidth,
                posterHeight: posterHeight,
                pullStretch: pullStretch,
                showSubtitle: true
            )

            verticalTrackList(tracks: page.tracks, numbered: true, showCover: false, onDark: true)

            VStack(alignment: .leading, spacing: 3) {
                if let date = page.releaseDate, !date.isEmpty {
                    Text(date)
                }
                Text("\(page.tracks.count) 首歌曲 · 约 \(mins) 分钟")
            }
            .font(.system(size: 13))
            .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.72))
            .padding(.horizontal, 20)
            .padding(.top, 4)
        }
    }

    // MARK: - 3. Platform Playlist Page (`mobile.css` lines 551-593, 999-1008 & `DESIGN.md` line 98)

    private func playlistContent(page: CatalogPage, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        let cardSize = min(fullWidth - 36, 440)
        return VStack(alignment: .leading, spacing: 16) {
            // Centered 26pt rounded glass card with 54%->100% feathered cover (no 64pt play button!)
            ZStack(alignment: .bottom) {
                Color.clear
                    .frame(width: cardSize, height: cardSize)
                    .overlay {
                        if let hero = decodedHeroImage {
                            Image(uiImage: hero)
                                .resizable()
                                .scaledToFill()
                        } else {
                            CoverImage(url: heroImageURL, cornerRadius: 0)
                        }
                    }
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.54),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                VStack(spacing: 10) {
                    Text(page.name)
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.32), radius: 8, y: 2)

                    // Centered Info + Favorite glass discs (`mobile.css` line 590)
                    HStack(spacing: 14) {
                        if hasDescription(page) {
                            aboutCircleButton(onDark: true)
                        }
                        favoriteCircleButton(page: page, onDark: true)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .frame(width: cardSize, height: cardSize)
            .background(Color.white.opacity(0.10))
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.6)
            )
            .frame(maxWidth: .infinity)
            .padding(.top, safeTop + 60)

            // `共 xx 首` + frosted glass `▶ 播放` capsule bar (`mobile.css` lines 551-593)
            if !page.tracks.isEmpty {
                HStack {
                    Text("共 \(page.tracks.count) 首")
                        .font(.system(size: 14))
                        .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.84))

                    Spacer()

                    Button {
                        player.play(tracks: page.tracks, startIndex: 0, openPlayer: true)
                    } label: {
                        HStack(spacing: 6) {
                            WebPlayGlyph()
                                .fill(.white)
                                .frame(width: 15, height: 15)
                            Text("播放")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 15)
                        .frame(height: 36)
                        .background {
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Capsule().fill(Color(red: 19 / 255, green: 18 / 255, blue: 24 / 255).opacity(0.34))
                                )
                                .overlay(
                                    Capsule().strokeBorder(.white.opacity(0.34), lineWidth: 0.65)
                                )
                        }
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
            }

            verticalTrackList(tracks: page.tracks, numbered: false, showCover: true, onDark: true)
        }
    }

    // MARK: - 4. Chart Page (`mobile.css` lines 997-998 & `DESIGN.md` line 104)

    private func chartContent(page: CatalogPage, fullWidth: CGFloat, safeTop: CGFloat) -> some View {
        let coverSide = min(fullWidth * 0.51, 210)
        return VStack(alignment: .leading, spacing: 18) {
            VStack(spacing: 12) {
                CoverImage(url: heroImageURL, cornerRadius: 13)
                    .frame(width: coverSide, height: coverSide)
                    .shadow(color: .black.opacity(0.14), radius: 14, y: 6)

                Text(page.name)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)

                if let date = page.releaseDate, !date.isEmpty {
                    Text(date)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }

                // Info + 64pt Play (no favorite button for charts)
                HStack(spacing: 14) {
                    if hasDescription(page) {
                        aboutCircleButton(onDark: colorScheme == .dark)
                    } else {
                        Color.clear.frame(width: 52, height: 52)
                    }

                    playCircleButton(onDark: colorScheme == .dark)

                    Color.clear.frame(width: 52, height: 52)
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
            .background(
                EnjoyTheme.cardSurface(for: colorScheme),
                in: RoundedRectangle(cornerRadius: 26, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
            )
            .padding(.horizontal, 18)
            .padding(.top, safeTop + 60)

            verticalTrackList(tracks: page.tracks, numbered: true, showCover: true, onDark: false)
        }
    }

    // MARK: - Full-Bleed Pull-to-Zoom Poster Header (Artist & Album)

    private func fullBleedPosterHeader(
        page: CatalogPage,
        fullWidth: CGFloat,
        posterHeight: CGFloat,
        pullStretch: CGFloat,
        showSubtitle: Bool
    ) -> some View {
        let stretchedHeight = posterHeight + pullStretch
        return VStack(spacing: 10) {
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
                                Color(hex: page.coverStyle?.dark?.top ?? "#25293a")
                                    .overlay {
                                        if let hero = decodedHeroImage {
                                            Image(uiImage: hero)
                                                .resizable()
                                                .scaledToFill()
                                        } else if let url = heroImageURL {
                                            AsyncImage(url: url) { phase in
                                                if case .success(let img) = phase {
                                                    img.resizable().scaledToFill()
                                                }
                                            }
                                        }
                                    }
                                    .frame(width: fullWidth, height: stretchedHeight)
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

                VStack(spacing: 5) {
                    Text(page.name)
                        .font(.system(size: route.kind == "artist" ? 28 : 26, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.32), radius: 10, y: 2)

                    if showSubtitle {
                        HStack(spacing: 4) {
                            if let artists = page.artists, !artists.isEmpty {
                                ForEach(Array(artists.enumerated()), id: \.offset) { idx, artist in
                                    if idx > 0 {
                                        Text("/")
                                            .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.75))
                                    }
                                    if let aid = artist.id, !aid.isEmpty {
                                        Button(artist.name) {
                                            onOpenCollection(.artist(source: page.source, id: aid, title: artist.name))
                                        }
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(Color(hex: "#d4ddeb"))
                                        .buttonStyle(.plain)
                                    } else {
                                        Text(artist.name)
                                            .font(.system(size: 14))
                                            .foregroundStyle(Color(hex: "#d4ddeb"))
                                    }
                                }
                            }
                            if let date = page.releaseDate, !date.isEmpty {
                                if !(page.artists ?? []).isEmpty {
                                    Text("·")
                                        .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.75))
                                }
                                Text(String(date.prefix(4)))
                                    .font(.system(size: 14))
                                    .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.86))
                            }
                        }
                        .lineLimit(1)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 4)
            }
            .frame(width: fullWidth, height: posterHeight)

            // Centered 52 / 64 / 52 action row (`DESIGN.md` line 104 & `mobile.css` lines 412-414)
            HStack(spacing: 12) {
                if hasDescription(page) {
                    aboutCircleButton(onDark: true)
                } else {
                    Color.clear.frame(width: 52, height: 52)
                }

                playCircleButton(onDark: true)

                favoriteCircleButton(page: page, onDark: true)
            }
        }
    }

    // MARK: - Shared Action Buttons & Lists

    private func hasDescription(_ page: CatalogPage) -> Bool {
        !(page.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func aboutCircleButton(onDark: Bool) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.24)) { showDescription = true }
        } label: {
            Image(systemName: "info")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(onDark ? .white : .primary)
                .frame(width: 44, height: 44)
                .modifier(PlayerGlassDisc(isLightTone: !onDark))
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("查看简介")
    }

    private func playCircleButton(onDark: Bool) -> some View {
        Button {
            guard !primaryPlayTracks.isEmpty else { return }
            player.play(tracks: primaryPlayTracks, startIndex: 0, openPlayer: true)
        } label: {
            WebPlayGlyph()
                .fill(onDark ? Color(hex: "#171c2b") : EnjoyTheme.pageBase(for: colorScheme))
                .frame(width: 28, height: 28)
                .offset(x: 2)
                .frame(width: 64, height: 64)
                .background(onDark ? Color.white : Color.primary, in: Circle())
                .shadow(color: .black.opacity(0.22), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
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
            Image(systemName: isSaved ? "heart.fill" : "heart")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isSaved ? EnjoyTheme.favoriteRed : (onDark ? .white : .primary))
                .frame(width: 44, height: 44)
                .modifier(PlayerGlassDisc(isLightTone: !onDark))
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isSaved ? "取消收藏" : "收藏")
    }

    private func verticalTrackList(
        tracks: [Track],
        numbered: Bool,
        showCover: Bool,
        onDark: Bool
    ) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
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
                    onOpenCollection: onOpenCollection
                )
            }
        }
        .padding(.horizontal, 18)
    }

    private func releaseCard(album: AlbumRef, cardWidth: CGFloat?) -> some View {
        Button {
            onOpenCollection(.album(source: album.source ?? route.source, id: album.id, title: album.name))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 11)
                    .aspectRatio(1, contentMode: .fit)
                Text(album.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 2)
                if let date = album.releaseDate, !date.isEmpty {
                    Text(String(date.prefix(4)))
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#e0e0e5").opacity(0.78))
                        .lineLimit(1)
                        .padding(.horizontal, 2)
                }
            }
            .frame(width: cardWidth, alignment: .leading)
            .padding(6)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#14141a").opacity(0.22), Color(hex: "#0d0d14").opacity(0.46)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Data Loading

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let loaded = try await APIClient.shared.fetchCatalog(kind: route.kind, source: route.source, id: route.id)
            page = loaded
            decodedTexture = decodeCSSDataURLImage(loaded.coverStyle?.classic?.dark?.background)
            if let imgURL = heroImageURL {
                Task { @MainActor in
                    if let (data, _) = try? await URLSession.shared.data(from: imgURL),
                       let image = UIImage(data: data) {
                        decodedHeroImage = image
                    }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct CollectionScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct CollectionDescriptionSheet: View {
    let title: String
    let text: String
    let coverImage: UIImage?
    let onClose: () -> Void

    var body: some View {
        PlayerFrostedSheetContainer(coverImage: coverImage, onClose: onClose) {
            VStack(spacing: 0) {
                HStack {
                    Text("简介")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    PlayerSheetCloseButton(action: onClose)
                }
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .padding(.top, 12)
                .padding(.bottom, 6)

                ScrollView {
                    Text(text)
                        .font(.system(size: 14.5))
                        .lineSpacing(6)
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 20)
                }
                .frame(maxHeight: 420)
            }
        }
    }
}
