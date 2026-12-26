import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var scheme

    var isDetailPage = false
    var isImmersiveDetail = false

    var body: some View {
        if let track = player.currentTrack {
            let favorite = account.isFavorite(track)
            HStack(spacing: 2) {
                Button {
                    player.isPlayerPresented = true
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            if let cover = player.currentCoverImage {
                                Image(uiImage: cover).resizable().scaledToFill()
                            } else {
                                CoverImage(url: track.thumbnailCoverURL)
                            }
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title).font(.subheadline.bold())
                            Text(player.statusMessage ?? track.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .accessibilityHint("打开播放页")

                Button {
                    Task { await account.toggleFavorite(track) }
                } label: {
                    Image(systemName: favorite ? "heart.fill" : "heart")
                        .font(.title3)
                        .foregroundStyle(favorite ? EnjoyTheme.favoriteRed : Color.primary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .accessibilityLabel(favorite ? "取消收藏" : "收藏")

                Button {
                    player.togglePlayPause()
                } label: {
                    Group {
                        if player.isLoading {
                            AudioWaveView(color: .primary, height: 16)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .background(.primary.opacity(0.08), in: Circle())
                    .overlay { MiniProgressRing() }
                }
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .buttonStyle(.plain)
            .padding(8)
            .frame(maxWidth: isDetailPage ? 660 : 420)
            .enjoyGlass(cornerRadius: 24)
            .environment(\.colorScheme, isImmersiveDetail ? .dark : scheme)
            .padding(.horizontal, 16)
        }
    }
}

private struct MiniProgressRing: View {
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        Circle()
            .trim(from: 0, to: min(1, max(0, player.currentTime / max(1, player.duration))))
            .stroke(.tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .allowsHitTesting(false)
    }
}
