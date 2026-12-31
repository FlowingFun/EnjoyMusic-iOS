import SwiftUI

struct ExploreView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var searchResult: CatalogSearchResponse?
    @State private var filter = 0
    @State private var artistColumns = 3
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    private static let chartPreviewCount = 8
    @State private var charts: [CatalogPage] = []
    @State private var isLoadingCharts = false
    @State private var chartsError: String?
    @State private var isEditingHistory = false
    @FocusState private var searchFocused: Bool
    #if targetEnvironment(macCatalyst)
    @Environment(\.desktopSearch) private var desktopSearch
    @Environment(\.isEnabled) private var enabled
    #endif

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            EnjoyTabBackground()

            WaveRefreshScrollView(onRefresh: {
                if trimmedQuery.isEmpty {
                    await loadCharts()
                } else {
                    runSearch(trimmedQuery, immediate: true)
                    await searchTask?.value
                }
            }) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    #if targetEnvironment(macCatalyst)
                    HStack {
                        PageHeading(tab: .explore).frame(width: 160)
                        Spacer(minLength: 12)
                        searchBar.frame(maxWidth: 440).padding(.top, 8)
                    }.padding(.trailing, EnjoyLayout.margin)
                    #else
                    PageHeading(tab: .explore)
                    searchBar.padding(.horizontal, EnjoyLayout.margin)
                    #endif

                    if trimmedQuery.isEmpty {
                        if !account.searchHistory.isEmpty {
                            historySection
                        }
                        chartsSection
                    } else {
                        searchResultsSection
                    }
                }
                .playerClearance()
                .keyboardBackdrop(active: searchFocused) { searchFocused = false }
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .toolbar(.hidden, for: .navigationBar)
        #if targetEnvironment(macCatalyst)
        .onChange(of: enabled) { if !enabled { searchFocused = false } }
        .onChange(of: desktopSearch.wrappedValue, initial: true) { _, requested in
            if requested {
                searchFocused = true
                desktopSearch.wrappedValue = false
            }
        }
        #endif
        .onDisappear { searchFocused = false }
        .onChange(of: player.isPlayerPresented) { _, visible in
            if visible { searchFocused = false }
        }
        .onChange(of: query) { oldValue, newValue in
            guard oldValue.trimmingCharacters(in: .whitespacesAndNewlines) != trimmedQuery else { return }
            isEditingHistory = false
            filter = 0
            let q = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty {
                searchTask?.cancel()
                searchResult = nil
                searchError = nil
                isSearching = false
            } else {
                // Never leave a previous query's rows tappable during debounce.
                searchResult = nil
                runSearch(q, immediate: false)
            }
        }
        .task {
            if charts.isEmpty {
                await loadCharts()
            }
        }
    }

    // MARK: - Pill Glass Search Bar (`.page-search #search`)

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .enjoyIcon(.action)
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)

            TextField("搜索歌曲、歌手或专辑", text: $query,
                      prompt: Text("搜索歌曲、歌手或专辑").foregroundColor(EnjoyTheme.secondaryInk(colorScheme)))
                .font(.callout)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .padding(.trailing, query.isEmpty ? 16 : 0)
                .onSubmit {
                    searchFocused = false
                    if !trimmedQuery.isEmpty {
                        account.addSearchHistory(trimmedQuery)
                        runSearch(trimmedQuery, immediate: true)
                    }
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    searchFocused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .enjoyIcon(.action)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        .enjoyButtonTarget()
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .accessibilityLabel("清空搜索")
            }
        }
        .padding(.leading, 16)
        .background {
            Color.clear.contentShape(Capsule())
                .onTapGesture { searchFocused = true }
                .accessibilityHidden(true)
        }
        #if targetEnvironment(macCatalyst)
        .frame(minHeight: 40)
        .enjoyGlass(cornerRadius: 22)
        #else
        .frame(minHeight: 48)
        .enjoyGlass(cornerRadius: 24)
        #endif
        .overlay(Capsule().strokeBorder(accentColor.opacity(searchFocused ? 0.45 : 0), lineWidth: 1.5).allowsHitTesting(false))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: searchFocused)
    }

    // MARK: - Search History Chips (`.discover-history`)

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                ShelfHeading(title: "搜索历史")
                Spacer()
                if isEditingHistory {
                    Button(role: .destructive) {
                        searchFocused = false
                        account.clearSearchHistory()
                        isEditingHistory = false
                    } label: {
                        Text("全部删除").font(EnjoyType.caption)
                            .foregroundStyle(EnjoyTheme.destructiveInk(colorScheme))
                            .frame(minHeight: EnjoyLayout.buttonSide)
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                }
                Button {
                    searchFocused = false
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { isEditingHistory.toggle() }
                } label: {
                    if isEditingHistory {
                        Text("完成")
                            .font(EnjoyType.caption)
                            .enjoyButtonTarget()
                            .foregroundStyle(accentColor)
                    } else {
                        Image(systemName: "trash")
                            .enjoyIcon(.compact)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                            .enjoyButtonTarget()
                    }
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .accessibilityLabel(isEditingHistory ? "完成" : "管理搜索历史")
            }
            .frame(minHeight: EnjoyLayout.buttonSide)
            .padding(.leading, EnjoyLayout.margin)
            .padding(.trailing, 10)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(account.searchHistory, id: \.self) { term in
                        Button {
                            searchFocused = false
                            if isEditingHistory {
                                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                                    account.removeSearchHistory(term)
                                    if account.searchHistory.isEmpty { isEditingHistory = false }
                                }
                            } else {
                                query = term
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(term)
                                    .font(EnjoyType.row)
                                    .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                    .lineLimit(1)
                                    .frame(maxWidth: 230)
                                if isEditingHistory {
                                    Image(systemName: "xmark.circle")
                                        .enjoyIcon(.small)
                                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                }
                            }
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6)
                            .frame(minHeight: 34)
                            #if targetEnvironment(macCatalyst)
                            .background(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.08), in: Capsule())
                            .enjoyGlass(cornerRadius: 24, interactive: true)
                            #else
                            .background(Color.primary.opacity(colorScheme == .dark ? 0.085 : 0.055), in: Capsule())
                            #endif
                            .frame(minHeight: EnjoyLayout.buttonSide)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))
                        .accessibilityLabel(isEditingHistory ? "移除搜索记录，\(term)" : "搜索，\(term)")
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, EnjoyLayout.margin, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
    }

    // MARK: - Charts

    #if targetEnvironment(macCatalyst)
    private func chartTone(_ chart: CatalogPage) -> AccentTone {
        // Use a stable hue even if only a subset of charts could load.
        switch (chart.source, chart.id) {
        case ("qqmusic", "62"): return .mint
        case ("qqmusic", "26"): return .rose
        case ("qqmusic", "4"): return .sky
        default:
            if chart.name.contains("热歌") { return .rose }
            if chart.name.contains("飙升") { return .mint }
            return .sky
        }
    }

    #endif

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ShelfHeading(title: "排行榜")
                Spacer()
            }
            .padding(.horizontal, EnjoyLayout.margin)

            if isLoadingCharts && charts.isEmpty {
                LoadingRows(count: Self.chartPreviewCount).padding(.horizontal, EnjoyLayout.margin)
            } else if let chartsError, charts.isEmpty {
                ContentUnavailableView {
                    Label("榜单暂不可用", systemImage: "chart.bar.xaxis")
                } description: {
                    Text(chartsError)
                } actions: {
                    Button("重试") {
                        searchFocused = false
                        Task { await loadCharts() }
                    }
                        .buttonStyle(EnjoyPressStyle(pill: true))
                }
                .padding(.top, 24)
            } else {
                #if targetEnvironment(macCatalyst)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 292), spacing: 18)], alignment: .leading, spacing: 22) {
                    ForEach(charts, id: \.id) { chart in chartCard(chart) }
                }.padding(.horizontal, EnjoyLayout.margin)
                #else
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(charts, id: \.id) { chart in
                            chartCard(chart)
                                .containerRelativeFrame(.horizontal) { width, _ in
                                    min(350, max(240, width * 0.83))
                                }
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, EnjoyLayout.margin, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned)
                #endif
            }
        }
    }

    private func chartCard(_ chart: CatalogPage) -> some View {
        #if targetEnvironment(macCatalyst)
        let tone = chartTone(chart)
        let rankInk = tone.ink(colorScheme)
        let art = chart.tracks.first?.thumbnailCoverURL ?? chart.coverUrl.flatMap(URL.init)
        #else
        let rankInk = EnjoyTheme.secondaryInk(colorScheme)
        let art = chart.tracks.first?.resolvedCoverURL ?? chart.coverUrl.flatMap(URL.init)
        #endif
        return VStack(spacing: 0) {
            Button {
                searchFocused = false
                onOpenCollection(.chart(source: chart.source, id: chart.id, title: chart.name, cover: chart.coverUrl))
            } label: {
                #if targetEnvironment(macCatalyst)
                HStack(spacing: 14) {
                    CoverImage(url: art, cornerRadius: 11, side: 60)
                    Text(chart.name).font(.system(size: 20, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right").font(.callout)
                }.padding(14).background(tone.wash.opacity(0.12))
                #else
                HStack {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(chart.name).font(.title2.bold()).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "arrow.up.right").enjoyIcon(.compact)
                            .mediaDisc(36, overArtwork: true)
                            .environment(\.colorScheme, .dark)
                    }
                    Spacer(minLength: 58)
                }
                .foregroundStyle(.white)
                .padding(18).frame(maxWidth: .infinity, minHeight: 130)
                .background { ChartBanner(url: art) }
                .contentShape(Rectangle())
                #endif
            }
            .buttonStyle(EnjoyPressStyle())
            .accessibilityLabel("查看" + chart.name)
            ForEach(chart.tracks.prefix(Self.chartPreviewCount).indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Text(String(index + 1)).font(.callout.monospacedDigit())
                        .foregroundStyle(rankInk).frame(width: 16)
                    TrackRowView(track: chart.tracks[index], showDuration: false,
                                 onTap: {
                                     searchFocused = false
                                     player.play(tracks: chart.tracks, startIndex: index, openPlayer: true)
                                 }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection,
                                 onShowOptions: { searchFocused = false })
                }.padding(.leading, 12).padding(.trailing, 4)
            }
        }
        .padding(.bottom, 10)
        #if targetEnvironment(macCatalyst)
        .background(tone.wash.opacity(0.048))
        .background(EnjoyTheme.pageBase(for: colorScheme))
        #else
        .backgroundPreferenceValue(ChartTint.self) { colors in
            EnjoyTheme.cardSurface(for: colorScheme)
                .overlay {
                    if let colors {
                        let dark = colorScheme == .dark
                        LinearGradient(stops: [
                            .init(color: colors.edge.opacity(dark ? 0.32 : 0.30), location: 0),
                            .init(color: colors.body.opacity(dark ? 0.21 : 0.17), location: 0.32),
                            .init(color: colors.body.opacity(dark ? 0.10 : 0.08), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
                }
        }
        #endif
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private var searchResultsSection: some View {
        if isSearching && searchResult == nil {
            LoadingRows().padding(.horizontal, EnjoyLayout.margin)
        } else if let searchError {
            ContentUnavailableView {
                Label("搜索失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(searchError)
            } actions: {
                Button("重试") { runSearch(trimmedQuery, immediate: true) }
                    .buttonStyle(EnjoyPressStyle(pill: true))
            }
        } else if let result = searchResult {
            let artists = result.artists ?? []
            let albums = result.albums ?? []
            MusicTabs(labels: ["综合", "歌手", "歌曲", "专辑"], selection: $filter)
                .padding(.horizontal, EnjoyLayout.margin)
                .onChange(of: filter) { _, _ in searchFocused = false }
            if filter == 0 {
                if !artists.isEmpty { artistResults(artists, all: false) }
                if !result.tracks.isEmpty { songs(result.tracks, limit: 4) }
                if !albums.isEmpty { albumResults(albums, all: false) }
                if artists.isEmpty && albums.isEmpty && result.tracks.isEmpty {
                    ContentUnavailableView.search(text: trimmedQuery)
                }
            } else if filter == 1 && !artists.isEmpty {
                artistResults(artists, all: true)
            } else if filter == 2 && !result.tracks.isEmpty {
                songs(result.tracks, limit: result.tracks.count)
            } else if filter == 3 && !albums.isEmpty {
                albumResults(albums, all: true)
            } else {
                ContentUnavailableView.search(text: trimmedQuery)
            }
        }
    }

    private func artistResults(_ artists: [SearchCollection], all: Bool) -> some View {
        // A partial name still gets the first shelf. Keep an exact match at
        // its head without disturbing the ranking of the other artists.
        var ranked = artists
        if let index = artists.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(trimmedQuery) == .orderedSame }),
           index != 0 {
            let match = ranked.remove(at: index)
            ranked.insert(match, at: 0)
        }
        return VStack(alignment: .leading, spacing: 14) {
            if !all { resultHeading("歌手", more: ranked.count > artistColumns, tab: 1) }
            ArtistPortraitGrid(artists: ranked, all: all, columnCount: $artistColumns) { route in
                selectResult()
                onOpenCollection(route)
            }
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func resultHeading(_ title: String, more: Bool, tab: Int) -> some View {
        HStack {
            ShelfHeading(title: title)
            Spacer()
            if more {
                Button { searchFocused = false; filter = tab } label: { SeeAllLabel() }
                    .buttonStyle(EnjoyPressStyle(compact: true))
            }
        }
    }

    private func songs(_ tracks: [Track], limit: Int) -> some View {
        VStack(spacing: 6) {
            if filter == 0 { resultHeading("歌曲", more: tracks.count > limit, tab: 2) }
            #if targetEnvironment(macCatalyst)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 344), spacing: 36)], spacing: 0) {
                searchSongRows(tracks, limit: limit)
            }
            #else
            LazyVStack(spacing: 0) { searchSongRows(tracks, limit: limit) }
            #endif
        }.padding(.horizontal, EnjoyLayout.margin)
    }

    private func searchSongRows(_ tracks: [Track], limit: Int) -> some View {
        ForEach(tracks.prefix(limit).indices, id: \.self) { index in
            TrackRowView(track: tracks[index], onTap: {
                selectResult()
                player.play(tracks: tracks, startIndex: index, openPlayer: true)
            }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection,
            onShowOptions: { searchFocused = false })
        }
    }

    private func albumResults(_ albums: [SearchCollection], all: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        let previewCount = 6
        #else
        let previewCount = 2
        #endif
        return VStack(spacing: 12) {
            if !all { resultHeading("专辑", more: albums.count > previewCount, tab: 3) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 16)], spacing: 18) {
                ForEach(albums.prefix(all ? albums.count : previewCount).indices, id: \.self) { i in
                    let album = albums[i]
                    Button {
                        selectResult()
                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name, cover: album.coverUrl))
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 16)
                            Text(album.name).font(EnjoyType.title).lineLimit(1)
                            Text(album.artist ?? "").font(EnjoyType.metadata).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }.buttonStyle(EnjoyPressStyle())
                }
            }
        }.padding(.horizontal, EnjoyLayout.margin)
    }

    private func selectResult() {
        searchFocused = false
        account.addSearchHistory(trimmedQuery)
    }

    private func runSearch(_ text: String, immediate: Bool) {
        searchTask?.cancel()
        searchError = nil
        isSearching = true
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            do {
                let res = try await APIClient.shared.search(query: text)
                guard !Task.isCancelled else { return }
                searchResult = res
            } catch {
                guard !Task.isCancelled else { return }
                searchError = error.localizedDescription
            }
            isSearching = false
        }
    }

    private func loadCharts() async {
        guard !isLoadingCharts else { return }
        isLoadingCharts = true
        chartsError = nil
        defer { isLoadingCharts = false }
        do {
            let res = try await APIClient.shared.fetchCharts()
            charts = res.charts
        } catch {
            guard !Task.isCancelled else { return }
            if charts.isEmpty { chartsError = error.localizedDescription }
            else { account.showToast("榜单刷新失败，请稍后重试") }
        }
    }
}

/// Search results and collaborator credits use identical sizing and navigation.
struct ArtistPortraitGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let artists: [SearchCollection]
    let all: Bool
    var fetchProfiles = false
    @Binding var columnCount: Int
    let open: (CollectionRoute) -> Void

    var body: some View {
        let gap: CGFloat = 16
        #if targetEnvironment(macCatalyst)
        let minimum: CGFloat = 120
        #else
        let minimum: CGFloat = typeSize.isAccessibilitySize ? 136 : 92
        #endif
        let columns = Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: columnCount)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
            ForEach(artists.prefix(all ? artists.count : columnCount), id: \.self) { artist in
                ArtistPortraitButton(artist: artist, fetchProfile: fetchProfiles, open: open)
            }
        }
        .onGeometryChange(for: Int.self) { bounds in
            max(1, Int((bounds.size.width + gap) / (minimum + gap)))
        } action: { columnCount = $0 }
    }
}

private struct ArtistPortraitButton: View {
    @Environment(\.colorScheme) private var scheme
    @State private var portrait: String?
    let artist: SearchCollection
    let fetchProfile: Bool
    let open: (CollectionRoute) -> Void

    var body: some View {
        let cover = artist.coverUrl ?? portrait
        Button {
            open(.artist(source: artist.source, id: artist.id, title: artist.name, cover: cover))
        } label: {
            VStack(spacing: 9) {
                Group {
                    if let cover, !cover.isEmpty, let url = URL(string: cover) {
                        CoverImage(url: url, isCircle: true)
                    } else {
                        Circle().fill(EnjoyTheme.cardSurface(for: scheme))
                            .aspectRatio(1, contentMode: .fit)
                            .overlay {
                                Image(systemName: "person.fill").enjoyIcon(.placeholder)
                                    .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                            }
                    }
                }
                .frame(maxWidth: 146)
                Text(artist.name).font(EnjoyType.title)
                    .foregroundStyle(EnjoyTheme.ink(scheme))
                    .multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityLabel("歌手，" + artist.name)
        .task(id: artist) {
            guard fetchProfile, cover == nil else { return }
            let url = await CatalogCache.shared.portrait(for: artist)
            guard !Task.isCancelled else { return }
            portrait = url
        }
    }
}


#if !targetEnvironment(macCatalyst)
/// Each card reads only its own banner's colours, even when two charts
/// share the same number-one track. No second cover request is needed.
private struct ChartTint: PreferenceKey {
    static var defaultValue: ArtworkStore.SleeveColors? { nil }
    static func reduce(value: inout ArtworkStore.SleeveColors?, nextValue: () -> ArtworkStore.SleeveColors?) {
        value = nextValue() ?? value
    }
}

private struct ChartBanner: View {
    let url: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var artwork: (url: URL, image: UIImage, soft: UIImage?, colors: ArtworkStore.SleeveColors)?

    private struct Request: Equatable {
        let url: URL?
        let size: CGSize
    }

    var body: some View {
        let current = artwork?.url == url ? artwork : nil
        GeometryReader { bounds in
            let request = Request(url: url, size: bounds.size)
            // Keep the original crop and hit target. Only the defocused image
            // extends under the first row, inside the card's rounded clip.
            Color.clear
                .frame(width: bounds.size.width, height: bounds.size.height + 40)
                .overlay {
                    if let soft = current?.soft {
                        Image(uiImage: soft).resizable().scaledToFill()
                    }
                }
                .overlay(alignment: .top) {
                    Color.clear.frame(height: bounds.size.height)
                        .overlay {
                            if let image = current?.image ?? url.flatMap({ ArtworkStore.shared.cachedImage($0) }) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                CoverPlaceholder()
                            }
                        }
                        .mask { fade(height: 84) }
                }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0.58), location: 0),
                        .init(color: .black.opacity(0.50), location: 0.34),
                        .init(color: .clear, location: 0.92)
                    ], startPoint: .leading, endPoint: .trailing)
                }
                .mask { fade(height: 132) }
                .task(id: request) {
                    guard let url, let image = await ArtworkStore.shared.image(url), !Task.isCancelled else { return }
                    let colors = await ArtworkStore.shared.sleeveColors(image, bannerSize: request.size)
                    let soft = await ArtworkStore.shared.blurredPoster(image)
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                        artwork = (url, image, soft, colors)
                    }
                }
        }
        .preference(key: ChartTint.self, value: current?.colors)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // Fade texture before fading colour. Anchor both ramps to the first row
    // so a taller Dynamic Type title gets more solid artwork, not more haze.
    private func fade(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black.opacity(0.96), location: 0.15),
                .init(color: .black.opacity(0.80), location: 0.31),
                .init(color: .black.opacity(0.51), location: 0.49),
                .init(color: .black.opacity(0.20), location: 0.68),
                .init(color: .black.opacity(0.04), location: 0.85),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom)
            .frame(height: height)
        }
    }
}
#endif
