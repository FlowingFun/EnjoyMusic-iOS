import SwiftUI

/// Matches Web App mobile immersive collection page (`frontend/mobile.css` lines 405-428, 826-905):
/// Edge-to-edge top square poster fading smoothly from 79% -> 99% into full-page blurred artwork,
/// floating 36pt glass back button, centered title/artists/meta, 52/64/52 circular action row,
/// and borderless track list + dark glass release cards directly on the immersive canvas.
struct CollectionDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    let route: CollectionRoute
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var page: CatalogPage?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showAllArtistTracks = false
    @State private var showDescription = false

    private var heroImageURL: URL? {
        if route.kind == "artist", let banner = page?.bannerUrl, !banner.isEmpty {
            return URL(string: banner)
        }
        return page?.coverUrl.flatMap(URL.init)
    }

    private var backdropTopColor: Color {
        if let hex = page?.coverStyle?.dark?.top {
            return Color(hex: hex)
        }
        return Color(hex: "#25293a")
    }

    private var backdropBottomColor: Color {
        if let hex = page?.coverStyle?.dark?.bottom {
            return Color(hex: hex)
        }
        return Color(hex: "#191b23")
    }

    private var displayedTracks: [Track] {
        guard let page else { return [] }
        if route.kind == "artist" && !showAllArtistTracks,
           let hotIds = page.hotTrackIds, !hotIds.isEmpty {
            let byId = Dictionary(page.tracks.map { ($0.trackId, $0) }, uniquingKeysWith: { first, _ in first })
            let hot = hotIds.compactMap { byId[$0] }
            if !hot.isEmpty { return Array(hot.prefix(12)) }
        }
        return page.tracks
    }

    private var isSaved: Bool {
        account.isCollectionSaved(kind: route.kind, source: route.source, id: route.id)
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(proxy.size.width, 320)
            let posterHeight = min(fullWidth, 430)

            ZStack(alignment: .topLeading) {
                immersiveBackdrop

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        if isLoading && page == nil {
                            VStack(spacing: 14) {
                                AudioWaveView(color: .white, height: 22)
                                Text("正在加载…")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.75))
                            }
                            .frame(width: fullWidth)
                            .padding(.top, 200)
                        } else if let errorMessage, page == nil {
                            ContentUnavailableView {
                                Label("加载失败", systemImage: "exclamationmark.triangle")
                            } description: {
                                Text(errorMessage)
                            } actions: {
                                Button("重试") { Task { await load() } }
                                    .buttonStyle(.borderedProminent)
                            }
                            .frame(width: fullWidth)
                            .padding(.top, 140)
                        } else if let page {
                            immersiveHeader(page, width: fullWidth, posterHeight: posterHeight)
                            tracksSection(page)
                            if let albums = page.albums, !albums.isEmpty {
                                releasesSection(albums)
                            }
                        }
                    }
                    .frame(width: fullWidth, alignment: .leading)
                    .padding(.bottom, player.currentTrack != nil ? 112 : 40)
                }
                .ignoresSafeArea(edges: .top)

                // Floating 36pt glass back button (46x46 hit area) matching `#collection-back`
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .enjoyGlassCircle()
                        .frame(width: 46, height: 46)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 12)
                .padding(.top, 4)
                .accessibilityLabel("返回")
            }
        }
        .preferredColorScheme(.dark)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showDescription) {
            NavigationStack {
                ScrollView {
                    Text(page?.description ?? "暂无简介")
                        .font(.body)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
                .navigationTitle(page?.name ?? "简介")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { showDescription = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .task {
            await load()
        }
    }

    private var immersiveBackdrop: some View {
        LinearGradient(
            colors: [backdropTopColor, backdropBottomColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay {
            if let url = heroImageURL {
                AsyncImage(url: url) { phase in
                    if case .success(let img) = phase {
                        img
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 48)
                            .saturation(1.25)
                            .opacity(0.45)
                    }
                }
            }
        }
        .overlay {
            LinearGradient(
                colors: [.black.opacity(0.10), .black.opacity(0.36), .black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipped()
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func immersiveHeader(_ page: CatalogPage, width: CGFloat, posterHeight: CGFloat) -> some View {
        VStack(spacing: 12) {
            // Top edge-to-edge poster fading from 79% to 99% (DESIGN.md line 133)
            ZStack(alignment: .bottom) {
                Color(hex: page.coverStyle?.dark?.top ?? "#25293a")
                    .frame(width: width, height: posterHeight)
                    .overlay {
                        if let url = heroImageURL {
                            AsyncImage(url: url) { phase in
                                if case .success(let img) = phase {
                                    img
                                        .resizable()
                                        .scaledToFill()
                                }
                            }
                        }
                    }
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.76),
                                .init(color: .black.opacity(0.48), location: 0.90),
                                .init(color: .clear, location: 0.99),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                VStack(spacing: 5) {
                    Text(page.name)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 2)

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
                                .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.85))
                        }
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 6)
            }
            .frame(width: width, height: posterHeight)

            // Action row matching `.collection-actions`: 52 / 64 / 52 centered
            HStack(spacing: 14) {
                if let desc = page.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        showDescription = true
                    } label: {
                        Image(systemName: "info")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .enjoyGlassCircle()
                            .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看简介")
                } else {
                    Color.clear.frame(width: 52, height: 52)
                }

                Button {
                    guard !displayedTracks.isEmpty else { return }
                    player.play(tracks: displayedTracks, startIndex: 0, openPlayer: true)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.black)
                        .offset(x: 2)
                        .frame(width: 64, height: 64)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.24), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .disabled(displayedTracks.isEmpty)
                .accessibilityLabel("播放全部")

                if route.kind != "chart" {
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
                            .foregroundStyle(isSaved ? EnjoyTheme.favoriteRed : .white)
                            .frame(width: 44, height: 44)
                            .enjoyGlassCircle()
                            .frame(width: 52, height: 52)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSaved ? "取消收藏" : "收藏")
                } else {
                    Color.clear.frame(width: 52, height: 52)
                }
            }
        }
    }

    @ViewBuilder
    private func tracksSection(_ page: CatalogPage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if route.kind == "artist" {
                HStack {
                    Text(!showAllArtistTracks && !(page.hotTrackIds ?? []).isEmpty ? "热门歌曲" : "曲库歌曲")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color(hex: "#f3f6ff"))
                    Spacer()
                    if page.tracks.count > displayedTracks.count {
                        Button(showAllArtistTracks ? "只看热门" : "查看全部") {
                            withAnimation { showAllArtistTracks.toggle() }
                        }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Color(hex: "#c7daff"))
                    }
                }
                .padding(.horizontal, 18)
            }

            LazyVStack(spacing: 0) {
                ForEach(Array(displayedTracks.enumerated()), id: \.element.id) { idx, track in
                    TrackRowView(
                        track: track,
                        indexNumber: (route.kind == "album" || route.kind == "chart") ? (idx + 1) : nil,
                        showCover: route.kind != "album",
                        onDarkSurface: true,
                        onTap: {
                            player.play(tracks: displayedTracks, startIndex: idx, openPlayer: true)
                        },
                        onAddToPlaylist: onAddToPlaylist,
                        onOpenCollection: onOpenCollection
                    )
                    if idx < displayedTracks.count - 1 {
                        Divider()
                            .overlay(Color(hex: "#d5e3ff").opacity(0.14))
                            .padding(.leading, route.kind == "album" ? 36 : 52)
                    }
                }
            }
            .padding(.horizontal, 18)

            // Footer meta for album (DESIGN.md line 97: release date & track count at bottom of list)
            if route.kind == "album" {
                let totalMs: Int64 = page.tracks.reduce(0) { $0 + max(0, $1.durationMs) }
                let mins = Int(totalMs / 60000)
                VStack(alignment: .leading, spacing: 3) {
                    if let date = page.releaseDate, !date.isEmpty {
                        Text(date)
                    }
                    Text("\(page.tracks.count) 首歌曲 · 约 \(mins) 分钟")
                }
                .font(.system(size: 13))
                .foregroundStyle(Color(hex: "#d4ddeb").opacity(0.68))
                .padding(.horizontal, 18)
                .padding(.top, 10)
            }
        }
    }

    @ViewBuilder
    private func releasesSection(_ albums: [AlbumRef]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("专辑与发行")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(Color(hex: "#f3f6ff"))
                .padding(.horizontal, 18)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(albums) { album in
                        Button {
                            onOpenCollection(.album(source: album.source ?? route.source, id: album.id, title: album.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 11)
                                    .frame(width: 136, height: 136)
                                Text(album.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 2)
                                if let date = album.releaseDate, !date.isEmpty {
                                    Text(date)
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color(hex: "#e0e0e5").opacity(0.76))
                                        .lineLimit(1)
                                        .padding(.horizontal, 2)
                                }
                            }
                            .frame(width: 136, alignment: .leading)
                            .padding(6)
                            .background(
                                LinearGradient(
                                    colors: [Color(hex: "#14141a").opacity(0.24), Color(hex: "#0d0d14").opacity(0.50)],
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
                }
                .padding(.horizontal, 18)
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            page = try await APIClient.shared.fetchCatalog(kind: route.kind, source: route.source, id: route.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
