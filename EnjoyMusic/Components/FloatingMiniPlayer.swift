import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    @Environment(\.dynamicTypeSize) private var typeSize

    let insets: EdgeInsets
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
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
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
            .padding(insets)
            .background { MiniPlayerBackdrop(artwork: artwork) }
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

/// The tab accessory (or legacy material) supplies the glass below this tint.
private struct MiniPlayerBackdrop: View {
    let artwork: UIImage?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        Group {
            if opaque || contrast == .increased {
                EnjoyTheme.cardSurface(for: scheme)
            } else if let artwork {
                // Match mobile.css: center / cover with 28 pt of overscan.
                // Blur before the final crop so edges don't fade into the capsule.
                let dark = scheme == .dark
                Color(hex: dark ? "#14161e" : "#fafcff")
                    .opacity(dark ? 0.46 : 0.56)
                    .overlay {
                        GeometryReader { proxy in
                            Image(uiImage: artwork)
                                .resizable()
                                .scaledToFill()
                                .frame(width: proxy.size.width, height: proxy.size.height)
                                .clipped()
                                .blur(radius: 15)
                                .saturation(1.45)
                                .opacity(0.38)
                        }
                        .padding(-28)
                    }
            }
        }
        .clipShape(Capsule())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
