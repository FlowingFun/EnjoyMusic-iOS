import SwiftUI

struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 10) {
                Button {
                    player.isPlayerPresented = true
                } label: {
                    HStack(spacing: 10) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: 11)
                            .frame(width: 42, height: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(player.statusMessage ?? track.artist)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    Task { await account.toggleFavorite(track) }
                } label: {
                    let fav = account.isFavorite(track)
                    Image(systemName: fav ? "heart.fill" : "heart")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(fav ? EnjoyTheme.favoriteRed : .primary)
                        .frame(width: 40, height: 40)
                        .background(.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(account.isFavorite(track) ? "取消收藏" : "收藏")

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        if player.isLoading {
                            AudioWaveView(color: .primary, height: 15)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.primary)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .background(.primary.opacity(0.08), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                if let url = track.thumbnailCoverURL {
                    Color.clear
                        .overlay {
                            AsyncImage(url: url) { phase in
                                if case .success(let image) = phase {
                                    image
                                        .resizable()
                                        .scaledToFill()
                                        .blur(radius: 26)
                                        .opacity(0.24)
                                }
                            }
                        }
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
            }
            .enjoyGlass(cornerRadius: 28, interactive: true)
            .padding(.horizontal, 16)
        }
    }
}
