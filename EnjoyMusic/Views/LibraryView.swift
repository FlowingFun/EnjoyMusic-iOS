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

    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var creating = false
    @State private var newPlaylist = ""
    @State private var monthlyDuration: Int64?
    @State private var lastRead = Date.distantPast

    private func loadMonth(force: Bool = false) async {
        guard force || Date().timeIntervalSince(lastRead) > 60 else { return }
        if let value = try? await account.api.fetchListeningReport(period: "month"), !Task.isCancelled {
            monthlyDuration = value.totals.ms
            lastRead = Date()
        }
    }

    private var coverGroups: [[URL]] {
        let favorites = account.favorites.prefix(2).compactMap { $0.thumbnailCoverURL }
        let lists = account.library.playlists.prefix(2).compactMap { $0.coverSong?.thumbnailCoverURL }
        let saved = savedPlaylists.prefix(2).compactMap { $0.coverUrl.flatMap(URL.init) }
        let albums = savedAlbums.prefix(1).compactMap { $0.coverUrl.flatMap(URL.init) }
        let artists = savedArtists.prefix(2).compactMap { $0.coverUrl.flatMap(URL.init) }
        return [favorites, Array((lists + saved).prefix(2)), albums, artists]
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

    enum Destination: Hashable {
        case smart, favorites, playlists, albums, artists, report, recent, offline
        case playlist(String)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            WaveRefreshScrollView(onRefresh: {
                do {
                    try await account.refreshState(force: true)
                    #if !targetEnvironment(macCatalyst)
                    await loadMonth(force: true)
                    #endif
                } catch {
                    guard !Task.isCancelled, !(error is CancellationError) else { return }
                    account.showToast("音乐库刷新失败，请稍后重试")
                }
            }) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    PageHeading(tab: .library)
                        .overlay(alignment: .bottomTrailing) {
                            Button { newPlaylist = ""; creating = true } label: {
                                Image(systemName: "plus").enjoyIcon(.action).mediaDisc()
                            }
                            .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
                            .accessibilityLabel("新建歌单")
                            .padding(.trailing, EnjoyLayout.margin)
                        }
                    #if targetEnvironment(macCatalyst)
                    desktopLibrary
                    #else
                    let covers = coverGroups

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: typeSize.isAccessibilitySize ? 1 : (horizontalSize == .regular ? 4 : 2)), spacing: 10) {
                        NavigationLink(value: Destination.favorites) {
                            categoryTile(icon: "heart.fill", tone: .rose, art: covers[0], title: "收藏歌曲", count: "\(account.favorites.count) 首")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.playlists) {
                            categoryTile(
                                icon: "music.note.list", tone: .mint,
                                art: covers[1], title: "歌单",
                                count: "\(account.library.playlists.count + savedPlaylists.count) 个"
                            )
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.albums) {
                            categoryTile(icon: "opticaldisc", tone: .sky, art: covers[2], title: "专辑", count: "\(savedAlbums.count) 张")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))

                        NavigationLink(value: Destination.artists) {
                            categoryTile(icon: "person.2", tone: .violet, art: covers[3], title: "歌手", count: "\(savedArtists.count) 位")
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))
                    }
                    .enjoyGlassGroup()
                    .padding(.horizontal, EnjoyLayout.margin)

                    NavigationLink(value: Destination.smart) {
                        HStack {
                            Label("智能歌单", systemImage: "wand.and.stars").font(.headline)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                        }.padding().enjoyGlass(cornerRadius: 20)
                    }.buttonStyle(EnjoyPressStyle(hasGlass: true)).padding(.horizontal, EnjoyLayout.margin)
                    NavigationLink(value: Destination.offline) {
                        HStack {
                            Label("离线音乐", systemImage: "arrow.down.circle").font(.headline)
                            Spacer()
                            Text(player.savingID == nil ? "\(player.downloads.count) 首" : "下载中").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                        }.padding().enjoyGlass(cornerRadius: 20)
                    }.buttonStyle(EnjoyPressStyle(hasGlass: true)).padding(.horizontal, EnjoyLayout.margin)

                    NavigationLink(value: Destination.report) {
                        HStack(spacing: EnjoyLayout.rowGap) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("听歌统计").font(.headline)
                                if let monthlyDuration {
                                    Text("本月已听 " + ListeningReportView.duration(monthlyDuration))
                                        .font(EnjoyType.metadata).foregroundStyle(.secondary)
                                }
                            }
                            Spacer(minLength: 0)
                            if !typeSize.isAccessibilitySize {
                                ListeningWave().frame(width: 94, height: 46)
                            }
                        }
                        .padding(.horizontal, 17).padding(.vertical, 12)
                        .frame(minHeight: 78)
                        .listeningPanel(account.accentPreset, scheme: colorScheme)
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                    .buttonStyle(EnjoyPressStyle())

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 10) {
                            ShelfHeading(title: "最近播放")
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
                    #endif
                }
                .playerClearance()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        #if !targetEnvironment(macCatalyst)
        .task { await loadMonth() }
        #endif
        .sheet(isPresented: $creating) {
            NameEditorSheet(title: "新建歌单", value: $newPlaylist, submitLabel: "创建") { name in
                try await account.createPlaylist(name: name)
            }
        }
        .navigationDestination(for: Destination.self) { destination in
            libraryPage(destination)
        }
    }

    #if targetEnvironment(macCatalyst)
    @AppStorage("macLibraryAsList") private var asList = false
    @State private var filter = 0

    private var desktopLibrary: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 12) {
                MusicTabs(labels: ["歌单", "专辑", "歌手"], selection: $filter)
                Spacer(minLength: 8)
                NavigationLink(value: Destination.smart) {
                    Label("智能歌单", systemImage: "wand.and.stars").font(.callout)
                        .padding(.horizontal, 12).frame(height: 34)
                }.buttonStyle(DesktopPress())
                Button { asList.toggle() } label: {
                    Image(systemName: asList ? "square.grid.2x2" : "list.bullet")
                        .frame(width: 34, height: 34)
                }.buttonStyle(DesktopPress()).help(asList ? "封面视图" : "列表视图")
                .accessibilityLabel(asList ? "封面视图" : "列表视图")
            }
            if filter == 0 {
                NavigationLink(value: Destination.playlists) {
                    HStack {
                        ShelfHeading(title: "我的歌单")
                        Text(String(account.library.playlists.count)).foregroundStyle(.secondary)
                        Spacer()
                        SeeAllLabel()
                    }
                }.buttonStyle(DesktopPress())
                if account.library.playlists.isEmpty {
                    Button { newPlaylist = ""; creating = true } label: {
                        Label("创建第一张歌单", systemImage: "plus.circle")
                            .frame(maxWidth: .infinity, minHeight: 112)
                    }.buttonStyle(DesktopPress())
                } else {
                    LazyVGrid(columns: libraryColumns, spacing: asList ? 4 : 20) {
                        ForEach(account.library.playlists) { list in
                            NavigationLink(value: Destination.playlist(list.id)) {
                                libraryItem(list.name, subtitle: "\(list.tracks.count) 首",
                                            url: list.coverSong?.thumbnailCoverURL, artist: false)
                            }.buttonStyle(DesktopPress())
                        }
                    }
                }
            }
            let items = filter == 0 ? savedPlaylists : (filter == 1 ? savedAlbums : savedArtists)
            if !items.isEmpty {
                ShelfHeading(title: ["收藏的歌单", "收藏的专辑", "收藏的歌手"][filter])
                LazyVGrid(columns: libraryColumns, spacing: asList ? 4 : 20) {
                    ForEach(items, id: \.uniqueKey) { value in
                        Button {
                            let route: CollectionRoute
                            switch value.kind {
                            case "artist": route = .artist(source: value.source, id: value.id, title: value.name, cover: value.coverUrl)
                            case "album": route = .album(source: value.source, id: value.id, title: value.name, cover: value.coverUrl)
                            default: route = .playlist(source: value.source, id: value.id, title: value.name, cover: value.coverUrl)
                            }
                            onOpenCollection(route)
                        } label: {
                            libraryItem(value.name, subtitle: value.artist ?? "", url: value.coverUrl.flatMap(URL.init),
                                        artist: value.kind == "artist")
                        }.buttonStyle(DesktopPress())
                    }
                }
            } else if filter != 0 {
                ContentUnavailableView(filter == 1 ? "还没有收藏的专辑" : "还没有收藏的歌手",
                                       systemImage: filter == 1 ? "opticaldisc" : "person.2")
            }
        }.padding(.horizontal, EnjoyLayout.margin)
    }

    private var libraryColumns: [GridItem] {
        asList ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 146), spacing: 18)]
    }

    private func libraryItem(_ title: String, subtitle: String, url: URL?, artist: Bool) -> some View {
        let layout = asList ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 9))
        return layout {
            CoverImage(url: url, cornerRadius: 12, isCircle: artist, side: asList ? 48 : nil)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(EnjoyType.title).lineLimit(1)
                if !subtitle.isEmpty { Text(subtitle).font(EnjoyType.metadata).foregroundStyle(.secondary).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(5).contentShape(Rectangle())
    }
    #endif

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
        case .smart:
            RuleDirectory(onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
        case .offline:
            OfflineMusicPage()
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

    private func categoryTile(icon: String, tone: AccentTone, art: [URL], title: String, count: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon).enjoyIcon(.category).foregroundStyle(tone.ink(colorScheme))
                .padding(.bottom, 6)
            Text(title).font(EnjoyType.row.weight(.semibold)).foregroundStyle(EnjoyTheme.ink(colorScheme))
            Text(count).font(EnjoyType.metadata.monospacedDigit()).foregroundStyle(tone.ink(colorScheme))
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 122, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            if !typeSize.isAccessibilitySize {
                tileArt(art, icon: icon, tone: tone)
                    .scaleEffect(typeSize > .large ? 0.66 : 1, anchor: .bottomTrailing)
                    .allowsHitTesting(false)
            }
        }
        .categoryGlass(tone.wash, interactive: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count)
    }

    @ViewBuilder private func tileArt(_ art: [URL], icon: String, tone: AccentTone) -> some View {
        let portrait = icon == "person.2"
        let side: CGFloat = 56
        ZStack(alignment: .bottomTrailing) {
            if art.isEmpty {
                Image(systemName: icon).font(.system(size: 54)).foregroundStyle(tone.wash.opacity(0.22))
                    .rotationEffect(.degrees(-14)).offset(x: 6, y: 10)
            } else {
                if icon == "opticaldisc" {
                    Circle().fill(.black.gradient).frame(width: 64, height: 64)
                        .overlay { Circle().fill(tone.wash).frame(width: 20, height: 20) }
                        .offset(x: 16, y: 5)
                }
                ForEach(art.indices.reversed(), id: \.self) { index in
                    CoverImage(url: art[index], cornerRadius: 8, isCircle: portrait, side: side, requestPixels: 150)
                        .overlay { RoundedRectangle(cornerRadius: portrait ? side / 2 : 8)
                            .stroke(.white.opacity(0.68), lineWidth: 1) }
                        .shadow(color: .black.opacity(0.13), radius: 4, y: 2)
                        .rotationEffect(.degrees(portrait ? 0 : (index == 0 ? -9 : 11)))
                        .offset(x: index == 0 ? -14 : 9, y: index == 0 ? 10 : -3)
                }
            }
        }
    }
}

struct TrackCollectionListView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let tracks: [Track]
    @State private var query = ""
    @State private var selected: Set<String> = []
    @State private var selecting = false
    @State private var sort = 0
    let showDuration: Bool
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        let rows = sortedTracks(tracks, query, sort)
        let chosen = rows.filter { selected.contains($0.id) }
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 0) {
                    HStack {
                        #if targetEnvironment(macCatalyst)
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        #endif
                        TextField("搜索歌曲、歌手或专辑", text: $query).submitLabel(.search)
                        #if targetEnvironment(macCatalyst)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(DesktopPress()).accessibilityLabel("清空搜索")
                        }
                        #endif
                        Menu {
                            Picker("排序", selection: $sort) {
                                Text("默认顺序").tag(0)
                                Text("按歌名").tag(1)
                                Text("按歌手").tag(2)
                                Text("按专辑").tag(3)
                            }
                        } label: { Image(systemName: "arrow.up.arrow.down").enjoyButtonTarget() }
                        Button(selecting ? "完成" : "多选") { selecting.toggle(); selected.removeAll() }
                    }.padding(.horizontal, 14).enjoyGlass(cornerRadius: 22)
                    #if targetEnvironment(macCatalyst)
                    .frame(maxWidth: 540).frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, 12)
                    #endif
                    .padding(.horizontal, EnjoyLayout.margin)
                    if selecting {
                        HStack {
                            Button("全选") { selected = Set(rows.map(\.id)) }
                            Spacer()
                            Button("队尾 · \(chosen.count)") { player.enqueue(chosen) }.disabled(chosen.isEmpty)
                            Menu("加入歌单") {
                                ForEach(account.library.playlists) { list in
                                    Button(list.name) { Task { await account.addMany(chosen, playlist: list.id) } }
                                }
                            }.disabled(chosen.isEmpty || account.library.playlists.isEmpty)
                        }.frame(minHeight: 45).padding(.horizontal, EnjoyLayout.margin)
                    }
                    if !rows.isEmpty {
                        HStack {
                            Text("共 \(rows.count) 首")
                                .font(EnjoyType.metadata)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                player.play(tracks: rows, startIndex: 0, openPlayer: true)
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

                    if rows.isEmpty {
                        ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                            .padding(.top, 80)
                    } else {
                        ForEach(rows.indices, id: \.self) { idx in
                            let track = rows[idx]
                            HStack(spacing: 6) {
                            if selecting { Image(systemName: selected.contains(track.id) ? "checkmark.circle.fill" : "circle") }
                            TrackRowView(
                                track: track,
                                showDuration: showDuration,
                                onTap: {
                                    if selecting {
                                        if !selected.insert(track.id).inserted { selected.remove(track.id) }
                                    } else { player.play(tracks: rows, startIndex: idx, openPlayer: true) }
                                },
                                onAddToPlaylist: onAddToPlaylist,
                                onOpenCollection: onOpenCollection
                            )
                            }
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                }
                .padding(.top, 8)
                .playerClearance()
            }
        }
        .scrollDismissesKeyboard(.immediately)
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
                    HStack(spacing: 8) {
                        MusicTabs(labels: ["我的歌单", "收藏的歌单"], selection: $tab)
                        Spacer(minLength: 0)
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
                                        playlistCard(coverURL: list.coverSong?.thumbnailCoverURL, title: list.name, count: list.tracks.count)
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

    private func playlistCard(coverURL: URL?, title: String, count: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverImage(url: coverURL, cornerRadius: 17)
                .background(alignment: .top) {
                    ForEach(1...2, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 17).fill(accentColor.opacity(i == 1 ? 0.20 : 0.11))
                            .padding(.horizontal, CGFloat(i) * 9).offset(y: CGFloat(i) * -5)
                    }
                }
                .padding(.top, 10)
            Text(title)
                .font(EnjoyType.section)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 3)
            if let count {
                Text("\(count) 首").font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 3)
            }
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
            NameEditorSheet(title: "重命名歌单", value: $renameText, coverURL: playlist?.coverSong?.thumbnailCoverURL) { name in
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
                              confirm: "删除歌单", coverURL: playlist?.coverSong?.thumbnailCoverURL) {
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

private struct OfflineMusicPage: View {
    @Environment(PlaybackEngine.self) private var player
    @State private var removing: Track?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                #if targetEnvironment(macCatalyst)
                HStack(alignment: .firstTextBaseline) {
                    ShelfHeading(title: "已下载")
                    Text("\(player.downloads.count) 首").font(EnjoyType.metadata).foregroundStyle(.secondary)
                    Spacer()
                    if let policy = player.access {
                        Label("今日已下载 \(policy.used) / \(policy.limit) 首", systemImage: "arrow.down.circle")
                            .font(EnjoyType.row).foregroundStyle(.secondary)
                    }
                }
                #else
                if let policy = player.access {
                    Text("今日已下载 \(policy.used) 首 · 限额 \(policy.limit) 首").font(.headline)
                }
                #endif
                Text("北京时间零点重置，当日重试不重复计数。每 7 天至少联网验证一次。")
                    .font(.footnote).foregroundStyle(.secondary)
                if player.savingID != nil {
                    Button("取消当前下载") { player.cancelDownload() }.buttonStyle(EnjoyPressStyle())
                }
                if player.downloads.isEmpty {
                    ContentUnavailableView("还没有离线音乐", systemImage: "arrow.down.circle", description: Text("在播放页的更多操作中选择下载到本机"))
                }
                ForEach(player.downloads, id: \.track.id) { entry in
                    HStack(spacing: 14) {
                        #if targetEnvironment(macCatalyst)
                        CoverImage(url: entry.track.thumbnailCoverURL, cornerRadius: 8, side: 48)
                        #endif
                        Button {
                            guard player.canReadDownloads else {
                                player.reportAccessIssue()
                                return
                            }
                            let tracks = player.downloads.map(\.track)
                            guard let index = tracks.firstIndex(where: { $0.id == entry.track.id }) else { return }
                            player.play(tracks: tracks, startIndex: index, openPlayer: true)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.track.title).font(EnjoyType.row).lineLimit(1)
                                Text(entry.track.artist + " · " + ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file))
                                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(EnjoyPressStyle())
                        #if targetEnvironment(macCatalyst)
                        Text(entry.track.formattedDuration).font(EnjoyType.counter).foregroundStyle(.secondary)
                        #endif
                        Button { removing = entry.track } label: {
                            Image(systemName: "trash").enjoyButtonTarget()
                        }.buttonStyle(EnjoyPressStyle()).accessibilityLabel("删除下载")
                    }
                }
            }.padding(EnjoyLayout.margin)
            #if targetEnvironment(macCatalyst)
            .frame(maxWidth: 960)
            #endif
        }
        .background { EnjoyPageBackground() }
        .navigationTitle("离线音乐").navigationBarTitleDisplayMode(.inline)
        .task { await player.refreshDownloads(); await player.verifyAccess() }
        .confirmationDialog("删除本机下载？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { track in
            Button("删除《" + track.title + "》", role: .destructive) { Task { await player.deleteDownload(track.id) } }
        }
    }
}

private func sortedTracks(_ input: [Track], _ query: String, _ sort: Int) -> [Track] {
    let words = query.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    let filtered = words.isEmpty ? input : input.filter { track in
        let text = [track.title, track.artist, track.album].joined(separator: " ")
        return words.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }
    guard sort > 0 else { return filtered }
    let field: KeyPath<Track, String> = sort == 1 ? \.title : sort == 2 ? \.artist : \.album
    return filtered.sorted { $0[keyPath: field].localizedStandardCompare($1[keyPath: field]) == .orderedAscending }
}

private struct RuleDirectory: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void
    @State private var rules: [ListeningRule] = []
    @State private var editing: ListeningRule?
    private var key: String { "smart.rules." + account.preferencesKey }

    var body: some View {
        ZStack {
            EnjoyPageBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("按本机规则从收藏、歌单、离线和最近播放中自动挑选。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    ForEach(rules) { rule in
                        let rows = rule.results(favorites: account.favorites, recent: account.recent,
                                                library: account.library.playlists.flatMap(\.tracks),
                                                offline: player.downloads.map(\.track))
                        HStack {
                            NavigationLink {
                                TrackCollectionListView(title: rule.name, tracks: rows, showDuration: true,
                                                        onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                            } label: {
                                HStack {
                                    #if targetEnvironment(macCatalyst)
                                    CoverImage(url: rows.first?.thumbnailCoverURL, cornerRadius: 9, side: 54)
                                    #else
                                    Image(systemName: "wand.and.stars")
                                    #endif
                                    Text(rule.name).font(.headline)
                                    Spacer()
                                    Text("\(rows.count) 首").foregroundStyle(.secondary)
                                }.frame(minHeight: 45).contentShape(Rectangle())
                            }.buttonStyle(EnjoyPressStyle())
                            Menu {
                                Button("编辑规则") { editing = rule }
                                Button("删除规则", role: .destructive) {
                                    rules.removeAll { $0.id == rule.id }
                                    save()
                                }
                            } label: { Image(systemName: "ellipsis").enjoyButtonTarget() }
                        }.padding(10)
                        #if targetEnvironment(macCatalyst)
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
                        #else
                        .enjoyGlass(cornerRadius: 20)
                        #endif
                    }
                    Button { editing = ListeningRule() } label: {
                        Label("新建智能歌单", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 45)
                    }.buttonStyle(EnjoyPressStyle())
                }.padding().playerClearance()
                #if targetEnvironment(macCatalyst)
                .frame(maxWidth: 860)
                #endif
            }
        }
        .navigationTitle("智能歌单").navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            rules = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([ListeningRule].self, from: $0) }
                ?? [ListeningRule(name: "好久不见", favoritesOnly: true, excludeRecent: true),
                    ListeningRule(name: "收藏中的非现场版", favoritesOnly: true, excludeLive: true)]
        }
        .sheet(item: $editing) { rule in
            RuleEditor(rule: rule) { value in
                if let i = rules.firstIndex(where: { $0.id == value.id }) { rules[i] = value }
                else { rules.append(value) }
                save()
                editing = nil
            }
        }
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: key) }
}

private struct RuleEditor: View {
    @State var rule: ListeningRule
    let save: (ListeningRule) -> Void
    var body: some View {
        FrostedPanel(title: "智能歌单规则") {
            ScrollView {
                VStack(spacing: 14) {
                    TextField("歌单名称", text: $rule.name).padding(12).enjoyGlass(cornerRadius: 16)
                    TextField("歌手，可用逗号分隔", text: $rule.artists).padding(12).enjoyGlass(cornerRadius: 16)
                    Toggle("只看收藏", isOn: $rule.favoritesOnly)
                    Toggle("只看离线歌曲", isOn: $rule.downloadsOnly)
                    Toggle("排除最近播放", isOn: $rule.excludeRecent)
                    Toggle("排除现场版", isOn: $rule.excludeLive)
                    Stepper("最多 \(rule.limit) 首", value: $rule.limit, in: 10...500, step: 10)
                    Button("保存规则") { save(rule) }.frame(minHeight: 45)
                        .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding()
            }.scrollDismissesKeyboard(.immediately)
        }
    }
}
