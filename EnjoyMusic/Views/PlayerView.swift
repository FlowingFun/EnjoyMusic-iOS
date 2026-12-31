import SwiftUI

struct PlayerView: View {
    @AppStorage("lyricTranslation") private var showTranslation = true
    @AppStorage("lyricRoman") private var showRoman = true
    @AppStorage("lyricSize") private var lyricSize = 22.0
    @AppStorage("lyricSpacing") private var lyricSpacing = 6.0
    @ScaledMetric(relativeTo: .title2) private var textScale: CGFloat = 1
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var appColorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var onAddToPlaylist: (Track) -> Void
    var onDismiss: (CollectionRoute?) -> Void

    @Binding var showFullLyrics: Bool

    @Namespace private var coverNS
    @AppStorage(PlayerPreview.key) private var previewLines = PlayerPreview.defaultCount
    @Environment(\.dynamicTypeSize) private var typeSize
    private enum Panel: String, Identifiable {
        case queue, quality, more, devices
        var id: String { rawValue }
    }
    @State private var panel: Panel?
    @State private var pendingAction: (() -> Void)?
    @State private var isScrubbing = false
    private enum Exit: Equatable { case close, collection(CollectionRoute) }
    @State private var requestedExit: Exit?
    @State private var artworkFrame = CGRect.zero
    @State private var railFrame = CGRect.zero
    @State private var suppressRelease = false
    @State private var dragIntent: PlayerSwipe?
    @State private var dragDistance: CGFloat = 0
    @GestureState private var dragging = false
    @State private var finishingDismissal = false
    @State private var returning = false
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

    private var lyricTransition: Animation? {
        guard !reduceMotion else { return nil }
        return isImmersive ? .smooth(duration: 0.45) :
            .timingCurve(0.25, 0.78, 0.22, 1.0, duration: 0.38)
    }

    // Let the sleeve clear the text before revealing the next layer. No delayed
    // state changes, so tapping back can immediately reverse the transition.
    private func reveal(after delay: Double) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        let entrance = AnyTransition.opacity.combined(with: .offset(y: 8))
        return .asymmetric(
            insertion: entrance.animation(.easeOut(duration: 0.24).delay(delay)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
        )
    }

    private var swipeOwnsTouch: Bool {
        returning || finishingDismissal || (dragIntent != nil && dragIntent != .ignore)
    }

    // Buttons may finish before or after the simultaneous drag recognizer.
    // Hold the gate through the release event, including cancelled swipes.
    private var canTap: Bool {
        !dragging && !suppressRelease && !swipeOwnsTouch && !isScrubbing &&
            !anySheetOpen && requestedExit == nil
    }

    var body: some View {
        GeometryReader { screen in
            let bounds = screen.frame(in: .global)
            let insets = screen.safeAreaInsets
            let viewport = CGSize(
                width: screen.size.width + insets.leading + insets.trailing,
                height: screen.size.height + insets.top + insets.bottom
            )
            let travel: CGFloat = reduceMotion ? 0 : dragDistance
            let radius = PlayerSwipe.topRadius(for: travel)
            ZStack(alignment: .bottom) {
                if let track {
                    Group {
                        #if targetEnvironment(macCatalyst)
                        desktopStage(track, size: screen.size)
                        #else
                        mainPlayerStage(track: track, screen: screen)
                        #endif
                    }
                        .allowsHitTesting(!anySheetOpen && !swipeOwnsTouch)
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

            }
            // Keep controls in the safe area, but clip the whole moving surface
            // from the physical top edge, including the status bar and blur.
            .frame(width: screen.size.width, height: screen.size.height)
            .coordinateSpace(name: "playerStage")
            .padding(insets)
            .background {
                PlayerBackdrop(immersive: isImmersive, lyrics: showFullLyrics)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius,
                                              style: .continuous))
            .offset(y: travel)
            .opacity(reduceMotion && finishingDismissal ? 0 : 1)
            .background {
                // A stationary shade reveals the existing list as the player leaves.
                let progress = min(1, dragDistance / max(1, viewport.height))
                Color.black.opacity(reduceMotion ? 0 : 0.14 * (1 - progress))
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .allowsHitTesting(!finishingDismissal)
            #if !targetEnvironment(macCatalyst)
            .simultaneousGesture(dismissGesture(bounds: bounds, viewport: viewport))
            #endif
            .offset(x: -insets.leading, y: -insets.top)
            .onChange(of: requestedExit) { _, exit in
                guard let exit else { return }
                settle(height: viewport.height, velocity: 0, exit: exit)
            }
            .onChange(of: dragging) { _, active in
                // GestureState also resets when a scroll view or the system cancels a drag.
                guard !active else { return }
                if dragIntent != nil { settle(height: viewport.height, velocity: 0, exit: nil) }
                DispatchQueue.main.async { suppressRelease = false }
            }
        }
        .sheet(item: $panel, onDismiss: {
            // Wait for UIKit to finish dismissing before presenting a playlist
            // picker or popping the player and pushing a collection.
            let action = pendingAction
            pendingAction = nil
            action?()
        }) { selection in
            switch selection {
            case .queue:
                PlayerQueueSheet(
                    onAddToPlaylist: { item in
                        pendingAction = { onAddToPlaylist(item) }
                        panel = nil
                    },
                    onNavigateCollection: { route in
                        pendingAction = { requestedExit = .collection(route) }
                        panel = nil
                    },
                    onClose: { panel = nil }
                )
            case .devices:
                PlayerDevicesSheet()
            case .quality:
                PlayerQualitySheet { panel = nil }
            case .more:
                if let track {
                    PlayerMoreSheet(
                        track: track,
                        onAddToPlaylist: { item in pendingAction = { onAddToPlaylist(item) } },
                        onNavigateCollection: { route in pendingAction = { requestedExit = .collection(route) } },
                        onClose: { panel = nil }
                    )
                }
            }
        }
        .task(id: track?.id) {
            guard let track, let artist = track.resolvedArtists.first, let id = artist.id else { return }
            try? await Task.sleep(for: .milliseconds(900))
            await CatalogCache.shared.warm(.artist(source: track.catalogSource, id: id, title: artist.name))
        }
    }

    private var anySheetOpen: Bool { panel != nil }

    // MARK: - Main Stage

    #if targetEnvironment(macCatalyst)
    private func desktopStage(_ track: Track, size: CGSize) -> some View {
        let split = !player.lyrics.isEmpty || player.isLoadingLyrics
        let margin = max(26, min(116, size.width * 0.082))
        let column = min(504, max(300, size.width * (split ? 0.355 : 0.54)))
        let artwork = max(96, min(column, size.height - 330))
        return HStack(spacing: margin) {
            VStack(spacing: size.height < 700 ? 8 : 14) {
                CrossfadeCoverArtwork(image: player.stageArtwork, cornerRadius: 18)
                    .frame(width: artwork, height: artwork)
                    .shadow(color: .black.opacity(0.14), radius: 18, y: 8)
                    .padding(.bottom, 8)
                trackInfo(track)
                PlaybackTimeline(inkColor: inkColor, mutedInkColor: mutedInkColor,
                                 isLightTone: isLightTone, hint: modeHintText,
                                 showQuality: { if canTap { panel = .quality } },
                                 isScrubbing: $isScrubbing)
                    .id(track.id)
                transportSection
            }
            .frame(width: column)
            if split {
                fullLyricsView(inset: 6)
                    .frame(maxWidth: 620)
                    .padding(.vertical, max(56, size.height * 0.1))
            }
        }
        .padding(.horizontal, margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            GlassDismissButton(symbol: "chevron.down", label: "收起播放页", overArtwork: true) {
                if canTap { requestedExit = .close }
            }
            .keyboardShortcut(.escape, modifiers: [])
            .padding(18)
        }
        .overlay(alignment: .topTrailing) {
            GlassDismissButton(symbol: "airplayaudio", label: "播放设备", overArtwork: true) {
                if canTap { panel = .devices }
            }.padding(18)
        }
    }
    #endif

    @ViewBuilder
    private func mainPlayerStage(track: Track, screen: GeometryProxy) -> some View {
        let safeTop = screen.safeAreaInsets.top
        let width = screen.size.width
        let safeHeight = screen.size.height

        let tablet = width >= 720 && safeHeight >= 540
        let landscape = tablet || (safeHeight < 450 && width > safeHeight)
        let inset: CGFloat = width < 375 ? EnjoyLayout.margin : 24
        let compact = landscape || safeHeight < 650
        let floorInset: CGFloat = landscape ? 4 : min(62, max(24, (safeHeight - 500) * 0.2))
        // Reallocate the bottom padding so the timeline and artwork stay anchored.
        let transportDrop: CGFloat = landscape ? 0 : (compact ? 4 : 8)
        let count = previewCount(height: safeHeight, landscape: landscape)
        let sharedPoster = isImmersive && !landscape
        let layout = landscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout {
            if tablet {
                VStack(spacing: 24) {
                    CrossfadeCoverArtwork(image: player.stageArtwork, cornerRadius: 24)
                        .aspectRatio(1, contentMode: .fit)
                        .frame(maxWidth: min(width * 0.42, safeHeight * 0.58))
                    trackInfo(track)
                }
                .padding(.horizontal, 24)
                .frame(width: width * 0.48)
            } else if sharedPoster {
                // Keep this surface alive in both modes. Only the text below
                // the cover is replaced. The transport has one fixed origin.
                VStack(spacing: 0) {
                    GeometryReader { space in
                        immersiveArtwork(track, size: space.size, top: safeTop, inset: inset)
                    }
                    .allowsHitTesting(!showFullLyrics)
                    .accessibilityHidden(showFullLyrics)
                    if !showFullLyrics {
                        metadata(track, compact: compact, landscape: false, count: count)
                            .padding(.horizontal, inset)
                            .padding(.bottom, count > 0 ? 8 : 26)
                            .transition(reveal(after: 0.06))
                    }
                }
                .background {
                    if showFullLyrics {
                        lyricsStage(track, inset: inset, sharedPoster: true)
                            .transition(reveal(after: 0.12))
                    }
                }
            } else if showFullLyrics {
                lyricsStage(track, inset: inset, sharedPoster: false)
                    .transition(.opacity)
            } else if landscape {
                VStack(spacing: 0) {
                    artworkButton {
                        CrossfadeCoverArtwork(image: player.stageArtwork,
                                              cornerRadius: 22)
                            .aspectRatio(1, contentMode: .fit)
                    }
                    .padding(.bottom, 12)
                }
                .frame(maxWidth: width * 0.42)
            } else {
                // Artwork takes the remaining height. The controls keep their rhythm
                // when switching between an instrumental, short lyrics and five lines.
                GeometryReader { space in
                    classicArtwork(track, side: min(width - inset * 2, max(1, space.size.height - 52), 460))
                        .frame(height: space.size.height)
                }
            }

            VStack(spacing: 0) {
                if tablet {
                    fullLyricsView(inset: 12).padding(.vertical, 22)
                } else if !sharedPoster && !showFullLyrics {
                    metadata(track, compact: compact, landscape: landscape, count: count)
                }
                PlaybackTimeline(inkColor: inkColor, mutedInkColor: mutedInkColor,
                                 isLightTone: isLightTone, hint: modeHintText,
                                 showQuality: { if canTap { panel = .quality } },
                                 isScrubbing: $isScrubbing)
                    .id(track.id)
                    .onGeometryChange(for: CGRect.self) { proxy in
                        let frame = proxy.frame(in: .named("playerStage"))
                        return CGRect(origin: frame.origin,
                                      size: CGSize(width: frame.width, height: EnjoyLayout.buttonSide))
                    } action: { railFrame = $0 }
                    .padding(.top, showFullLyrics || sharedPoster || landscape ? 0 : (count > 0 ? 8 : 26))
                transportSection
                    .padding(.top, (compact ? 5 : 12) + transportDrop)
                    .padding(.bottom, floorInset - transportDrop)
            }
            .fixedSize(horizontal: false, vertical: !tablet)
            .frame(maxWidth: 540)
            .padding(.horizontal, landscape ? 12 : inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if !showFullLyrics {
                GlassDismissButton(symbol: "airplayaudio", label: "播放设备", overArtwork: true) {
                    if canTap { panel = .devices }
                }
                .padding(.trailing, 16)
                .padding(.top, 4)
                .transition(sharedPoster ? reveal(after: 0.16) : .opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            if !showFullLyrics {
                GlassDismissButton(symbol: "chevron.down", label: "收起播放页", overArtwork: true) {
                    guard canTap else { return }
                    requestedExit = .close
                }
                .padding(.leading, 16)
                .padding(.top, 4)
                .transition(sharedPoster ? reveal(after: 0.16) : .opacity)
            }
        }
    }

    private func metadata(_ track: Track, compact: Bool, landscape: Bool, count: Int) -> some View {
        VStack(spacing: 0) {
            trackInfo(track)
                .padding(.top, landscape ? 0 : (compact ? 10 : 14))
            if count > 0 {
                lyricPreview(count: count, compact: compact)
                    .padding(.top, compact ? 9 : 20)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 540)
    }

    private func previewCount(height: CGFloat, landscape: Bool) -> Int {
        let requested = min(PlayerPreview.choices.upperBound, max(0, previewLines))
        guard requested > 0 else { return 0 }
        if landscape {
            if height < 310 || (typeSize.isAccessibilitySize && height < 370) { return 0 }
            return min(requested, height < 375 || typeSize > .large ? 1 : 3)
        }
        if height < 560 { return min(requested, typeSize > .large ? 1 : 3) }
        if typeSize.isAccessibilitySize && height < 700 { return min(requested, 3) }
        return requested
    }

    // MARK: - Cover layouts

    // The cover doubles as a drag surface. A completed tap transitions to
    // lyrics, but touching down must never scale, tint or outline the poster.
    private struct ArtworkTapStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
        }
    }

    private func artworkButton<Artwork: View>(@ViewBuilder artwork: () -> Artwork) -> some View {
        Button(action: openFullLyricsIfAvailable) {
            artwork().contentShape(Rectangle())
        }
        .buttonStyle(ArtworkTapStyle())
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("playerStage"))
        } action: { artworkFrame = $0 }
        .accessibilityLabel("展开完整歌词")
    }

    private func classicArtwork(_ track: Track, side: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 52)
            Spacer(minLength: 0)
            artworkButton {
                CrossfadeCoverArtwork(image: player.stageArtwork,
                                      cornerRadius: 20)
                    .frame(width: side, height: side)
                    .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private let headerInset: CGFloat = 8

    private func immersiveArtwork(_ track: Track, size: CGSize, top: CGFloat, inset: CGFloat) -> some View {
        let small = showFullLyrics
        let side = EnjoyLayout.coverSide
        let width = small ? side : size.width
        let height = small ? side : max(1, size.height + top)
        return artworkButton {
            CrossfadeCoverArtwork(image: player.stageArtwork,
                                  cornerRadius: small ? EnjoyLayout.coverRadius : 0,
                                  presentation: small ? .thumbnail : .poster)
                .frame(width: width, height: height)
                .overlay(alignment: .top) {
                    let paper = EnjoyTheme.pageBase(for: appColorScheme)
                    LinearGradient(stops: [
                        .init(color: paper.opacity(0.54), location: 0),
                        .init(color: paper.opacity(0.42), location: 0.36),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: small ? 0 : top + 52)
                    .opacity(small ? 0 : 1)
                    .allowsHitTesting(false)
                }
        }
        .padding(.leading, small ? inset : 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .offset(y: small ? headerInset : -top)
    }

    private func lyricsStage(_ track: Track, inset: CGFloat, sharedPoster: Bool) -> some View {
        VStack(spacing: 0) {
            lyricsHeader(track, sharedPoster: sharedPoster)
                .padding(.horizontal, inset)
                .padding(.vertical, headerInset)
            fullLyricsView(inset: inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func lyricsHeader(_ track: Track, sharedPoster: Bool) -> some View {
        HStack(alignment: .top, spacing: EnjoyLayout.rowGap) {
            Button(action: closeFullLyrics) {
                HStack(alignment: .top, spacing: EnjoyLayout.rowGap) {
                    if sharedPoster {
                        // Hit target for the same artwork drawn above this header.
                        Color.clear.frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                    } else {
                        CrossfadeCoverArtwork(image: player.stageArtwork,
                                              cornerRadius: EnjoyLayout.coverRadius)
                            .frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                            .matchedGeometryEffect(id: "sharedPlayerCover", in: coverNS)
                    }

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
                    .frame(minHeight: EnjoyLayout.coverSide)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(ArtworkTapStyle())
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("playerStage"))
        } action: { artworkFrame = $0 }
            .accessibilityLabel("返回大封面")

            actionButtons(track)
                .frame(minHeight: EnjoyLayout.coverSide)
        }
    }

    // MARK: - Track information

    private func trackInfo(_ track: Track) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                MarqueeTitleText(text: track.title, font: .title2.bold(), color: inkColor, tracking: -0.2)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
                let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines)
                if !artist.isEmpty || !album.isEmpty {
                    HStack(spacing: 6) {
                        if !artist.isEmpty {
                            if let ref = track.resolvedArtists.first(where: { !($0.id ?? "").isEmpty }),
                               let id = ref.id {
                                Button(artist) {
                                    guard canTap else { return }
                                    requestedExit = .collection(.artist(source: track.catalogSource, id: id, title: ref.name))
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
                                    guard canTap else { return }
                                    requestedExit = .collection(.album(source: track.catalogSource, id: id, title: album, cover: track.coverUrlLarge ?? track.coverUrl))
                                }
                                .accessibilityHint("查看专辑")
                            } else { Text(album) }
                        }
                    }
                    .buttonStyle(EnjoyPressStyle())
                    .font(.subheadline)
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
            // Measure exactly the same rows during download and playback.
            // No text or spinner may change the remaining height of the poster.
            VStack(alignment: .leading, spacing: compact ? 4 : 8) {
                ForEach(0..<count, id: \.self) { slot in
                    let index = indices.lowerBound + slot
                    let active = index == current
                    Text(indices.contains(index) ? lines[index].text : " ")
                        .font(.callout.weight(active ? .semibold : .regular))
                        .foregroundStyle(active ? inkColor : mutedInkColor)
                        .opacity(active ? 1 : (abs(index - current) == 1 ? 0.80 : 0.62))
                        .lineLimit(1, reservesSpace: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.opacity)
                }
            }
            .overlay(alignment: .leading) {
                if indices.isEmpty && player.isLoadingLyrics {
                    AudioWaveView(color: mutedInkColor, height: 14)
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
                guard canTap else { return }
                Task { await account.toggleFavorite(track) }
            } label: {
                FavoriteHeart(isSaved: account.isFavorite(track), ink: inkColor, inPlayer: true)
                    .enjoyButtonTarget()
            }
            .buttonStyle(EnjoyPressStyle(compact: true))
            .accessibilityLabel(account.isFavorite(track) ? "取消收藏" : "收藏歌曲")

            Button {
                guard canTap else { return }
                panel = .more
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

    private func highlighted(_ words: [LyricWord], clock: Double) -> Text {
        var result = AttributedString()
        for word in words {
            var part = AttributedString(word.text)
            part.foregroundColor = inkColor.opacity(reduceMotion || Double(word.timeMs) <= clock ? 1 : 0.48)
            result.append(part)
        }
        return Text(result)
    }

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
                    LazyVStack(alignment: .leading, spacing: 25) {
                        #if targetEnvironment(macCatalyst)
                        Color.clear.containerRelativeFrame(.vertical) { height, _ in max(0, height * lyricAnchor - 54) }
                        #else
                        Color.clear.frame(height: 18)
                        #endif
                        ForEach(player.lyrics.indices, id: \.self) { idx in
                            let line = player.lyrics[idx]
                            let isCurrent = idx == player.activeLyricIndex
                            Button {
                                guard canTap else { return }
                                browsingLyrics = false
                                player.seekToLyric(line)
                                if isCurrent { centerLyric(idx, in: proxy) }
                            } label: {
                                VStack(alignment: line.alternate == true ? .trailing : .leading, spacing: 6) {
                                    if isCurrent, let words = line.words, !words.isEmpty,
                                       words.map(\.text).joined() == line.text {
                                        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !player.isPlaying || reduceMotion)) { _ in
                                            highlighted(words, clock: player.lyricClock)
                                        }
                                    } else {
                                        Text(line.text)
                                    }
                                    if let backing = line.backing { Text(backing).font(.callout).opacity(0.7) }
                                    if showRoman, let sound = line.romanization, !sound.isEmpty {
                                        Text(sound).font(.subheadline).opacity(0.74)
                                    }
                                    if showTranslation, let translation = line.translation, !translation.isEmpty {
                                        Text(translation).font(.body).opacity(0.86)
                                    }
                                }
                                    #if targetEnvironment(macCatalyst)
                                    .font(.system(size: lyricSize * textScale * 1.32, weight: .semibold))
                                    #else
                                    .font(.system(size: lyricSize * textScale, weight: isCurrent ? .bold : .regular))
                                    #endif
                                    .lineSpacing(lyricSpacing)
                                    .padding(.vertical, lyricSpacing / 2)
                                    .foregroundStyle(inkColor)
                                    .opacity(lyricOpacity(index: idx, browsing: browsingLyrics))
                                    .multilineTextAlignment(line.alternate == true ? .trailing : .leading)
                                    .frame(maxWidth: .infinity, alignment: line.alternate == true ? .trailing : .leading)
                                    .animation(
                                        reduceMotion ? nil : .easeOut(duration: isCurrent ? 0.14 : 0.28),
                                        value: player.activeLyricIndex
                                    )
                            }
                            .buttonStyle(EnjoyPressStyle())
                            .contextMenu {
                                ShareLink(item: line.text + " · " + (player.currentTrack?.title ?? "")) {
                                    Label("分享这句歌词", systemImage: "square.and.arrow.up")
                                }
                            }
                            .id(idx)
                        }
                        Color.clear.containerRelativeFrame(.vertical) { height, _ in height * (1 - lyricAnchor) }
                    }
                    .padding(.horizontal, inset)
                }
            }
            .simultaneousGesture(
                DragGesture().updating($movingLyrics) { value, moving, _ in
                    guard !swipeOwnsTouch else { return }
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
                    // Start at the playing line without inheriting the sleeve animation.
                    var initial = Transaction(animation: nil)
                    initial.disablesAnimations = true
                    withTransaction(initial) {
                        proxy.scrollTo(player.activeLyricIndex, anchor: UnitPoint(x: 0.5, y: lyricAnchor))
                    }
                }
            }
        }
    }

    private var lyricAnchor: CGFloat {
        #if targetEnvironment(macCatalyst)
        return 0.46
        #else
        return 0.32
        #endif
    }

    private func centerLyric(_ index: Int, in proxy: ScrollViewProxy) {
        guard player.lyrics.indices.contains(index) else { return }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
            proxy.scrollTo(index, anchor: UnitPoint(x: 0.5, y: lyricAnchor))
        }
    }

    /// Exact opacity ladder from `frontend/mobile.css` lines 1245-1251, 1634-1637.
    private func lyricOpacity(index: Int, browsing: Bool) -> Double {
        if index == player.activeLyricIndex { return 1.0 }
        if browsing { return 0.85 }
        switch abs(index - player.activeLyricIndex) {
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
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(!player.canGoBack)
            .opacity(player.canGoBack ? 1 : 0.4)
            Spacer(minLength: 0)
            transportKey(player.showsPauseControl ? "pause.fill" : "play.fill", diameter: EnjoyLayout.playSide, size: 27,
                         label: player.showsPauseControl ? "暂停" : "播放", primary: true) {
                player.togglePlayPause()
            }
            .keyboardShortcut(.space, modifiers: [])
            Spacer(minLength: 0)
            transportKey("forward.end.fill", diameter: 52, size: 22, label: "下一首") {
                player.step(1)
            }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(!player.canGoForward)
            .opacity(player.canGoForward ? 1 : 0.4)
            Spacer(minLength: 0)
            Button {
                guard canTap else { return }
                panel = .queue
            } label: {
                Image("PlaybackQueue")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 26, height: 26)
                    .foregroundStyle(inkColor)
                    .frame(width: EnjoyLayout.buttonSide, height: EnjoyLayout.buttonSide)
                    .contentShape(Circle())
            }
            .buttonStyle(EnjoyPressStyle(compact: true))
            .accessibilityLabel("播放队列")
        }
    }

    private func transportKey(_ symbol: String, diameter: CGFloat, size: CGFloat,
                              weight: Font.Weight = .semibold, label: String, primary: Bool = false,
                              action: @escaping () -> Void) -> some View {
        Button(action: { if canTap { action() } }) {
            let glyph = Image(systemName: symbol)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: size, weight: weight, design: .rounded))
                .imageScale(.medium)
                .foregroundStyle(inkColor)
                .offset(x: symbol == "play.fill" ? 1.5 : 0)
                .contentTransition(.symbolEffect(.replace))
            if primary {
                ZStack {
                    if player.isLoading && player.showsPauseControl {
                        AudioWaveView(color: inkColor, height: 21)
                    } else {
                        glyph
                    }
                }
                .mediaDisc(diameter, overArtwork: true)
            } else {
                glyph
                    .frame(width: diameter, height: diameter)
                    .contentShape(Circle())
            }
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: primary))
        .accessibilityLabel(label)
    }

    // MARK: - Gestures & Helpers

    private func closeFullLyrics() {
        guard canTap else { return }
        withAnimation(lyricTransition) { showFullLyrics = false }
    }

    private func openFullLyricsIfAvailable() {
        guard canTap, !player.lyrics.isEmpty else { return }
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

    // Button, edge swipe and pull all finish on the same vertical track.
    // A gesture can only close the player or return to rest, never push a route.
    private func settle(height: CGFloat, velocity: CGFloat, exit: Exit?) {
        dragIntent = nil
        guard !finishingDismissal, !returning else { return }
        if exit == nil && dragDistance == 0 { return }
        let target = exit == nil ? 0 : height
        let timing = PlayerSwipe.timing(from: dragDistance, to: target, velocity: velocity)
        let motion = Animation.timingCurve(0.2, timing.tangent, 0.30, 1, duration: timing.duration)
        returning = exit == nil
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : motion, completionCriteria: .removed) {
            finishingDismissal = exit != nil
            dragDistance = target
        } completion: {
            switch exit {
            case .close: onDismiss(nil)
            case .collection(let route): onDismiss(route)
            case nil: returning = false
            }
        }
    }

    private func dismissGesture(bounds: CGRect, viewport: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                guard !finishingDismissal, !returning else { return }
                // Keep the first decision throughout a diagonal or reversing drag.
                if dragIntent == nil {
                    suppressRelease = true
                    dragIntent = PlayerSwipe.intent(start: value.startLocation, delta: value.translation,
                                                    bounds: bounds, artwork: artworkFrame,
                                                    rail: railFrame, lyrics: showFullLyrics,
                                                    blocked: anySheetOpen || isScrubbing)
                }
                guard let axis = dragIntent, axis == .edgeBack || axis == .pullDown else { return }
                dragDistance = min(viewport.height, max(0, axis.travel(value.translation)))
            }
            .onEnded { value in
                // A fast flick can begin and end within one render pass,
                // so the GestureState change observer may not fire.
                DispatchQueue.main.async { suppressRelease = false }
                guard let axis = dragIntent else { return }
                guard !anySheetOpen, !isScrubbing else {
                    settle(height: viewport.height, velocity: 0, exit: nil)
                    return
                }
                switch axis {
                case .edgeBack, .pullDown:
                    let commit = axis.shouldDismiss(translation: value.translation,
                                                    velocity: value.velocity, viewport: viewport)
                    settle(height: viewport.height, velocity: axis.travel(value.velocity),
                           exit: commit ? .close : nil)
                case .skip:
                    dragIntent = nil
                    let dx = value.translation.width
                    if abs(dx) > max(56, abs(value.translation.height) * 1.4) {
                        player.step(dx < 0 ? 1 : -1)
                    }
                case .ignore:
                    dragIntent = nil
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

    @Environment(\.dynamicTypeSize) private var typeSize

    // Move the visible controls towards the seam, not their hit areas.
    // The two 45 pt rows remain adjacent, with no competing drag and tap zones.
    private var inwardShift: CGFloat {
        if typeSize >= .xxLarge { return 3 }
        return typeSize == .xLarge ? 6 : 8
    }

    var body: some View {
        // The rail follows the player surface, independent of the navigation accent.
        let played = EnjoyTheme.ink(isLightTone ? .light : .dark)
        let displayedTime = isScrubbing ? scrubTime : player.currentTime
        let seekable = player.duration.isFinite && player.duration > 0
        let total = seekable ? player.duration : 1
        let progress = seekable ? max(0, min(1, displayedTime / total)) : 0

        return VStack(spacing: 0) {
            GeometryReader { geo in
                let barHeight: CGFloat = isScrubbing ? 9 : 6
                let thumb: CGFloat = isScrubbing ? 17 : 10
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
                .offset(y: inwardShift)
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
            .offset(y: -inwardShift)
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
                .offset(y: -inwardShift)
        } else if let message = hint, !message.isEmpty {
            Text(message)
                .font(EnjoyType.metadata)
                .lineLimit(1)
                .frame(maxWidth: 156)
                .offset(y: -inwardShift)
        } else {
            let available = player.originalAvailable && !player.isSwitchingQuality
            Button(action: showQuality) {
                HStack(spacing: 4) {
                    if typeSize < .xxLarge {
                        Image(systemName: "waveform").imageScale(.small).accessibilityHidden(true)
                    }
                    Text(player.isSwitchingQuality ? "切换中…" : player.quality.shortBadge)
                }
                    .font(EnjoyType.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(inkColor)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .enjoyGlass(cornerRadius: 22, interactive: true)
                    .offset(y: -inwardShift)
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    .contentShape(Rectangle())
            }
            .fixedSize()
            .buttonStyle(EnjoyPressStyle(hasGlass: true))
            .disabled(!available)
            .accessibilityHint(available ? "切换音乐品质" : "")
        }
    }
}
