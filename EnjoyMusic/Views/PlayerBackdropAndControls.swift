import SwiftUI
import UIKit

// MARK: - Cover atmosphere

struct PlayerBackdrop: View {
    @Environment(PlaybackEngine.self) private var player
    let immersive: Bool
    let lyrics: Bool

    var body: some View {
        // Use the same sleeve as the foreground. Avoid another network request
        // while the playback engine is already fetching this cover.
        PosterBackground(cover: player.currentCoverImage,
                         placement: lyrics ? .lyrics : (immersive ? .immersive : .classic))
    }
}

// MARK: - 440ms Crossfading Cover Artwork (1:1 with frontend/artwork-motion.js)

struct CrossfadeCoverArtwork: View {
    let image: UIImage?
    let fallbackURL: URL?
    let cornerRadius: CGFloat
    enum Presentation {
        case fixed, poster, thumbnail

        var requestPixels: Int? {
            switch self {
            case .fixed: nil
            case .poster: ArtworkSizing.posterPixels
            case .thumbnail: ArtworkSizing.tilePixels
            }
        }
    }
    var presentation: Presentation = .fixed

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: UIImage?
    @State private var outgoing: UIImage?
    @State private var fadeOpacity: Double = 1.0

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    if let outgoing {
                        Image(uiImage: outgoing)
                            .resizable()
                            .scaledToFill()
                    }
                    if let active = displayed ?? image {
                        Image(uiImage: active)
                            .resizable()
                            .scaledToFill()
                            .opacity(fadeOpacity)
                    } else {
                        CoverImage(url: fallbackURL, cornerRadius: 0,
                                   requestPixels: presentation.requestPixels)
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .modifier(ImmersiveFeatherModifier(presentation: presentation))
        .onAppear {
            displayed = image
            fadeOpacity = 1.0
        }
        .onChange(of: image) { _, next in
            guard next !== displayed else { return }
            if let prev = displayed, let next, !reduceMotion {
                outgoing = prev
                displayed = next
                fadeOpacity = 0.0
                withAnimation(.easeInOut(duration: 0.44)) {
                    fadeOpacity = 1.0
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 480_000_000)
                    if displayed === next {
                        outgoing = nil
                    }
                }
            } else {
                outgoing = nil
                displayed = next
                fadeOpacity = 1.0
            }
        }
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

struct PlayerFrostedSheetContainer<Content: View>: View {
    @Environment(PlaybackEngine.self) private var player: PlaybackEngine?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.verticalSizeClass) private var verticalSize
    var cover: UIImage? = nil
    var coverURL: URL? = nil
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.primary.opacity(0.26))
                .frame(width: 36, height: 5)
                .frame(maxWidth: .infinity, minHeight: verticalSize == .compact ? 18 : 28)
                .accessibilityHidden(true)
            content()
        }
        .frame(maxWidth: 580, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity)
        .foregroundStyle(EnjoyTheme.ink(scheme))
        // Use the system sheet as the only glass boundary. Its background
        // extends behind the bottom safe area without adding a second card.
        .presentationBackground {
            PosterBackground(
                cover: cover ?? (coverURL == nil ? player?.currentCoverImage : nil),
                url: coverURL ?? (cover == nil ? player?.currentTrack?.thumbnailCoverURL : nil)
            )
            .opacity(0.91)
        }
        .presentationDetents([.custom(PanelHeight.self), .large])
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
    var cover: UIImage? = nil
    var coverURL: URL? = nil
    var busy = false
    var endEditing: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        PlayerFrostedSheetContainer(cover: cover, coverURL: coverURL, onClose: close) {
            HStack(spacing: 12) {
                if let subtitle {
                    CoverImage(url: coverURL, cornerRadius: 10, side: 45)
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
        Text(title).font(EnjoyType.section).lineLimit(verticalSize == .compact ? 1 : 2).accessibilityAddTraits(.isHeader)
    }

    private func close() {
        guard !busy else { return }
        endEditing?()
        dismiss()
    }
}

struct PanelChoice: View {
    let title: String
    var detail: String? = nil
    var icon: String? = nil
    var swatch: Color? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.primary.opacity(0.09), lineWidth: 0.5))
                } else if let icon {
                    Image(systemName: icon).enjoyIcon(.action).frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(EnjoyType.row.weight(.medium))
                    if let detail {
                        Text(detail).font(EnjoyType.metadata).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").enjoyIcon(.compact) }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: detail == nil ? 50 : 60)
            .background(Color.primary.opacity(selected ? 0.10 : 0.035), in: RoundedRectangle(cornerRadius: 17))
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title).font(EnjoyType.title).opacity(busy ? 0 : 1)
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
    let title: String
    let message: String
    let confirm: String
    var coverURL: URL? = nil
    let action: () -> Void

    var body: some View {
        FrostedPanel(title: title, coverURL: coverURL) {
            Text(message)
                .font(EnjoyType.row)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
                .padding(.bottom, 12)
            HStack(spacing: 12) {
                PanelAction(title: "取消") { dismiss() }
                PanelAction(title: confirm) {
                    dismiss()
                    action()
                }
            }
        }
    }
}

// MARK: - In-Player Frosted Glass Sheets (Queue, Quality, More Menu)

struct PlayerQueueSheet: View {
    @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 60
    @Environment(PlaybackEngine.self) private var player
    let onClose: () -> Void

    var body: some View {
        PlayerFrostedSheetContainer(onClose: onClose) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("播放队列")
                        .font(EnjoyType.section)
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
                            Text(player.playMode.label)
                                .font(EnjoyType.caption)
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.primary.opacity(0.07), in: Capsule())
                        .frame(minHeight: EnjoyLayout.buttonSide)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EnjoyPressStyle())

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
                                                CoverImage(url: item.thumbnailCoverURL, cornerRadius: 10, side: EnjoyLayout.buttonSide)
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(item.title)
                                                        .font(EnjoyType.title.weight(isCurrent ? .semibold : .medium))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    Text(item.artist)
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
                                        if isCurrent && (player.isPlaying || player.isLoading) {
                                            AudioWaveView(color: .primary, height: 14)
                                                .frame(width: EnjoyLayout.buttonSide)
                                        } else if !isCurrent {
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
                                    }
                                    .padding(.leading, 10)
                                    .padding(.trailing, 4)
                                    .frame(minHeight: rowHeight)
                                    .background(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .fill(isCurrent ? Color.primary.opacity(0.09) : .clear)
                                    )
                                    .id(idx)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 14)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .onChange(of: player.queueIndices, initial: true) {
                            if player.queue.indices.contains(player.currentIndex) {
                                proxy.scrollTo(player.currentIndex, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PlayerQualitySheet: View {
    @Environment(PlaybackEngine.self) private var player
    let onClose: () -> Void

    var body: some View {
        FrostedPanel(title: "音乐品质") {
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
        case appearance
    }

    @State private var subPage: SubPage = .root

    var body: some View {
        PlayerFrostedSheetContainer(onClose: onClose) {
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
                        case .artists: artistOptions
                        case .info: infoContent
                        case .appearance: appearanceOptions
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
        case .root: return track.title
        case .artists: return "查看歌手"
        case .info: return "歌曲信息"
        case .appearance: return "封面样式"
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

            menuRow(title: "歌曲信息", systemImage: "info.circle", chevron: true) {
                withAnimation(.easeOut(duration: 0.2)) { subPage = .info }
            }

            Divider()
                .padding(.vertical, 4)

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
            infoRow(label: "歌手", value: track.artist)
            infoRow(label: "专辑", value: track.album.isEmpty ? "—" : track.album)
            infoRow(label: "时长", value: track.formattedDuration)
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
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(EnjoyType.metadata)
                .foregroundStyle(.primary.opacity(0.74))
                .frame(width: 40, alignment: .leading)
            Text(value)
                .font(EnjoyType.row)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
