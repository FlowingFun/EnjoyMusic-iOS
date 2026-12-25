import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    @State private var showCreatePlaylist = false
    @State private var newPlaylistName = ""
    @State private var showListeningReport = false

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
            EnjoyPageBackground(accent: accentColor)

            ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                // 4-category grid matching DESIGN.md
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    NavigationLink {
                        TrackCollectionListView(
                            title: "收藏的歌曲",
                            tracks: account.favorites,
                            showDuration: true,
                            onAddToPlaylist: onAddToPlaylist,
                            onOpenCollection: onOpenCollection
                        )
                    } label: {
                        categoryTile(icon: "heart.fill", tint: EnjoyTheme.favoriteRed, title: "收藏歌曲", count: "\(account.favorites.count) 首")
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
                            tint: .accentColor,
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
                        categoryTile(icon: "square.stack.fill", tint: .orange, title: "专辑", count: "\(savedAlbums.count) 张")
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
                        categoryTile(icon: "person.2.fill", tint: .purple, title: "歌手", count: "\(savedArtists.count) 位")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)

                // Listening report banner
                Button {
                    showListeningReport = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "chart.bar.doc.horizontal.fill")
                            .font(.title3)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 38, height: 38)
                            .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("听歌统计")
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text("查看今日、本周、本月和年度听歌报告")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.5)
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 8, y: 3)
                    .padding(.horizontal, 16)
                }
                .buttonStyle(.plain)

                // Recent plays (preview top 3 + View All)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("最近播放")
                            .font(.title3.weight(.bold))
                        Spacer()
                        if account.recent.count > 3 {
                            NavigationLink("查看全部") {
                                TrackCollectionListView(
                                    title: "最近播放",
                                    tracks: account.recent,
                                    showDuration: false,
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection
                                )
                            }
                            .font(.subheadline.weight(.medium))
                        }
                    }
                    .padding(.horizontal, 16)

                    if account.recent.isEmpty {
                        Text("还没有播放记录")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .padding(.horizontal, 16)
                    } else {
                        let preview = Array(account.recent.prefix(3))
                        LazyVStack(spacing: 0) {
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
                                if idx < preview.count - 1 {
                                    Divider().padding(.leading, 56)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 8, y: 3)
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, player.currentTrack != nil ? 108 : 28)
        }
        }
        .navigationTitle("音乐库")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newPlaylistName = ""
                    showCreatePlaylist = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新建歌单")
            }
        }
        .refreshable {
            try? await account.refreshState(force: true)
        }
        .alert("新建歌单", isPresented: $showCreatePlaylist) {
            TextField("歌单名称", text: $newPlaylistName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                Task {
                    do {
                        try await account.createPlaylist(name: newPlaylistName)
                    } catch {
                        account.showToast(error.localizedDescription)
                    }
                }
            }
        }
        .sheet(isPresented: $showListeningReport) {
            ListeningReportView()
                .environment(account)
        }
    }

    private func categoryTile(icon: String, tint: Color, title: String, count: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Text(count)
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(15)
        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 8, y: 3)
    }
}

private struct TrackCollectionListView: View {
    @Environment(PlaybackEngine.self) private var player

    let title: String
    let tracks: [Track]
    let showDuration: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("共 \(tracks.count) 首")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !tracks.isEmpty {
                        Button {
                            player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                        } label: {
                            Label("播放", systemImage: "play.fill")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                    }
                }
                .padding(.horizontal, 16)

                if tracks.isEmpty {
                    ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                        .padding(.top, 60)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, track in
                            TrackRowView(
                                track: track,
                                showDuration: showDuration,
                                onTap: { player.play(tracks: tracks, startIndex: idx, openPlayer: true) },
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                            if idx < tracks.count - 1 {
                                Divider().padding(.leading, 56)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, player.currentTrack != nil ? 104 : 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PlaylistsDirectoryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    let savedPlaylists: [SavedCollection]
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var tab = 0
    @State private var showCreate = false
    @State private var newName = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("歌单类型", selection: $tab) {
                    Text("自建歌单").tag(0)
                    Text("收藏歌单").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                if tab == 0 {
                    if account.library.playlists.isEmpty {
                        ContentUnavailableView("还没有自建歌单", systemImage: "music.note.list", description: Text("点右上角 + 创建你的第一个歌单"))
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(account.library.playlists) { list in
                                NavigationLink {
                                    UserPlaylistDetailView(
                                        playlistId: list.id,
                                        onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onOpenCollection
                                    )
                                } label: {
                                    HStack(spacing: 12) {
                                        CoverImage(url: list.tracks.first?.thumbnailCoverURL, cornerRadius: 10)
                                            .frame(width: 56, height: 56)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(list.name)
                                                .font(.headline)
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(list.tracks.count) 首")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(12)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                } else {
                    if savedPlaylists.isEmpty {
                        ContentUnavailableView("暂无收藏歌单", systemImage: "heart")
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(savedPlaylists) { item in
                                Button {
                                    onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                                } label: {
                                    HStack(spacing: 12) {
                                        CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 10)
                                            .frame(width: 56, height: 56)
                                        Text(item.name)
                                            .font(.headline)
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(12)
                                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, player.currentTrack != nil ? 104 : 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newName = ""
                    showCreate = true
                } label: { Image(systemName: "plus") }
            }
        }
        .alert("新建歌单", isPresented: $showCreate) {
            TextField("歌单名称", text: $newName)
            Button("取消", role: .cancel) {}
            Button("创建") {
                Task {
                    do {
                        try await account.createPlaylist(name: newName)
                    } catch {
                        account.showToast(error.localizedDescription)
                    }
                }
            }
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

    private var playlist: UserPlaylist? {
        account.library.playlists.first { $0.id == playlistId }
    }

    var body: some View {
        ScrollView {
            if let playlist {
                LazyVStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("共 \(playlist.tracks.count) 首")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !playlist.tracks.isEmpty {
                            Button {
                                player.play(tracks: playlist.tracks, startIndex: 0, openPlayer: true)
                            } label: {
                                Label("播放", systemImage: "play.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    if playlist.tracks.isEmpty {
                        ContentUnavailableView("歌单为空", systemImage: "music.note", description: Text("在任意歌曲的更多菜单中选择「加入歌单」"))
                            .padding(.top, 60)
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(playlist.tracks.enumerated()), id: \.element.id) { idx, track in
                                TrackRowView(
                                    track: track,
                                    onTap: { player.play(tracks: playlist.tracks, startIndex: idx, openPlayer: true) },
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection,
                                    onRemoveFromPlaylist: {
                                        Task { await account.removeTrack(track, fromPlaylist: playlist.id) }
                                    }
                                )
                                if idx < playlist.tracks.count - 1 {
                                    Divider().padding(.leading, 56)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.5)
                        )
                        .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 8, y: 3)
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, player.currentTrack != nil ? 104 : 28)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(playlist?.name ?? "歌单")
        .navigationBarTitleDisplayMode(.inline)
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
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .alert("重命名歌单", isPresented: $showRename) {
            TextField("新名称", text: $renameText)
            Button("取消", role: .cancel) {}
            Button("保存") {
                Task {
                    do {
                        try await account.renamePlaylist(id: playlistId, name: renameText)
                    } catch {
                        account.showToast(error.localizedDescription)
                    }
                }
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
            Text("删除后不可恢复，但不会移除已收藏的歌曲。")
        }
    }
}

private struct SavedCollectionsListView: View {
    @Environment(PlaybackEngine.self) private var player

    let title: String
    let items: [SavedCollection]
    let isCircle: Bool
    var onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        ScrollView {
            if items.isEmpty {
                ContentUnavailableView("暂无收藏", systemImage: isCircle ? "person.2" : "square.stack")
                    .padding(.top, 80)
            } else if isCircle {
                LazyVStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.uniqueKey) { idx, item in
                        Button {
                            onOpenCollection(.artist(source: item.source, id: item.id, title: item.name))
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), isCircle: true)
                                    .frame(width: 44, height: 44)
                                Text(item.name)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.plain)
                        if idx < items.count - 1 { Divider().padding(.leading, 56) }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, player.currentTrack != nil ? 96 : 28)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 18) {
                    ForEach(items, id: \.uniqueKey) { item in
                        Button {
                            onOpenCollection(.album(source: item.source, id: item.id, title: item.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 12)
                                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let artist = item.artist, !artist.isEmpty {
                                    Text(artist)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, player.currentTrack != nil ? 96 : 28)
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
