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
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 28) {
                // Header: "精选" title and user avatar strictly centered on the exact same row
                HStack(alignment: .center) {
                    Text("精选")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Button(action: onOpenSettings) {
                        if let img = account.avatarImage {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 36, height: 36)
                                .clipShape(Circle())
                                .overlay(
                                    Circle().strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.75)
                                )
                        } else {
                            Text(account.user?.initial ?? "乐")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(accentColor)
                                .frame(width: 36, height: 36)
                                .background(accentColor.opacity(0.16), in: Circle())
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                    .accessibilityLabel("打开设置")
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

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
                        featuredSection(home.featuredAlbums)
                    }
                    if !home.tracks.isEmpty {
                        recommendedTracksSection(home.tracks)
                    }
                    if !home.playlists.isEmpty {
                        playlistsSection(home.playlists)
                    }
                }
            }
            .padding(.bottom, player.currentTrack != nil ? 108 : 32)
        }
        .background {
            EnjoyPageBackground(accent: accentColor)
        }
        .toolbar(.hidden, for: .navigationBar)
        .refreshable {
            await load()
        }
        .task {
            if home == nil {
                await load()
            }
        }
    }

    // MARK: - Featured Albums (Hero Square Cards with Glass Caption Band)

    @ViewBuilder
    private func featuredSection(_ albums: [FeaturedAlbum]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) {
                ForEach(albums) { album in
                    Button {
                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
                    } label: {
                        ZStack(alignment: .bottomLeading) {
                            CoverImage(url: URL(string: album.coverUrl), cornerRadius: 18)
                                .frame(width: 304, height: 304)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.name)
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(album.artist)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.84))
                                    .lineLimit(1)
                            }
                            .frame(width: 304, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                            .background {
                                Rectangle()
                                    .fill(.ultraThinMaterial)
                                    .overlay(
                                        LinearGradient(
                                            colors: [.black.opacity(0.18), .black.opacity(0.46)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                            }
                            .overlay(alignment: .top) {
                                Rectangle()
                                    .fill(.white.opacity(0.28))
                                    .frame(height: 0.5)
                            }
                        }
                        .frame(width: 304, height: 304)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(.white.opacity(colorScheme == .dark ? 0.12 : 0.25), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.34 : 0.14), radius: 14, y: 7)
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .scrollTargetBehavior(.viewAligned)
    }

    // MARK: - Recommended Tracks (Frameless Editorial Covers, 2-Row Columns)

    @ViewBuilder
    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        let columnCount = (tracks.count + 1) / 2
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐歌曲")
                .font(.system(size: 21, weight: .bold))
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(0..<columnCount, id: \.self) { col in
                        VStack(spacing: 16) {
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
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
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
                    CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12)
                        .frame(width: 148, height: 148)
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 8, y: 4)
                    if isCurrent && player.isPlaying {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.black.opacity(0.36))
                            .frame(width: 148, height: 148)
                        AudioWaveView(color: .white, height: 22)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(track.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(isCurrent ? accentColor : .primary)
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(width: 148, alignment: .leading)
            }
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
                .font(.system(size: 21, weight: .bold))
                .padding(.horizontal, 20)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 12)
                                    .frame(width: 152, height: 152)
                                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.28 : 0.10), radius: 8, y: 4)
                                Text(item.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 152, height: 38, alignment: .topLeading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollTargetBehavior(.viewAligned)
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
