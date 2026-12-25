import SwiftUI

struct ExploreView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var onAddToPlaylist: (Track) -> Void
    var onOpenCollection: (CollectionRoute) -> Void

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    @State private var query = ""
    @State private var searchResult: CatalogSearchResponse?
    @State private var isSearching = false
    @State private var searchError: String?
    @State private var searchTask: Task<Void, Never>?

    @State private var charts: [CatalogPage] = []
    @State private var isLoadingCharts = false
    @State private var chartsError: String?
    @State private var isEditingHistory = false

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground(accent: accentColor)

            ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if trimmedQuery.isEmpty {
                    if !account.searchHistory.isEmpty {
                        historySection
                    }
                    chartsSection
                } else {
                    searchResultsSection
                }
            }
            .padding(.top, 8)
            .padding(.bottom, player.currentTrack != nil ? 108 : 28)
        }
        }
        .navigationTitle("发现")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索歌曲、歌手或专辑")
        .onSubmit(of: .search) {
            if !trimmedQuery.isEmpty {
                account.addSearchHistory(trimmedQuery)
                runSearch(trimmedQuery, immediate: true)
            }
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
        .refreshable {
            if trimmedQuery.isEmpty {
                await loadCharts()
            } else {
                runSearch(trimmedQuery, immediate: true)
            }
        }
        .task {
            if charts.isEmpty {
                await loadCharts()
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("搜索历史")
                    .font(.title3.weight(.bold))
                Spacer()
                if isEditingHistory {
                    Button("清空", role: .destructive) {
                        account.clearSearchHistory()
                        isEditingHistory = false
                    }
                    .font(.footnote.weight(.medium))
                }
                Button(isEditingHistory ? "完成" : "管理") {
                    isEditingHistory.toggle()
                }
                .font(.footnote.weight(.medium))
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(account.searchHistory, id: \.self) { term in
                        HStack(spacing: 5) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(term)
                                .font(.subheadline)
                                .lineLimit(1)
                            if isEditingHistory {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
                        .onTapGesture {
                            if isEditingHistory {
                                account.removeSearchHistory(term)
                            } else {
                                query = term
                                runSearch(term, immediate: true)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var chartsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("排行榜")
                    .font(.title3.weight(.bold))
                Spacer()
                if isLoadingCharts {
                    AudioWaveView(color: .accentColor, height: 14)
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
                }
                .padding(.top, 24)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(charts, id: \.id) { chart in
                        Button {
                            onOpenCollection(.chart(source: chart.source, id: chart.id, title: chart.name))
                        } label: {
                            HStack(spacing: 14) {
                                CoverImage(url: chart.coverUrl.flatMap(URL.init), cornerRadius: 10)
                                    .frame(width: 86, height: 86)

                                VStack(alignment: .leading, spacing: 6) {
                                    Text(chart.name)
                                        .font(.headline.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    ForEach(Array(chart.tracks.prefix(3).enumerated()), id: \.offset) { idx, t in
                                        HStack(spacing: 6) {
                                            Text("\(idx + 1)")
                                                .font(.caption.monospacedDigit().weight(.bold))
                                                .foregroundStyle(Color.accentColor)
                                                .frame(width: 14, alignment: .leading)
                                            Text("\(t.title) - \(t.artist)")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(12)
                            .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.5)
                            )
                            .shadow(color: .black.opacity(colorScheme == .dark ? 0.18 : 0.04), radius: 8, y: 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    @ViewBuilder
    private var searchResultsSection: some View {
        if isSearching && searchResult == nil {
            HStack {
                Spacer()
                AudioWaveView(color: .accentColor, height: 20)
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
                    VStack(alignment: .leading, spacing: 10) {
                        Text("歌手")
                            .font(.title3.weight(.bold))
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
                                                .frame(width: 82, height: 82)
                                            Text(artist.name)
                                                .font(.footnote.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                        }
                                        .frame(width: 88)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                        }
                    }
                }

                if !albums.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("专辑")
                            .font(.title3.weight(.bold))
                            .padding(.horizontal, 16)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(albums) { album in
                                    Button {
                                        account.addSearchHistory(trimmedQuery)
                                        onOpenCollection(.album(source: album.source, id: album.id, title: album.name))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CoverImage(url: album.coverUrl.flatMap(URL.init), cornerRadius: 12)
                                                .frame(width: 122, height: 122)
                                            Text(album.name)
                                                .font(.footnote.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            if let artist = album.artist, !artist.isEmpty {
                                                Text(artist)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(width: 122)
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
                            .font(.title3.weight(.bold))
                            .padding(.horizontal, 16)

                        LazyVStack(spacing: 0) {
                            ForEach(Array(result.tracks.enumerated()), id: \.element.id) { idx, track in
                                TrackRowView(
                                    track: track,
                                    onTap: {
                                        account.addSearchHistory(trimmedQuery)
                                        player.play(tracks: result.tracks, startIndex: idx, openPlayer: true)
                                    },
                                    onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection
                                )
                                if idx < result.tracks.count - 1 {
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
