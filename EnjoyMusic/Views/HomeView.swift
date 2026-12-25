import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onOpenSettings: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var home: HomeResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        GeometryReader { geo in
            let featuredSide = min(max(290, geo.size.width - 34), 360)
            ZStack {
                EnjoyPageBackground(accent: accentColor)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                    // Header: "精选" title and user avatar strictly centered on the exact same row (aligned with Web mobile)
                    HStack(alignment: .center) {
                        Text("精选")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(.primary)
                        Spacer()
                        Button(action: onOpenSettings) {
                            if let img = account.avatarImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 34, height: 34)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle().strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.75)
                                    )
                            } else {
                                Text(account.user?.initial ?? "乐")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(accentColor)
                                    .frame(width: 34, height: 34)
                                    .background(accentColor.opacity(0.16), in: Circle())
                            }
                        }
                        .buttonStyle(.plain)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .accessibilityLabel("打开设置")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    if isLoading && home == nil {
                        VStack(spacing: 14) {
                            AudioWaveView(color: accentColor, height: 22)
                            Text("正在为你挑歌…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 110)
                    } else if let errorMessage, home == nil {
                        ContentUnavailableView {
                            Label("首页加载失败", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text(errorMessage)
                        } actions: {
                            Button("重试") { Task { await load() } }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 80)
                    } else if let home {
                        if !home.featuredAlbums.isEmpty {
                            featuredSection(home.featuredAlbums, cardSide: featuredSide)
                        }
                        if !home.tracks.isEmpty {
                            recommendedTracksSection(home.tracks)
                        }
                        if !home.playlists.isEmpty {
                            playlistsSection(home.playlists)
                        }
                    }
                    }
                    .padding(.bottom, player.currentTrack != nil ? 152 : 86)
                }
                .refreshable {
                    await load()
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if home == nil {
                await load()
            }
        }
    }

    // MARK: - Featured Albums (Hero Square Cards with Glass Caption Band)

    @ViewBuilder
    private func featuredSection(_ albums: [FeaturedAlbum], cardSide: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 12) {
                ForEach(albums) { album in
                    Button {
                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            CoverImage(url: URL(string: album.coverUrl), cornerRadius: 16)
                                .frame(width: cardSide, height: cardSide)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.name)
                                    .font(.system(size: 21, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(album.artist)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.90))
                                    .lineLimit(1)
                            }
                            .frame(width: cardSide, alignment: .leading)
                            .padding(.horizontal, 20)
                            .padding(.top, 12)
                            .padding(.bottom, 14)
                            .background {
                                Rectangle()
                                    .fill(.ultraThinMaterial)
                                    .overlay(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 8 / 255, green: 8 / 255, blue: 10 / 255).opacity(0.68),
                                                Color(red: 8 / 255, green: 8 / 255, blue: 10 / 255).opacity(0.34),
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                            }
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(.white.opacity(0.20))
                                    .frame(height: 0.5)
                            }
                        }
                        .frame(width: cardSide, height: cardSide)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.30 : 0.10), radius: 12, y: 6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
        }
    }

    // MARK: - Recommended Tracks (Frameless Editorial Covers, 2-Row Columns)

    @ViewBuilder
    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        let columnCount = (tracks.count + 1) / 2
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐歌曲")
                .font(.system(size: 18, weight: .bold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<columnCount, id: \.self) { col in
                        VStack(spacing: 14) {
                            let topIdx = col * 2
                            if topIdx < tracks.count {
                                recommendedTrackItem(tracks[topIdx], allTracks: tracks, index: topIdx)
                            }
                            let bottomIdx = topIdx + 1
                            if bottomIdx < tracks.count {
                                recommendedTrackItem(tracks[bottomIdx], allTracks: tracks, index: bottomIdx)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func recommendedTrackItem(_ track: Track, allTracks: [Track], index: Int) -> some View {
        let isCurrent = player.currentTrack?.id == track.id
        Button {
            player.play(tracks: allTracks, startIndex: index, openPlayer: true)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    CoverImage(url: track.thumbnailCoverURL, cornerRadius: 11)
                        .frame(width: 144, height: 144)
                    if isCurrent && player.isPlaying {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(.black.opacity(0.36))
                            .frame(width: 144, height: 144)
                        AudioWaveView(color: .white, height: 22)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isCurrent ? accentColor : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 3)
                .frame(width: 144, alignment: .leading)
            }
            .padding(6)
            .background(
                EnjoyTheme.cardSurface(for: colorScheme),
                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.04), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                player.addNext(track)
            } label: { Label("下一首播放", systemImage: "text.insert") }
            Button {
                Task { await account.toggleFavorite(track) }
            } label: {
                Label(account.isFavorite(track) ? "取消收藏" : "收藏歌曲", systemImage: account.isFavorite(track) ? "heart.slash" : "heart")
            }
            Button {
                onAddToPlaylist(track)
            } label: { Label("加入歌单", systemImage: "text.badge.plus") }
            if let albumId = track.resolvedAlbumId {
                Button {
                    onOpenCollection(.album(source: track.catalogSource, id: albumId, title: track.album))
                } label: { Label("查看专辑", systemImage: "square.stack") }
            }
        }
    }

    // MARK: - Recommended Playlists (Frameless Covers, Clean 2-Line Titles)

    @ViewBuilder
    private func playlistsSection(_ playlists: [PlaylistSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐歌单")
                .font(.system(size: 18, weight: .bold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 11)
                                    .frame(width: 144, height: 144)
                                Text(item.name)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .padding(.horizontal, 3)
                                    .frame(width: 144, height: 38, alignment: .topLeading)
                            }
                            .padding(6)
                            .background(
                                EnjoyTheme.cardSurface(for: colorScheme),
                                in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                            )
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.04), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            home = try await APIClient.shared.fetchHome()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
