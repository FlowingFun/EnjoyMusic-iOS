import SwiftUI
import AVKit

private struct AudioRouteButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .label
        view.activeTintColor = .systemGreen
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}
import UIKit

// MARK: - Cover atmosphere

struct PlayerBackdrop: View {
    @Environment(PlaybackEngine.self) private var player
    let immersive: Bool
    let lyrics: Bool

    var body: some View {
        #if targetEnvironment(macCatalyst)
        DesktopPosterStage(immersive: immersive, cover: player.stageArtwork).id(immersive)
        #else
        if immersive {
            SleeveGradient(cover: player.stageArtwork, lyrics: lyrics)
        } else {
            PosterBackground(cover: player.stageArtwork, placement: lyrics ? .lyrics : .classic)
        }
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct DesktopPosterStage: View {
    let immersive: Bool
    let cover: UIImage?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var poster: UIImage?

    var body: some View {
        let dark = scheme == .dark
        let shade = dark ? Color(red: 0.025, green: 0.04, blue: 0.065) : Color.white
        let strong = contrast == .increased
        ZStack {
            // The surface is fully opaque, even with Reduce Transparency.
            EnjoyTheme.cardSurface(for: scheme)
            ArtworkDissolve(image: poster, duration: 0.55) {
                EnjoyTheme.cardSurface(for: scheme)
            }
            .saturation(1.18)
            LinearGradient(stops: [
                .init(color: shade.opacity(dark ? 0.18 : 0.32), location: 0),
                .init(color: shade.opacity(dark ? 0.30 : 0.44), location: 0.38),
                .init(color: shade.opacity(dark ? 0.55 : 0.66), location: 0.66),
                .init(color: shade.opacity(dark ? 0.44 : 0.60), location: 1)
            ], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, shade.opacity(dark ? 0.48 : 0.58)],
                           startPoint: UnitPoint(x: 0.5, y: 0.42), endPoint: .bottom)
            if strong { shade.opacity(0.25) }
        }
        .task(id: cover) {
            guard let cover else { poster = nil; return }
            let image: UIImage?
            if immersive { image = await ArtworkStore.shared.desktopBackdrop(cover) }
            else { image = await ArtworkStore.shared.blurredPoster(cover) }
            guard !Task.isCancelled else { return }
            poster = image
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#else
private struct SleeveGradient: View {
    let cover: UIImage?
    let lyrics: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var colors = ArtworkStore.SleeveColors.fallback

    var body: some View {
        let shade = Color(.sRGB, red: 7.0/255, green: 12.0/255, blue: 24.0/255)
        let strong = contrast == .increased
        let full = lyrics || strong
        LinearGradient(stops: [
            .init(color: colors.edge, location: 0.32),
            .init(color: colors.body, location: 0.80)
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
        .animation(reduced ? nil : .easeInOut(duration: 1.1), value: colors)
        .overlay {
            LinearGradient(stops: [
                .init(color: shade.opacity(full ? 0.62 : 0), location: 0.32),
                .init(color: shade.opacity(full ? 0.66 : 0.46), location: 0.55),
                .init(color: shade.opacity(0.75), location: 1)
            ], startPoint: .top, endPoint: .bottom)
        }
        .overlay(opaque ? shade : Color.clear)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: cover) {
            guard let cover else { colors = .fallback; return }
            let next = await ArtworkStore.shared.sleeveColors(cover)
            guard !Task.isCancelled else { return }
            colors = next
        }
    }
}

#endif

// MARK: - 440ms Crossfading Cover Artwork (1:1 with frontend/artwork-motion.js)

struct CrossfadeCoverArtwork: View {
    let image: UIImage?
    let cornerRadius: CGFloat
    enum Presentation { case fixed, poster, thumbnail }
    var presentation: Presentation = .fixed

    var body: some View {
        ArtworkDissolve(image: image, duration: 0.44) {
            CoverPlaceholder()
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .modifier(ImmersiveFeatherModifier(presentation: presentation))
    }
}

private struct ImmersiveFeatherModifier: ViewModifier {
    let presentation: CrossfadeCoverArtwork.Presentation

    func body(content: Content) -> some View {
        if presentation != .fixed {
            // Exact 5-stop curve from frontend/mobile.css line 1112:
            // black 62%, rgba(0,0,0,.94) 72%, rgba(0,0,0,.48) 86%, rgba(0,0,0,.08) 96%, transparent 100%
            content.mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.62),
                        .init(color: .black.opacity(0.94), location: 0.72),
                        .init(color: .black.opacity(0.48), location: 0.86),
                        .init(color: .black.opacity(0.08), location: 0.96),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .background(Color.black.opacity(presentation == .poster ? 0 : 1))
            )
        } else {
            content
        }
    }
}

// MARK: - Overflow Marquee Track Title (DESIGN.md line 274)

struct MarqueeTitleText: View {
    let text: String
    let font: Font
    let color: Color
    var tracking: CGFloat = -0.35

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var animTask: Task<Void, Never>?

    private var overflow: CGFloat { max(0, textWidth - containerWidth) }

    var body: some View {
        if reduceMotion {
            Text(text)
                .font(font)
                .foregroundStyle(color)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            scrollingTitle
        }
    }

    private var scrollingTitle: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                GeometryReader { geo in
                    Text(text)
                        .font(font)
                        .tracking(tracking)
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .background(
                            GeometryReader { textGeo in
                                Color.clear
                                    .onAppear { textWidth = textGeo.size.width }
                                    .onChange(of: textGeo.size.width) { _, w in textWidth = w }
                            }
                        )
                        .offset(x: offsetX)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .onAppear { containerWidth = geo.size.width }
                        .onChange(of: geo.size.width) { _, w in containerWidth = w }
                }
            }
        .clipped()
        .mask(
            HStack(spacing: 0) {
                if overflow > 2 && offsetX < -1 {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                }
                Color.black
                if overflow > 2 && offsetX > -(overflow - 1) {
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 12)
                }
            }
        )
        .onChange(of: text) { _, _ in restartMarquee() }
        .onChange(of: overflow) { _, _ in restartMarquee() }
        .onChange(of: scenePhase) { _, _ in restartMarquee() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
        .onAppear { restartMarquee() }
        .onDisappear { animTask?.cancel() }
    }

    private func restartMarquee() {
        animTask?.cancel()
        offsetX = 0
        guard overflow > 2, !reduceMotion, scenePhase == .active, containerWidth > 0 else { return }
        let dist = overflow
        let travelDuration = max(2.2, Double(dist) / 28.0)
        animTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: travelDuration)) {
                    offsetX = -dist
                }
                try? await Task.sleep(nanoseconds: UInt64((travelDuration + 1.8) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: travelDuration)) {
                    offsetX = 0
                }
                try? await Task.sleep(nanoseconds: UInt64(travelDuration * 1_000_000_000))
            }
        }
    }
}

// MARK: - Shared frosted sheets

// The system recomputes the detent on rotation and in split view. When
// height is scarce (e.g. iPhone landscape), only the large detent remains.
private struct PanelHeight: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        guard context.maxDetentValue >= 500 else { return nil }
        return context.maxDetentValue * 0.59
    }
}

// Short prompts need room for the header, two or three lines and one row
// of actions. Keep the full detent for long titles, landscape and accessibility text sizes.
private struct ConfirmationHeight: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        guard context.maxDetentValue >= 420, !context.dynamicTypeSize.isAccessibilitySize else { return nil }
        return context.dynamicTypeSize > .large ? 254 : 214
    }
}

// A sheet can display artwork only when its presenter supplies it.
struct FrostedSheetContainer<Content: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var verticalSize
    var cover: UIImage? = nil
    var coverURL: URL? = nil
    var initialDetent: PresentationDetent = .custom(PanelHeight.self)
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            #if targetEnvironment(macCatalyst)
            Color.clear.frame(height: 20)
            #else
            Capsule()
                .fill(.primary.opacity(0.26))
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: verticalSize == .compact ? 18 : 28)
                .accessibilityHidden(true)
            #endif
            content()
        }
        .frame(maxWidth: 580, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .foregroundStyle(EnjoyTheme.ink(scheme))
        // Use the system sheet as the only glass boundary. Its background
        // extends behind the bottom safe area without adding a second card.
        .presentationBackground {
            if cover != nil || coverURL != nil {
                PosterBackground(cover: cover, url: coverURL)
                #if targetEnvironment(macCatalyst)
                .opacity(0.45)
                #else
                .opacity(0.91)
                #endif
            } else if opaque {
                EnjoyTheme.cardSurface(for: scheme)
            } else {
                Rectangle().fill(.regularMaterial)
                    .overlay(EnjoyTheme.pageBase(for: scheme).opacity(scheme == .dark ? 0.30 : 0.48))
            }
        }
        .presentationDetents([initialDetent, .large])
        .presentationContentInteraction(.scrolls)
        .presentationCompactAdaptation(.sheet)
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(30)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onClose)
    }
}

struct GlassDismissButton: View {
    var symbol = "xmark"
    var label = "关闭"
    var overArtwork = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .enjoyIcon(.action)
                .foregroundStyle(.primary)
                .mediaDisc(overArtwork: overArtwork)
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
        .accessibilityLabel(label)
    }
}

extension View {
    // Only unoccupied space participates. A tap inside an input must still
    // position the caret, and controls keep their own gestures.
    func keyboardBackdrop(active: Bool, dismiss: @escaping () -> Void) -> some View {
        background {
            if active {
                Color.clear.contentShape(Rectangle())
                    .onTapGesture(perform: dismiss)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct FrostedPanel<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSize
    let title: String
    var subtitle: String? = nil
    var thumbnailURL: URL? = nil
    var cover: UIImage? = nil
    var coverURL: URL? = nil
    var initialDetent: PresentationDetent = .custom(PanelHeight.self)
    var busy = false
    var endEditing: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        FrostedSheetContainer(cover: cover, coverURL: coverURL, initialDetent: initialDetent, onClose: close) {
            HStack(spacing: 12) {
                if let subtitle {
                    CoverImage(url: thumbnailURL, cornerRadius: 10, side: 45)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        heading
                        Text(subtitle).font(EnjoyType.metadata).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    heading
                }
                Spacer(minLength: 0)
                GlassDismissButton(action: close).disabled(busy)
            }
            .padding(.leading, EnjoyLayout.margin)
            .padding(.trailing, 10)
            .padding(.bottom, verticalSize == .compact ? 5 : 12)
            .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    content()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.bottom, 18)
                .keyboardBackdrop(active: endEditing != nil) { endEditing?() }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .interactiveDismissDisabled(busy)
    }

    private var heading: some View {
        Text(title).font(.headline).lineLimit(verticalSize == .compact ? 1 : 2).accessibilityAddTraits(.isHeader)
    }

    private func close() {
        guard !busy else { return }
        endEditing?()
        dismiss()
    }
}

struct PanelChoice: View {
    @Environment(\.colorScheme) private var scheme
    let title: String
    var detail: String? = nil
    var icon: String? = nil
    var swatch: Color? = nil
    let selected: Bool
    var destructive = false
    let action: () -> Void

    var body: some View {
        let ink = destructive ? EnjoyTheme.destructiveInk(scheme) : EnjoyTheme.ink(scheme)
        Button(role: destructive ? .destructive : nil, action: action) {
            HStack(spacing: 10) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.09), lineWidth: 0.5))
                } else if let icon {
                    Image(systemName: icon).enjoyIcon(.action).frame(width: 24)
                        .foregroundStyle(destructive ? ink : EnjoyTheme.secondaryInk(scheme))
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.callout.weight(selected ? .medium : .regular))
                        .foregroundStyle(ink)
                    if let detail {
                        Text(detail).font(EnjoyType.metadata).foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark").enjoyIcon(.compact)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: detail == nil ? 50 : 60)
            .background(Color.primary.opacity(selected ? 0.085 : 0.035), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PanelAction: View {
    let title: String
    var busy = false
    var enabled = true
    var role: ButtonRole? = nil
    let action: () -> Void

    var body: some View {
        Button(role: role, action: action) {
            ZStack {
                Text(title).font(EnjoyType.title)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .opacity(busy ? 0 : 1)
                if busy { AudioWaveView() }
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .enjoyGlass(cornerRadius: 24, interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: true))
        .disabled(busy || !enabled)
        .accessibilityLabel(busy ? "正在处理" : title)
    }
}

struct PanelConfirmation: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    let title: String
    let message: String
    let confirm: String
    let action: () -> Void

    var body: some View {
        let buttons = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        FrostedPanel(title: title, initialDetent: .custom(ConfirmationHeight.self)) {
            Text(message)
                .font(.callout)
                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
            buttons {
                PanelAction(title: "取消", role: .cancel) { dismiss() }
                PanelAction(title: confirm, role: .destructive) {
                    dismiss()
                    action()
                }
                .foregroundStyle(EnjoyTheme.destructiveInk(scheme))
            }
        }
    }
}

// MARK: - In-Player Frosted Glass Sheets (Queue, Quality, More Menu)

struct PlayerQueueSheet: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: Selection?

    private struct Selection {
        let index: Int
        let track: Track
    }

    let onAddToPlaylist: (Track) -> Void
    let onNavigateCollection: (CollectionRoute) -> Void
    let onClose: () -> Void

    var body: some View {
        FrostedSheetContainer(cover: player.currentCoverImage, coverURL: player.currentTrack?.thumbnailCoverURL,
                               onClose: onClose) {
            // Keep the scroll view mounted while inspecting a song. Only the
            // selected surface participates in taps and VoiceOver navigation.
            ZStack(alignment: .top) {
                PlaybackQueueContent(onOptions: { index in
                    guard player.queue.indices.contains(index) else { return }
                    selection = Selection(index: index, track: player.queue[index])
                }, onOpenCollection: onNavigateCollection, onClose: onClose)
                .opacity(selection == nil ? 1 : 0)
                .allowsHitTesting(selection == nil)
                .accessibilityHidden(selection != nil)

                if let selection {
                    options(selection)
                        .onChange(of: player.queue) { self.selection = nil }
                        .accessibilityAction(.escape) { self.selection = nil }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selection?.index)
            .overlay(alignment: .bottom) {
                if let toast = account.toastMessage {
                    Text(toast).font(EnjoyType.row)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .enjoyGlass(cornerRadius: 24)
                        .padding(.bottom, 12).allowsHitTesting(false)
                }
            }
        }
    }

    private func options(_ item: Selection) -> some View {
        let index = item.index
        let track = item.track
        let current = index == player.currentIndex
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                GlassDismissButton(symbol: "chevron.left", label: "返回播放队列") { selection = nil }
                CoverImage(url: track.thumbnailCoverURL, album: track.artworkAlbum, cornerRadius: 9, side: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.title).font(EnjoyType.title).lineLimit(1)
                    ArtistCredit(track: track, text: track.artist, color: .secondary, open: onNavigateCollection)
                        .font(EnjoyType.metadata).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .contain)
                GlassDismissButton(action: onClose)
            }
            .padding(.horizontal, 10).padding(.bottom, 12)
            ScrollView {
                VStack(spacing: 0) {
                    Divider()
                    if current {
                        TrackActionRow(player.showsPauseControl ? "暂停播放" : "继续播放",
                                       icon: player.showsPauseControl ? "pause" : "play") {
                            selection = nil
                            if player.currentIndex == index { player.togglePlayPause() }
                        }
                    } else {
                        if let target = player.nextQueueTarget(for: index) {
                            TrackActionRow(player.playMode == .one ? "移到当前歌曲之后" : "下一首播放",
                                           icon: "text.insert") {
                                guard player.nextQueueTarget(for: index) == target else { return }
                                move(item, to: target, message: "已移到当前歌曲之后")
                            }
                        }
                        if let last = player.queueIndices.last, last != index,
                           last != player.nextQueueTarget(for: index) {
                            TrackActionRow("移到队尾", icon: "text.append") {
                                move(item, to: last, message: "已移到队尾")
                            }
                        }
                    }
                    TrackLibraryActions(track: track, onAddToPlaylist: onAddToPlaylist,
                                        onOpenCollection: onNavigateCollection) { action in
                        selection = nil
                        action()
                    }
                    if !current {
                        Divider()
                        TrackActionRow("从队列移除", icon: "minus.circle", destructive: true) {
                            selection = nil
                            guard valid(item) else { return }
                            player.removeFromQueue(at: index)
                            account.showToast("已从队列移除")
                        }
                    }
                }
                .padding(.horizontal, EnjoyLayout.margin)
                .padding(.bottom, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func valid(_ item: Selection) -> Bool {
        player.queue.indices.contains(item.index) && item.index != player.currentIndex
            && player.queue[item.index].id == item.track.id
    }

    private func move(_ item: Selection, to target: Int, message: String) {
        selection = nil
        guard valid(item) else { return }
        player.moveQueue(item.index, to: target)
        account.showToast(message)
    }
}

// The inspector and full-screen sheet share the live playback order, including
// shuffle, row removal, drag reordering and the current track indicator.
struct PlaybackQueueContent: View {
    @State private var dragKey = UUID().uuidString
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 60
    @Environment(PlaybackEngine.self) private var player
    var onOptions: ((Int) -> Void)? = nil
    var onOpenCollection: ((CollectionRoute) -> Void)? = nil
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("播放队列")
                    .font(EnjoyType.section).lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(.primary)
                Text("\(player.queue.count)")
                    .font(EnjoyType.counter)
                    .foregroundStyle(.primary.opacity(0.74))

                Button {
                    player.cycleMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: player.playMode.symbolName)
                            .font(.system(size: 16, weight: .heavy, design: .rounded))
                        #if !targetEnvironment(macCatalyst)
                        Text(player.playMode.label)
                            .font(EnjoyType.caption)
                        #endif
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .frame(minHeight: EnjoyLayout.buttonSide)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle())
                .accessibilityLabel(player.playMode.label)
                .help(player.playMode.label)

                Spacer()

                GlassDismissButton(action: onClose)
            }
            .padding(.leading, EnjoyLayout.margin)
            .padding(.trailing, 8)
            .padding(.bottom, 6)

            if player.queue.isEmpty {
                Text("队列里还没有歌曲")
                    .font(.subheadline)
                    .foregroundStyle(.primary.opacity(0.74))
                    .padding(.vertical, 48)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(player.queueIndices, id: \.self) { idx in
                                let item = player.queue[idx]
                                let isCurrent = idx == player.currentIndex
                                HStack(spacing: EnjoyLayout.rowGap) {
                                    Button {
                                        player.playFromQueue(index: idx)
                                    } label: {
                                        HStack(spacing: EnjoyLayout.rowGap) {
                                            CoverImage(url: item.thumbnailCoverURL, album: item.artworkAlbum, cornerRadius: 10, side: EnjoyLayout.buttonSide)
                                                #if !targetEnvironment(macCatalyst)
                                                .overlay {
                                                    if isCurrent {
                                                        RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.48))
                                                        if player.isPlaying || player.isLoading {
                                                            AudioWaveView(color: .white, height: 14)
                                                        } else {
                                                            Image(systemName: "pause.fill").enjoyIcon(.compact)
                                                                .foregroundStyle(.white)
                                                        }
                                                    }
                                                }
                                                #endif
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.title)
                                                    .font(EnjoyType.title.weight(isCurrent ? .semibold : .medium))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(1)
                                                Text(item.artist).artistSlot()
                                                    .font(EnjoyType.metadata)
                                                    .foregroundStyle(.primary.opacity(0.74))
                                                    .lineLimit(1)
                                            }
                                        }
                                        .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(EnjoyPressStyle())
                                    .accessibilityAddTraits(isCurrent ? .isSelected : [])
                                    .accessibilityHint("点按播放，长按拖动排序")
                                    .artistOverlay(item, color: .primary.opacity(0.74), open: onOpenCollection)
                                    #if targetEnvironment(macCatalyst)
                                    Text(item.formattedDuration).font(.caption.monospacedDigit())
                                        .foregroundStyle(.secondary).fixedSize()
                                    if isCurrent {
                                        if player.isPlaying || player.isLoading {
                                            AudioWaveView(color: .primary, height: 14)
                                                .frame(width: EnjoyLayout.buttonSide)
                                        }
                                        if !player.isPlaying && !player.isLoading {
                                            Image(systemName: "pause.fill").font(.caption)
                                                .frame(width: EnjoyLayout.buttonSide)
                                                .foregroundStyle(.secondary).accessibilityHidden(true)
                                        }
                                    } else {
                                        Button {
                                            player.removeFromQueue(at: idx)
                                        } label: {
                                            Image(systemName: "minus.circle")
                                                .enjoyIcon(.action)
                                                .foregroundStyle(.primary.opacity(0.74))
                                                .enjoyButtonTarget()
                                                .accessibilityLabel("从队列移除")
                                        }
                                        .buttonStyle(EnjoyPressStyle(compact: true))
                                    }
                                    #else
                                    Button { onOptions?(idx) } label: {
                                        Image(systemName: "ellipsis").enjoyIcon()
                                            .foregroundStyle(.primary.opacity(0.74))
                                            .enjoyButtonTarget()
                                    }
                                    .buttonStyle(EnjoyPressStyle(compact: true))
                                    .accessibilityLabel("\(item.title)，更多操作")
                                    #endif
                                }
                                .padding(.leading, 10)
                                .padding(.trailing, 4)
                                .frame(minHeight: rowHeight)
                                .background(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .fill(isCurrent ? Color.primary.opacity(0.09) : .clear)
                                )
                                .draggable(dragKey + ":" + String(idx))
                                .dropDestination(for: String.self) { items, _ in
                                    guard let token = items.first, token.hasPrefix(dragKey + ":"),
                                          let source = Int(token.dropFirst(dragKey.count + 1)) else { return false }
                                    player.moveQueue(source, to: idx)
                                    return true
                                }
                                .id(idx)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 14)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    #if targetEnvironment(macCatalyst)
                    .onChange(of: player.currentIndex) { proxy.scrollTo(player.currentIndex, anchor: .center) }
                    .onChange(of: player.queueIndices, initial: true) {
                        if player.queue.indices.contains(player.currentIndex) {
                            proxy.scrollTo(player.currentIndex, anchor: .center)
                        }
                    }
                    #else
                    // Don't pull the list back to the current song after a removal.
                    .onChange(of: player.playMode, initial: true) {
                        if player.queue.indices.contains(player.currentIndex) {
                            proxy.scrollTo(player.currentIndex, anchor: .center)
                        }
                    }
                    #endif
                }
            }
        }
    }
}

struct PlayerQualitySheet: View {
    @Environment(PlaybackEngine.self) private var player
    let onClose: () -> Void

    var body: some View {
        FrostedPanel(title: "音乐品质", cover: player.currentCoverImage,
                     coverURL: player.currentTrack?.thumbnailCoverURL) {
            ForEach(AudioQuality.allCases, id: \.rawValue) { q in
                PanelChoice(title: q.label, detail: q.detail,
                            icon: q == .original ? "waveform" : "music.note", selected: player.quality == q) {
                    player.switchQuality(to: q)
                    onClose()
                }
            }
        }
    }
}

struct PlayerMoreSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    let track: Track
    let onAddToPlaylist: (Track) -> Void
    let onNavigateCollection: (CollectionRoute) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum SubPage {
        case root
        case artists
        case info
        case appearance, timing, sleep, versions
    }

    @State private var subPage: SubPage = .root
    @State private var versions: [Track]?
    @State private var failed = false

    var body: some View {
        FrostedSheetContainer(cover: player.currentCoverImage, coverURL: player.currentTrack?.thumbnailCoverURL,
                               onClose: onClose) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    if subPage != .root {
                        GlassDismissButton(symbol: "chevron.left", label: "返回") {
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { subPage = .root }
                        }
                    }
                    Text(headerTitle)
                        .font(EnjoyType.section)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    GlassDismissButton(action: onClose)
                }
                .padding(.leading, subPage == .root ? EnjoyLayout.margin : 8)
                .padding(.trailing, 8)

                ScrollView {
                    Group {
                        switch subPage {
                        case .root: rootOptions
                        case .versions: versionOptions
                        case .artists: artistOptions
                        case .info: infoContent
                        case .appearance: appearanceOptions
                        case .timing: timingOptions
                        case .sleep:
                            VStack {
                                ForEach([-1, 15, 30, 45, 60, 90, 0], id: \.self) { n in
                                    menuRow(title: n < 0 ? "播完本首" : n == 0 ? "关闭" : "\(n) 分钟",
                                            systemImage: n == 0 ? "xmark" : "moon") {
                                        player.sleepAfter(n)
                                        subPage = .root
                                    }
                                }
                            }
                        }
                    }
                    .id(subPage)
                    .transition(reduceMotion ? .opacity : .push(from: subPage == .root ? .leading : .trailing))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private var headerTitle: String {
        switch subPage {
        case .versions: return "其他版本 · 下一首播放"
        case .root: return track.title
        case .artists: return "查看歌手"
        case .info: return "歌曲信息"
        case .appearance: return "封面样式"
        case .timing: return "歌词校准"
        case .sleep: return "定时停止"
        }
    }

    private var versionOptions: some View {
        VStack(spacing: 6) {
            if failed {
                Text("暂时无法查询，返回后重试").foregroundStyle(.secondary)
            } else if let versions {
                if versions.isEmpty { Text("曲库里还没有找到其他版本").foregroundStyle(.secondary) }
                ForEach(versions) { song in
                    menuRow(title: song.title, detail: song.artist + " · " + song.album,
                            systemImage: "text.insert") {
                        player.addNext(song)
                        onClose()
                    }
                }
            } else {
                AudioWaveView().padding()
            }
        }
        .task(id: track.id) {
            versions = nil
            failed = false
            let key = track.versionTitle
            do {
                let response = try await account.api.search(query: key)
                guard !Task.isCancelled else { return }
                var seen = Set([track.id])
                versions = response.tracks.filter {
                    $0.versionTitle == key && seen.insert($0.id).inserted
                }.sorted { $0.artist == track.artist && $1.artist != track.artist }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private var rootOptions: some View {
        let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
        return VStack(spacing: 6) {
            menuRow(title: "加入歌单", systemImage: "text.badge.plus") {
                onClose()
                onAddToPlaylist(track)
            }

            if let albumId = track.resolvedAlbumId {
                menuRow(title: "查看专辑", systemImage: "square.stack") {
                    onClose()
                    onNavigateCollection(.album(source: track.catalogSource, id: albumId, title: track.album, cover: track.coverUrlLarge ?? track.coverUrl))
                }
            }

            if artists.count == 1, let first = artists.first, let aid = first.id {
                menuRow(title: "查看歌手", detail: first.name, systemImage: "person") {
                    onClose()
                    onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: first.name))
                }
            } else if artists.count > 1 {
                menuRow(title: "查看歌手", systemImage: "person.2", chevron: true) {
                    withAnimation(.easeOut(duration: 0.2)) { subPage = .artists }
                }
            }

            if player.savingID == track.id {
                menuRow(title: "取消下载", systemImage: "stop.circle") { player.cancelDownload() }
            } else if player.downloads.contains(where: { $0.track.id == track.id }) && !player.unreadable.contains(track.id) {
                Label("已下载到音乐库", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            } else if player.savingID == nil {
                menuRow(title: player.unreadable.contains(track.id) ? "重新下载" : "下载到本机", detail: "标准音质", systemImage: "arrow.down.circle") {
                    player.download(track)
                    onClose()
                }
            }
            if track.source == "local" {
                menuRow(title: "相似歌曲加入队尾", systemImage: "sparkles") {
                    player.startMix("related", seed: track)
                    onClose()
                }
            }
            menuRow(title: "其他版本", systemImage: "square.stack.3d.up", chevron: true) {
                subPage = .versions
            }
            menuRow(title: "定时停止", detail: player.sleepLabel, systemImage: "moon", chevron: true) {
                subPage = .sleep
            }
            menuRow(title: "歌曲信息", systemImage: "info.circle", chevron: true) {
                withAnimation(.easeOut(duration: 0.2)) { subPage = .info }
            }

            Divider()
                .padding(.vertical, 4)

            if !player.lyrics.isEmpty && track.id == player.currentTrack?.id {
                menuRow(title: "歌词校准", systemImage: "waveform", chevron: true) {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { subPage = .timing }
                }
            }

            menuRow(
                title: "封面样式",
                detail: account.playerAppearance.label,
                systemImage: "photo.on.rectangle.angled",
                chevron: true
            ) {
                withAnimation(.easeOut(duration: 0.2)) { subPage = .appearance }
            }
        }
    }

    private var timingOptions: some View {
        let ms = player.lyricAdjustment
        let index = player.activeLyricIndex
        let seconds = String(format: "%.1f", Double(abs(ms)) / 1000)
        return VStack(spacing: 16) {
            Text(track.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            Text(player.lyrics.indices.contains(index) ? player.lyrics[index].text : "等待第一句")
                .font(.headline).multilineTextAlignment(.center).lineLimit(3)
                .frame(maxWidth: .infinity, minHeight: 64)
            Text(ms == 0 ? "原始时间" : (ms > 0 ? "提前 " : "延后 ") + seconds + " 秒")
                .font(.subheadline.monospacedDigit()).accessibilityAddTraits(.updatesFrequently)
            HStack(spacing: 12) {
                adjustment("提前 0.1 秒", delta: LyricCalibration.step)
                adjustment("延后 0.1 秒", delta: -LyricCalibration.step)
            }
            Button("恢复原始时间") { player.adjustLyrics(0, for: track.id) }
                .buttonStyle(EnjoyPressStyle()).disabled(ms == 0)
                .frame(minHeight: EnjoyLayout.buttonSide)
            Text("仅在本机对这首歌生效").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .onChange(of: player.currentTrack?.id) { _, _ in onClose() }
    }

    private func adjustment(_ label: String, delta: Int) -> some View {
        let next = player.lyricAdjustment + delta
        return Button {
            player.adjustLyrics(next, for: track.id)
        } label: {
            Text(label).font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: EnjoyLayout.buttonSide)
                .background(.thinMaterial, in: Capsule())
        }
        .buttonStyle(EnjoyPressStyle())
        .disabled(abs(next) > LyricCalibration.limit)
    }

    private var artistOptions: some View {
        let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
        return VStack(spacing: 6) {
            ForEach(artists, id: \.name) { artist in
                if let aid = artist.id {
                    menuRow(title: artist.name, systemImage: "person") {
                        onClose()
                        onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: artist.name))
                    }
                }
            }
        }
    }

    private var infoContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoRow(label: "歌曲", value: track.title)
            infoRow(label: "歌手") {
                ArtistCredit(track: track, text: track.artist, color: .primary) { route in
                    onClose()
                    onNavigateCollection(route)
                }
            }
            infoRow(label: "专辑", value: track.album.isEmpty ? "—" : track.album)
            infoRow(label: "时长", value: track.formattedDuration)
            if let profile = player.profile {
                infoRow(label: "标准音源", value: "MP3 · \(profile.rate) Hz · \(profile.kbps) kbps")
                infoRow(label: "文件大小", value: ByteCountFormatter.string(fromByteCount: profile.bytes, countStyle: .file))
                infoRow(label: "综合响度", value: String(format: "%.1f LUFS", profile.lufs))
                if let beat = profile.headBeat {
                    infoRow(label: "开头节拍", value: "\(Int((60 / beat).rounded())) BPM")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private var appearanceOptions: some View {
        VStack(spacing: 8) {
            ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                PanelChoice(title: style.label, selected: account.playerAppearance == style) {
                    Task { await account.updatePlayerAppearance(style) }
                    onClose()
                }
            }
        }
    }

    private func menuRow(
        title: String,
        detail: String? = nil,
        systemImage: String,
        chevron: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .enjoyIcon(.action)
                    .foregroundStyle(.primary)
                    .frame(width: 24)
                Text(title)
                    .font(EnjoyType.row)
                    .foregroundStyle(.primary)
                Spacer()
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(EnjoyType.metadata)
                        .foregroundStyle(.primary.opacity(0.74))
                        .lineLimit(1)
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .enjoyIcon(.small)
                        .foregroundStyle(.primary.opacity(0.74))
                }
            }
            .padding(.horizontal, 6)
            .frame(minHeight: EnjoyLayout.actionHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
    }

    private func infoRow(label: String, value: String) -> some View {
        infoRow(label: label) { Text(value) }
    }

    private func infoRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(EnjoyType.metadata)
                .foregroundStyle(.primary.opacity(0.74))
                .frame(width: 40, alignment: .leading)
            content()
                .font(EnjoyType.row)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MovePlaybackIcon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 16, y: 6))
        p.addLine(to: CGPoint(x: 16, y: 4.5))
        p.addQuadCurve(to: CGPoint(x: 13.5, y: 2), control: CGPoint(x: 16, y: 2))
        p.addLine(to: CGPoint(x: 5.5, y: 2))
        p.addQuadCurve(to: CGPoint(x: 3, y: 4.5), control: CGPoint(x: 3, y: 2))
        p.addLine(to: CGPoint(x: 3, y: 19.5))
        p.addQuadCurve(to: CGPoint(x: 5.5, y: 22), control: CGPoint(x: 3, y: 22))
        p.addLine(to: CGPoint(x: 13.5, y: 22))
        p.addQuadCurve(to: CGPoint(x: 16, y: 19.5), control: CGPoint(x: 16, y: 22))
        p.addLine(to: CGPoint(x: 16, y: 18))
        p.move(to: CGPoint(x: 8, y: 18.5))
        p.addLine(to: CGPoint(x: 11, y: 18.5))
        p.move(to: CGPoint(x: 22, y: 12))
        p.addLine(to: CGPoint(x: 8, y: 12))
        p.move(to: CGPoint(x: 12, y: 8))
        p.addLine(to: CGPoint(x: 8, y: 12))
        p.addLine(to: CGPoint(x: 12, y: 16))
        return p.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
    }
}

struct PlayerDevicesSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @State private var devices: [ListeningDevice] = []
    @State private var loaded = false
    @State private var message = ""
    @State private var confirming: ListeningDevice?
    @State private var busy = false
    private let path = "/api/account/devices"

    private func refresh() async {
        do {
            let list: [ListeningDevice] = try await account.api.send(path: path)
            guard !Task.isCancelled else { return }
            devices = list.filter { !$0.current && $0.online && !$0.title.isEmpty }
            loaded = true
        } catch {
            if !Task.isCancelled { devices = []; message = "无法连接其他设备" }
        }
    }

    private func perform(_ device: ListeningDevice, _ action: String) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                if action == "begin" {
                    message = "正在本机准备播放…"
                    try await player.receiveQueue(from: device)
                    message = "已在本机继续播放"
                } else {
                    try await account.api.sendNoContent(path: path + "/" + device.id + "/" + action, method: "POST")
                    message = "已发送到 " + device.label
                }
                try await Task.sleep(for: .milliseconds(700))
                await refresh()
            } catch {
                message = action == "begin" ? "接续未完成，请检查两台设备的播放状态" : "操作失败，请稍后重试"
            }
        }
    }

    private func key(_ d: ListeningDevice, _ symbol: String, _ label: String, _ action: String) -> some View {
        let primary = action == "play" || action == "pause"
        return Button { perform(d, action) } label: {
            Image(systemName: symbol)
                .font(.system(size: primary ? 21 : 19, weight: .semibold))
                .frame(width: 52, height: 52)
                .background {
                    if primary { Color.clear.enjoyGlassCircle() }
                }
                .contentShape(Circle())
        }.accessibilityLabel(label).buttonStyle(EnjoyPressStyle(hasGlass: primary))
    }

    private func deviceRow(_ d: ListeningDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: d.kind == "Web" || d.kind == "Mac" ? "desktopcomputer" : d.kind == "iPad" ? "ipad" : "iphone")
                    .font(.title3.weight(.medium))
                    .frame(width: 45, height: 45)
                    .background(.primary.opacity(0.07), in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(d.kind).font(.headline)
                        Text(String(d.id.suffix(4))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        if d.playing { Image(systemName: "waveform").font(.caption.weight(.semibold)).foregroundStyle(.tint) }
                    }
                    HStack(spacing: 6) {
                        Text(d.title).lineLimit(1)
                        Text(Track.formatSeconds(Double(d.positionMs) / 1000)).monospacedDigit().fixedSize()
                    }.font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if d.playing, d.trackKey != nil {
                    Button {
                        if player.showsPauseControl { confirming = d } else { perform(d, "begin") }
                    } label: {
                        MovePlaybackIcon().stroke(style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                            .frame(width: 22, height: 22).enjoyButtonTarget().enjoyGlassCircle()
                    }.buttonStyle(EnjoyPressStyle(hasGlass: true))
                        .accessibilityLabel("在本机继续播放")
                }
            }
            HStack(spacing: 24) {
                key(d, "backward.end.fill", "上一首", "previous")
                key(d, d.playing ? "pause.fill" : "play.fill", d.playing ? "暂停" : "播放", d.playing ? "pause" : "play")
                key(d, "forward.end.fill", "下一首", "next")
            }.frame(maxWidth: .infinity)
        }.padding(16).enjoyGlass(cornerRadius: 22).disabled(busy || player.transferring)
    }

    var body: some View {
        FrostedPanel(title: "播放设备", cover: player.currentCoverImage,
                     coverURL: player.currentTrack?.thumbnailCoverURL) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        CoverImage(url: player.currentTrack?.thumbnailCoverURL, album: player.currentTrack?.artworkAlbum, cornerRadius: 11, side: 45)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("本机").font(.headline)
                            Text(player.currentTrack?.title ?? "暂无播放")
                                .lineLimit(1).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if player.previousQueue != nil {
                            Button { player.undoTransfer(); message = "已恢复原队列" } label: {
                                Image(systemName: "arrow.uturn.backward").enjoyButtonTarget().enjoyGlassCircle()
                            }.buttonStyle(EnjoyPressStyle(hasGlass: true)).disabled(busy)
                                .accessibilityLabel("恢复接续前的队列（暂停）")
                        }
                        AudioRouteButton().frame(width: 45, height: 45)
                    }
                    if !message.isEmpty { Text(message).font(.footnote) }
                    Text("其他设备").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                        .padding(.top, 6)
                    if devices.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "laptopcomputer.and.iphone").font(.title)
                            Text(loaded ? "没有其他播放设备" : "正在查找设备…").font(.subheadline)
                        }.foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 34)
                    } else {
                        ForEach(devices) { deviceRow($0) }
                        if devices.contains(where: { $0.playing }) {
                            HStack(spacing: 6) {
                                MovePlaybackIcon().stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                                    .frame(width: 15, height: 15)
                                Text("接到本机播放，原设备将暂停")
                            }.font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                        }
                    }
                }.padding(.horizontal, 18).padding(.bottom, 20)
            }
            .task {
                while !Task.isCancelled {
                    if !busy { await refresh() }
                    try? await Task.sleep(for: .seconds(4))
                }
            }
            .confirmationDialog("暂停本机播放并接续？", isPresented: Binding(get: { confirming != nil },
                set: { if !$0 { confirming = nil } }), presenting: confirming) { d in
                Button("接续播放") { perform(d, "begin") }
            }
        }
    }
}
