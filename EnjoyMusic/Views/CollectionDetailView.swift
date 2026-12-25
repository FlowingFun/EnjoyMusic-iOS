import SwiftUI

struct CollectionDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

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
        return Color(hex: "#121319")
    }

    private var displayedTracks: [Track] {
        guard let page else { return [] }
        if route.kind == "artist" && !showAllArtistTracks,
           let hotIds = page.hotTrackIds, !hotIds.isEmpty {
            let byId = Dictionary(uniqueKeysWithValues: page.tracks.map { ($0.trackId, $0) })
            let hot = hotIds.compactMap { byId[$0] }
            if !hot.isEmpty { return Array(hot.prefix(12)) }
        }
        return page.tracks
    }

    private var isSaved: Bool {
        account.isCollectionSaved(kind: route.kind, source: route.source, id: route.id)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 22) {
                if isLoading && page == nil {
                    VStack(spacing: 14) {
                        AudioWaveView(color: .white, height: 22)
                        Text("正在加载…")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 140)
                } else if let errorMessage, page == nil {
                    ContentUnavailableView {
                        Label("加载失败", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("重试") { Task { await load() } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(.top, 90)
                } else if let page {
                    headerSection(page)
                    tracksSection(page)
                    if let albums = page.albums, !albums.isEmpty {
                        releasesSection(albums)
                    }
                }
            }
            .padding(.bottom, player.currentTrack != nil ? 108 : 36)
        }
        .background {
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
                                .blur(radius: 64)
                                .saturation(1.25)
                                .opacity(0.42)
                        }
                    }
                }
            }
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(0.14), .black.opacity(0.42), .black.opacity(0.72)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .navigationTitle(page?.name ?? route.initialTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(.hidden, for: .navigationBar)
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

    @ViewBuilder
    private func headerSection(_ page: CatalogPage) -> some View {
        VStack(spacing: 16) {
            CoverImage(url: heroImageURL, cornerRadius: route.kind == "artist" ? 110 : 20, isCircle: route.kind == "artist" && (page.bannerUrl ?? "").isEmpty)
                .frame(width: 220, height: 220)
                .shadow(color: .black.opacity(0.32), radius: 22, y: 10)
                .padding(.top, 16)

            VStack(spacing: 6) {
                Text(page.name)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)

                if let artists = page.artists, !artists.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(artists, id: \.name) { artist in
                            if let aid = artist.id, !aid.isEmpty {
                                Button(artist.name) {
                                    onOpenCollection(.artist(source: page.source, id: aid, title: artist.name))
                                }
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.86))
                            } else {
                                Text(artist.name)
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.86))
                            }
                        }
                    }
                }

                if let date = page.releaseDate, !date.isEmpty {
                    Text("\(date) · \(page.tracks.count) 首")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                } else {
                    Text("共 \(page.tracks.count) 首")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            .padding(.horizontal, 20)

            // Action row: Info, Play All, Save
            HStack(spacing: 22) {
                if let desc = page.description, !desc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        showDescription = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .enjoyGlassCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("查看简介")
                }

                Button {
                    guard !displayedTracks.isEmpty else { return }
                    player.play(tracks: displayedTracks, startIndex: 0, openPlayer: true)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(.black)
                        .frame(width: 60, height: 60)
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
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(isSaved ? EnjoyTheme.favoriteRed : .white)
                            .frame(width: 48, height: 48)
                            .enjoyGlassCircle()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSaved ? "取消收藏" : "收藏")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func tracksSection(_ page: CatalogPage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(route.kind == "artist" && !showAllArtistTracks && !(page.hotTrackIds ?? []).isEmpty ? "热门歌曲" : "曲目")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.white)
                Spacer()
                if route.kind == "artist" && page.tracks.count > displayedTracks.count {
                    Button(showAllArtistTracks ? "只看热门" : "查看全部 (\(page.tracks.count))") {
                        withAnimation { showAllArtistTracks.toggle() }
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.86))
                }
            }
            .padding(.horizontal, 16)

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
                            .overlay(.white.opacity(0.10))
                            .padding(.leading, route.kind == "album" ? 38 : 56)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
            )
            .padding(.horizontal, 16)
        }
    }

    @ViewBuilder
    private func releasesSection(_ albums: [AlbumRef]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("专辑与发行")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(albums) { album in
                        Button {
                            onOpenCollection(.album(source: album.source ?? route.source, id: album.id, title: album.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 12)
                                    .frame(width: 136, height: 136)
                                    .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
                                Text(album.name)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                if let date = album.releaseDate, !date.isEmpty {
                                    Text(date)
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                        .lineLimit(1)
                                }
                            }
                            .frame(width: 136, alignment: .leading)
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
            page = try await APIClient.shared.fetchCatalog(kind: route.kind, source: route.source, id: route.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
