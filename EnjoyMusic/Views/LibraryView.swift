import SwiftUI

struct LibraryView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.horizontalSizeClass) private var horizontalSize
    @State private var rules: [ListeningRule] = []
    @State private var creating = false
    @State private var newPlaylist = ""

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
        #if targetEnvironment(macCatalyst)
        case smart, favorites, offline
        #else
        case songs
        #endif
        case playlists, albums, artists, report, recent
        case playlist(String)
    }

    var body: some View {
        ZStack {
            EnjoyTabBackground()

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

                    VStack(alignment: .leading, spacing: 4) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                ShelfHeading(title: "最近播放").fixedSize()
                                Spacer(minLength: 0)
                                recentActions.fixedSize()
                            }
                            VStack(alignment: .leading, spacing: 0) {
                                ShelfHeading(title: "最近播放")
                                recentActions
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
        .onChange(of: account.preferencesKey, initial: true) { _, owner in
            let data = UserDefaults.standard.data(forKey: "smart.rules." + owner)
            rules = data.flatMap { try? JSONDecoder().decode([ListeningRule].self, from: $0) }
                ?? [ListeningRule(name: "好久不见", favoritesOnly: true, excludeRecent: true),
                    ListeningRule(name: "收藏中的非现场版", favoritesOnly: true, excludeLive: true)]
        }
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
        #if targetEnvironment(macCatalyst)
        case .favorites:
            TrackCollectionListView(
                title: "收藏的歌曲",
                tracks: account.favorites,
                showDuration: true,
                onAddToPlaylist: onAddToPlaylist,
                onOpenCollection: onOpenCollection
            )
        case .smart:
            RuleDirectory(onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection, rules: $rules)
        case .offline:
            OfflineMusicPage()
        #else
        case .songs:
            SongsDirectoryView(onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
        #endif
        case .playlists:
            PlaylistsDirectoryView(
                savedPlaylists: savedPlaylists, rules: $rules,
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

    #if !targetEnvironment(macCatalyst)
    private var recentActions: some View {
        HStack(spacing: 18) {
            NavigationLink(value: Destination.report) {
                ShelfActionLabel(title: "听歌统计")
            }
            if account.recent.count > 6 {
                NavigationLink(value: Destination.recent) { SeeAllLabel() }
            }
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
    }

    private var categories: some View {
        let columns = typeSize > .xLarge ? 1 : (horizontalSize == .regular ? 4 : 2)
        let songCount = account.favorites.count + player.downloads.lazy.filter { !account.isFavorite($0.track) }.count
        let covers = account.favorites.prefix(12).compactMap(\.thumbnailCoverURL)
            + player.downloads.prefix(12).compactMap { $0.track.thumbnailCoverURL }
        let playlists = account.library.playlists.prefix(12).compactMap { $0.coverSong?.thumbnailCoverURL }
        let saved = savedPlaylists.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        let albums = savedAlbums.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        let artists = savedArtists.prefix(12).compactMap { $0.coverUrl.flatMap(URL.init) }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
            category(.songs, "歌曲", "\(songCount) 首", icon: "music.note", covers: covers)
            category(.playlists, "歌单", "\(account.library.playlists.count + savedPlaylists.count + rules.count) 个",
                     icon: "music.note.list", covers: playlists + saved)
            category(.albums, "专辑", "\(savedAlbums.count) 张", icon: "opticaldisc", covers: albums)
            category(.artists, "歌手", "\(savedArtists.count) 位", icon: "person.2", covers: artists)
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    // Reserve the same area for a stack, a single cover and an empty category.
    private var artworkSlot: CGFloat { 48 }

    private func categoryArtwork(_ destination: Destination, front: URL, back: URL?) -> some View {
        let album = destination == .albums
        let artist = destination == .artists
        let stacked = album || back != nil
        let side: CGFloat = stacked ? (artist ? 38 : 36) : artworkSlot
        let shape = RoundedRectangle(cornerRadius: artist ? side / 2 : 7, style: .continuous)
        return ZStack {
            if album {
                VinylDisc().frame(width: 38, height: 38).offset(x: 6, y: -1)
            } else if let back {
                CoverImage(url: back, cornerRadius: 7, isCircle: artist, side: side, requestPixels: 150)
                    .rotationEffect(.degrees(artist ? 0 : 9))
                    .offset(x: 5, y: -3)
            }
            CoverImage(url: front, cornerRadius: stacked ? 7 : 9, isCircle: artist, side: side, requestPixels: 150)
                .overlay {
                    if stacked {
                        shape.stroke(EnjoyTheme.cardSurface(for: colorScheme), lineWidth: 1.2)
                    }
                }
                .shadow(color: .black.opacity(stacked ? 0.19 : 0.10), radius: 3, y: 2)
                .rotationEffect(.degrees(stacked && !artist ? -7 : 0))
                .offset(x: stacked ? -5 : 0, y: stacked ? 3 : 0)
        }
        .frame(width: artworkSlot, height: artworkSlot)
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
                        .frame(width: artworkSlot, height: artworkSlot)
                        .background(Color.primary.opacity(0.045),
                                    in: RoundedRectangle(cornerRadius: destination == .artists ? artworkSlot / 2 : 12,
                                                         style: .continuous))
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.callout.weight(.semibold))
                    Text(count).font(EnjoyType.metadata.monospacedDigit())
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .minimumScaleFactor(0.82)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .frame(minHeight: 82)
            .foregroundStyle(EnjoyTheme.ink(colorScheme))
            .background { LibraryGlass(cover: covers.first) }
            .contentShape(RoundedRectangle(cornerRadius: LibraryGlass.radius, style: .continuous))
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: true))
        .accessibilityLabel(title)
        .accessibilityValue(count)
    }

    #endif
}

#if !targetEnvironment(macCatalyst)
/// Keep the glass live and let only the leading cover cast colour onto it.
private struct LibraryGlass: View {
    static let radius: CGFloat = 21
    let cover: URL?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var light: (url: URL, colors: ArtworkStore.SleeveColors)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let dark = scheme == .dark
        let solid = opaque || contrast == .increased
        ZStack {
            if solid {
                shape.fill(EnjoyTheme.cardSurface(for: scheme))
            } else {
                Color.clear.enjoyGlass(cornerRadius: Self.radius, interactive: true)
                if let light, light.url == cover {
                    // A fixed radius keeps the light near the stack even on iPad.
                    shape.fill(RadialGradient(
                        colors: [light.colors.body.opacity(dark ? 0.52 : 0.33),
                                 light.colors.edge.opacity(dark ? 0.20 : 0.13), .clear],
                        center: .leading, startRadius: 10, endRadius: 95))
                }
                shape.fill(LinearGradient(colors: [.white.opacity(dark ? 0.09 : 0.28), .clear,
                                                  .black.opacity(dark ? 0.08 : 0.032)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(LinearGradient(
                    colors: [.white.opacity(dark ? 0.34 : 0.86), .white.opacity(0.06),
                             .black.opacity(dark ? 0.26 : 0.09), .white.opacity(dark ? 0.20 : 0.64)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)
            }
        }
        .task(id: solid ? nil : cover) {
            guard !solid, let cover else { light = nil; return }
            guard let image = await ArtworkStore.shared.image(cover, pixels: ArtworkSizing.tilePixels) else { return }
            let colors = await ArtworkStore.shared.sleeveColors(image)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { light = (cover, colors) }
        }
        .accessibilityHidden(true)
    }
}
#endif

#if !targetEnvironment(macCatalyst)
private struct SongsDirectoryView: View {
    @Environment(AccountStore.self) private var account
    @State private var songsTab = 0
    let onAddToPlaylist: (Track) -> Void
    let onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            MusicTabs(labels: ["收藏歌曲", "离线歌曲"], selection: $songsTab)
                .padding(.horizontal, EnjoyLayout.margin)
            if songsTab == 0 {
                TrackCollectionListView(title: "歌曲", tracks: account.favorites, showDuration: true,
                                        onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection,
                                        embedded: true)
            } else {
                OfflineMusicPage(onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { EnjoyPageBackground() }
        .navigationTitle("歌曲")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
#endif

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
    var embedded = false

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private func selectionActions(_ rows: [Track]) -> some View {
        let chosen = rows.filter { selected.contains($0.id) }
        return HStack(spacing: 12) {
            let allSelected = !rows.isEmpty && chosen.count == rows.count
            Button {
                let ids = rows.map(\.id)
                if allSelected { selected.subtract(ids) }
                else { selected.formUnion(ids) }
            } label: {
                ShelfActionLabel(title: allSelected ? "取消全选" : "全选")
            }
            .disabled(rows.isEmpty)
            Spacer(minLength: 0)
            Text("已选 \(chosen.count) 首")
                .font(EnjoyType.metadata.monospacedDigit())
                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
            Menu {
                Button("添加到队尾", systemImage: "text.append") { player.enqueue(chosen) }
                Menu("加入歌单", systemImage: "music.note.list") {
                    ForEach(account.library.playlists) { list in
                        Button(list.name) { Task { await account.addMany(chosen, playlist: list.id) } }
                    }
                }
                .disabled(account.library.playlists.isEmpty)
            } label: {
                MoreActionsLabel(color: EnjoyTheme.secondaryInk(colorScheme))
            }
            .accessibilityLabel("所选歌曲的操作")
            .disabled(chosen.isEmpty)
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .padding(.horizontal, EnjoyLayout.margin)
    }

    var body: some View {
        let rows = sortedTracks(tracks, query, sort)
        ZStack {
            if !embedded { EnjoyPageBackground() }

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
                        selectionActions(rows)
                    }
                    if rows.count > 1 && !selecting {
                        HStack {
                            Text("\(rows.count) 首")
                                .font(EnjoyType.metadata.monospacedDigit())
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                            Spacer()
                            Button {
                                player.play(tracks: rows, startIndex: 0, openPlayer: true)
                            } label: {
                                #if targetEnvironment(macCatalyst)
                                Label("播放", systemImage: "play.fill")
                                    .font(EnjoyType.title)
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(accentColor.opacity(0.12), in: Capsule())
                                #else
                                ShelfActionLabel(title: "播放全部")
                                #endif
                            }
                            .buttonStyle(EnjoyPressStyle(compact: true))
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                        .padding(.bottom, 4)
                    }

                    if rows.isEmpty {
                        if query.isEmpty {
                            #if targetEnvironment(macCatalyst)
                            ContentUnavailableView("暂无歌曲", systemImage: "music.note").padding(.top, 80)
                            #else
                            if embedded {
                                LibraryEmptyState(title: "还没有收藏歌曲", icon: "heart",
                                                  detail: "轻点歌曲旁的心形，收藏的歌曲会出现在这里。")
                            } else {
                                ContentUnavailableView("暂无歌曲", systemImage: "music.note").padding(.top, 80)
                            }
                            #endif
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

private enum PlaylistGrid {
    static func columns(_ size: DynamicTypeSize) -> [GridItem] {
        size.isAccessibilitySize ? [GridItem(.flexible())] :
            [GridItem(.adaptive(minimum: 132, maximum: 212), spacing: 16, alignment: .top)]
    }
}

private struct PlaylistCoverStyle: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        content
            .clipShape(shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.08), lineWidth: 0.6) }
            .background(alignment: .top) {
                ForEach(1...2, id: \.self) { depth in
                    shape.fill(EnjoyTheme.ink(scheme).opacity(depth == 1 ? 0.14 : 0.075))
                        .padding(.horizontal, CGFloat(depth) * 9)
                        .offset(y: CGFloat(depth) * -5)
                }
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.20 : 0.09), radius: 5, y: 3)
            .padding(.top, 10)
            .accessibilityHidden(true)
    }
}

private struct PlaylistTile<Artwork: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let detail: String?
    var hasMenu = false
    @ViewBuilder let artwork: () -> Artwork

    var body: some View {
        let large = typeSize.isAccessibilitySize
        let layout = large ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        layout {
            artwork().frame(width: large ? 68 : nil)
            CoverCaption(title: title, credit: detail, lines: large ? 3 : 2)
                .padding(.trailing, hasMenu ? EnjoyLayout.buttonSide : 0)
                .frame(minHeight: detail == nil ? nil : EnjoyLayout.buttonSide, alignment: .leading)
        }
        .foregroundStyle(.primary)
        .contentShape(Rectangle())
    }
}

private struct PlaylistsDirectoryView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    let savedPlaylists: [SavedCollection]
    @Binding var rules: [ListeningRule]
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @State private var tab = 0
    @State private var showCreate = false
    @State private var newName = ""

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            #if targetEnvironment(macCatalyst)
            HStack {
                MusicTabs(labels: ["我的歌单", "收藏的歌单"], selection: $tab)
                Spacer()
                if tab == 0 {
                    Button { newName = ""; showCreate = true } label: {
                        Image(systemName: "plus").enjoyIcon(.action).foregroundStyle(accentColor).mediaDisc()
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
                    .accessibilityLabel("新建歌单")
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)
            playlistLists
            #else
            MusicTabs(labels: ["我的歌单", "收藏的歌单", "智能歌单"], selection: $tab)
                .padding(.horizontal, EnjoyLayout.margin)
            if tab == 2 {
                RuleDirectory(onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection, rules: $rules)
            } else {
                playlistLists
            }
            #endif
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { EnjoyPageBackground() }
        .navigationTitle("歌单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #if !targetEnvironment(macCatalyst)
        .toolbar {
            if tab == 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { newName = ""; showCreate = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("新建歌单")
                }
            }
        }
        #endif
        .sheet(isPresented: $showCreate) {
            NameEditorSheet(title: "新建歌单", value: $newName, submitLabel: "创建") { name in
                try await account.createPlaylist(name: name)
            }
        }
    }

    private var playlistLists: some View {
        ScrollView(showsIndicators: false) {
            VStack {
                if tab == 0 {
                    if account.library.playlists.isEmpty {
                        ContentUnavailableView("还没有自建歌单", systemImage: "music.note.list", description: Text("点右上角 + 创建你的第一个歌单"))
                            .padding(.top, 60)
                    } else {
                        LazyVGrid(columns: PlaylistGrid.columns(typeSize), alignment: .leading, spacing: 18) {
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
                        LazyVGrid(columns: PlaylistGrid.columns(typeSize), alignment: .leading, spacing: 18) {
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
            .padding(.top, 16)
            .playerClearance()
        }
    }

    private func playlistCard(coverURL: URL?, title: String, count: Int? = nil) -> some View {
        PlaylistTile(title: title, detail: count.map { "\($0) 首" }) {
            CoverImage(url: coverURL, cornerRadius: 0)
                .modifier(PlaylistCoverStyle())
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
            NameEditorSheet(title: "重命名歌单", value: $renameText) { name in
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
                              confirm: "删除歌单") {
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
                                    CoverImage(url: item.coverUrl.flatMap(URL.init), cornerRadius: 16)
                                    CoverCaption(title: item.name, credit: item.artist)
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

#if targetEnvironment(macCatalyst)
private struct OfflineMusicPage: View {
    @Environment(PlaybackEngine.self) private var player
    @State private var removing: Track?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    ShelfHeading(title: "已下载")
                    Text("\(player.downloads.count) 首").font(EnjoyType.metadata).foregroundStyle(.secondary)
                    Spacer()
                    if let policy = player.access {
                        Label("今日已下载 \(policy.used) / \(policy.limit) 首", systemImage: "arrow.down.circle")
                            .font(EnjoyType.metadata.monospacedDigit()).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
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
                        CoverImage(url: entry.track.thumbnailCoverURL, cornerRadius: 8, side: 48)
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
                        Text(entry.track.formattedDuration).font(EnjoyType.counter).foregroundStyle(.secondary)
                        Button { removing = entry.track } label: {
                            Image(systemName: "trash").enjoyButtonTarget()
                        }.buttonStyle(EnjoyPressStyle()).accessibilityLabel("删除下载")
                    }
                }
            }.padding(EnjoyLayout.margin)
            .frame(maxWidth: 960)
        }
        .background { EnjoyPageBackground() }
        .navigationTitle("离线音乐").navigationBarTitleDisplayMode(.inline)
        .task { await player.refreshDownloads(); await player.verifyAccess() }
        .confirmationDialog("删除本机下载？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { track in
            Button("删除《" + track.title + "》", role: .destructive) { Task { await player.deleteDownload(track.id) } }
        }
    }
}

#else
private struct OfflineMusicPage: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme
    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void
    @State private var removing: Track?
    @State private var showingInfo = false

    var body: some View {
        let downloads = player.downloads
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 0) {
                if let first = downloads.first {
                    HStack {
                        let total = downloads.reduce(Int64(0)) { $0 + $1.bytes }
                        Text("\(downloads.count) 首 · " + ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
                            .font(EnjoyType.metadata.monospacedDigit())
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button { play(first.track) } label: {
                            ShelfActionLabel(title: downloads.count == 1 ? "播放" : "播放全部")
                        }
                            .buttonStyle(EnjoyPressStyle(compact: true))
                            .fixedSize()
                            .accessibilityLabel("播放全部离线歌曲")
                    }
                    .padding(.bottom, 4)
                }
                if player.savingID != nil {
                    HStack(spacing: 12) {
                        ProgressView()
                        let title = player.currentTrack.flatMap { $0.id == player.savingID ? $0.title : nil }
                        Text(title.map { "正在下载《" + $0 + "》" } ?? "正在下载")
                            .font(EnjoyType.row).lineLimit(2)
                        Spacer()
                        Button { player.cancelDownload() } label: { ShelfActionLabel(title: "取消") }
                            .fixedSize()
                            .buttonStyle(EnjoyPressStyle(compact: true))
                            .accessibilityLabel("取消当前下载")
                    }.frame(minHeight: 48)
                }
                if downloads.isEmpty && player.savingID == nil {
                    LibraryEmptyState(title: "还没有离线歌曲", icon: "arrow.down",
                                      detail: "在播放页轻点「…」，选择「下载到本机」。")
                }
                ForEach(downloads, id: \.track.id) { entry in
                    TrackRowView(track: entry.track, showDuration: true, onTap: { play(entry.track) },
                                 onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection,
                                 download: entry, onDeleteDownload: { removing = entry.track })
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)
            .padding(.top, 8)
            .playerClearance()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingInfo = true } label: { Image(systemName: "info.circle") }
                    .accessibilityLabel("下载额度和离线说明")
            }
        }
        .task { await player.refreshDownloads(); await player.verifyAccess() }
        .sheet(isPresented: $showingInfo) {
            FrostedPanel(title: "下载与离线播放") {
                quota
                accessNotes
            }
        }
        .sheet(item: $removing) { track in
            PanelConfirmation(title: "删除本机下载？", message: "将从这台设备移除《" + track.title + "》，收藏和歌单会保留。",
                              confirm: "删除") {
                Task { await player.deleteDownload(track.id) }
            }
        }
    }

    @ViewBuilder private var quota: some View {
        if let policy = player.access {
            if policy.limit > 0 {
                Label("今日已下载 \(policy.used) / \(policy.limit) 首", systemImage: "arrow.down.circle")
            } else {
                Text("当前账号未开通离线下载")
            }
        }
    }

    private var accessNotes: some View {
        Text("下载额度在北京时间每天零点重置，同一天重试不重复计数。每 7 天至少联网验证一次，才能继续离线播放。")
            .font(EnjoyType.row).foregroundStyle(.secondary).lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func play(_ track: Track) {
        guard player.canReadDownloads else {
            player.reportAccessIssue()
            return
        }
        let tracks = player.downloads.map(\.track)
        guard let index = tracks.firstIndex(where: { $0.id == track.id }) else { return }
        player.play(tracks: tracks, startIndex: index, openPlayer: true)
    }
}

private struct LibraryEmptyState: View {
    let title: String
    let icon: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            VinylDisc().frame(width: 96, height: 96)
                .overlay {
                    Image(systemName: icon).font(.headline).foregroundStyle(.black)
                        .frame(width: 38, height: 38).background(.white, in: Circle())
                }
                .shadow(color: .black.opacity(0.14), radius: 9, y: 5)
                .padding(.bottom, 12)
                .accessibilityHidden(true)
            Text(title).font(EnjoyType.section)
            Text(detail).font(EnjoyType.row).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 72)
    }
}

#endif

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
    @Binding var rules: [ListeningRule]
    @State private var editing: ListeningRule?
    private var key: String { "smart.rules." + account.preferencesKey }

    var body: some View {
        ZStack {
            #if targetEnvironment(macCatalyst)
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
                                    CoverImage(url: rows.first?.thumbnailCoverURL, cornerRadius: 9, side: 54)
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
                        .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
                    }
                    Button { editing = ListeningRule() } label: {
                        Label("新建智能歌单", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 45)
                    }.buttonStyle(EnjoyPressStyle())
                }.padding().playerClearance()
                .frame(maxWidth: 860)
            }
            #else
            SmartPlaylistGrid(rules: rules, edit: { editing = $0 }, remove: { rule in
                rules.removeAll { $0.id == rule.id }
                save()
            }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .navigationTitle("智能歌单").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .sheet(item: $editing) { rule in
            #if targetEnvironment(macCatalyst)
            RuleEditor(rule: rule, save: update)
            #else
            SmartRuleSheet(rule: rule, creating: !rules.contains { $0.id == rule.id }, save: update)
            #endif
        }
    }

    private func update(_ value: ListeningRule) {
        if let i = rules.firstIndex(where: { $0.id == value.id }) { rules[i] = value }
        else { rules.append(value) }
        save()
        editing = nil
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: key) }
}

#if targetEnvironment(macCatalyst)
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
#endif

#if !targetEnvironment(macCatalyst)
private struct SmartPlaylistGrid: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize
    let rules: [ListeningRule]
    let edit: (ListeningRule) -> Void
    let remove: (ListeningRule) -> Void
    let onAddToPlaylist: (Track) -> Void
    let onOpenCollection: (CollectionRoute) -> Void
    @State private var deleting: ListeningRule?

    var body: some View {
        let library = account.library.playlists.flatMap(\.tracks)
        let offline = player.downloads.map(\.track)
        ScrollView(showsIndicators: false) {
            if rules.isEmpty {
                LibraryEmptyState(title: "还没有智能歌单", icon: "wand.and.stars",
                                  detail: "轻点右上角的加号，按歌手和收听习惯自动选歌。")
                    .padding(.horizontal, EnjoyLayout.margin)
                    .playerClearance()
            } else {
                LazyVGrid(columns: PlaylistGrid.columns(typeSize), alignment: .leading, spacing: 18) {
                    ForEach(rules) { rule in
                        let tracks = rule.results(favorites: account.favorites, recent: account.recent,
                                                  library: library, offline: offline)
                        tile(rule, tracks: tracks)
                    }
                }
                .padding(.top, 16)
                .padding(.horizontal, EnjoyLayout.margin)
                .playerClearance()
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { edit(ListeningRule()) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("新建智能歌单")
            }
        }
        .sheet(item: $deleting) { rule in
            PanelConfirmation(title: "删除智能歌单？", message: "将删除「" + rule.name + "」和对应规则，歌曲会保留。",
                              confirm: "删除") { remove(rule) }
        }
    }

    private func tile(_ rule: ListeningRule, tracks: [Track]) -> some View {
        let large = typeSize.isAccessibilitySize
        let label = PlaylistTile(title: rule.name, detail: tracks.isEmpty ? "暂无匹配 · 编辑" : "\(tracks.count) 首",
                                 hasMenu: true) {
            SmartArtwork(tracks: tracks)
        }
        return Group {
            if tracks.isEmpty {
                Button { edit(rule) } label: { label }
            } else {
                NavigationLink {
                    TrackCollectionListView(title: rule.name, tracks: tracks, showDuration: true,
                                            onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                } label: { label }
            }
        }
        .buttonStyle(EnjoyPressStyle())
        .foregroundStyle(.primary)
        .overlay(alignment: large ? .trailing : .bottomTrailing) {
            Menu {
                Button("编辑规则", systemImage: "pencil") { edit(rule) }
                Button("删除歌单", systemImage: "trash", role: .destructive) { deleting = rule }
            } label: {
                MoreActionsLabel(color: EnjoyTheme.secondaryInk(scheme))
            }
            .tint(EnjoyTheme.secondaryInk(scheme))
            .accessibilityLabel(rule.name + "的更多操作")
        }
    }
}

/// Use the songs that actually matched. A small set keeps one full cover.
private struct SmartArtwork: View {
    @Environment(\.colorScheme) private var scheme
    let tracks: [Track]

    private var covers: [URL] {
        var urls: [URL] = []
        for track in tracks {
            if let url = track.thumbnailCoverURL, !urls.contains(url) { urls.append(url) }
            if urls.count == 4 { break }
        }
        return urls
    }

    var body: some View {
        let images = covers
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        Color.clear.aspectRatio(1, contentMode: .fit)
            .overlay {
                if images.count == 4 {
                    VStack(spacing: 1) {
                        ForEach(0..<2, id: \.self) { row in
                            HStack(spacing: 1) {
                                ForEach(0..<2, id: \.self) { col in
                                    CoverImage(url: images[2 * row + col], cornerRadius: 0, requestPixels: 300).clipped()
                                }
                            }
                        }
                    }
                } else if let url = images.first {
                    CoverImage(url: url, cornerRadius: 0)
                } else {
                    shape.fill(EnjoyTheme.cardSurface(for: scheme))
                        .overlay { Image(systemName: "wand.and.stars").font(.title).foregroundStyle(.secondary) }
                }
            }
            .modifier(PlaylistCoverStyle())
    }
}

private struct SmartRuleSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var rule: ListeningRule
    let creating: Bool
    let save: (ListeningRule) -> Void
    private var title: String { rule.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let rows = rule.results(favorites: account.favorites, recent: account.recent,
                                library: account.library.playlists.flatMap(\.tracks), offline: player.downloads.map(\.track))
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 22) {
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                        AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        SmartArtwork(tracks: rows).frame(width: 86)
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("歌单名称", text: $rule.name)
                                .font(.title3.bold()).submitLabel(.done)
                                .accessibilityLabel("歌单名称")
                            Text(rows.isEmpty ? "暂无匹配歌曲" : "已匹配 \(rows.count) 首")
                                .font(EnjoyType.row).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ShelfHeading(title: "歌手")
                        TextField("不限，多位歌手用逗号分隔", text: $rule.artists)
                            .font(EnjoyType.row).submitLabel(.done).accessibilityLabel("歌手")
                            .padding(.horizontal, 16).frame(minHeight: 50)
                            .enjoyGlass(cornerRadius: 18)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ShelfHeading(title: "筛选条件")
                        VStack(spacing: 0) {
                            Toggle("仅收藏歌曲", isOn: $rule.favoritesOnly).frame(minHeight: 50)
                            Toggle("仅离线歌曲", isOn: $rule.downloadsOnly).frame(minHeight: 50)
                            Toggle("排除最近播放", isOn: $rule.excludeRecent).frame(minHeight: 50)
                            Toggle("排除现场版", isOn: $rule.excludeLive).frame(minHeight: 50)
                            Stepper("最多 \(rule.limit) 首", value: $rule.limit, in: 10...500, step: 10).frame(minHeight: 50)
                        }
                        .font(EnjoyType.title)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .enjoyGlass(cornerRadius: 21)
                        Text("从收藏、歌单、离线音乐和最近播放中自动选歌。")
                            .font(EnjoyType.caption).foregroundStyle(.secondary).padding(.horizontal, 4)
                    }
                }
                .padding(EnjoyLayout.margin)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { EnjoyPageBackground() }
            .navigationTitle(creating ? "新建智能歌单" : "编辑智能歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(creating ? "创建" : "保存") {
                        var value = rule
                        value.name = title
                        save(value)
                    }.disabled(title.isEmpty)
                }
            }
        }
        .presentationDetents([.large])
    }
}
#endif
