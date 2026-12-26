import SwiftUI

struct PlayerView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var appColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onDismiss: () -> Void
    var onAddToPlaylist: (Track) -> Void
    var onNavigateCollection: (CollectionRoute) -> Void

    @Namespace private var coverNS

    #if DEBUG && targetEnvironment(simulator)
    @State private var showFullLyrics = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "lyrics"
    #else
    @State private var showFullLyrics = false
    #endif
    @State private var showQueueSheet = false
    @State private var showQualitySheet = false
    @State private var showMoreSheet = false
    @State private var isScrubbing = false
    private enum DragIntent { case edgeBack, pullDown, skip, ignore }
    @State private var dragIntent: DragIntent?
    @State private var dragOffset: CGSize = .zero
    @GestureState private var dragging = false
    @State private var finishingDismissal = false
    @State private var manualLyricBrowseUntil: Date = .distantPast
    @State private var modeHintText: String?
    @State private var modeHintTask: Task<Void, Never>?

    private var track: Track? { player.currentTrack }

    private var isImmersive: Bool {
        account.playerAppearance == .immersive
    }

    private var isLightTone: Bool {
        appColorScheme == .light
    }

    private var inkColor: Color {
        isLightTone ? Color(hex: "#19191e") : .white
    }

    private var mutedInkColor: Color {
        isLightTone ? Color(hex: "#595961") : Color.white.opacity(0.76)
    }

    private var lyricTransition: Animation {
        reduceMotion
            ? .linear(duration: 0.01)
            : .timingCurve(0.25, 0.78, 0.22, 1.0, duration: 0.38)
    }

    var body: some View {
        GeometryReader { screen in
            ZStack(alignment: .bottom) {
                if let track {
                    mainPlayerStage(track: track, screen: screen)
                        .allowsHitTesting(!anySheetOpen)
                        .accessibilityHidden(anySheetOpen)
                }

                if anySheetOpen {
                    Color.black.opacity(0.32)
                        .ignoresSafeArea()
                        .onTapGesture { closeSheet() }
                        .transition(.opacity)
                        .zIndex(29)
                }
                if showQueueSheet {
                    PlayerQueueSheet {
                        closeSheet()
                    }
                    .environment(player)
                    .transition(sheetTransition)
                    .zIndex(30)
                }

                if showQualitySheet {
                    PlayerQualitySheet {
                        closeSheet()
                    }
                    .environment(player)
                    .transition(sheetTransition)
                    .zIndex(31)
                }

                if showMoreSheet, let track {
                    PlayerMoreSheet(
                        track: track,
                        onAddToPlaylist: onAddToPlaylist,
                        onNavigateCollection: onNavigateCollection,
                        onClose: {
                            closeSheet()
                        }
                    )
                    .environment(account)
                    .environment(player)
                    .transition(sheetTransition)
                    .zIndex(32)
                }
            }
            .frame(width: screen.size.width, height: screen.size.height)
            .background {
                PlayerBackdrop(immersive: isImmersive, lyrics: showFullLyrics)
                    .ignoresSafeArea()
            }
            .animation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.32), value: anySheetOpen)
            .offset(dragOffset)
            .simultaneousGesture(dismissGesture(screen: screen))
            .onChange(of: dragging) { _, active in
                // GestureState also resets when a scroll view or the system cancels a drag.
                if !active && !finishingDismissal { resetDrag() }
            }
        }
        .onChange(of: player.lyrics.isEmpty) { _, empty in
            if empty && showFullLyrics {
                withAnimation(lyricTransition) { showFullLyrics = false }
            }
        }
    }

    private var anySheetOpen: Bool {
        showQueueSheet || showQualitySheet || showMoreSheet
    }

    private var sheetTransition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    private func closeSheet() {
        showQueueSheet = false
        showQualitySheet = false
        showMoreSheet = false
    }

    // MARK: - Main Stage

    @ViewBuilder
    private func mainPlayerStage(track: Track, screen: GeometryProxy) -> some View {
        let safeTop = screen.safeAreaInsets.top
        let width = screen.size.width
        let safeHeight = screen.size.height

        let landscape = safeHeight < 450 && width > safeHeight
        let layout = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if showFullLyrics {
                VStack(spacing: 0) {
                    lyricsHeader(track)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 8)
                    fullLyricsView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .transition(.opacity)
            } else if landscape {
                VStack(spacing: 6) {
                    closeHandle
                    Button { openFullLyricsIfAvailable() } label: {
                        CrossfadeCoverArtwork(image: player.currentCoverImage,
                                              fallbackURL: track.resolvedCoverURL,
                                              cornerRadius: 22, immersiveFeather: false)
                            .aspectRatio(1, contentMode: .fit)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 12)
                }
                .frame(maxWidth: width * 0.42)
            } else if isImmersive {
                immersiveStageContent(track: track, width: width, safeHeight: safeHeight, safeTop: safeTop)
            } else {
                classicStageContent(track: track, width: width, safeHeight: safeHeight)
            }

            VStack(spacing: 4) {
                if landscape && !showFullLyrics {
                    trackMetaAndPreview(track: track, maxPreviewLines: 0, immersive: false)
                }
                PlaybackTimeline(inkColor: inkColor, mutedInkColor: mutedInkColor,
                                 isLightTone: isLightTone, isScrubbing: $isScrubbing,
                                 showQualitySheet: $showQualitySheet)
                transportSection
            }
            .frame(maxWidth: 540)
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var closeHandle: some View {
        Button(action: onDismiss) {
            Capsule().fill(mutedInkColor.opacity(0.6))
                .frame(width: 42, height: 5)
                .frame(width: 96, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("收起播放页")
    }

    // MARK: - Classic Cover Stage (`mobile.css` lines 1573-1599)

    @ViewBuilder
    private func classicStageContent(track: Track, width: CGFloat, safeHeight: CGFloat) -> some View {
        let coverSide = min(width - 44, max(96, safeHeight - 332), 460)

        VStack(spacing: 0) {
            closeHandle
            Spacer(minLength: 4)

            Button {
                openFullLyricsIfAvailable()
            } label: {
                CrossfadeCoverArtwork(
                    image: player.currentCoverImage,
                    fallbackURL: track.resolvedCoverURL,
                    cornerRadius: 18,
                    immersiveFeather: false
                )
                .frame(width: coverSide, height: coverSide)
                .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            Spacer(minLength: 12)

            trackMetaAndPreview(track: track, maxPreviewLines: 0, immersive: false)
                .padding(.horizontal, 20)
                .transition(.opacity.combined(with: .offset(y: 9)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Immersive Full-Bleed Cover Stage (`mobile.css` lines 1085-1113, 1178-1190)

    @ViewBuilder
    private func immersiveStageContent(track: Track, width: CGFloat, safeHeight: CGFloat, safeTop: CGFloat) -> some View {
        // Total physical poster height starts at physical y = 0 (behind status bar) down to feathered edge
        let fullHeight = safeHeight + safeTop
        let reservedBelow: CGFloat = safeHeight >= 720 ? 334 : 306
        let posterHeight = min(width * 1.12, max(128, fullHeight - reservedBelow), 694)
        let visiblePosterBelowSafeTop = max(160, posterHeight - safeTop)
        let previewRows = max(0, min(3, Int((safeHeight - visiblePosterBelowSafeTop - 266) / 24)))

        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                // Anchor poster at bottom so its top `safeTop` extends seamlessly behind the status bar
                Color.clear
                    .frame(width: width, height: visiblePosterBelowSafeTop)
                    .overlay(alignment: .bottom) {
                        Button {
                            openFullLyricsIfAvailable()
                        } label: {
                            CrossfadeCoverArtwork(
                                image: player.currentCoverImage,
                                fallbackURL: track.resolvedCoverURL,
                                cornerRadius: 0,
                                immersiveFeather: true
                            )
                            .frame(width: width, height: posterHeight)
                            .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
                        }
                        .buttonStyle(.plain)
                    }

                // Top-left 36pt circular glass close button safely below Dynamic Island
                closeButton
                    .padding(.leading, 15)
                    .padding(.top, 4)
            }
            .frame(width: width, height: visiblePosterBelowSafeTop)

            // Meta sits seamlessly at the feathered edge of the immersive poster
            trackMetaAndPreview(track: track, maxPreviewLines: previewRows, immersive: true)
                .padding(.horizontal, 20)
                .padding(.top, 2)
                .transition(.opacity.combined(with: .offset(y: 9)))

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Headers & Chrome Buttons

    private var closeButton: some View {
        Button {
            onDismiss()
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(inkColor)
                .frame(width: 36, height: 36)
                .modifier(PlayerGlassDisc(isLightTone: isLightTone))
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("收起播放页")
    }

    private func lyricsHeader(_ track: Track) -> some View {
        HStack(spacing: 11) {
            Button {
                withAnimation(lyricTransition) {
                    showFullLyrics = false
                }
            } label: {
                HStack(spacing: 11) {
                    CrossfadeCoverArtwork(
                        image: player.currentCoverImage,
                        fallbackURL: track.thumbnailCoverURL,
                        cornerRadius: 8,
                        immersiveFeather: false
                    )
                    .frame(width: 50, height: 50)
                    .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)

                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeTitleText(
                            text: track.title,
                            font: .system(size: 16, weight: .bold),
                            color: inkColor,
                            tracking: -0.2
                        )
                        .frame(height: 21)

                        Text(track.artist)
                            .font(.system(size: 15))
                            .foregroundStyle(mutedInkColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回大封面")

            actionButtons(track, forceDarkGlass: !isLightTone)
        }
        .frame(height: 50)
    }

    // MARK: - Track Meta + Adaptive Multi-Line Lyric Preview

    private func trackMetaAndPreview(track: Track, maxPreviewLines: Int, immersive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    MarqueeTitleText(
                        text: track.title,
                        font: .system(size: 26, weight: .bold),
                        color: inkColor,
                        tracking: -0.35
                    )
                    .frame(height: 32)

                    // Artist-only subtitle matching Web App `#now-artist` (tappable to open artist)
                    artistSubtitle(track, immersive: immersive)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                actionButtons(track, forceDarkGlass: !isLightTone)
            }

            if maxPreviewLines > 0 && !player.lyrics.isEmpty {
                Button {
                    openFullLyricsIfAvailable()
                } label: {
                    let slice = previewLyricSlice(maxLines: maxPreviewLines)
                    VStack(alignment: .leading, spacing: immersive ? 4 : 2) {
                        ForEach(Array(slice.enumerated()), id: \.offset) { offset, entry in
                            let isCurrent = entry.index == player.activeLyricIndex
                            Text(entry.line.text)
                                .font(.system(
                                    size: isCurrent ? (immersive ? 16.5 : 15) : (immersive ? 14 : 13.5),
                                    weight: isCurrent ? .semibold : .regular
                                ))
                                .foregroundStyle(isCurrent ? inkColor : mutedInkColor.opacity(immersive ? 0.92 : 0.86))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                                .animation(.easeOut(duration: 0.22), value: player.activeLyricIndex)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, immersive ? 12 : 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("展开完整歌词")
            }
        }
    }

    @ViewBuilder
    private func artistSubtitle(_ track: Track, immersive: Bool) -> some View {
        let primaryArtist = track.resolvedArtists.first { !($0.id ?? "").isEmpty }
        if let primaryArtist, let aid = primaryArtist.id {
            Button {
                onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: primaryArtist.name))
            } label: {
                Text(track.artist)
                    .font(.system(size: immersive ? 15 : 16))
                    .foregroundStyle(mutedInkColor)
                    .lineLimit(1)
            }
            .buttonStyle(.plain)
        } else {
            Text(track.artist)
                .font(.system(size: immersive ? 15 : 16))
                .foregroundStyle(mutedInkColor)
                .lineLimit(1)
        }
    }

    private func previewLyricSlice(maxLines: Int) -> [(index: Int, line: LyricLine)] {
        let total = player.lyrics.count
        guard total > 0, maxLines > 0 else { return [] }
        let count = min(maxLines, total)
        let active = max(0, player.activeLyricIndex)
        // At the tail of the song, backfill earlier lines to keep preview height stable (`DESIGN.md` line 154)
        let start = min(active, max(0, total - count))
        return (start..<(start + count)).map { ($0, player.lyrics[$0]) }
    }

    private func actionButtons(_ track: Track, forceDarkGlass: Bool) -> some View {
        HStack(spacing: 1) {
            Button {
                Task { await account.toggleFavorite(track) }
            } label: {
                let fav = account.isFavorite(track)
                Image(systemName: fav ? "heart.fill" : "heart")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fav ? EnjoyTheme.favoriteRed : (forceDarkGlass ? .white : inkColor))
                    .frame(width: 36, height: 36)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(account.isFavorite(track) ? "取消收藏" : "收藏歌曲")

            Button {
                showMoreSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(forceDarkGlass ? .white : inkColor)
                    .frame(width: 36, height: 36)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("播放页更多操作")
        }
    }

    // MARK: - Full-Screen Synced Lyrics (`mobile.css` lines 1234-1251, 1627-1637)

    private var fullLyricsView: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                if player.isLoadingLyrics && player.lyrics.isEmpty {
                    AudioWaveView(color: inkColor, height: 22)
                        .padding(.top, 140)
                } else if player.lyrics.isEmpty {
                    Text("暂无同步歌词")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(mutedInkColor)
                        .padding(.top, 140)
                } else {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        Color.clear.frame(height: 18)
                        ForEach(player.lyrics.indices, id: \.self) { idx in
                            let line = player.lyrics[idx]
                            let isCurrent = idx == player.activeLyricIndex
                            let browsing = Date() < manualLyricBrowseUntil
                            Button {
                                manualLyricBrowseUntil = .distantPast
                                player.seek(to: Double(line.timeMs) / 1000.0)
                            } label: {
                                Text(line.text)
                                    .font(.title.bold())
                                    .lineSpacing(6)
                                    .foregroundStyle(inkColor)
                                    .opacity(lyricOpacity(index: idx, browsing: browsing))
                                    .scaleEffect((isCurrent || browsing || reduceMotion) ? 1.0 : 0.94, anchor: .leading)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .animation(
                                        reduceMotion ? nil : .easeOut(duration: isCurrent ? 0.14 : 0.28),
                                        value: player.activeLyricIndex
                                    )
                            }
                            .buttonStyle(.plain)
                            .id(idx)
                        }
                        Color.clear.frame(height: 260)
                    }
                    .padding(.horizontal, 22)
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
                        .init(color: .clear, location: 0.0),
                        .init(color: .black, location: 0.08),
                        .init(color: .black, location: 0.81),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .onChange(of: player.activeLyricIndex) { _, newIdx in
                guard newIdx >= 0, Date() > manualLyricBrowseUntil else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                    proxy.scrollTo(newIdx, anchor: UnitPoint(x: 0.5, y: 0.32))
                }
            }
            .onAppear {
                if player.activeLyricIndex >= 0 {
                    proxy.scrollTo(player.activeLyricIndex, anchor: UnitPoint(x: 0.5, y: 0.32))
                }
            }
        }
    }

    /// Exact opacity ladder from `frontend/mobile.css` lines 1245-1251, 1634-1637.
    private func lyricOpacity(index: Int, browsing: Bool) -> Double {
        if index == player.activeLyricIndex { return 1.0 }
        if browsing { return 0.85 }
        if index < player.activeLyricIndex { return 0.34 }
        switch index - player.activeLyricIndex {
        case 1: return 0.68
        case 2, 3: return 0.53
        default: return 0.43
        }
    }


    // MARK: - Transport

    private func skipButton(direction: Int) -> some View {
        Button { player.step(direction) } label: {
            Image(systemName: direction < 0 ? "backward.fill" : "forward.fill")
                .font(.title2)
                .foregroundStyle(inkColor)
                .frame(maxWidth: .infinity, minHeight: 58)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(direction < 0 ? "上一首" : "下一首")
    }

    private var transportSection: some View {
        VStack(spacing: 4) {
            HStack(spacing: 0) {
                skipButton(direction: -1)
                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        if player.isLoading {
                            AudioWaveView(color: inkColor, height: 24)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 33, weight: .semibold))
                                .foregroundStyle(inkColor)
                        }
                    }
                    .frame(width: 62, height: 62)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
                skipButton(direction: 1)
            }

            // Secondary controls
            HStack(spacing: 0) {
                Button {
                    player.cycleMode()
                    flashModeHint(player.playMode.label)
                } label: {
                    Image(systemName: player.playMode.symbolName)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(mutedInkColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放模式：\(player.playMode.label)")

                Button {
                    withAnimation(lyricTransition) {
                        showFullLyrics.toggle()
                    }
                } label: {
                    Image(systemName: showFullLyrics ? "quote.bubble.fill" : "quote.bubble")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(showFullLyrics ? inkColor : mutedInkColor)
                        .opacity(player.lyrics.isEmpty ? 0.45 : 1)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!showFullLyrics && player.lyrics.isEmpty)
                .accessibilityLabel("歌词")

                Button {
                    showQueueSheet = true
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(mutedInkColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放队列")
            }
            .padding(.vertical, 3)
            .enjoyGlass(cornerRadius: 25)

            if let hint = modeHintText ?? player.statusMessage, !hint.isEmpty {
                Text(hint)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(mutedInkColor)
                    .padding(.top, 2)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: 326)
        .frame(maxWidth: .infinity)
    }

    // MARK: - Gestures & Helpers

    private func openFullLyricsIfAvailable() {
        guard !player.lyrics.isEmpty else { return }
        withAnimation(lyricTransition) {
            showFullLyrics = true
        }
    }

    private func flashModeHint(_ label: String) {
        modeHintTask?.cancel()
        withAnimation(.easeOut(duration: 0.16)) { modeHintText = label }
        modeHintTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.24)) { modeHintText = nil }
        }
    }

    private func resetDrag() {
        dragIntent = nil
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { dragOffset = .zero }
    }

    private func dismissGesture(screen: GeometryProxy) -> some Gesture {
        let bounds = screen.frame(in: .global)
        let height = bounds.height + screen.safeAreaInsets.top + screen.safeAreaInsets.bottom
        return DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard !finishingDismissal else { return }
                let delta = value.translation
                // Decide once, in fixed screen coordinates. A diagonal path must
                // never change a back swipe into a skip or a seek.
                if dragIntent == nil {
                    let horizontal = abs(delta.width) > abs(delta.height) * 1.15
                    let fromEdge = value.startLocation.x - bounds.minX < 36
                    let overControls = value.startLocation.y > bounds.maxY - 205
                    if anySheetOpen || isScrubbing || overControls {
                        dragIntent = .ignore
                    } else if horizontal && fromEdge && delta.width > 0 {
                        dragIntent = .edgeBack
                    } else if showFullLyrics {
                        dragIntent = .ignore
                    } else if horizontal && !fromEdge {
                        dragIntent = .skip
                    } else if delta.height > abs(delta.width) {
                        dragIntent = .pullDown
                    } else {
                        dragIntent = .ignore
                    }
                }
                if dragIntent == .edgeBack {
                    dragOffset.width = max(0, delta.width)
                } else if dragIntent == .pullDown {
                    dragOffset.height = max(0, delta.height)
                }
            }
            .onEnded { value in
                guard !finishingDismissal, !anySheetOpen, !isScrubbing else { return }
                if dragIntent == .skip {
                    let dx = value.translation.width
                    if abs(dx) > max(56, abs(value.translation.height) * 1.4) {
                        player.step(dx < 0 ? 1 : -1)
                    }
                    resetDrag()
                    return
                }
                let edge = dragIntent == .edgeBack
                guard edge || dragIntent == .pullDown else { resetDrag(); return }
                let distance = edge ? dragOffset.width : dragOffset.height
                let projected = edge ? value.predictedEndTranslation.width : value.predictedEndTranslation.height
                let threshold = edge ? bounds.width * 0.32 : min(175, height * 0.20)
                guard distance > threshold || (distance > 24 && projected > threshold * 1.35) else {
                    resetDrag()
                    return
                }
                finishingDismissal = true
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22), completionCriteria: .removed) {
                    dragOffset = edge ? CGSize(width: bounds.width, height: 0) : CGSize(width: 0, height: height)
                } completion: {
                    // The drag already completed the transition. Don't play a second slide down.
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { player.isPlayerPresented = false }
                }
            }
    }
}

/// Keep AVPlayer time changes scoped to the controls that actually display time.
private struct PlaybackTimeline: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    let inkColor: Color
    let mutedInkColor: Color
    let isLightTone: Bool
    @Binding var isScrubbing: Bool
    @Binding var showQualitySheet: Bool
    @State private var scrubTime: Double = 0

    var body: some View {
        let displayedTime = isScrubbing ? scrubTime : player.currentTime
        let total = max(player.duration, 1)
        let progress = max(0, min(1, displayedTime / total))
        let scrubLyric = isScrubbing ? player.lyricLine(at: scrubTime)?.text : nil

        return VStack(spacing: 2) {
            GeometryReader { geo in
                let barHeight: CGFloat = isScrubbing ? 8 : 4
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(inkColor.opacity(isLightTone ? 0.14 : 0.24))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(account.accentPreset.color(for: isLightTone ? .light : .dark))
                        .frame(width: max(barHeight, width * progress), height: barHeight)
                    Circle()
                        .fill(inkColor)
                        .frame(width: 10, height: 10)
                        .offset(x: max(0, (width - 10) * progress))
                }
                .frame(height: 30, alignment: .center)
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
                .animation(.easeOut(duration: 0.14), value: isScrubbing)
            }
            .frame(height: 30)
            .accessibilityElement()
            .accessibilityLabel("播放进度")
            .accessibilityValue(Track.formatSeconds(displayedTime))
            .accessibilityAdjustableAction { direction in
                player.seek(to: displayedTime + (direction == .increment ? 10 : -10))
            }

            ZStack {
                HStack {
                    Text(Track.formatSeconds(displayedTime))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(mutedInkColor)
                    Spacer()
                    Text(player.duration > 0 ? "-\(Track.formatSeconds(max(0, player.duration - displayedTime)))" : "—")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(mutedInkColor)
                }

                // While scrubbing, preview target lyric right between timestamps (`mobile.css` lines 1036-1048)
                if let scrubLyric, !scrubLyric.isEmpty {
                    Text(scrubLyric)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(inkColor)
                        .lineLimit(1)
                        .padding(.horizontal, 52)
                } else {
                    qualityBadgeButton
                }
            }
            .frame(minHeight: 32)
        }
    }

    private var qualityBadgeButton: some View {
        Button {
            if player.originalAvailable {
                showQualitySheet = true
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: player.quality == .original ? "waveform" : "music.note")
                    .font(.system(size: 11, weight: .bold))
                Text(player.isSwitchingQuality ? "切换中…" : player.quality.shortBadge)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(player.originalAvailable ? (isLightTone ? inkColor : .white) : mutedInkColor)
            .padding(.horizontal, player.originalAvailable ? 11 : 6)
            .frame(height: 24)
            .background {
                if player.originalAvailable {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(
                            Capsule().fill(
                                isLightTone
                                    ? Color.black.opacity(0.08)
                                    : Color(red: 19 / 255, green: 18 / 255, blue: 24 / 255).opacity(0.34)
                            )
                        )
                        .overlay(
                            Capsule().strokeBorder(.white.opacity(isLightTone ? 0.5 : 0.28), lineWidth: 0.65)
                        )
                }
            }
            .frame(minHeight: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!player.originalAvailable)
    }
}
