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
    @GestureState private var movingLyrics = false
    @State private var browsingLyrics = false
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
        EnjoyTheme.ink(appColorScheme)
    }

    private var mutedInkColor: Color {
        isLightTone ? Color(hex: "#383940") : Color.white.opacity(0.88)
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
        let inset: CGFloat = width < 375 ? EnjoyLayout.margin : 24
        let controlsHeight = min(348, max(260, safeHeight * 0.40))
        let coverHeight = max(126, safeHeight - controlsHeight)
        let layout = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if showFullLyrics {
                VStack(spacing: 0) {
                    lyricsHeader(track)
                        .padding(.horizontal, inset)
                        .padding(.vertical, 8)
                    fullLyricsView(inset: inset)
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
                immersiveArtwork(track, width: width, top: safeTop, height: min(coverHeight, width * 1.22 - safeTop, 710))
            } else {
                classicArtwork(track, side: min(width - inset * 2, max(100, coverHeight - 52), 460))
                    .frame(height: coverHeight)
            }

            VStack(spacing: 0) {
                if !showFullLyrics {
                    Spacer(minLength: 8)
                    trackInfo(track)
                    Spacer(minLength: 4)
                    if player.isLoadingLyrics || !player.lyrics.isEmpty { lyricPreview }
                    Spacer(minLength: 2)
                }
                PlaybackTimeline(inkColor: inkColor, mutedInkColor: mutedInkColor,
                                 isLightTone: isLightTone, isScrubbing: $isScrubbing)
                    .id(track.id)
                transportSection
                    .padding(.top, landscape ? 6 : 16)
                    .padding(.bottom, landscape ? 4 : (safeHeight > 720 ? 24 : 12))
            }
            .frame(maxWidth: 540)
            .padding(.horizontal, inset)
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

    // MARK: - Cover layouts

    private func classicArtwork(_ track: Track, side: CGFloat) -> some View {
        VStack(spacing: 0) {
            closeHandle
            Spacer(minLength: 0)
            Button { openFullLyricsIfAvailable() } label: {
                CrossfadeCoverArtwork(image: player.currentCoverImage, fallbackURL: track.resolvedCoverURL,
                                      cornerRadius: 20, immersiveFeather: false)
                    .frame(width: side, height: side)
                    .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("展开完整歌词")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func immersiveArtwork(_ track: Track, width: CGFloat, top: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: height)
            .overlay(alignment: .bottom) {
                Button { openFullLyricsIfAvailable() } label: {
                    CrossfadeCoverArtwork(image: player.currentCoverImage, fallbackURL: track.resolvedCoverURL,
                                          cornerRadius: 0, immersiveFeather: true)
                        .frame(width: width, height: height + top)
                        .overlay(alignment: .top) {
                            // Keep the system status icons readable over both pale and dark sleeves.
                            let paper = EnjoyTheme.pageBase(for: appColorScheme)
                            LinearGradient(stops: [
                                .init(color: paper.opacity(0.54), location: 0),
                                .init(color: paper.opacity(0.42), location: 0.36),
                                .init(color: .clear, location: 1)
                            ], startPoint: .top, endPoint: .bottom)
                            .frame(height: top + 52)
                            .allowsHitTesting(false)
                        }
                        .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("展开完整歌词")
            }
            .overlay(alignment: .topLeading) {
                closeButton.padding(.leading, 15).padding(.top, 4)
            }
    }

    // MARK: - Headers & Chrome Buttons

    private var closeButton: some View {
        Button {
            onDismiss()
        } label: {
            Image(systemName: "chevron.down")
                .enjoyIcon(.compact)
                .foregroundStyle(inkColor)
                .frame(width: 36, height: 36)
                .background(EnjoyTheme.pageBase(for: appColorScheme).opacity(0.64), in: Circle())
                .modifier(PlayerGlassDisc(isLightTone: isLightTone))
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("收起播放页")
    }

    private func lyricsHeader(_ track: Track) -> some View {
        HStack(spacing: EnjoyLayout.rowGap) {
            Button {
                withAnimation(lyricTransition) {
                    showFullLyrics = false
                }
            } label: {
                HStack(spacing: EnjoyLayout.rowGap) {
                    CrossfadeCoverArtwork(
                        image: player.currentCoverImage,
                        fallbackURL: track.thumbnailCoverURL,
                        cornerRadius: EnjoyLayout.coverRadius,
                        immersiveFeather: false
                    )
                    .frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                    .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)

                    VStack(alignment: .leading, spacing: 2) {
                        MarqueeTitleText(
                            text: track.title,
                            font: EnjoyType.title,
                            color: inkColor,
                            tracking: 0
                        )
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)

                        Text(track.artist)
                            .font(EnjoyType.row)
                            .foregroundStyle(mutedInkColor)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(EnjoyPressStyle())
            .accessibilityLabel("返回大封面")

            actionButtons(track)
        }
        .frame(minHeight: 50)
    }

    // MARK: - Track information

    private func trackInfo(_ track: Track) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeTitleText(text: track.title, font: EnjoyType.page, color: inkColor, tracking: 0)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                HStack(spacing: 7) {
                    if !track.artist.isEmpty {
                        artistSubtitle(track)
                        Text("·").accessibilityHidden(true)
                    }
                    qualityButton.layoutPriority(1)
                }
                .foregroundStyle(mutedInkColor)
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actionButtons(track)
        }
    }

    @ViewBuilder
    private func artistSubtitle(_ track: Track) -> some View {
        if let artist = track.resolvedArtists.first(where: { !($0.id ?? "").isEmpty }), let id = artist.id {
            Button {
                onNavigateCollection(.artist(source: track.catalogSource, id: id, title: artist.name))
            } label: {
                Text(track.artist).font(EnjoyType.row)
            }
            .buttonStyle(EnjoyPressStyle())
        } else {
            Text(track.artist).font(EnjoyType.row)
        }
    }

    @ViewBuilder
    private var qualityButton: some View {
        if player.isSwitchingQuality {
            Text("切换中…").font(EnjoyType.metadata)
        } else if player.originalAvailable {
            Button { showQualitySheet = true } label: {
                HStack(spacing: 4) {
                    Text(player.quality.shortBadge).font(EnjoyType.metadata)
                    Image(systemName: "chevron.down").enjoyIcon(.small)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(EnjoyPressStyle())
            .padding(.vertical, -12)
            .accessibilityHint("切换音乐品质")
        } else {
            Text(player.quality.shortBadge).font(EnjoyType.metadata)
        }
    }

    private var lyricPreview: some View {
        let index = max(0, player.activeLyricIndex)
        let line = player.lyrics.indices.contains(index) ? player.lyrics[index].text : nil
        return Button {
            openFullLyricsIfAvailable()
        } label: {
            HStack(spacing: 8) {
                if player.isLoadingLyrics && line == nil {
                    AudioWaveView(color: mutedInkColor, height: 14)
                } else if let line {
                    Image(systemName: "quote.bubble")
                        .enjoyIcon(.compact)
                    Text(line)
                        .font(EnjoyType.row)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: line)
                }
            }
            .foregroundStyle(mutedInkColor)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .disabled(line == nil)
        .accessibilityLabel("歌词")
        .accessibilityValue(line ?? "暂无歌词")
        .accessibilityHidden(line == nil)
    }

    private func actionButtons(_ track: Track) -> some View {
        HStack(spacing: 1) {
            Button {
                Task { await account.toggleFavorite(track) }
            } label: {
                FavoriteHeart(isSaved: account.isFavorite(track), ink: inkColor, inPlayer: true)
                    .enjoyButtonTarget()
            }
            .buttonStyle(EnjoyPressStyle(compact: true))
            .accessibilityLabel(account.isFavorite(track) ? "取消收藏" : "收藏歌曲")

            Button {
                showMoreSheet = true
            } label: {
                Image(systemName: "ellipsis")
                    .enjoyIcon(.action)
                    .foregroundStyle(inkColor)
                    .enjoyButtonTarget()
            }
            .buttonStyle(EnjoyPressStyle(compact: true))
            .accessibilityLabel("播放页更多操作")
        }
    }

    // MARK: - Full-Screen Synced Lyrics (`mobile.css` lines 1234-1251, 1627-1637)

    private func fullLyricsView(inset: CGFloat) -> some View {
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
                    LazyVStack(alignment: .leading, spacing: 22) {
                        Color.clear.frame(height: 18)
                        ForEach(player.lyrics.indices, id: \.self) { idx in
                            let line = player.lyrics[idx]
                            let isCurrent = idx == player.activeLyricIndex
                            Button {
                                browsingLyrics = false
                                player.seekToLyric(line)
                                if isCurrent { centerLyric(idx, in: proxy) }
                            } label: {
                                Text(line.text)
                                    .font(.title2.weight(isCurrent ? .semibold : .regular))
                                    .lineSpacing(6)
                                    .foregroundStyle(inkColor)
                                    .opacity(lyricOpacity(index: idx, browsing: browsingLyrics))
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .animation(
                                        reduceMotion ? nil : .easeOut(duration: isCurrent ? 0.14 : 0.28),
                                        value: player.activeLyricIndex
                                    )
                            }
                            .buttonStyle(EnjoyPressStyle())
                            .id(idx)
                        }
                        Color.clear.containerRelativeFrame(.vertical) { height, _ in height * 0.68 }
                    }
                    .padding(.horizontal, inset)
                }
            }
            .simultaneousGesture(
                DragGesture().updating($movingLyrics) { value, moving, _ in
                    if abs(value.translation.height) > abs(value.translation.width) { moving = true }
                }
            )
            .task(id: movingLyrics) {
                if movingLyrics {
                    browsingLyrics = true
                    return
                }
                guard browsingLyrics else { return }
                do { try await Task.sleep(for: .milliseconds(2400)) } catch { return }
                guard browsingLyrics, !Task.isCancelled else { return }
                browsingLyrics = false
                centerLyric(player.activeLyricIndex, in: proxy)
            }
            .onDisappear { browsingLyrics = false }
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
                guard !browsingLyrics, !movingLyrics else { return }
                centerLyric(newIdx, in: proxy)
            }
            .onAppear {
                if player.activeLyricIndex >= 0 {
                    proxy.scrollTo(player.activeLyricIndex, anchor: UnitPoint(x: 0.5, y: 0.32))
                }
            }
        }
    }

    private func centerLyric(_ index: Int, in proxy: ScrollViewProxy) {
        guard player.lyrics.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
            proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: 0.32))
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
            Image(systemName: direction < 0 ? "backward.end.fill" : "forward.end.fill")
                .enjoyIcon(.skip)
                .foregroundStyle(inkColor)
                .frame(minWidth: EnjoyLayout.buttonSide, maxWidth: .infinity, minHeight: 58)
                .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel(direction < 0 ? "上一首" : "下一首")
    }

    private var transportSection: some View {
        HStack(spacing: 0) {
            Button {
                player.cycleMode()
                flashModeHint(player.playMode.label)
            } label: {
                Image(systemName: player.playMode.symbolName)
                    .enjoyIcon(.action)
                    .foregroundStyle(mutedInkColor)
                    .frame(width: EnjoyLayout.buttonSide, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("播放模式，\(player.playMode.label)")

            skipButton(direction: -1)
            Button { player.togglePlayPause() } label: {
                Group {
                    if player.isLoading {
                        AudioWaveView(color: inkColor, height: 21)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .enjoyIcon(.play)
                            .foregroundStyle(inkColor)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 64, height: 64)
                .enjoyGlassCircle()
                .contentShape(Circle())
            }
            .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            skipButton(direction: 1)

            Button { showQueueSheet = true } label: {
                Image(systemName: "list.bullet")
                    .enjoyIcon(.action)
                    .foregroundStyle(mutedInkColor)
                    .frame(width: EnjoyLayout.buttonSide, height: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("播放队列")
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .overlay(alignment: .top) {
            if let hint = modeHintText ?? player.statusMessage, !hint.isEmpty {
                Text(hint)
                    .font(EnjoyType.metadata)
                    .foregroundStyle(mutedInkColor)
                    .lineLimit(1)
                    .padding(.horizontal, 60)
                    .offset(y: -32)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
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
                    let overControls = value.startLocation.y > bounds.maxY - 156
                    if anySheetOpen || isScrubbing {
                        dragIntent = .ignore
                    } else if horizontal && fromEdge && delta.width > 0 {
                        dragIntent = .edgeBack
                    } else if showFullLyrics || overControls {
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
    @Environment(PlaybackEngine.self) private var player
    let inkColor: Color
    let mutedInkColor: Color
    let isLightTone: Bool
    @Binding var isScrubbing: Bool
    @State private var scrubTime: Double = 0
    @GestureState private var touchingRail = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The rail follows the player surface, independent of the navigation accent.
        let played = EnjoyTheme.ink(isLightTone ? .light : .dark)
        let displayedTime = isScrubbing ? scrubTime : player.currentTime
        let seekable = player.duration.isFinite && player.duration > 0
        let total = seekable ? player.duration : 1
        let progress = seekable ? max(0, min(1, displayedTime / total)) : 0
        let scrubLyric = isScrubbing ? player.lyricLine(at: scrubTime)?.text : nil

        return VStack(spacing: 0) {
            GeometryReader { geo in
                let barHeight: CGFloat = isScrubbing ? 6 : 3.5
                let thumb: CGFloat = isScrubbing ? 15 : 10
                let width = max(1, geo.size.width)
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(played.opacity(isLightTone ? 0.14 : 0.24))
                        .frame(height: barHeight)
                    Capsule()
                        .fill(played)
                        .frame(width: max(barHeight, width * progress), height: barHeight)
                    Circle()
                        .fill(played)
                        .frame(width: thumb, height: thumb)
                        .offset(x: max(0, (width - thumb) * progress))
                }
                .frame(height: EnjoyLayout.buttonSide, alignment: .center)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($touchingRail) { _, touching, _ in touching = true }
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
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isScrubbing)
            }
            .frame(height: EnjoyLayout.buttonSide)
            .disabled(!seekable)
            .onChange(of: touchingRail) { _, touching in
                // System gestures can interrupt a drag without calling onEnded.
                if !touching { isScrubbing = false }
            }
            .onDisappear { isScrubbing = false }
            .accessibilityElement()
            .accessibilityLabel("播放进度")
            .accessibilityValue(Track.formatSeconds(displayedTime))
            .accessibilityAdjustableAction { direction in
                guard seekable else { return }
                player.seek(to: displayedTime + (direction == .increment ? 10 : -10))
            }

            // Reserve the actual timestamp widths, including large text and long tracks.
            HStack(spacing: 10) {
                Text(Track.formatSeconds(displayedTime))
                    .fixedSize()
                Text(scrubLyric ?? "")
                    .font(EnjoyType.caption)
                    .foregroundStyle(inkColor)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                Text(seekable ? "-\(Track.formatSeconds(max(0, total - displayedTime)))" : "—")
                    .fixedSize()
            }
            .font(EnjoyType.counter)
            .foregroundStyle(mutedInkColor)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(minHeight: 18)
        }
    }
}
