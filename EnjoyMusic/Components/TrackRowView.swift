import SwiftUI

struct TrackRowView: View {
    static let recommendationSide: CGFloat = 56

    @Environment(\.colorScheme) private var scheme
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

    @State private var showingOptions = false
    @State private var pendingAction: (() -> Void)?

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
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

                    if showCover {
                        let side: CGFloat = recommendation ? Self.recommendationSide : EnjoyLayout.coverSide
                        ZStack {
                            CoverImage(url: track.thumbnailCoverURL, cornerRadius: EnjoyLayout.coverRadius)
                                .frame(width: side, height: side)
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
                            .lineLimit(1)
                        Text(subtitle)
                            .font(EnjoyType.metadata)
                            .foregroundStyle(secondaryColor)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if showDuration {
                        Text(track.formattedDuration)
                            .font(EnjoyType.counter)
                            .foregroundStyle(secondaryColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(EnjoyPressStyle())

            Button {
                showingOptions = true
            } label: {
                Image(systemName: "ellipsis")
                    .enjoyIcon(.action)
                    .foregroundStyle(secondaryColor)
                    .enjoyButtonTarget()
            }
            .buttonStyle(EnjoyPressStyle(compact: true))
            .accessibilityLabel("更多操作")
            .sheet(isPresented: $showingOptions, onDismiss: {
                // Let the first sheet finish closing before opening a second one or navigating.
                let action = pendingAction
                pendingAction = nil
                action?()
            }) {
                optionsSheet
            }
        }
        .padding(.vertical, recommendation ? 8 : 6)
    }

    private var optionsSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: EnjoyLayout.rowGap) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: EnjoyLayout.coverRadius)
                            .frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(EnjoyType.title).lineLimit(2)
                            Text(track.artist).font(EnjoyType.metadata).foregroundStyle(.primary.opacity(0.74)).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        PlayerSheetCloseButton { showingOptions = false }
                    }
                    .padding(.bottom, 16)
                    Divider()
                    if !isCurrent {
                        option("下一首播放", icon: "text.insert") { player.addNext(track) }
                    }
                    let favorite = account.isFavorite(track)
                    option(favorite ? "取消收藏" : "收藏歌曲", icon: favorite ? "heart.slash" : "heart") {
                        Task { await account.toggleFavorite(track) }
                    }
                    if let onAddToPlaylist {
                        option("加入歌单", icon: "text.badge.plus") { onAddToPlaylist(track) }
                    }
                    if let onOpenCollection {
                        if let albumId = track.resolvedAlbumId {
                            option("查看专辑", icon: "square.stack", detail: track.album) {
                                onOpenCollection(.album(source: track.catalogSource, id: albumId, title: track.album, cover: track.coverUrlLarge ?? track.coverUrl))
                            }
                        }
                        ForEach(track.resolvedArtists, id: \.self) { artist in
                            if let id = artist.id, !id.isEmpty {
                                option("查看歌手", icon: "person", detail: artist.name) {
                                    onOpenCollection(.artist(source: track.catalogSource, id: id, title: artist.name))
                                }
                            }
                        }
                    }
                    if let onRemoveFromPlaylist {
                        Divider()
                        option("移出此歌单", icon: "minus.circle", destructive: true, action: onRemoveFromPlaylist)
                    }
                }
                .padding(EnjoyLayout.margin)
            }
            .background { PosterBackground(url: track.thumbnailCoverURL).ignoresSafeArea() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func option(_ title: String, icon: String, detail: String? = nil, destructive: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(role: destructive ? .destructive : nil) {
            pendingAction = action
            showingOptions = false
        } label: {
            HStack(spacing: EnjoyLayout.rowGap) {
                Image(systemName: icon).enjoyIcon(.action).frame(width: 24)
                Text(title).font(EnjoyType.row)
                Spacer()
                if let detail {
                    Text(detail).font(EnjoyType.metadata).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(destructive ? Color.red : EnjoyTheme.ink(scheme))
            .frame(minHeight: EnjoyLayout.actionHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
    }

    private var subtitle: String {
        if !recommendation && !track.album.isEmpty && showCover {
            return "\(track.artist) · \(track.album)"
        }
        return track.artist
    }
}

/// A four-song page with the same margins and snapping on Home and artist profiles.
struct TrackPages: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    let tracks: [Track]
    @Binding var position: Int?
    var recommendation: Bool
    var onDarkSurface = false
    let onAddToPlaylist: (Track) -> Void
    let onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        let rows = 4
        let pages = (tracks.count + rows - 1) / rows
        let coverSide = recommendation ? TrackRowView.recommendationSide : EnjoyLayout.coverSide
        VStack(spacing: 4) {
            // Each page owns its margins, so no sliver of the next cover is visible at rest.
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(0..<pages, id: \.self) { group in
                        let start = group * rows
                        let end = min(start + rows, tracks.count)
                        VStack(spacing: 0) {
                            ForEach(start..<end, id: \.self) { index in
                                if index != start {
                                    Divider().opacity(0.5).padding(.leading, coverSide + EnjoyLayout.rowGap)
                                }
                                TrackRowView(track: tracks[index], showDuration: false,
                                             onDarkSurface: onDarkSurface, recommendation: recommendation, onTap: {
                                    player.play(tracks: tracks, startIndex: index, openPlayer: true)
                                }, onAddToPlaylist: onAddToPlaylist, onOpenCollection: onOpenCollection)
                            }
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                        .containerRelativeFrame(.horizontal)
                        .id(group)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $position)
            .scrollTargetBehavior(.paging)
            .scrollDisabled(pages <= 1)

            if pages > 1 {
                let index = min(pages - 1, position ?? 0)
                HStack(spacing: 5) {
                    if pages <= 8 {
                        ForEach(0..<pages, id: \.self) { page in
                            Capsule()
                                .fill(page == index ? account.accentPreset.color(for: scheme) : Color.primary.opacity(0.16))
                                .frame(width: page == index ? 15 : 5, height: 5)
                        }
                    } else {
                        Text("\(index + 1) / \(pages)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("第 \(index + 1) 页，共 \(pages) 页")
            }
        }
    }
}
