import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private var savedAlbums: [SavedCollection] {
        account.collectionIndex["album"]
    }

    private var savedArtists: [SavedCollection] {
        account.collectionIndex["artist"]
    }

    private var savedPlaylists: [SavedCollection] {
        account.collectionIndex["playlist"]
    }

    fileprivate enum Destination: Hashable {
        case favorites, playlists, albums, artists, report, recent
        case playlist(String)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            WaveRefreshScrollView(onRefresh: {
                do {
                    try await account.refreshState(force: true)
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError) else { return }
                    account.showToast("音乐库刷新失败，请稍后重试")
                }
            }) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    PageHeading(tab: .library)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                        NavigationLink(value: Destination.favorites) {
                            categoryTile(icon: "heart", tone: .rose, title: "收藏歌曲", count: "\(account.favorites.count) 首")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.playlists) {
                            categoryTile(
                                icon: "music.note.list", tone: .mint,
                                title: "歌单",
                                count: "\(account.library.playlists.count + savedPlaylists.count) 个"
                            )
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.albums) {
                            categoryTile(icon: "opticaldisc", tone: .sky, title: "专辑", count: "\(savedAlbums.count) 个")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.artists) {
                            categoryTile(icon: "person.2", tone: .violet, title: "歌手", count: "\(savedArtists.count) 个")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))
                    }
                    .enjoyGlassGroup()
                    .padding(.horizontal, EnjoyLayout.margin)

                    NavigationLink(value: Destination.report) {
                        HStack(spacing: EnjoyLayout.rowGap) {
                            Image(systemName: "chart.bar.xaxis").enjoyIcon(.action).foregroundStyle(accentColor)
                            Text("听歌统计").font(EnjoyType.title)
                                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                            Spacer(minLength: 0)
                            if !typeSize.isAccessibilitySize {
                                ListeningWave().frame(width: 82, height: 28)
                            }
                            Image(systemName: "chevron.right").enjoyIcon(.small).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .listeningPanel(account.accentPreset, scheme: colorScheme)
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                    .buttonStyle(EnjoyPressStyle())

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            ShelfHeading(title: "最近播放", symbol: "clock.arrow.circlepath")
                            Spacer()
                            if account.recent.count > 6 {
                                NavigationLink(value: Destination.recent) {
                                    SeeAllLabel()
                                }
                                .buttonStyle(EnjoyPressStyle(compact: true))
                            }
                        }

                        if account.recent.isEmpty {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("还没有播放记录")
                                        .font(EnjoyType.title)
                                    Text("播放过的歌曲会显示在这里。")
                                        .font(EnjoyType.metadata)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 12)
                        } else {
                            let recent = account.recent
                            VStack(spacing: 0) {
                                ForEach(recent.prefix(6).indices, id: \.self) { idx in
                                    TrackRowView(
                                        track: recent[idx],
                                        showDuration: false,
                                        onTap: {
                                            player.play(tracks: recent, startIndex: idx, openPlayer: true)
                                        },
                                        onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onOpenCollection
                                    )
                                }
                            }
                            .padding(.bottom, 6)
                        }
                    }
                    .padding(.horizontal, EnjoyLayout.margin)
                }
                .playerClearance()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: Destination.self) { destination in
            libraryPage(destination)
        }
    }

    @ViewBuilder
    private func libraryPage(_ destination: Destination) -> some View {
        switch destination {
        case .favorites:
            TrackCollectionListView(
                title: "收藏的歌曲",
                tracks: account.favorites,
                showDuration: true,
                onAddToPlaylist: onAddToPlaylist,
                onOpenCollection: onOpenCollection
            )
        case .playlists:
            PlaylistsDirectoryView(
                savedPlaylists: savedPlaylists,
                onAddToPlaylist: onAddToPlaylist,
                onOpenCollection: onOpenCollection
            )
        case .albums:
            SavedCollectionsListView(
                title: "收藏的专辑",
                items: savedAlbums,
                isCircle: false,
                onOpenCollection: onOpenCollection
            )
        case .artists:
            SavedCollectionsListView(
                title: "收藏的歌手",
                items: savedArtists,
                isCircle: true,
                onOpenCollection: onOpenCollection
            )
        case .report:
            ListeningReportView()
        case .recent:
            TrackCollectionListView(
                title: "最近播放",
                tracks: account.recent,
                showDuration: false,
                onAddToPlaylist: onAddToPlaylist,
                onOpenCollection: onOpenCollection
            )
        case .playlist(let id):
            UserPlaylistDetailView(
                playlistId: id,
                onAddToPlaylist: onAddToPlaylist,
                onOpenCollection: onOpenCollection
            )
        }
    }

    private func categoryTile(icon: String, tone: AccentTone, title: String, count: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .enjoyIcon(.category)
                    .foregroundStyle(tone.ink(colorScheme))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Text(count)
                    .font(EnjoyType.counter)
                    .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
            }
            Text(title)
                .font(EnjoyType.row.weight(.semibold))
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .enjoyGlass(cornerRadius: 16, interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count)
    }
}

private struct TrackCollectionListView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let tracks: [Track]
    let showDuration: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if !tracks.isEmpty {
                        HStack {
                            Text("共 \(tracks.count) 首")
                                .font(EnjoyType.metadata)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                            } label: {
                                Label("播放", systemImage: "play.fill")
                                    .font(EnjoyType.title)
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(accentColor.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(EnjoyPressStyle())
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                        .padding(.bottom, 12)
                    }

                    if tracks.isEmpty {
                        ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                            .padding(.top, 80)
                    } else {
                        ForEach(tracks.indices, id: \.self) { idx in
                            let track = tracks[idx]
                            TrackRowView(
                                track: track,
                                showDuration: showDuration,
                                onTap: { player.play(tracks: tracks, startIndex: idx, openPlayer: true) },
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                }
                .padding(.top, 8)
                .playerClearance()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

private struct PlaylistsDirectoryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let savedPlaylists: [SavedCollection]
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tab = 0
    @State private var showCreate = false
    @State private var newName = ""

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // `#playlist-tools`: segmented pill + circular create button
                    HStack(spacing: 12) {
                        HStack(spacing: 0) {
                            segmentButton(title: "我的歌单", index: 0)
                            segmentButton(title: "收藏的歌单", index: 1)
                        }
                        .padding(4)
                        .enjoyGlass(cornerRadius: 27)

                        if tab == 0 {
                            Button {
                                newName = ""
                                showCreate = true
                            } label: {
                                Image(systemName: "plus")
                                    .enjoyIcon(.action)
                                    .foregroundStyle(accentColor)
                                    .mediaDisc()
                            }
                            .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
                            .accessibilityLabel("新建歌单")
                        }
                    }
                    .padding(.horizontal, EnjoyLayout.margin)

                    if tab == 0 {
                        if account.library.playlists.isEmpty {
                            ContentUnavailableView("还没有自建歌单", systemImage: "music.note.list", description: Text("点右上角 + 创建你的第一个歌单"))
                                .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 212), spacing: 16)], spacing: 12) {
                                ForEach(account.library.playlists) { list in
                                    NavigationLink(value: LibraryView.Destination.playlist(list.id)) {
                                        playlistCard(coverURL: list.tracks.first?.thumbnailCoverURL, title: list.name)
                                    }
                                    .buttonStyle(EnjoyPressStyle())
                                }
                            }
                            .padding(.horizontal, EnjoyLayout.margin)
                        }
                    } else {
                        if savedPlaylists.isEmpty {
                            ContentUnavailableView("暂无收藏歌单", systemImage: "heart")
                                .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 212), spacing: 16)], spacing: 12) {
                                ForEach(savedPlaylists) { item in
                                    Button {
                                        onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name, cover: item.coverUrl))
                                    } label: {
                                        playlistCard(coverURL: item.coverUrl.flatMap(URL.init), title: item.name)
                                    }
                                    .buttonStyle(EnjoyPressStyle())
                                }
                            }
                            .padding(.horizontal, EnjoyLayout.margin)
                        }
                    }
                }
                .padding(.top, 10)
                .playerClearance()
            }
        }
        .navigationTitle("歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .sheet(isPresented: $showCreate) {
            NameEditorSheet(title: "新建歌单", value: $newName, submitLabel: "创建") { name in
                try await account.createPlaylist(name: name)
            }
        }
    }

    private func segmentButton(title: String, index: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                tab = index
            }
        } label: {
            Text(title)
                .font(EnjoyType.row.weight(tab == index ? .semibold : .regular))
                .foregroundStyle(tab == index ? accentColor : .secondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: EnjoyLayout.buttonSide)
                .background(tab == index ? accentColor.opacity(0.12) : .clear, in: Capsule())
                .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityAddTraits(tab == index ? .isSelected : [])
    }

    private func playlistCard(coverURL: URL?, title: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverImage(url: coverURL, cornerRadius: 19)
            Text(title)
                .font(EnjoyType.section)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                .padding(.horizontal, 3)
        }
    }
}

private struct UserPlaylistDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    let playlistId: String
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false
    @State private var deleteAfterDismiss = false

    private var playlist: UserPlaylist? {
        account.library.playlists.first { $0.id == playlistId }
    }

    var body: some View {
        Group {
            if let playlist {
                CollectionDetailView(
                    route: .playlist(source: "local", id: playlist.id, title: playlist.name),
                    onAddToPlaylist: onAddToPlaylist,
                    onOpenCollection: onOpenCollection,
                    owned: .init(playlist: playlist, rename: {
                        renameText = playlist.name
                        showRename = true
                    }, delete: { showDeleteConfirm = true })
                )
            }
        }
        .sheet(isPresented: $showRename) {
            NameEditorSheet(title: "重命名歌单", value: $renameText, coverURL: playlist?.tracks.first?.thumbnailCoverURL) { name in
                try await account.renamePlaylist(id: playlistId, name: name)
            }
        }
        .sheet(isPresented: $showDeleteConfirm, onDismiss: {
            guard deleteAfterDismiss else { return }
            deleteAfterDismiss = false
            Task {
                await account.deletePlaylist(id: playlistId)
                if playlist == nil { dismiss() }
            }
        }) {
            PanelConfirmation(title: "删除歌单？",
                              message: "删除「\(playlist?.name ?? "此歌单")」后无法恢复，已收藏的歌曲会保留。",
                              confirm: "删除歌单", coverURL: playlist?.tracks.first?.thumbnailCoverURL) {
                deleteAfterDismiss = true
            }
        }
    }
}

private struct SavedCollectionsListView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let items: [SavedCollection]
    let isCircle: Bool
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                if items.isEmpty {
                    ContentUnavailableView("暂无收藏", systemImage: isCircle ? "person.2" : "opticaldisc")
                        .padding(.top, 80)
                } else if isCircle {
                    LazyVStack(spacing: 4) {
                        ForEach(items, id: \.uniqueKey) { item in
                            Button {
                                onOpenCollection(.artist(source: item.source, id: item.id, title: item.name, cover: item.coverUrl))
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImage(url: item.coverUrl.flatMap(URL.init), isCircle: true, side: 42)
                                    Text(item.name)
                                        .font(EnjoyType.title)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .enjoyIcon(.small)
                                        .foregroundStyle(.secondary.opacity(0.65))
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(EnjoyPressStyle())
                        }
                    }
                    .padding(.horizontal, EnjoyLayout.margin)
                    .padding(.top, 8)
                    .playerClearance()
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 212), spacing: 16)], spacing: 18) {
                        ForEach(items, id: \.uniqueKey) { item in
                            Button {
                                onOpenCollection(.album(source: item.source, id: item.id, title: item.name, cover: item.coverUrl))
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 13)
                                    Text(item.name)
                                        .font(EnjoyType.title)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let artist = item.artist, !artist.isEmpty {
                                        Text(artist)
                                            .font(EnjoyType.metadata)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .buttonStyle(EnjoyPressStyle())
                        }
                    }
                    .padding(.horizontal, EnjoyLayout.margin)
                    .padding(.top, 8)
                    .playerClearance()
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
