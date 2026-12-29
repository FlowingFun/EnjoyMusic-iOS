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
            let width = max(1, geo.size.width)
            let height = min(width * 1.02, max(246, geo.size.height * 0.69), 560)
            let top = geo.safeAreaInsets.top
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
                                featuredSection(home.featuredAlbums, width: width, height: height, top: top)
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
            // Soften lettering beneath the status icons, never the whole sleeve.
            Rectangle().fill(.ultraThinMaterial)
                .frame(height: top + 34)
                .mask(LinearGradient(stops: [
                    .init(color: .black.opacity(0.85), location: 0),
                    .init(color: .black.opacity(0.72), location: 0.54),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
        }
    }

    private func featuredSection(_ albums: [FeaturedAlbum], width: CGFloat, height: CGFloat, top: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 0) {
                ForEach(albums) { album in
                    Button { open(album) } label: {
                        Color.clear.frame(width: width, height: height)
                            .overlay {
                                CoverImage(url: URL(string: album.coverUrl), cornerRadius: 0, side: width,
                                           requestPixels: ArtworkSizing.homeCoverPixels)
                                    .scaleEffect(max(1.04, height / width))
                            }
                            .clipped()
                            .overlay {
                                LinearGradient(stops: [
                                    .init(color: .black.opacity(0.54), location: 0),
                                    .init(color: .clear, location: 0.39),
                                    .init(color: .clear, location: 0.58),
                                    .init(color: .black.opacity(0.48), location: 1)
                                ], startPoint: .top, endPoint: .bottom)
                            }
                            .overlay(alignment: .bottom) {
                                HStack(alignment: .bottom, spacing: 10) {
                                    featuredCaption(album)
                                    Spacer(minLength: 0)
                                    if albums.count > 1 {
                                        let index = albums.firstIndex(where: { $0.id == album.id }) ?? 0
                                        let start = min(max(0, index - 3), max(0, albums.count - 7))
                                        HStack(spacing: 4) {
                                            ForEach(start..<min(start + 7, albums.count), id: \.self) { i in
                                                Capsule().fill(.white.opacity(i == index ? 1 : 0.48))
                                                    .frame(width: i == index ? 15 : 5, height: 5)
                                            }
                                        }.padding(.bottom, 9).accessibilityHidden(true)
                                    }
                                }.padding(EnjoyLayout.margin)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(HeroPress())
                    .accessibilityLabel([album.name, album.artist].filter { !$0.isEmpty }.joined(separator: "，"))
                    .accessibilityHint("打开专辑")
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
        .overlay(alignment: .top) { heroHeader(top) }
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
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 20))
        .enjoyGlass(cornerRadius: 20)
        .environment(\.colorScheme, .dark)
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
