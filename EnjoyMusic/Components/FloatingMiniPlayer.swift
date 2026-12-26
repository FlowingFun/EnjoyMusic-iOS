import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var thumbnail: (url: URL, image: UIImage)?

    var body: some View {
        if let track = player.currentTrack {
            let favorite = account.isFavorite(track)
            let url = track.thumbnailCoverURL
            // Keep both surfaces on the same thumbnail even after the player
            // upgrades its artwork. Ignore stale results during rapid skips.
            let artwork = (thumbnail?.url == url ? thumbnail?.image : nil) ?? player.currentCoverImage
            HStack(spacing: 2) {
                Button {
                    player.isPlayerPresented = true
                } label: {
                    HStack(spacing: EnjoyLayout.rowGap) {
                        Group {
                            if let cover = artwork {
                                Image(uiImage: cover).resizable().scaledToFill()
                            } else {
                                CoverImage(url: nil)
                            }
                        }
                        .frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(EnjoyType.row.weight(.medium))
                            if typeSize <= .xLarge {
                                Text(player.statusMessage ?? track.artist)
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

                Button {
                    Task { await account.toggleFavorite(track) }
                } label: {
                    FavoriteHeart(isSaved: favorite, ink: EnjoyTheme.ink(scheme))
                        .enjoyButtonTarget()
                }
                .accessibilityLabel(favorite ? "取消收藏" : "收藏")

                Button {
                    player.togglePlayPause()
                } label: {
                    Group {
                        if player.isLoading {
                            AudioWaveView(color: account.accentPreset.color(for: scheme), height: 14)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .enjoyIcon(.action)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    .enjoyButtonTarget()
                }
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .foregroundStyle(EnjoyTheme.ink(scheme))
            .buttonStyle(EnjoyPressStyle(compact: true))
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 60)
            .background { MiniPlayerBackdrop(artwork: artwork) }
            .contentShape(Capsule())
            .task(id: url) {
                guard let url else { thumbnail = nil; return }
                guard thumbnail?.url != url else { return }
                thumbnail = nil
                guard let image = await ArtworkStore.shared.image(url, pixels: 192),
                      !Task.isCancelled else { return }
                thumbnail = (url, image)
            }
        }
    }
}

/// One boundary for the tint, artwork and native glass, independent of tab layout.
private struct MiniPlayerBackdrop: View {
    let artwork: UIImage?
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
                        if let artwork {
                            GeometryReader { proxy in
                                Image(uiImage: artwork)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: proxy.size.width, height: proxy.size.height)
                                    .clipped()
                                    .blur(radius: 15)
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
