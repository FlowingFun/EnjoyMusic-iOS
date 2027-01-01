import SwiftUI

extension EnvironmentValues {
    @Entry var displayedCollection: CollectionRoute? = nil
}

// The row is a playback button. Lay out the credit in its usual place, then
// host its links as a sibling so following a name never triggers playback.
private struct CreditBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

extension View {
    func artistSlot() -> some View {
        hidden().anchorPreference(key: CreditBounds.self, value: .bounds) { $0 }
    }

    func artistOverlay(_ track: Track, text: String? = nil, font: Font = EnjoyType.metadata,
                       color: Color, lines: Int = 1, viewport: CGFloat? = nil, open: ((CollectionRoute) -> Void)?) -> some View {
        overlayPreferenceValue(CreditBounds.self) { anchor in
            if let anchor {
                GeometryReader { proxy in
                    let rect = proxy[anchor]
                    let x = proxy.frame(in: .scrollView(axis: .horizontal)).midX
                    let alpha = viewport.map { Double(min(1, max(0, ($0 - x) / 24))) } ?? 1
                    ArtistCredit(track: track, text: text ?? track.artist, color: color, open: open)
                        .opacity(alpha)
                        .font(font).lineLimit(lines)
                        .frame(width: rect.width, height: rect.height, alignment: .leading)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }
}

struct ArtistCredit: View {
    @Environment(\.displayedCollection) private var displayed
    let track: Track
    let text: String
    let color: Color
    let open: ((CollectionRoute) -> Void)?

    var body: some View {
        let artists = track.resolvedArtists
        let links = track.creditLinks(in: text, excluding: displayed)
        if let open, let links {
            Text(links).foregroundStyle(color).tint(color)
                .environment(\.openURL, OpenURLAction { url in
                    guard url.scheme == "enjoy-artist", let index = Int(url.lastPathComponent),
                          artists.indices.contains(index), let id = artists[index].id else { return .discarded }
                    open(.artist(source: track.catalogSource, id: id, title: artists[index].name))
                    return .handled
                })
        } else {
            Text(text).foregroundStyle(color).allowsHitTesting(false)
        }
    }
}

struct TrackRowView: View {
    #if targetEnvironment(macCatalyst)
    static let recommendationSide: CGFloat = 46
    #else
    static let recommendationSide: CGFloat = 56
    #endif

    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    let track: Track
    var indexNumber: Int? = nil
    var showCover: Bool = true
    var showDuration: Bool = true
    var onDarkSurface: Bool = false
    var recommendation = false
    var onTap: () -> Void
    var onAddToPlaylist: ((Track) -> Void)? = nil
    var onOpenCollection: ((CollectionRoute) -> Void)? = nil
    var onRemoveFromPlaylist: (() -> Void)? = nil
    var download: OfflineLibrary.Entry? = nil
    var onDeleteDownload: (() -> Void)? = nil

    var onShowOptions: (() -> Void)? = nil

    private var isCurrent: Bool {
        track.matches(player.currentTrack)
    }

    private var primaryColor: Color {
        if isCurrent { return onDarkSurface ? .white : account.accentPreset.color(for: scheme) }
        return onDarkSurface ? .white : EnjoyTheme.ink(scheme)
    }

    private var secondaryColor: Color {
        onDarkSurface ? .white.opacity(0.72) : EnjoyTheme.secondaryInk(scheme)
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onTap) {
                HStack(spacing: EnjoyLayout.rowGap) {
                    if let num = indexNumber {
                        ZStack {
                            if isCurrent && (player.isPlaying || player.isLoading) {
                                AudioWaveView(color: onDarkSurface ? .white : account.accentPreset.color(for: scheme), height: 14)
                            } else {
                                Text("\(num)")
                                    .font(EnjoyType.counter.weight(isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? primaryColor : secondaryColor)
                            }
                        }
                        .frame(width: 26, alignment: .center)
                    }

                    if !showCover && indexNumber == nil && isCurrent && (player.isPlaying || player.isLoading) {
                        AudioWaveView(color: primaryColor, height: 14).frame(width: 20)
                    }
                    if showCover {
                        let side: CGFloat = recommendation ? Self.recommendationSide : EnjoyLayout.coverSide
                        ZStack {
                            if let download {
                                DownloadArtwork(entry: download, side: side)
                                    .id(account.preferencesKey + track.id)
                            } else {
                                CoverImage(url: track.thumbnailCoverURL, album: track.artworkAlbum, cornerRadius: EnjoyLayout.coverRadius, side: side)
                            }
                            if isCurrent && (player.isPlaying || player.isLoading) && indexNumber == nil {
                                RoundedRectangle(cornerRadius: EnjoyLayout.coverRadius, style: .continuous)
                                    .fill(.black.opacity(0.42))
                                    .frame(width: side, height: side)
                                AudioWaveView(color: .white, height: 15)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.title)
                            .font(EnjoyType.title)
                            .foregroundStyle(primaryColor)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        Text(subtitle).artistSlot()
                            .font(EnjoyType.metadata)
                            .foregroundStyle(secondaryColor)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                        if typeSize.isAccessibilitySize && (showDuration || download != nil) {
                            Text(download.map { downloadDetail($0) } ?? track.formattedDuration)
                                .font(EnjoyType.counter)
                                .foregroundStyle(secondaryColor)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if showDuration && !typeSize.isAccessibilitySize {
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(track.formattedDuration)
                            if let download {
                                Text(fileSize(download))
                            }
                        }
                        .font(EnjoyType.counter)
                        .foregroundStyle(secondaryColor)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(EnjoyPressStyle())
            .artistOverlay(track, text: subtitle, color: secondaryColor,
                           lines: typeSize.isAccessibilitySize ? 2 : 1, open: onOpenCollection)

            TrackOptionsButton(track: track, color: secondaryColor, recommendation: recommendation,
                               onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection,
                               onRemoveFromPlaylist: onRemoveFromPlaylist, onDeleteDownload: onDeleteDownload,
                               onShowOptions: onShowOptions)
        }
        .padding(.vertical, recommendation ? 8 : 6)
        #if targetEnvironment(macCatalyst)
        .contextMenu {
            Button("下一首播放", systemImage: "text.insert") { player.addNext(track) }
            Button("加入播放队列", systemImage: "text.append") { player.enqueue([track]) }
            Divider()
            Button(account.isFavorite(track) ? "取消收藏" : "收藏", systemImage: "heart") {
                Task { await account.toggleFavorite(track) }
            }
            if let onAddToPlaylist {
                Button("添加到歌单", systemImage: "plus") { onAddToPlaylist(track) }
            }
        }
        #endif
    }

    private func fileSize(_ entry: OfflineLibrary.Entry) -> String {
        ByteCountFormatter.string(fromByteCount: entry.bytes, countStyle: .file)
    }

    private func downloadDetail(_ entry: OfflineLibrary.Entry) -> String {
        track.formattedDuration + " · " + fileSize(entry)
    }

    private var subtitle: String {
        if download != nil { return track.artist.isEmpty ? "未知歌手" : track.artist }
        if !recommendation && !track.album.isEmpty && showCover {
            return "\(track.artist) · \(track.album)"
        }
        return track.artist
    }
}

/// Keep the sheet and its deferred navigation with the button that presented it.
struct TrackOptionsButton: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    let track: Track
    let color: Color
    let recommendation: Bool
    let onAddToPlaylist: ((Track) -> Void)?
    let onOpenCollection: ((CollectionRoute) -> Void)?
    var onRemoveFromPlaylist: (() -> Void)? = nil
    var onDeleteDownload: (() -> Void)? = nil
    var onShowOptions: (() -> Void)? = nil

    @State private var showingOptions = false
    @State private var pendingAction: (() -> Void)?

    var body: some View {
        Button {
            onShowOptions?()
            showingOptions = true
        } label: {
            MoreActionsLabel(color: color)
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel("更多操作")
        .accessibilityValue(track.title + "，" + track.artist)
        .sheet(isPresented: $showingOptions, onDismiss: {
            // Let the first sheet finish closing before opening a second one or navigating.
            let action = pendingAction
            pendingAction = nil
            action?()
        }) {
            optionsSheet
        }
    }

    private var optionsSheet: some View {
        FrostedPanel(title: track.title, subtitle: track.artist, thumbnailURL: track.thumbnailCoverURL) {
            VStack(spacing: 0) {
                if !track.matches(player.currentTrack) {
                    TrackActionRow("下一首播放", icon: "text.insert") { dismissThen { player.addNext(track) } }
                    TrackActionRow("添加到队尾", icon: "text.append") { dismissThen { player.enqueue([track]) } }
                }
                if recommendation {
                    TrackActionRow("不感兴趣", icon: "minus.circle") {
                        dismissThen { account.discovery.hidden.insert(track.id) }
                    }
                    TrackActionRow("隐藏这位歌手的推荐", icon: "person.crop.circle.badge.minus") {
                        dismissThen { account.discovery.muted.insert(track.artist) }
                    }
                }
                TrackLibraryActions(track: track, onAddToPlaylist: onAddToPlaylist,
                                    onOpenCollection: onOpenCollection, perform: dismissThen)
                if let onDeleteDownload {
                    TrackActionRow("删除本机下载", icon: "trash", destructive: true) {
                        dismissThen(onDeleteDownload)
                    }
                }
                if let onRemoveFromPlaylist {
                    Divider()
                    TrackActionRow("移出此歌单", icon: "minus.circle", destructive: true) {
                        dismissThen(onRemoveFromPlaylist)
                    }
                }
            }
        }
    }

    private func dismissThen(_ action: @escaping () -> Void) {
        pendingAction = action
        showingOptions = false
    }
}

/// Both browsing and queue sheets operate on the selected song, which may
/// be different from the song currently playing.
struct TrackLibraryActions: View {
    @Environment(\.displayedCollection) private var displayedCollection
    @Environment(AccountStore.self) private var account
    let track: Track
    let onAddToPlaylist: ((Track) -> Void)?
    let onOpenCollection: ((CollectionRoute) -> Void)?
    let perform: (@escaping () -> Void) -> Void

    private func alreadyViewing(_ kind: String, _ id: String) -> Bool {
        displayedCollection?.kind == kind && displayedCollection?.source == track.catalogSource
            && displayedCollection?.id == id
    }

    var body: some View {
        let favorite = account.isFavorite(track)
        TrackActionRow(favorite ? "取消收藏" : "收藏歌曲", icon: favorite ? "heart.slash" : "heart") {
            perform { Task { await account.toggleFavorite(track) } }
        }
        if let onAddToPlaylist {
            TrackActionRow("加入歌单", icon: "text.badge.plus") { perform { onAddToPlaylist(track) } }
        }
        if let onOpenCollection {
            if let albumId = track.resolvedAlbumId, !alreadyViewing("album", albumId) {
                TrackActionRow("查看专辑", icon: "square.stack", detail: track.album) {
                    perform {
                        onOpenCollection(.album(source: track.catalogSource, id: albumId, title: track.album,
                                                cover: track.coverUrlLarge ?? track.coverUrl))
                    }
                }
            }
            ForEach(track.resolvedArtists, id: \.self) { artist in
                if let id = artist.id, !id.isEmpty, !alreadyViewing("artist", id) {
                    TrackActionRow("查看歌手", icon: "person", detail: artist.name) {
                        perform { onOpenCollection(.artist(source: track.catalogSource, id: id, title: artist.name)) }
                    }
                }
            }
        }
    }
}

struct TrackActionRow: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    let icon: String
    let detail: String?
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, icon: String, detail: String? = nil, destructive: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).enjoyIcon(.action).frame(width: 24)
                    .foregroundStyle(destructive ? EnjoyTheme.destructiveInk(scheme) : EnjoyTheme.secondaryInk(scheme))
                    .accessibilityHidden(true)
                let labels = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                    : AnyLayout(HStackLayout(spacing: 8))
                labels {
                    Text(title).font(.callout).layoutPriority(1)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if let detail {
                        Text(detail).font(EnjoyType.metadata)
                            .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 5)
            .foregroundStyle(destructive ? EnjoyTheme.destructiveInk(scheme) : EnjoyTheme.ink(scheme))
            .frame(minHeight: EnjoyLayout.actionHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
    }
}

/// Paged artist tracks on iOS and the desktop song grid.
struct TrackPages: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.dynamicTypeSize) private var typeSize

    let tracks: [Track]
    let width: CGFloat
    @State private var position: Int? = 0
    var recommendation: Bool
    var onDarkSurface = false
    let onAddToPlaylist: (Track) -> Void
    let onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        #if targetEnvironment(macCatalyst)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 36)], spacing: 2) {
            ForEach(tracks.indices, id: \.self) { index in
                TrackRowView(track: tracks[index], showDuration: true, onDarkSurface: onDarkSurface,
                             recommendation: recommendation, onTap: {
                    player.play(tracks: tracks, startIndex: index, openPlayer: false)
                }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
            }
        }.padding(.horizontal, EnjoyLayout.margin)
        #else
        let rows = 4
        let pages = (tracks.count + rows - 1) / rows
        let gap = EnjoyLayout.margin
        let columns = max(1, min(pages, Int(width / (typeSize.isAccessibilitySize ? 480 : 360))))
        // Only the next sleeve peeks in. Keep its title off screen and the
        // previous group's more button outside the leading margin.
        let peek: CGFloat = pages <= columns ? 0 : (width < 365 || typeSize.isAccessibilitySize ? 28 : 42)
        let groupWidth = max(1, (width - gap - peek) / CGFloat(columns) - gap)
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: gap) {
                ForEach(0..<pages, id: \.self) { group in
                    let start = group * rows
                    let end = min(start + rows, tracks.count)
                    VStack(spacing: 0) {
                        ForEach(start..<end, id: \.self) { index in
                            TrackRowView(track: tracks[index], showDuration: false,
                                         onDarkSurface: onDarkSurface, recommendation: recommendation, onTap: {
                                player.play(tracks: tracks, startIndex: index, openPlayer: true)
                            }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                        }
                    }
                    .frame(width: groupWidth)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("第 \(group + 1) 组，共 \(pages) 组")
                    .id(group)
                }
            }
            .scrollTargetLayout()
        }
        .safeAreaPadding(.leading, gap)
        .safeAreaPadding(.trailing, gap + peek)
        .scrollPosition(id: $position, anchor: .leading)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollDisabled(pages <= columns)
        .onChange(of: tracks.first?.id) { position = 0 }
        .onChange(of: pages) {
            if (position ?? 0) >= pages { position = 0 }
        }
        #endif
    }
}

private struct DownloadArtwork: View {
    @Environment(PlaybackEngine.self) private var player
    let entry: OfflineLibrary.Entry
    let side: CGFloat
    @State private var local: UIImage?
    @State private var checked = false

    var body: some View {
        Color.clear.frame(width: side, height: side)
            .overlay {
                if let local {
                    Image(uiImage: local).resizable().scaledToFill()
                } else if checked {
                    CoverImage(url: entry.track.thumbnailCoverURL, album: entry.track.artworkAlbum, cornerRadius: 0, side: side)
                } else {
                    CoverPlaceholder()
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: EnjoyLayout.coverRadius, style: .continuous))
            .accessibilityHidden(true)
            .task(id: entry.saved) {
                let image = await player.downloadThumbnail(entry.track.id)
                guard !Task.isCancelled else { return }
                local = image
                checked = true
            }
    }
}
