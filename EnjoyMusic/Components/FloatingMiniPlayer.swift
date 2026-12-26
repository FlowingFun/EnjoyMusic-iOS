import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let track = player.currentTrack {
            let favorite = account.isFavorite(track)
            HStack(spacing: 2) {
                Button {
                    player.isPlayerPresented = true
                } label: {
                    HStack(spacing: 10) {
                        Group {
                            if let cover = player.currentCoverImage {
                                Image(uiImage: cover).resizable().scaledToFill()
                            } else {
                                CoverImage(url: track.thumbnailCoverURL)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(track.title).font(.subheadline.weight(.medium))
                            if typeSize <= .xLarge {
                                Text(player.statusMessage ?? track.artist)
                                    .font(.caption)
                                    .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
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

                Button {
                    Task { await account.toggleFavorite(track) }
                } label: {
                    Image(systemName: favorite ? "heart.fill" : "heart")
                        .font(.system(size: 19, weight: .medium))
                        .foregroundStyle(favorite ? EnjoyTheme.favoriteRed : EnjoyTheme.ink(scheme))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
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
                                .contentTransition(.symbolEffect(.replace))
                                .font(.system(size: 19, weight: .medium))
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
                }
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .foregroundStyle(EnjoyTheme.ink(scheme))
            .buttonStyle(.plain)
        }
    }
}
