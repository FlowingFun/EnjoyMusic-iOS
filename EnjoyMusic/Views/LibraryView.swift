import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showListeningReport = false

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private var savedAlbums: [SavedCollection] {
        account.library.collections.filter { $0.kind == "album" }
    }

    private var savedArtists: [SavedCollection] {
        account.library.collections.filter { $0.kind == "artist" }
    }

    private var savedPlaylists: [SavedCollection] {
        account.library.collections.filter { $0.kind == "playlist" }
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    PageHeading(tab: .library)

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 4), spacing: 16) {
                        NavigationLink {
                            TrackCollectionListView(
                                title: "收藏的歌曲",
                                tracks: account.favorites,
                                showDuration: true,
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                        } label: {
                            categoryTile(icon: "heart", title: "收藏", count: "\(account.favorites.count) 首")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            PlaylistsDirectoryView(
                                savedPlaylists: savedPlaylists,
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                        } label: {
                            categoryTile(
                                icon: "music.note.list",
                                title: "歌单",
                                count: "\(account.library.playlists.count + savedPlaylists.count) 个"
                            )
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            SavedCollectionsListView(
                                title: "收藏的专辑",
                                items: savedAlbums,
                                isCircle: false,
                                onOpenCollection: onOpenCollection
                            )
                        } label: {
                            categoryTile(icon: "opticaldisc", title: "专辑", count: "\(savedAlbums.count) 个")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            SavedCollectionsListView(
                                title: "收藏的歌手",
                                items: savedArtists,
                                isCircle: true,
                                onOpenCollection: onOpenCollection
                            )
                        } label: {
                            categoryTile(icon: "person.2", title: "歌手", count: "\(savedArtists.count) 个")
                        }
                        .buttonStyle(.plain)
                    }
                    .enjoyGlassGroup()
                    .padding(.horizontal, EnjoyLayout.margin)

                    Button {
                        showListeningReport = true
                    } label: {
                        HStack(spacing: EnjoyLayout.rowGap) {
                            Image(systemName: "chart.bar.xaxis").enjoyIcon(.action).foregroundStyle(accentColor)
                            Text("听歌统计").font(EnjoyType.title)
                            Spacer()
                            Image(systemName: "chevron.right").enjoyIcon(.small).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 56)
                        .paperPanel(colorScheme)
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                    .buttonStyle(EnjoyPressStyle())

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("最近播放")
                                .font(EnjoyType.section)
                                .foregroundStyle(.primary)
                            Spacer()
                            if account.recent.count > 6 {
                                NavigationLink {
                                    TrackCollectionListView(
                                        title: "最近播放",
                                        tracks: account.recent,
                                        showDuration: false,
                                        onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onOpenCollection
                                    )
                                } label: {
                                    HStack(spacing: 2) {
                                        Text("查看全部")
                                        Image(systemName: "chevron.right")
                                            .enjoyIcon(.small)
                                    }
                                    .font(EnjoyType.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: 36)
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
                            let preview = Array(account.recent.prefix(6))
                            VStack(spacing: 0) {
                                ForEach(Array(preview.enumerated()), id: \.element.id) { idx, track in
                                    TrackRowView(
                                        track: track,
                                        showDuration: false,
                                        onTap: {
                                            player.play(tracks: account.recent, startIndex: idx, openPlayer: true)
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
                .padding(.bottom, 32)
            }
            .refreshable {
                try? await account.refreshState(force: true)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showListeningReport) {
            ListeningReportView()
                .environment(account)
        }
    }

    private func categoryTile(icon: String, title: String, count: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .enjoyIcon(.category)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .frame(width: 54, height: 54)
                .enjoyGlassCircle()
                .padding(.bottom, 4)
            Text(title).font(EnjoyType.row.weight(.medium))
            Text(count).font(EnjoyType.counter).foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
        }
        .frame(maxWidth: .infinity)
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
                LazyVStack(alignment: .leading, spacing: 8) {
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
                        .padding(.bottom, 4)
                    }

                    if tracks.isEmpty {
                        ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                            .padding(.top, 80)
                    } else {
                        LazyVStack(spacing: 0) {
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
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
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
                                    .frame(width: 46, height: 46)
                                    .enjoyGlassCircle()
                            }
                            .buttonStyle(.plain)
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
                                    NavigationLink {
                                        UserPlaylistDetailView(
                                            playlistId: list.id,
                                            onAddToPlaylist: onAddToPlaylist,
                                            onOpenCollection: onOpenCollection
                                        )
                                    } label: {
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
                                        onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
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
                .padding(.bottom, 32)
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
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let playlistId: String
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private var playlist: UserPlaylist? {
        account.library.playlists.first { $0.id == playlistId }
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                if let playlist {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if !playlist.tracks.isEmpty {
                            HStack {
                                Text("共 \(playlist.tracks.count) 首")
                                    .font(EnjoyType.metadata)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    player.play(tracks: playlist.tracks, startIndex: 0, openPlayer: true)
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
                            .padding(.bottom, 4)
                        }

                        if playlist.tracks.isEmpty {
                            ContentUnavailableView("歌单为空", systemImage: "music.note", description: Text("在任意歌曲的更多菜单中选择「加入歌单」"))
                                .padding(.top, 80)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(playlist.tracks.indices, id: \.self) { idx in
                                    let track = playlist.tracks[idx]
                                    TrackRowView(
                                        track: track,
                                        onTap: { player.play(tracks: playlist.tracks, startIndex: idx, openPlayer: true) },
                                        onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onOpenCollection,
                                        onRemoveFromPlaylist: {
                                            Task { await account.removeTrack(track, fromPlaylist: playlist.id) }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, EnjoyLayout.margin)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
        }
        .navigationTitle(playlist?.name ?? "歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        renameText = playlist?.name ?? ""
                        showRename = true
                    } label: {
                        Label("重命名歌单", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("删除歌单", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis").enjoyIcon(.action).accessibilityLabel("管理歌单")
                }
            }
        }
        .sheet(isPresented: $showRename) {
            NameEditorSheet(title: "重命名歌单", value: $renameText, coverURL: playlist?.tracks.first?.thumbnailCoverURL) { name in
                try await account.renamePlaylist(id: playlistId, name: name)
            }
        }
        .confirmationDialog("确定删除此歌单？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除歌单", role: .destructive) {
                Task {
                    await account.deletePlaylist(id: playlistId)
                    dismiss()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除「\(playlist?.name ?? "此歌单")」后无法恢复，已收藏的歌曲会保留。")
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
                                onOpenCollection(.artist(source: item.source, id: item.id, title: item.name))
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImage(url: item.coverUrl.flatMap(URL.init), isCircle: true)
                                        .frame(width: 42, height: 42)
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
                    .padding(.bottom, 32)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 132, maximum: 212), spacing: 16)], spacing: 18) {
                        ForEach(items, id: \.uniqueKey) { item in
                            Button {
                                onOpenCollection(.album(source: item.source, id: item.id, title: item.name))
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
                    .padding(.bottom, 32)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
