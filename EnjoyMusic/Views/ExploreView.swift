import SwiftUI

struct ExploreView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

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
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    PageHeading(title: "发现", accent: accentColor)
                        .padding(.horizontal, 20)
                    searchBar
                        .padding(.horizontal, 16)

                    if trimmedQuery.isEmpty {
                        if !account.searchHistory.isEmpty {
                            historySection
                        }
                        chartsSection
                    } else {
                        searchResultsSection
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, player.currentTrack != nil ? 152 : 86)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                if trimmedQuery.isEmpty {
                    await loadCharts()
                } else {
                    runSearch(trimmedQuery, immediate: true)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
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
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 14)

            TextField("搜索歌曲、歌手或专辑", text: $query)
                .font(.system(size: 16))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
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
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清空搜索")
            }
        }
        .frame(height: 52)
        .enjoyGlass(cornerRadius: 26)
        .overlay(Capsule().strokeBorder(accentColor.opacity(searchFocused ? 0.55 : 0), lineWidth: 1.5))
    }

    // MARK: - Search History Chips (`.discover-history`)

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                if isEditingHistory {
                    Button("全部删除") {
                        account.clearSearchHistory()
                        isEditingHistory = false
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(accentColor)
                    .padding(.trailing, 8)
                }
                Button {
                    isEditingHistory.toggle()
                } label: {
                    if isEditingHistory {
                        Text("完成")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accentColor)
                    } else {
                        Image(systemName: "trash")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, height: 40)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(account.searchHistory, id: \.self) { term in
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Text(term)
                                .font(.system(size: 13))
                                .lineLimit(1)
                            if isEditingHistory {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 13)
                        .frame(minHeight: 40)
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: Capsule())
                        .overlay(
                            Capsule().strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                        )
                        .onTapGesture {
                            if isEditingHistory {
                                account.removeSearchHistory(term)
                            } else {
                                query = term
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Charts

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("排行榜")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                if isLoadingCharts {
                    AudioWaveView(color: accentColor, height: 14)
                }
            }
            .padding(.horizontal, 16)

            if let chartsError, charts.isEmpty {
                ContentUnavailableView {
                    Label("榜单暂不可用", systemImage: "chart.bar.xaxis")
                } description: {
                    Text(chartsError)
                } actions: {
                    Button("重试") { Task { await loadCharts() } }
                        .buttonStyle(.bordered)
                }
                .padding(.top, 24)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                    ForEach(charts, id: \.id) { chart in
                        Button {
                            onOpenCollection(.chart(source: chart.source, id: chart.id, title: chart.name))
                        } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 12) {
                                    CoverImage(url: chart.coverUrl.flatMap(URL.init), cornerRadius: 10)
                                        .frame(width: 52, height: 52)

                                    Text(chart.name)
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    Spacer(minLength: 4)

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary.opacity(0.65))
                                }

                                VStack(spacing: 8) {
                                    ForEach(Array(chart.tracks.prefix(3).enumerated()), id: \.offset) { idx, t in
                                        HStack(spacing: 8) {
                                            Text("\(idx + 1)")
                                                .font(.system(.subheadline, design: .rounded, weight: .bold).monospacedDigit())
                                                .foregroundStyle(accentColor)
                                                .frame(width: 18, alignment: .leading)
                                            Text(t.title)
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Spacer(minLength: 8)
                                            Text(t.artist)
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .frame(maxWidth: 92, alignment: .trailing)
                                        }
                                        .frame(minHeight: 24)
                                    }
                                }
                            }
                            .padding(15)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .fill(LinearGradient(colors: [accentColor.opacity(0.09), .clear],
                                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                            }
                            .paperPanel(colorScheme)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private var searchResultsSection: some View {
        if isSearching && searchResult == nil {
            HStack {
                Spacer()
                AudioWaveView(color: accentColor, height: 20)
                Spacer()
            }
            .padding(.top, 60)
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
                            .font(.system(size: 18, weight: .bold))
                            .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(artists) { artist in
                                    Button {
                                        account.addSearchHistory(trimmedQuery)
                                        onOpenCollection(.artist(source: artist.source, id: artist.id, title: artist.name))
                                    } label: {
                                        VStack(spacing: 8) {
                                            CoverImage(url: artist.coverUrl.flatMap(URL.init), isCircle: true)
                                                .frame(width: 88, height: 88)
                                            Text(artist.name)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 92)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("专辑")
                            .font(.system(size: 18, weight: .bold))
                            .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(albums) { album in
                                    Button {
                                        account.addSearchHistory(trimmedQuery)
                                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 15)
                                                .frame(width: 126, height: 126)
                                            Text(album.name)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if let artist = album.artist, !artist.isEmpty {
                                                Text(artist)
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(width: 126, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                if !result.tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("歌曲")
                            .font(.system(size: 18, weight: .bold))
                            .padding(.horizontal, 16)

                        LazyVStack(spacing: 0) {
                            ForEach(result.tracks.indices, id: \.self) { idx in
                                let track = result.tracks[idx]
                                TrackRowView(
                                    track: track,
                                    onTap: {
                                        account.addSearchHistory(trimmedQuery)
                                        player.play(tracks: result.tracks, startIndex: idx, openPlayer: true)
                                    },
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
            }
        }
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
        isLoadingCharts = true
        chartsError = nil
        defer { isLoadingCharts = false }
        do {
            let res = try await APIClient.shared.fetchCharts()
            charts = res.charts
        } catch {
            chartsError = error.localizedDescription
        }
    }
}
