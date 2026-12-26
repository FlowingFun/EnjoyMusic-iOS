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
            let featuredSide = min(max(1, geo.size.width - 56), 366)
            ZStack {
                EnjoyPageBackground(accent: accentColor)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        HStack {
                            PageHeading(title: "今日精选", accent: accentColor)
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
                        .padding(.horizontal, 20)
                        .padding(.top, 12)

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

    private func featuredSection(_ albums: [FeaturedAlbum], cardSide: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 14) {
                ForEach(albums) { album in
                    Button {
                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
                    } label: {
                        CoverImage(url: URL(string: album.coverUrl), cornerRadius: 30)
                            .frame(width: cardSide, height: cardSide)
                            .overlay(alignment: .bottom) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(album.name).font(.title3.bold()).lineLimit(1)
                                        Text(album.artist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "arrow.up.right").font(.headline)
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 13)
                                .enjoyGlass(cornerRadius: 21, interactive: true)
                                .padding(11)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }

    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("为你推荐").font(.title2.bold())
                Spacer()
                Button {
                    player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                } label: {
                    Label("全部播放", systemImage: "play.fill")
                        .font(.subheadline.bold())
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(accentColor.opacity(0.09), in: Capsule())
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(0..<((tracks.count + 2) / 3), id: \.self) { group in
                        VStack(spacing: 2) {
                            ForEach(group * 3..<min(group * 3 + 3, tracks.count), id: \.self) { index in
                                TrackRowView(track: tracks[index], showDuration: false, onTap: {
                                    player.play(tracks: tracks, startIndex: index, openPlayer: true)
                                }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                            }
                        }
                        .containerRelativeFrame(.horizontal) { length, _ in min(length, 420) }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    private func playlistsSection(_ playlists: [PlaylistSummary]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("推荐歌单").font(.title2.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(playlists) { item in
                        Button {
                            onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 20)
                                    .frame(width: 158, height: 158)
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 158, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 20)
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
