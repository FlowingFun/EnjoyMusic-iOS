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
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    @State private var charts: [CatalogPage] = []
    @State private var isLoadingCharts = false
    @State private var chartsError: String?
    @State private var isEditingHistory = false
    @FocusState private var searchFocused: Bool

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            WaveRefreshScrollView(onRefresh: {
                if trimmedQuery.isEmpty {
                    await loadCharts()
                } else {
                    runSearch(trimmedQuery, immediate: true)
                    await searchTask?.value
                }
            }) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    PageHeading(tab: .explore)
                    searchBar
                        .padding(.horizontal, EnjoyLayout.margin)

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
        .onDisappear { searchFocused = false }
        .onChange(of: player.isPlayerPresented) { _, visible in
            if visible { searchFocused = false }
        }
        .onChange(of: query) { _, newValue in
            let q = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if q.isEmpty {
                searchTask?.cancel()
                searchResult = nil
                searchError = nil
                isSearching = false
            } else {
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
                .padding(.leading, 14)

            TextField("搜索歌曲、歌手或专辑", text: $query)
                .font(.callout)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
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
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark.circle")
                        .enjoyIcon(.action)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        .enjoyButtonTarget()
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .accessibilityLabel("清空搜索")
            }
        }
        .frame(minHeight: 52)
        .enjoyGlass(cornerRadius: 26)
        .overlay(Capsule().strokeBorder(accentColor.opacity(searchFocused ? 0.45 : 0), lineWidth: 1.5).allowsHitTesting(false))
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: searchFocused)
    }

    // MARK: - Search History Chips (`.discover-history`)

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ShelfHeading(title: "搜索历史", symbol: "clock.arrow.circlepath")
                Spacer()
                if isEditingHistory {
                    Button("全部删除") {
                        searchFocused = false
                        account.clearSearchHistory()
                        isEditingHistory = false
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                    .font(EnjoyType.caption)
                    .foregroundStyle(accentColor)
                    .padding(.trailing, 8)
                }
                Button {
                    searchFocused = false
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.2)) { isEditingHistory.toggle() }
                } label: {
                    if isEditingHistory {
                        Text("完成")
                            .font(EnjoyType.caption)
                            .foregroundStyle(accentColor)
                    } else {
                        Image(systemName: "trash")
                            .enjoyIcon(.compact)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                            .enjoyButtonTarget()
                    }
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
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
                                Image(systemName: "magnifyingglass")
                                    .enjoyIcon(.small)
                                    .foregroundStyle(accentColor)
                                Text(term)
                                    .font(EnjoyType.metadata)
                                    .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                    .lineLimit(1)
                                if isEditingHistory {
                                    Image(systemName: "xmark.circle")
                                        .enjoyIcon(.small)
                                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                }
                            }
                            .padding(.horizontal, 13)
                            .frame(minHeight: 40)
                            .background(accentColor.opacity(colorScheme == .dark ? 0.16 : 0.08), in: Capsule())
                            .enjoyGlass(cornerRadius: 24, interactive: true)
                            .frame(minHeight: EnjoyLayout.buttonSide)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(EnjoyPressStyle(hasGlass: true))
                        .accessibilityLabel(isEditingHistory ? "移除搜索记录，\(term)" : "搜索，\(term)")
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    // MARK: - Charts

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

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ShelfHeading(title: "排行榜", symbol: "chart.bar.fill")
                Spacer()
            }
            .padding(.horizontal, EnjoyLayout.margin)

            if isLoadingCharts && charts.isEmpty {
                LoadingRows().padding(.horizontal, EnjoyLayout.margin)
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 16)], spacing: 16) {
                    ForEach(charts, id: \.id) { chart in
                        let tone = chartTone(chart)
                        Button {
                            searchFocused = false
                            onOpenCollection(.chart(source: chart.source, id: chart.id, title: chart.name, cover: chart.coverUrl))
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    CoverImage(url: chart.coverUrl.flatMap(URL.init), cornerRadius: EnjoyLayout.coverRadius, side: EnjoyLayout.coverSide)

                                    Text(chart.name)
                                        .font(EnjoyType.title)
                                        .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    Spacer(minLength: 4)

                                    Image(systemName: "chevron.right")
                                        .enjoyIcon(.small)
                                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                }

                                VStack(spacing: 8) {
                                    ForEach(Array(chart.tracks.prefix(3).enumerated()), id: \.offset) { idx, t in
                                        HStack(spacing: 8) {
                                            Text("\(idx + 1)")
                                                .font(EnjoyType.counter.weight(.medium))
                                                .foregroundStyle(tone.ink(colorScheme))
                                                .frame(width: 18, alignment: .leading)
                                            Text(t.title)
                                                .font(EnjoyType.row)
                                                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                                .lineLimit(1)
                                            Spacer(minLength: 8)
                                            Text(t.artist)
                                                .font(EnjoyType.metadata)
                                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                                .lineLimit(1)
                                                .frame(maxWidth: 92, alignment: .trailing)
                                        }
                                        .frame(minHeight: 24)
                                    }
                                }
                            }
                            .padding(16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
                                shape.fill(EnjoyTheme.cardSurface(for: colorScheme))
                                shape.fill(LinearGradient(colors: [tone.wash.opacity(0.17), tone.wash.opacity(0.025)],
                                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                            }
                        }
                        .buttonStyle(EnjoyPressStyle())
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
            }
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var searchResultsSection: some View {
        if isSearching && searchResult == nil {
            LoadingRows().padding(.horizontal, EnjoyLayout.margin)
        } else if let searchError {
            ContentUnavailableView("搜索失败", systemImage: "exclamationmark.triangle", description: Text(searchError))
                .padding(.top, 40)
        } else if let result = searchResult {
            let artists = result.artists ?? []
            let albums = result.albums ?? []
            if artists.isEmpty && albums.isEmpty && result.tracks.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
                    .padding(.top, 40)
            } else {
                if !artists.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("歌手")
                            .font(EnjoyType.section)
                            .padding(.horizontal, EnjoyLayout.margin)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(artists) { artist in
                                    Button {
                                        selectResult()
                                        onOpenCollection(.artist(source: artist.source, id: artist.id, title: artist.name, cover: artist.coverUrl))
                                    } label: {
                                        VStack(spacing: 8) {
                                            CoverImage(url: artist.coverUrl.flatMap(URL.init), isCircle: true, side: 88)
                                            Text(artist.name)
                                                .font(EnjoyType.caption)
                                                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                                .lineLimit(1)
                                        }
                                        .frame(width: 92)
                                    }
                                    .buttonStyle(EnjoyPressStyle())
                                }
                            }
                            .padding(.horizontal, EnjoyLayout.margin)
                        }
                    }
                }

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("专辑")
                            .font(EnjoyType.section)
                            .padding(.horizontal, EnjoyLayout.margin)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 14) {
                                ForEach(albums) { album in
                                    Button {
                                        selectResult()
                                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name, cover: album.coverUrl))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 15, side: 126)
                                            Text(album.name)
                                                .font(EnjoyType.caption)
                                                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                                .lineLimit(1)
                                            Text(album.artist ?? "")
                                                .font(EnjoyType.metadata)
                                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                                .lineLimit(1, reservesSpace: true)
                                        }
                                        .frame(width: 126, alignment: .leading)
                                    }
                                    .buttonStyle(EnjoyPressStyle())
                                }
                            }
                            .padding(.horizontal, EnjoyLayout.margin)
                        }
                    }
                }

                if !result.tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("歌曲")
                            .font(EnjoyType.section)
                            .padding(.horizontal, EnjoyLayout.margin)

                        LazyVStack(spacing: 0) {
                            ForEach(result.tracks.indices, id: \.self) { idx in
                                let track = result.tracks[idx]
                                TrackRowView(
                                    track: track,
                                    onTap: {
                                        selectResult()
                                        player.play(tracks: result.tracks, startIndex: idx, openPlayer: true)
                                    },
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection,
                                    onShowOptions: { searchFocused = false }
                                )
                            }
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                    }
                }
            }
        }
    }

    private func selectResult() {
        searchFocused = false
        account.addSearchHistory(trimmedQuery)
    }

    private func runSearch(_ text: String, immediate: Bool) {
        searchTask?.cancel()
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
            }
            isSearching = true
            searchError = nil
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
