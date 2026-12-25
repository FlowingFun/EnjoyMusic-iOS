import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    var onOpenSettings: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var home: HomeResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if isLoading && home == nil {
                    VStack(spacing: 14) {
                        AudioWaveView(color: .accentColor, height: 22)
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
            .padding(.top, 8)
            .padding(.bottom, player.currentTrack != nil ? 104 : 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("精选")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: onOpenSettings) {
                    if let img = account.avatarImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 34, height: 34)
                            .clipShape(Circle())
                    } else {
                        Text(account.user?.initial ?? "乐")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 34, height: 34)
                            .background(Color.accentColor.opacity(0.15), in: Circle())
                    }
                }
                .accessibilityLabel("打开设置")
            }
        }
        .refreshable {
            await load()
        }
        .task {
            if home == nil {
                await load()
            }
        }
    }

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
                                .frame(width: 280, height: 280)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(album.name)
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(2)
                                Text(album.artist)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.white.opacity(0.88))
                                    .lineLimit(1)
                            }
                            .frame(width: 280, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(.ultraThinMaterial.opacity(0.88))
                            .background(Color.black.opacity(0.32))
                        }
                        .frame(width: 280, height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 5)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        let columnCount = (tracks.count + 1) / 2
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐歌曲")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<columnCount, id: \.self) { col in
                        VStack(spacing: 12) {
                            let topIdx = col * 2
                            if topIdx < tracks.count {
                                recommendedTrackCard(tracks[topIdx], allTracks: tracks, index: topIdx)
                            }
                            let bottomIdx = topIdx + 1
                            if bottomIdx < tracks.count {
                                recommendedTrackCard(tracks[bottomIdx], allTracks: tracks, index: bottomIdx)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private func recommendedTrackCard(_ track: Track, allTracks: [Track], index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                player.play(tracks: allTracks, startIndex: index, openPlayer: true)
            } label: {
                CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12)
                    .frame(width: 146, height: 146)
            }
            .buttonStyle(.plain)

            Text(track.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(player.currentTrack?.id == track.id ? Color.accentColor : .primary)
                .lineLimit(1)

            HStack(spacing: 4) {
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let albumId = track.resolvedAlbumId {
                    Button {
                        onOpenCollection(.album(source: track.catalogSource, id: albumId, title: track.album))
                    } label: {
                        Image(systemName: "square.stack")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 146, alignment: .leading)
        .padding(6)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
        }
    }

    @ViewBuilder
    private func playlistsSection(_ playlists: [PlaylistSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("推荐歌单")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 12)
                                    .frame(width: 146, height: 146)
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                    .frame(width: 146, height: 38, alignment: .topLeading)
                            }
                            .frame(width: 146, alignment: .leading)
                            .padding(6)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
