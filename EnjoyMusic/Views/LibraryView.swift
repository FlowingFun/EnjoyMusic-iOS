import SwiftUI

/// Matches Web App mobile Library overview (`frontend/mobile.css` lines 348-404, 507-614):
/// No redundant large title; 2x2 glass category cards (accent icon top-left, count top-right, title bottom-left),
/// followed by a single "最近播放" card with inline "听歌统计" & "查看全部" actions and up to 3 compact rows.
struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    @Binding var isInSubpage: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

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
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    // 2x2 Category Grid matching `.library-categories`
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        NavigationLink {
                            TrackCollectionListView(
                                title: "收藏的歌曲",
                                tracks: account.favorites,
                                showDuration: true,
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                            .onAppear { isInSubpage = true }
                            .onDisappear { isInSubpage = false }
                        } label: {
                            categoryTile(icon: "heart.fill", tint: accentColor, title: "收藏歌曲", count: "\(account.favorites.count) 首")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            PlaylistsDirectoryView(
                                savedPlaylists: savedPlaylists,
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                            .onAppear { isInSubpage = true }
                            .onDisappear { isInSubpage = false }
                        } label: {
                            categoryTile(
                                icon: "music.note.list",
                                tint: accentColor,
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
                            .onAppear { isInSubpage = true }
                            .onDisappear { isInSubpage = false }
                        } label: {
                            categoryTile(icon: "opticaldisc.fill", tint: accentColor, title: "专辑", count: "\(savedAlbums.count) 个")
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            SavedCollectionsListView(
                                title: "收藏的歌手",
                                items: savedArtists,
                                isCircle: true,
                                onOpenCollection: onOpenCollection
                            )
                            .onAppear { isInSubpage = true }
                            .onDisappear { isInSubpage = false }
                        } label: {
                            categoryTile(icon: "person.2.fill", tint: accentColor, title: "歌手", count: "\(savedArtists.count) 个")
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)

                    // Unified "最近播放" card matching `.overview #library-body`
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            Text("最近播放")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.primary)
                            Spacer()
                            Button("听歌统计") {
                                showListeningReport = true
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(minHeight: 36)

                            if account.recent.count > 3 {
                                NavigationLink {
                                    TrackCollectionListView(
                                        title: "最近播放",
                                        tracks: account.recent,
                                        showDuration: false,
                                        onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onOpenCollection
                                    )
                                    .onAppear { isInSubpage = true }
                                    .onDisappear { isInSubpage = false }
                                } label: {
                                    HStack(spacing: 2) {
                                        Text("查看全部")
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                    }
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(minHeight: 36)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)

                        if account.recent.isEmpty {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("还没有播放记录")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text("播放过的歌曲会显示在这里。")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 16)
                        } else {
                            let preview = Array(account.recent.prefix(3))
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
                            .padding(.horizontal, 14)
                            .padding(.bottom, 6)
                        }
                    }
                    .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 21, style: .continuous)
                            .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                    )
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 10, y: 3)
                    .padding(.horizontal, 16)
                }
                .padding(.top, 12)
                .padding(.bottom, player.currentTrack != nil ? 152 : 86)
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

    private func categoryTile(icon: String, tint: Color, title: String, count: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Text(count)
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.16 : 0.04), radius: 8, y: 3)
    }
}

private struct TrackCollectionListView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let tracks: [Track]
    let showDuration: Bool
    @Binding var isInSubpage: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if !tracks.isEmpty {
                        HStack {
                            Text("共 \(tracks.count) 首")
                                .font(.system(size: 14))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                player.play(tracks: tracks, startIndex: 0, openPlayer: true)
                            } label: {
                                Label("播放", systemImage: "play.fill")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(accentColor.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 4)
                    }

                    if tracks.isEmpty {
                        ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                            .padding(.top, 80)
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
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, player.currentTrack != nil ? 152 : 86)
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
    @Binding var isInSubpage: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var tab = 0
    @State private var showCreate = false
    @State private var newName = ""

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // `#playlist-tools`: segmented pill + circular create button
                    HStack(spacing: 12) {
                        HStack(spacing: 0) {
                            segmentButton(title: "我的歌单", index: 0)
                            segmentButton(title: "收藏的歌单", index: 1)
                        }
                        .padding(4)
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: Capsule())
                        .overlay(Capsule().strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6))

                        if tab == 0 {
                            Button {
                                newName = ""
                                showCreate = true
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(accentColor)
                                    .frame(width: 46, height: 46)
                                    .background(EnjoyTheme.cardSurface(for: colorScheme), in: Circle())
                                    .overlay(Circle().strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("新建歌单")
                        }
                    }
                    .padding(.horizontal, 16)

                    if tab == 0 {
                        if account.library.playlists.isEmpty {
                            ContentUnavailableView("还没有自建歌单", systemImage: "music.note.list", description: Text("点右上角 + 创建你的第一个歌单"))
                                .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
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
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                                ForEach(savedPlaylists) { item in
                                    Button {
                                        onOpenCollection(.playlist(source: item.source, id: item.id, title: item.name))
                                    } label: {
                                        playlistCard(coverURL: item.coverUrl.flatMap(URL.init), title: item.name)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, player.currentTrack != nil ? 152 : 86)
            }
        }
        .navigationTitle("歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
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

    private func segmentButton(title: String, index: Int) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.22)) {
                tab = index
            }
        } label: {
            Text(title)
                .font(.system(size: 15, weight: tab == index ? .bold : .medium))
                .foregroundStyle(tab == index ? accentColor : .secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background(
                    tab == index ? EnjoyTheme.raised(for: colorScheme) : .clear,
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
    }

    /// Matches `.playlist-card` in `frontend/mobile.css`: 6pt padding, 16pt glass surface, 11pt cover, 2-line title only.
    private func playlistCard(coverURL: URL?, title: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverImage(url: coverURL, cornerRadius: 11)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
                .padding(.horizontal, 3)
        }
        .padding(6)
        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
        )
    }
}

private struct UserPlaylistDetailView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    let playlistId: String
    @Binding var isInSubpage: Bool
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
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                if let playlist {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        if !playlist.tracks.isEmpty {
                            HStack {
                                Text("共 \(playlist.tracks.count) 首")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    player.play(tracks: playlist.tracks, startIndex: 0, openPlayer: true)
                                } label: {
                                    Label("播放", systemImage: "play.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(accentColor)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(accentColor.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)
                        }

                        if playlist.tracks.isEmpty {
                            ContentUnavailableView("歌单为空", systemImage: "music.note", description: Text("在任意歌曲的更多菜单中选择「加入歌单」"))
                                .padding(.top, 80)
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
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, player.currentTrack != nil ? 152 : 86)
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
            EnjoyPageBackground(accent: accentColor)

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
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary.opacity(0.65))
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, player.currentTrack != nil ? 152 : 86)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 18) {
                        ForEach(items, id: \.uniqueKey) { item in
                            Button {
                                onOpenCollection(.album(source: item.source, id: item.id, title: item.name))
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 13)
                                    Text(item.name)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    if let artist = item.artist, !artist.isEmpty {
                                        Text(artist)
                                            .font(.system(size: 13))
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
                    .padding(.bottom, player.currentTrack != nil ? 152 : 86)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
