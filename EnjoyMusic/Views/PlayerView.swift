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
    @AppStorage(PlayerPreview.key) private var previewLines = PlayerPreview.defaultCount
    @Environment(\.dynamicTypeSize) private var typeSize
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

                if let message = player.statusMessage, !message.isEmpty, !anySheetOpen {
                    Text(message)
                        .font(EnjoyType.metadata)
                        .foregroundStyle(inkColor)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .enjoyGlass(cornerRadius: 18)
                        .padding(.horizontal, 66)
                        .padding(.top, showFullLyrics ? 72 : 12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .allowsHitTesting(false)
                        .transition(.opacity)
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
        let compact = landscape || safeHeight < 650
        let floorInset: CGFloat = landscape ? 4 : min(62, max(24, (safeHeight - 500) * 0.2))
        // Reallocate the bottom padding so the timeline and artwork stay anchored.
        let transportDrop: CGFloat = landscape ? 0 : (compact ? 4 : 8)
        let count = previewCount(height: safeHeight, landscape: landscape)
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
                    .buttonStyle(EnjoyPressStyle())
                    .padding(.bottom, 12)
                }
                .frame(maxWidth: width * 0.42)
            } else {
                // Artwork takes the remaining height. The controls keep their rhythm
                // when switching between an instrumental, short lyrics and five lines.
                GeometryReader { space in
                    if isImmersive {
                        immersiveArtwork(track, width: width, top: safeTop, height: space.size.height)
                    } else {
                        classicArtwork(track, side: min(width - inset * 2, max(1, space.size.height - 52), 460))
                            .frame(height: space.size.height)
                    }
                }
            }

            VStack(spacing: 0) {
                if !showFullLyrics {
                    trackInfo(track)
                        .padding(.top, landscape ? 0 : (compact ? 10 : 14))
                    if count > 0 {
                        lyricPreview(count: count, compact: compact)
                            .padding(.top, compact ? 8 : 18)
                    }
                }
                PlaybackTimeline(inkColor: inkColor, mutedInkColor: mutedInkColor,
                                 isLightTone: isLightTone, hint: modeHintText,
                                 showQuality: { showQualitySheet = true },
                                 isScrubbing: $isScrubbing)
                    .id(track.id)
                    .padding(.top, showFullLyrics || landscape ? 0 : (count > 0 ? 8 : 26))
                transportSection
                    .padding(.top, (compact ? 5 : 12) + transportDrop)
                    .padding(.bottom, floorInset - transportDrop)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 540)
            .padding(.horizontal, landscape ? 12 : inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func previewCount(height: CGFloat, landscape: Bool) -> Int {
        let requested = min(PlayerPreview.choices.upperBound, max(0, previewLines))
        guard requested > 0, player.isLoadingLyrics || !player.lyrics.isEmpty else { return 0 }
        if landscape {
            if height < 310 || (typeSize.isAccessibilitySize && height < 370) { return 0 }
            return min(requested, height < 375 || typeSize > .large ? 1 : 3)
        }
        if height < 560 { return min(requested, typeSize > .large ? 1 : 3) }
        if typeSize.isAccessibilitySize && height < 700 { return min(requested, 3) }
        return requested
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
            .buttonStyle(EnjoyPressStyle())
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
                .buttonStyle(EnjoyPressStyle())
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
        .buttonStyle(EnjoyPressStyle(compact: true))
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

                        Text([track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(EnjoyType.metadata)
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
                let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty || !album.isEmpty {
                    HStack(spacing: 6) {
                        if !artist.isEmpty {
                            if let ref = track.resolvedArtists.first(where: { !($0.id ?? "").isEmpty }),
                               let id = ref.id {
                                Button(artist) {
                                    onNavigateCollection(.artist(source: track.catalogSource, id: id, title: ref.name))
                                }
                                .accessibilityHint("查看歌手")
                            } else { Text(artist) }
                        }
                        if !artist.isEmpty && !album.isEmpty {
                            Text("·").fixedSize().accessibilityHidden(true)
                        }
                        if !album.isEmpty {
                            if let id = track.resolvedAlbumId {
                                Button(album) {
                                    onNavigateCollection(.album(source: track.catalogSource, id: id, title: album, cover: track.coverUrlLarge ?? track.coverUrl))
                                }
                                .accessibilityHint("查看专辑")
                            } else { Text(album) }
                        }
                    }
                    .buttonStyle(EnjoyPressStyle())
                    .font(EnjoyType.row)
                    .foregroundStyle(mutedInkColor)
                    .lineLimit(1)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            actionButtons(track)
        }
    }

    private func lyricPreview(count: Int, compact: Bool) -> some View {
        let current = max(0, player.activeLyricIndex)
        let lines = player.lyrics
        let indices = PlayerPreview.window(count: lines.count, current: current, limit: count)
        return Button(action: openFullLyricsIfAvailable) {
            VStack(alignment: .leading, spacing: compact ? 4 : 7) {
                if indices.isEmpty {
                    AudioWaveView(color: mutedInkColor, height: 14)
                } else {
                    ForEach(indices, id: \.self) { index in
                        let active = index == current
                        Text(lines[index].text)
                            .font(.callout.weight(active ? .medium : .regular))
                            .foregroundStyle(active ? inkColor : mutedInkColor)
                            .opacity(active ? 1 : (abs(index - current) == 1 ? 0.80 : 0.62))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .transition(.opacity)
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: current)
            .frame(maxWidth: .infinity, minHeight: EnjoyLayout.buttonSide, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .disabled(indices.isEmpty)
        .accessibilityLabel("歌词")
        .accessibilityValue(lines.indices.contains(current) ? lines[current].text : "")
        .accessibilityHint("展开完整歌词")
        .accessibilityHidden(indices.isEmpty)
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

    private var transportSection: some View {
        HStack(spacing: 0) {
            transportKey(player.playMode.symbolName, diameter: 45, size: 21, weight: .heavy,
                         label: "播放模式，\(player.playMode.label)") {
                player.cycleMode()
                flashModeHint(player.playMode.label)
            }
            Spacer(minLength: 0)
            transportKey("backward.end.fill", diameter: 52, size: 22, label: "上一首") {
                player.step(-1)
            }
            .disabled(!player.canGoBack)
            .opacity(player.canGoBack ? 1 : 0.4)
            Spacer(minLength: 0)
            transportKey(player.isPlaying ? "pause.fill" : "play.fill", diameter: 68, size: 27,
                         label: player.isPlaying ? "暂停" : "播放", primary: true) {
                player.togglePlayPause()
            }
            Spacer(minLength: 0)
            transportKey("forward.end.fill", diameter: 52, size: 22, label: "下一首") {
                player.step(1)
            }
            .disabled(!player.canGoForward)
            .opacity(player.canGoForward ? 1 : 0.4)
            Spacer(minLength: 0)
            transportKey("list.bullet", diameter: 45, size: 21, weight: .heavy, label: "播放队列") {
                showQueueSheet = true
            }
        }
    }

    private func transportKey(_ symbol: String, diameter: CGFloat, size: CGFloat,
                              weight: Font.Weight = .semibold, label: String, primary: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            let glyph = Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size, weight: weight, design: .rounded))
                .imageScale(.medium)
                .foregroundStyle(inkColor)
                .offset(x: symbol == "play.fill" ? 1.5 : 0)
                .contentTransition(.symbolEffect(.replace))
            if primary {
                ZStack {
                    if player.isLoading {
                        AudioWaveView(color: inkColor, height: 21)
                    } else {
                        glyph
                    }
                }
                .mediaDisc(diameter, scheme: appColorScheme, primary: true)
            } else {
                glyph
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
            }
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel(label)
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
                    let overControls = value.startLocation.y > bounds.maxY - (bounds.height < 450 ? 164 : 230)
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
    let hint: String?
    let showQuality: () -> Void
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

        return VStack(spacing: 0) {
            GeometryReader { geo in
                let barHeight: CGFloat = isScrubbing ? 9 : 5.5
                let thumb: CGFloat = isScrubbing ? 17 : 11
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

            // Equal outer columns keep quality centered even across minute boundaries.
            HStack(spacing: 6) {
                timestamp(Track.formatSeconds(displayedTime), alignment: .leading)
                timelineCenter
                timestamp(seekable ? "-\(Track.formatSeconds(max(0, total - displayedTime)))" : "—",
                          alignment: .trailing)
            }
            .font(EnjoyType.counter)
            .foregroundStyle(mutedInkColor)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(height: EnjoyLayout.buttonSide)
        }
    }

    private func timestamp(_ text: String, alignment: Alignment) -> some View {
        Text(text)
            .lineLimit(1)
            .minimumScaleFactor(0.70)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: alignment)
    }

    @ViewBuilder
    private var timelineCenter: some View {
        if isScrubbing, let lyric = player.lyricLine(at: scrubTime)?.text, !lyric.isEmpty {
            Text(lyric)
                .font(EnjoyType.caption)
                .foregroundStyle(inkColor)
                .lineLimit(1)
                .frame(maxWidth: 150)
                .layoutPriority(0.5)
        } else if let message = hint, !message.isEmpty {
            Text(message)
                .font(EnjoyType.metadata)
                .lineLimit(1)
                .frame(maxWidth: 156)
        } else {
            let available = player.originalAvailable && !player.isSwitchingQuality
            Button(action: showQuality) {
                Text(player.isSwitchingQuality ? "切换中…" : player.quality.shortBadge)
                    .font(EnjoyType.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(inkColor)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(inkColor.opacity(0.075), in: Capsule())
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    .contentShape(Rectangle())
            }
            .fixedSize()
            .buttonStyle(EnjoyPressStyle())
            .disabled(!available)
            .accessibilityHint(available ? "切换音乐品质" : "")
        }
    }
}
