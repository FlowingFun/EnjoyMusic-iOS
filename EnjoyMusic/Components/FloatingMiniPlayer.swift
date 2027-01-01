import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    @Environment(\.dynamicTypeSize) private var typeSize

    // The inset is outside the scrolling content, so its buttons do not
    // inherit a scroll view's cancellation when a finger starts moving.
    @GestureState private var dragging = false
    @State private var suppressRelease = false
    private var canTap: Bool { !dragging && !suppressRelease }

    @State private var thumbnail: (url: URL, image: UIImage)?

    let onOpenCollection: (CollectionRoute) -> Void

    var body: some View {
        if let track = player.currentTrack {
            let favorite = account.isFavorite(track)
            let url = track.thumbnailCoverURL
            // Keep both surfaces on the same thumbnail even after the player
            // upgrades its artwork. Ignore stale results during rapid skips.
            let artwork = (thumbnail?.url == url ? thumbnail?.image : nil) ?? player.currentCoverImage
            HStack(spacing: 2) {
                Button {
                    guard canTap else { return }
                    player.isPlayerPresented = true
                } label: {
                    HStack(spacing: EnjoyLayout.rowGap) {
                        Group {
                            if let cover = artwork {
                                Image(uiImage: cover).resizable().scaledToFill()
                            } else {
                                CoverImage(url: nil, cornerRadius: 0, side: 42)
                            }
                        }
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(EnjoyType.row.weight(.medium))
                            if typeSize <= .xLarge {
                                Group {
                                    if let message = player.statusMessage { Text(message) }
                                    else { Text(track.artist).artistSlot() }
                                }
                                .font(.caption)
                                .foregroundStyle(EnjoyTheme.ink(scheme).opacity(0.82))
                            }
                        }
                        .lineLimit(1)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 45)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("\(track.title)，\(player.statusMessage ?? track.artist)")
                .accessibilityHint("打开播放页")
                .buttonStyle(EnjoyPressStyle())
                .artistOverlay(track, font: .caption, color: EnjoyTheme.ink(scheme).opacity(0.82)) { route in
                    if canTap { onOpenCollection(route) }
                }

                Button {
                    guard canTap else { return }
                    Task { await account.toggleFavorite(track) }
                } label: {
                    FavoriteHeart(isSaved: favorite, ink: EnjoyTheme.ink(scheme))
                        .enjoyButtonTarget()
                }
                .accessibilityLabel(favorite ? "取消收藏" : "收藏")

                Button {
                    guard canTap else { return }
                    player.togglePlayPause()
                } label: {
                    Group {
                        if player.isLoading && player.showsPauseControl {
                            AudioWaveView(color: account.accentPreset.color(for: scheme), height: 14)
                        } else {
                            Image(systemName: player.showsPauseControl ? "pause.fill" : "play.fill")
                                .enjoyIcon(.action)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .enjoyButtonTarget()
                }
                .accessibilityLabel(player.showsPauseControl ? "暂停" : "播放")
            }
            .foregroundStyle(EnjoyTheme.ink(scheme))
            .buttonStyle(EnjoyPressStyle(compact: true))
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 60)
            .background { MiniPlayerBackdrop(artwork: artwork) }
            .contentShape(Capsule())
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .updating($dragging) { _, active, _ in active = true }
                    .onChanged { _ in
                        if !suppressRelease { suppressRelease = true }
                    }
                    .onEnded { _ in
                        DispatchQueue.main.async { suppressRelease = false }
                    }
            )
            .onChange(of: dragging) { _, active in
                // A native back gesture can cancel tracking without onEnded.
                if !active { DispatchQueue.main.async { suppressRelease = false } }
            }
            .onDisappear { suppressRelease = false }
            .task(id: url) {
                guard let url else { thumbnail = nil; return }
                guard thumbnail?.url != url else { return }
                thumbnail = nil
                guard let image = await ArtworkStore.shared.image(url, album: track.artworkAlbum, pixels: ArtworkSizing.tilePixels),
                      !Task.isCancelled else { return }
                thumbnail = (url, image)
            }
        }
    }
}

/// One boundary for the tint, artwork and native glass, independent of tab layout.
private struct MiniPlayerBackdrop: View {
    let artwork: UIImage?
    @State private var wash: (source: UIImage, image: UIImage)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        Group {
            if opaque || contrast == .increased {
                Capsule().fill(EnjoyTheme.cardSurface(for: scheme))
            } else {
                glass
                    .overlay {
                        if let artwork, let wash, wash.source === artwork {
                            GeometryReader { proxy in
                                Image(uiImage: wash.image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: proxy.size.width, height: proxy.size.height)
                                    .clipped()
                                    .saturation(1.32)
                            }
                            .padding(-28)
                            .opacity(0.38)
                            .background(EnjoyTheme.pageBase(for: scheme).opacity(0.48))
                            .clipShape(Capsule())
                        }
                    }
            }
        }
        // Keep system glass live. Only the sleeve tint is a reusable bitmap.
        .task(id: opaque || contrast == .increased ? nil : artwork) {
            guard !opaque, contrast != .increased, let artwork else { wash = nil; return }
            guard wash?.source !== artwork,
                  let image = await ArtworkStore.shared.blurredPoster(artwork),
                  !Task.isCancelled else { return }
            wash = (artwork, image)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var glass: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: Capsule())
        } else {
            Capsule().fill(.regularMaterial)
        }
        #else
        Capsule().fill(.regularMaterial)
        #endif
    }
}
