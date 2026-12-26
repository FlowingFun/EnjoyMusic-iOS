import SwiftUI

struct HomeView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    @State var home: HomeResponse? = nil
    var onOpenProfile: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var openingAlbum: String?
    @State private var isLoading = false
    @State private var recommendationPage: Int? = 0
    @State private var errorMessage: String?

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        GeometryReader { geo in
            let featuredSide = min(max(1, geo.size.width - 44), 460)
            ZStack {
                EnjoyPageBackground()

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 24) {
                        HStack {
                            BrandMark(side: 29)
                                .accessibilityLabel("轻柠音乐")
                                .accessibilityAddTraits(.isHeader)
                            Spacer()
                            Button(action: onOpenProfile) {
                                AccountAvatar(side: 36)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("个人设置")
                        }
                        .padding(.leading, 22)
                        .padding(.trailing, 18)
                        .padding(.top, 6)
                        .padding(.bottom, -6)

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
                    .padding(.bottom, 32)
                }
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .refreshable {
                    await load()
                }
            }
        }
        .onDisappear { openingAlbum = nil }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if home == nil {
                await load()
            }
        }
    }

    private func featuredSection(_ albums: [FeaturedAlbum], cardSide: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 22) {
                ForEach(albums) { album in
                    VStack(spacing: 8) {
                        Button { open(album) } label: {
                            CoverImage(url: URL(string: album.coverUrl), cornerRadius: 18)
                                .frame(width: cardSide, height: cardSide)
                        }
                        .accessibilityLabel("查看专辑，\(album.name)")
                        HStack {
                            Button { open(album) } label: {
                                ViewThatFits(in: .horizontal) {
                                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                                        Text(album.name).font(EnjoyType.section)
                                        if !album.artist.isEmpty {
                                            Text("·").accessibilityHidden(true)
                                            Text(album.artist)
                                                .font(EnjoyType.row)
                                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                        }
                                    }
                                    .fixedSize(horizontal: true, vertical: false)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(album.name).font(EnjoyType.section).lineLimit(2)
                                        Text(album.artist).font(EnjoyType.metadata).lineLimit(1)
                                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                    }
                                    .multilineTextAlignment(.leading)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            Button {
                                openingAlbum = album.id
                                Task { await play(album) }
                            } label: {
                                Group {
                                    if openingAlbum == album.id {
                                        AudioWaveView(color: accentColor, height: 15)
                                    } else {
                                        Image(systemName: "play.fill")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(accentColor)
                                    }
                                }
                                .frame(width: 36, height: 36)
                                .enjoyGlass(cornerRadius: 18, interactive: true)
                                .frame(width: 44, height: 44)
                                .contentShape(Circle())
                            }
                            .disabled(openingAlbum != nil)
                            .accessibilityLabel("播放专辑，\(album.name)")
                        }
                    }
                    .buttonStyle(.plain)
                    .frame(width: cardSide)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, 22, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }

    private func open(_ album: FeaturedAlbum) {
        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
    }

    private func play(_ album: FeaturedAlbum) async {
        defer { openingAlbum = nil }
        do {
            let page = try await APIClient.shared.fetchCatalog(kind: "album", source: album.source, id: album.id)
            guard !Task.isCancelled, openingAlbum == album.id else { return }
            guard !page.tracks.isEmpty else {
                account.showToast("专辑暂无可播放歌曲")
                return
            }
            player.play(tracks: page.tracks, startIndex: 0, openPlayer: true)
        } catch {
            if openingAlbum == album.id { account.showToast(error.localizedDescription) }
        }
    }

    private var recentSection: some View {
        let recent = account.recent
        return VStack(alignment: .leading, spacing: 12) {
            shelfTitle("最近播放").padding(.horizontal, 22)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(0..<min(12, recent.count), id: \.self) { index in
                        let track = recent[index]
                        Button { player.play(tracks: recent, startIndex: index, openPlayer: true) } label: {
                            VStack(alignment: .leading, spacing: 9) {
                                CoverImage(url: track.resolvedCoverURL, cornerRadius: 12)
                                    .frame(width: 112, height: 112)
                                Text(track.title).font(EnjoyType.caption).lineLimit(1)
                            }
                            .frame(width: 112, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 22)
            }
        }
    }

    private func shelfTitle(_ title: String) -> some View {
        Text(title)
            .font(EnjoyType.section)
            .accessibilityAddTraits(.isHeader)
    }

    private func recommendedTracksSection(_ tracks: [Track]) -> some View {
        let rows = 4
        let pages = (tracks.count + rows - 1) / rows
        return VStack(spacing: 4) {
            HStack {
                shelfTitle("为你推荐")
                Spacer()
                Button {
                    player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill").font(.caption2)
                        Text("全部播放").font(EnjoyType.caption)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .enjoyGlass(cornerRadius: 16, interactive: true)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 22)

            // Each page owns its margins, so no sliver of the next cover is visible at rest.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(0..<pages, id: \.self) { group in
                        let start = group * rows
                        let end = min(start + rows, tracks.count)
                        VStack(spacing: 0) {
                            ForEach(start..<end, id: \.self) { index in
                                if index != start {
                                    Divider().opacity(0.55).padding(.leading, 68)
                                }
                                TrackRowView(track: tracks[index], showDuration: false, recommendation: true, onTap: {
                                    player.play(tracks: tracks, startIndex: index, openPlayer: true)
                                }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                            }
                        }
                        .padding(.leading, 22)
                        .padding(.trailing, 12)
                        .containerRelativeFrame(.horizontal)
                        .id(group)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $recommendationPage)
            .scrollTargetBehavior(.paging)
            .scrollDisabled(pages <= 1)

            if pages > 1 {
                let index = min(pages - 1, recommendationPage ?? 0)
                HStack(spacing: 5) {
                    if pages <= 8 {
                        ForEach(0..<pages, id: \.self) { page in
                            Capsule()
                                .fill(page == index ? accentColor : Color.primary.opacity(0.16))
                                .frame(width: page == index ? 15 : 5, height: 5)
                        }
                    } else {
                        Text("\(index + 1) / \(pages)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("第 \(index + 1) 页，共 \(pages) 页")
            }
        }
    }

    private func playlistsSection(_ playlists: [PlaylistSummary]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            shelfTitle("推荐歌单").padding(.horizontal, 22)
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
                                    .font(EnjoyType.caption)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 158, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 22)
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            home = try await APIClient.shared.fetchHome()
            recommendationPage = 0
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
