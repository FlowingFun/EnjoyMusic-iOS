import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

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
                    categories
                    libraryLinks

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

    #if !targetEnvironment(macCatalyst)
    private var categories: some View {
        let columns = typeSize > .xLarge ? 1 : (horizontalSize == .regular ? 4 : 2)
        let favorites = account.favorites.prefix(12).compactMap(\.thumbnailCoverURL)
        let playlists = account.library.playlists.prefix(12).compactMap { $0.coverSong?.thumbnailCoverURL }
        let saved = savedPlaylists.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        let albums = savedAlbums.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        let artists = savedArtists.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
            category(.favorites, "收藏歌曲", "\(account.favorites.count) 首", icon: "heart", covers: favorites)
            category(.playlists, "歌单", "\(account.library.playlists.count + savedPlaylists.count) 个",
                     icon: "music.note.list", covers: playlists + saved)
            category(.albums, "专辑", "\(savedAlbums.count) 张", icon: "opticaldisc", covers: albums)
            category(.artists, "歌手", "\(savedArtists.count) 位", icon: "person.2", covers: artists)
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    // Keep every variant in the same 42 pt slot, including an empty library.
    private func categoryArtwork(_ destination: Destination, front: URL, back: URL?) -> some View {
        let album = destination == .albums
        let artist = destination == .artists
        let stacked = album || back != nil
        let side: CGFloat = stacked ? (artist ? 34 : 32) : 42
        let shape = RoundedRectangle(cornerRadius: artist ? side / 2 : 7, style: .continuous)
        return ZStack {
            if album {
                VinylDisc().frame(width: 34, height: 34).offset(x: 4, y: -2)
            } else if let back {
                CoverImage(url: back, cornerRadius: 7, isCircle: artist, side: side, requestPixels: 150)
                    .rotationEffect(.degrees(artist ? 0 : 9))
                    .offset(x: 4, y: -3)
            }
            CoverImage(url: front, cornerRadius: stacked ? 7 : 9, isCircle: artist, side: side, requestPixels: 150)
                .overlay {
                    if stacked {
                        shape.stroke(EnjoyTheme.cardSurface(for: colorScheme), lineWidth: 1.2)
                    }
                }
                .shadow(color: .black.opacity(stacked ? 0.12 : 0), radius: 2, y: 1)
                .rotationEffect(.degrees(stacked && !artist ? -7 : 0))
                .offset(x: stacked ? -4 : 0, y: stacked ? 3 : 0)
        }
        .frame(width: 42, height: 42)
        .accessibilityHidden(true)
    }

    private func category(_ destination: Destination, _ title: String, _ count: String,
                          icon: String, covers: [URL]) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 10) {
                if let front = covers.first {
                    categoryArtwork(destination, front: front, back: covers.first { $0 != front })
                } else {
                    Image(systemName: icon).enjoyIcon(.category)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        .frame(width: 42, height: 42)
                        .background(EnjoyTheme.raised(for: colorScheme), in: RoundedRectangle(cornerRadius: 9))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(EnjoyType.row.weight(.semibold))
                    Text(count).font(EnjoyType.metadata.monospacedDigit())
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(11)
            .frame(minHeight: 70)
            .foregroundStyle(EnjoyTheme.ink(colorScheme))
            .contentSurface(colorScheme, radius: 15)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(count)
    }

    private var libraryLinks: some View {
        VStack(spacing: 0) {
            libraryLink(.smart, "智能歌单", icon: "wand.and.stars")
            Divider().padding(.leading, 36)
            libraryLink(.offline, "离线音乐", icon: "arrow.down.circle",
                        detail: player.savingID == nil ? "\(player.downloads.count) 首" : "下载中")
            Divider().padding(.leading, 36)
            libraryLink(.report, "听歌统计", icon: "waveform",
                        detail: monthlyDuration.map { "本月已听 " + ListeningReportView.duration($0) })
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func libraryLink(_ destination: Destination, _ title: String, icon: String,
                             detail: String? = nil) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return NavigationLink(value: destination) {
            HStack(spacing: 12) {
                Image(systemName: icon).enjoyIcon().frame(width: 24).accessibilityHidden(true)
                layout {
                    Text(title).font(EnjoyType.title)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let detail {
                        Text(detail).font(EnjoyType.metadata.monospacedDigit())
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                    }
                }
                .multilineTextAlignment(.leading)
                Image(systemName: "chevron.right").enjoyIcon(.small)
                    .foregroundStyle(EnjoyTheme.faint(for: colorScheme)).accessibilityHidden(true)
            }
            .foregroundStyle(EnjoyTheme.ink(colorScheme))
            .padding(.vertical, 8)
            .frame(minHeight: EnjoyLayout.actionHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
    }
    #endif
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
                    #if targetEnvironment(macCatalyst)
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索歌曲、歌手或专辑", text: $query).submitLabel(.search)
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(DesktopPress()).accessibilityLabel("清空搜索")
                        }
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
                    .frame(maxWidth: 540).frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.bottom, 12)
                    .padding(.horizontal, EnjoyLayout.margin)
                    #endif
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
                    if rows.count > 1 && !selecting {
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
                        if query.isEmpty {
                            ContentUnavailableView("暂无歌曲", systemImage: "music.note")
                                .padding(.top, 80)
                        } else {
                            ContentUnavailableView.search(text: query)
                        }
                    } else {
                        ForEach(rows.indices, id: \.self) { idx in
                            let track = rows[idx]
                            HStack(spacing: 6) {
                            if selecting {
                                Button {
                                    toggleSelection(track)
                                } label: {
                                    Image(systemName: selected.contains(track.id) ? "checkmark.circle.fill" : "circle")
                                        .enjoyButtonTarget()
                                }
                                .accessibilityLabel(selected.contains(track.id) ? "取消选择" : "选择")
                            }
                            TrackRowView(
                                track: track,
                                showDuration: showDuration,
                                onTap: {
                                    if selecting {
                                        toggleSelection(track)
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
        #if !targetEnvironment(macCatalyst)
        .modifier(CollectionSearch(enabled: tracks.count > 6, query: $query))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if selecting {
                    Button("完成") { selecting = false; selected.removeAll() }
                } else if tracks.count > 1 {
                    Menu {
                        Button("多选", systemImage: "checkmark.circle") { selecting = true }
                        Picker("排序", selection: $sort) {
                            Text("默认顺序").tag(0)
                            Text("按歌名").tag(1)
                            Text("按歌手").tag(2)
                            Text("按专辑").tag(3)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("排序与多选")
                }
            }
        }
        .onChange(of: tracks.count) { _, count in
            if count <= 6 { query = "" }
            if count < 2 { selecting = false; selected.removeAll() }
        }
        #endif
    }

    private func toggleSelection(_ track: Track) {
        if !selected.insert(track.id).inserted { selected.remove(track.id) }
    }
}

#if !targetEnvironment(macCatalyst)
private struct CollectionSearch: ViewModifier {
    let enabled: Bool
    @Binding var query: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                               prompt: "歌曲、歌手或专辑")
        } else {
            content
        }
    }
}
#endif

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
                        RoundedRectangle(cornerRadius: 17)
                            #if targetEnvironment(macCatalyst)
                            .fill(accentColor.opacity(i == 1 ? 0.20 : 0.11))
                            #else
                            .fill(EnjoyTheme.ink(colorScheme).opacity(i == 1 ? 0.12 : 0.06))
                            #endif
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
                            }.buttonStyle(EnjoyPressStyle()).disabled(rows.isEmpty)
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
