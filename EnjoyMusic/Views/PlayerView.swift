import SwiftUI

struct PlayerView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    var onAddToPlaylist: (Track) -> Void
    var onNavigateCollection: (CollectionRoute) -> Void

    @State private var showFullLyrics = false
    @State private var showQueueSheet = false
    @State private var showQualitySheet = false
    @State private var showTrackInfo = false
    @State private var isScrubbing = false
    @State private var scrubTime: Double = 0
    @State private var dragOffset: CGFloat = 0
    @State private var manualLyricBrowseUntil: Date = .distantPast

    private var track: Track? { player.currentTrack }

    private var isImmersive: Bool {
        account.playerAppearance == .immersive
    }

    private var topColor: Color {
        if let hex = player.coverStyle?.dark?.top { return Color(hex: hex) }
        return Color(hex: "#262836")
    }

    private var bottomColor: Color {
        if let hex = player.coverStyle?.dark?.bottom { return Color(hex: hex) }
        return Color(hex: "#13141b")
    }

    var body: some View {
        Group {
            if let track {
                VStack(spacing: 0) {
                    if showFullLyrics {
                        lyricsHeader(track)
                        fullLyricsView
                    } else if isImmersive {
                        immersiveCoverHero(track)
                        Spacer(minLength: 6)
                        trackMetaAndPreview(track)
                    } else {
                        coverModeHeader
                        Spacer(minLength: 10)
                        classicCoverHero(track)
                        Spacer(minLength: 10)
                        trackMetaAndPreview(track)
                    }

                    // Bottom timeline, quality badge, and transport controls
                    VStack(spacing: 14) {
                        timelineSection
                        transportSection
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 10)
                    .padding(.bottom, 22)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Color.clear
            }
        }
        .background {
            playerBackdrop
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .offset(y: max(0, dragOffset))
        .gesture(
            DragGesture(minimumDistance: 16)
                .onChanged { value in
                    if !showFullLyrics && value.translation.height > 0 && abs(value.translation.height) > abs(value.translation.width) {
                        dragOffset = value.translation.height
                    }
                }
                .onEnded { value in
                    if !showFullLyrics && (value.translation.height > 120 || value.predictedEndTranslation.height > 260) {
                        dismiss()
                    } else {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            dragOffset = 0
                        }
                    }
                }
        )
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView()
                .environment(player)
                .environment(account)
        }
        .sheet(isPresented: $showQualitySheet) {
            QualitySheetView()
                .environment(player)
        }
        .sheet(isPresented: $showTrackInfo) {
            if let track {
                TrackInfoSheetView(track: track)
            }
        }
    }

    // MARK: - Backdrop

    private var playerBackdrop: some View {
        LinearGradient(colors: [topColor, bottomColor], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let url = track?.resolvedCoverURL {
                    AsyncImage(url: url) { phase in
                        if case .success(let img) = phase {
                            img
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 68)
                                .saturation(1.3)
                                .opacity(0.45)
                        }
                    }
                }
            }
            .overlay {
                LinearGradient(
                    colors: [.black.opacity(0.14), .black.opacity(0.32), .black.opacity(0.56)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
    }

    // MARK: - Headers

    private var coverModeHeader: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .enjoyGlassCircle()
            }
            .buttonStyle(.plain)
            .frame(width: 46, height: 46)
            .accessibilityLabel("收起播放页")

            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
    }

    private func lyricsHeader(_ track: Track) -> some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    showFullLyrics = false
                }
            } label: {
                HStack(spacing: 11) {
                    CoverImage(url: track.thumbnailCoverURL, cornerRadius: 9)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.75))
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            actionButtons(track)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Cover & Meta

    @ViewBuilder
    private func classicCoverHero(_ track: Track) -> some View {
        Button {
            if !player.lyrics.isEmpty {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                    showFullLyrics = true
                }
            }
        } label: {
            CoverImage(url: track.resolvedCoverURL, cornerRadius: 20)
                .frame(maxWidth: 316, maxHeight: 316)
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                )
                .shadow(color: .black.opacity(0.42), radius: 28, y: 14)
                .scaleEffect(player.isPlaying ? 1.0 : 0.90)
                .animation(.spring(response: 0.42, dampingFraction: 0.78), value: player.isPlaying)
                .padding(.horizontal, 28)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func immersiveCoverHero(_ track: Track) -> some View {
        ZStack(alignment: .topLeading) {
            Button {
                if !player.lyrics.isEmpty {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        showFullLyrics = true
                    }
                }
            } label: {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxHeight: 420)
                    .overlay {
                        AsyncImage(url: track.resolvedCoverURL) { phase in
                            if case .success(let img) = phase {
                                img
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color.white.opacity(0.06)
                            }
                        }
                    }
                    .clipped()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0),
                                .init(color: .black, location: 0.72),
                                .init(color: .black.opacity(0.45), location: 0.90),
                                .init(color: .clear, location: 1.0),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }
            .buttonStyle(.plain)
            .ignoresSafeArea(edges: .top)

            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .enjoyGlassCircle()
            }
            .buttonStyle(.plain)
            .frame(width: 46, height: 46)
            .padding(.leading, 18)
            .padding(.top, 6)
            .accessibilityLabel("收起播放页")
        }
    }

    private func trackMetaAndPreview(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                actionButtons(track)
            }

            // 3-line lyric preview (tap to open full lyrics)
            if !player.lyrics.isEmpty {
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        showFullLyrics = true
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        let idx = max(0, player.activeLyricIndex)
                        ForEach(idx..<min(player.lyrics.count, idx + 3), id: \.self) { i in
                            Text(player.lyrics[i].text)
                                .font(i == idx ? .subheadline.weight(.semibold) : .footnote)
                                .foregroundStyle(i == idx ? .white : .white.opacity(0.62))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 6)
    }

    private func actionButtons(_ track: Track) -> some View {
        HStack(spacing: 8) {
            Button {
                Task { await account.toggleFavorite(track) }
            } label: {
                let fav = account.isFavorite(track)
                Image(systemName: fav ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fav ? EnjoyTheme.favoriteRed : .white)
                    .frame(width: 36, height: 36)
                    .enjoyGlassCircle()
            }
            .buttonStyle(.plain)
            .frame(width: 44, height: 44)

            Menu {
                Button {
                    onAddToPlaylist(track)
                } label: {
                    Label("加入歌单", systemImage: "text.badge.plus")
                }

                if let albumId = track.resolvedAlbumId {
                    Button {
                        onNavigateCollection(.album(source: track.catalogSource, id: albumId, title: track.album))
                    } label: {
                        Label("查看专辑", systemImage: "square.stack")
                    }
                }

                let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
                if artists.count == 1, let first = artists.first, let aid = first.id {
                    Button {
                        onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: first.name))
                    } label: {
                        Label("查看歌手：\(first.name)", systemImage: "person")
                    }
                } else if artists.count > 1 {
                    Menu("查看歌手") {
                        ForEach(artists, id: \.name) { artist in
                            if let aid = artist.id {
                                Button(artist.name) {
                                    onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: artist.name))
                                }
                            }
                        }
                    }
                }

                Button {
                    showTrackInfo = true
                } label: {
                    Label("歌曲信息", systemImage: "info.circle")
                }

                Divider()

                Menu("封面样式：\(account.playerAppearance.label)") {
                    ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                        Button {
                            Task { await account.updatePlayerAppearance(style) }
                        } label: {
                            if account.playerAppearance == style {
                                Label(style.label, systemImage: "checkmark")
                            } else {
                                Text(style.label)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .enjoyGlassCircle()
            }
            .frame(width: 44, height: 44)
        }
    }

    // MARK: - Full-Screen Synced Lyrics

    private var fullLyricsView: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                if player.isLoadingLyrics && player.lyrics.isEmpty {
                    AudioWaveView(color: .white, height: 22)
                        .padding(.top, 140)
                } else if player.lyrics.isEmpty {
                    Text("暂无同步歌词")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                        .padding(.top, 140)
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Color.clear.frame(height: 90)
                        ForEach(Array(player.lyrics.enumerated()), id: \.offset) { idx, line in
                            let isCurrent = idx == player.activeLyricIndex
                            Button {
                                manualLyricBrowseUntil = .distantPast
                                player.seek(to: Double(line.timeMs) / 1000.0)
                            } label: {
                                Text(line.text)
                                    .font(.system(size: 25, weight: .bold))
                                    .foregroundStyle(.white)
                                    .opacity(lyricOpacity(index: idx))
                                    .scaleEffect(isCurrent ? 1.0 : 0.94, anchor: .leading)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .animation(.easeOut(duration: 0.26), value: player.activeLyricIndex)
                            }
                            .buttonStyle(.plain)
                            .id(idx)
                        }
                        Color.clear.frame(height: 180)
                    }
                    .padding(.horizontal, 26)
                }
            }
            .simultaneousGesture(
                DragGesture().onChanged { _ in
                    manualLyricBrowseUntil = Date().addingTimeInterval(1.8)
                }
            )
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: 0.10),
                        .init(color: .black, location: 0.88),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onChange(of: player.activeLyricIndex) { _, newIdx in
                guard newIdx >= 0, Date() > manualLyricBrowseUntil else { return }
                withAnimation(.easeOut(duration: 0.32)) {
                    proxy.scrollTo(newIdx, anchor: UnitPoint(x: 0.5, y: 0.34))
                }
            }
            .onAppear {
                if player.activeLyricIndex >= 0 {
                    proxy.scrollTo(player.activeLyricIndex, anchor: UnitPoint(x: 0.5, y: 0.34))
                }
            }
        }
    }

    private func lyricOpacity(index: Int) -> Double {
        if Date() < manualLyricBrowseUntil { return index == player.activeLyricIndex ? 1.0 : 0.82 }
        if index == player.activeLyricIndex { return 1.0 }
        if index < player.activeLyricIndex { return 0.36 }
        let dist = index - player.activeLyricIndex
        switch dist {
        case 1: return 0.68
        case 2, 3: return 0.52
        default: return 0.38
        }
    }

    // MARK: - Timeline & Transport

    private var timelineSection: some View {
        let displayedTime = isScrubbing ? scrubTime : player.currentTime
        let total = max(player.duration, 1)
        let progress = max(0, min(1, displayedTime / total))

        return VStack(spacing: 8) {
            // Sleek Apple Music-style interactive capsule scrubber
            GeometryReader { geo in
                let barHeight: CGFloat = isScrubbing ? 10 : 7
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.white.opacity(0.24))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(.white.opacity(isScrubbing ? 1.0 : 0.88))
                        .frame(width: max(barHeight, width * progress), height: barHeight)
                }
                .frame(height: 24, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            isScrubbing = true
                            let ratio = max(0, min(1, value.location.x / width))
                            scrubTime = ratio * total
                        }
                        .onEnded { value in
                            let ratio = max(0, min(1, value.location.x / width))
                            let target = ratio * total
                            scrubTime = target
                            isScrubbing = false
                            player.seek(to: target)
                        }
                )
                .animation(.snappy(duration: 0.16), value: isScrubbing)
            }
            .frame(height: 24)

            HStack {
                Text(Track.formatSeconds(displayedTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.76))

                Spacer()

                Button {
                    if player.originalAvailable {
                        showQualitySheet = true
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: player.quality == .original ? "waveform" : "music.note")
                            .font(.caption2.weight(.bold))
                        Text(player.isSwitchingQuality ? "切换中…" : player.quality.shortBadge)
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(player.originalAvailable ? 0.18 : 0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!player.originalAvailable)

                Spacer()

                Text(player.duration > 0 ? "-\(Track.formatSeconds(max(0, player.duration - displayedTime)))" : "—")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.76))
            }

            if let status = player.statusMessage, !status.isEmpty {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
    }

    private var transportSection: some View {
        VStack(spacing: 14) {
            HStack(spacing: 44) {
                Button {
                    player.step(-1)
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上一首")

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        if player.isLoading {
                            AudioWaveView(color: .white, height: 26)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 42, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .frame(width: 68, height: 68)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")

                Button {
                    player.step(1)
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下一首")
            }

            HStack {
                Button {
                    player.cycleMode()
                } label: {
                    Image(systemName: player.playMode.symbolName)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放模式：\(player.playMode.label)")

                Spacer()

                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        showFullLyrics.toggle()
                    }
                } label: {
                    Image(systemName: showFullLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(showFullLyrics ? .white : .white.opacity(0.76))
                        .frame(width: 38, height: 38)
                        .background(showFullLyrics ? .white.opacity(0.22) : .clear, in: Circle())
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(.plain)
                .disabled(!showFullLyrics && player.lyrics.isEmpty)
                .accessibilityLabel("歌词")

                Spacer()

                Button {
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.86))
                        .frame(width: 46, height: 46)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放队列")
            }
            .padding(.horizontal, 12)
        }
    }
}

// MARK: - Supporting Player Sheets

private struct QueueSheetView: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, item in
                    let isCurrent = idx == player.currentIndex
                    HStack(spacing: 12) {
                        CoverImage(url: item.thumbnailCoverURL, cornerRadius: 8)
                            .frame(width: 42, height: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(.subheadline.weight(isCurrent ? .bold : .medium))
                                .foregroundStyle(isCurrent ? Color.accentColor : .primary)
                                .lineLimit(1)
                            Text(item.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        if isCurrent && player.isPlaying {
                            AudioWaveView(color: .accentColor, height: 14)
                        } else if !isCurrent {
                            Button {
                                player.removeFromQueue(at: idx)
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        player.playFromQueue(index: idx)
                    }
                }
            }
            .navigationTitle("播放队列 (\(player.queue.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        player.cycleMode()
                    } label: {
                        Label(player.playMode.label, systemImage: player.playMode.symbolName)
                            .font(.subheadline)
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct QualitySheetView: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(AudioQuality.allCases, id: \.rawValue) { q in
                    Button {
                        player.switchQuality(to: q)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(q.label)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text(q.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if player.quality == q {
                                Image(systemName: "checkmark")
                                    .font(.headline)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("音乐品质")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.fraction(0.36)])
    }
}

private struct TrackInfoSheetView: View {
    @Environment(\.dismiss) private var dismiss
    let track: Track

    var body: some View {
        NavigationStack {
            List {
                LabeledContent("歌曲", value: track.title)
                LabeledContent("歌手", value: track.artist)
                LabeledContent("专辑", value: track.album.isEmpty ? "—" : track.album)
                LabeledContent("时长", value: track.formattedDuration)
                LabeledContent("曲库编号", value: track.id)
            }
            .navigationTitle("歌曲信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
