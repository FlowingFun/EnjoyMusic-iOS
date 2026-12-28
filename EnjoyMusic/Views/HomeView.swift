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

    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        GeometryReader { geo in
            let featuredSide = min(max(1, geo.size.width - 2 * EnjoyLayout.margin), 460)
            ZStack {
                EnjoyPageBackground()

                WaveRefreshScrollView(onRefresh: { await load() }) {
                    // Keep the four shelves and their horizontal positions mounted.
                    // Each shelf still creates only the cards near its viewport.
                    VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                        PageHeading(tab: .home, onOpenProfile: onOpenProfile)

                        if page == nil && errorMessage == nil {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.primary.opacity(0.07))
                                .frame(width: featuredSide, height: featuredSide)
                                .padding(.horizontal, EnjoyLayout.margin)
                                .accessibilityHidden(true)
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
                                featuredSection(home.featuredAlbums, cardSide: featuredSide)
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

    private func featuredSection(_ albums: [FeaturedAlbum], cardSide: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: EnjoyLayout.margin) {
                ForEach(albums) { album in
                    Button { open(album) } label: {
                        CoverImage(url: URL(string: album.coverUrl), cornerRadius: 0, side: cardSide,
                                   requestPixels: ArtworkSizing.posterPixels)
                            .overlay(alignment: .bottomLeading) { featuredCaption(album) }
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    .buttonStyle(EnjoyPressStyle())
                    .accessibilityLabel([album.name, album.artist].filter { !$0.isEmpty }.joined(separator: "，"))
                    .accessibilityHint("打开专辑")
                    .task(id: album.coverUrl) {
                        if album.id == albums.first?.id {
                            try? await Task.sleep(for: .milliseconds(400))
                            guard !Task.isCancelled else { return }
                            await CatalogCache.shared.warm(.album(source: album.source, id: album.id, title: album.name))
                        }
                        // Warm only the adjacent poster when the user pauses on a card.
                        guard let index = albums.firstIndex(where: { $0.id == album.id }),
                              index + 1 < albums.count,
                              let next = URL(string: albums[index + 1].coverUrl) else { return }
                        try? await Task.sleep(for: .milliseconds(180))
                        guard !Task.isCancelled else { return }
                        _ = await ArtworkStore.shared.image(next)
                    }
                }
            }
            .scrollTargetLayout()
        }
        .frame(height: cardSide)
        .contentMargins(.horizontal, EnjoyLayout.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }

    private func open(_ album: FeaturedAlbum) {
        onOpenCollection(.album(source: album.source, id: album.id, title: album.name, cover: album.coverUrl))
    }

    private func featuredCaption(_ album: FeaturedAlbum) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(album.name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
            if !album.artist.isEmpty {
                Text(album.artist)
                    .font(EnjoyType.row)
                    .foregroundStyle(.white.opacity(0.86))
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.leading)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(LinearGradient(colors: [.black.opacity(0.32), .black.opacity(0.12)],
                                   startPoint: .leading, endPoint: .trailing))
        .enjoyGlass(cornerRadius: 0)
        .overlay(alignment: .top) {
            Rectangle().fill(.white.opacity(0.2)).frame(height: 0.5)
        }
        .environment(\.colorScheme, .dark)
    }

    private var recentSection: some View {
        let recent = account.recent
        return VStack(alignment: .leading, spacing: 12) {
            ShelfHeading(title: "最近播放", symbol: "clock.arrow.circlepath").padding(.horizontal, EnjoyLayout.margin)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<min(12, recent.count), id: \.self) { index in
                        let track = recent[index]
                        Button { player.play(tracks: recent, startIndex: index, openPlayer: true) } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12, side: 112)
                                Text(track.title).font(EnjoyType.caption).lineLimit(1)
                            }
                            .frame(width: 112, alignment: .leading)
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
                ShelfHeading(title: "为你推荐", symbol: "sparkles")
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
            ShelfHeading(title: "推荐歌单", symbol: "music.note.list").padding(.horizontal, EnjoyLayout.margin)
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
