import SwiftUI

/// Matches Web App mobile mini-player dock (`frontend/mobile.css` lines 177-232):
/// 58pt height, 22pt corner radius, 40x40 cover (12pt radius), two 36pt optical glass circle buttons inside 46pt hit targets.
struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var isDetailPage: Bool = false

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.34)) {
                        player.isPlayerPresented = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(player.statusMessage ?? track.artist)
                                .font(.system(size: 13))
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
                        .frame(width: 36, height: 36)
                        .background(
                            Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07),
                            in: Circle()
                        )
                        .overlay(
                            Circle().strokeBorder(.white.opacity(colorScheme == .dark ? 0.16 : 0.35), lineWidth: 0.65)
                        )
                        .frame(width: 46, height: 46)
                        .contentShape(Circle())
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
                    .frame(width: 36, height: 36)
                    .background(
                        Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07),
                        in: Circle()
                    )
                    .overlay(
                        Circle().strokeBorder(.white.opacity(colorScheme == .dark ? 0.16 : 0.35), lineWidth: 0.65)
                    )
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .padding(.leading, 9)
            .padding(.trailing, 5)
            .frame(minHeight: 58)
            .frame(maxWidth: isDetailPage ? 660 : 420)
            .background {
                if let cover = player.currentCoverImage {
                    Color.clear
                        .overlay {
                            Image(uiImage: cover)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 18)
                                .saturation(1.45)
                                .opacity(0.28)
                        }
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                } else if let url = track.thumbnailCoverURL {
                    Color.clear
                        .overlay {
                            AsyncImage(url: url) { phase in
                                if case .success(let image) = phase {
                                    image
                                        .resizable()
                                        .scaledToFill()
                                        .blur(radius: 18)
                                        .saturation(1.45)
                                        .opacity(0.28)
                                }
                            }
                        }
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                }
            }
            .enjoyGlass(cornerRadius: 29, interactive: false)
            .padding(.horizontal, isDetailPage ? 12 : 24)
        }
    }
}
