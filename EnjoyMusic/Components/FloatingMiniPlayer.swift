import SwiftUI
import UIKit

/// 1:1 replica of Web App mobile mini-player dock (`frontend/mobile.css` lines 177-232, 1455-1506):
/// - 58pt height, 32pt capsule radius, 40x40 cover (12pt radius)
/// - Blurred cover-art glow (`blur 15`, `saturation 1.45`, `opacity 0.38`) layered cleanly under a 110° frosted veil
/// - Dedicated dark glass palette on immersive detail pages (`rgba(22,23,31,0.72)` + white ink) even in Light Mode
/// - Exact Web App rounded Play/Pause glyphs + Heart inside 36pt optical glass discs (46x46 hit areas)
struct FloatingMiniPlayer: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    var isDetailPage: Bool = false
    var isImmersiveDetail: Bool = false

    private var useDarkChrome: Bool {
        isImmersiveDetail || colorScheme == .dark
    }

    private var primaryInk: Color {
        useDarkChrome ? .white : Color(hex: "#19191e")
    }

    private var secondaryInk: Color {
        useDarkChrome ? Color(hex: "#e3e4ea").opacity(0.84) : Color(hex: "#595961")
    }

    var body: some View {
        if let track = player.currentTrack {
            HStack(spacing: 4) {
                Button {
                    withAnimation(.timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.34)) {
                        player.isPlayerPresented = true
                    }
                } label: {
                    HStack(spacing: 10) {
                        Group {
                            if let cover = player.currentCoverImage {
                                Image(uiImage: cover)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            } else {
                                CoverImage(url: track.thumbnailCoverURL, cornerRadius: 12)
                                    .frame(width: 40, height: 40)
                            }
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(track.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(primaryInk)
                                .lineLimit(1)
                            Text(player.statusMessage ?? track.artist)
                                .font(.system(size: 13))
                                .foregroundStyle(secondaryInk)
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
                        .foregroundStyle(fav ? EnjoyTheme.favoriteRed : primaryInk)
                        .frame(width: 36, height: 36)
                        .background(actionDiscBackground)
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
                            AudioWaveView(color: primaryInk, height: 15)
                        } else if player.isPlaying {
                            WebPauseGlyph(color: primaryInk)
                                .frame(width: 20, height: 20)
                        } else {
                            WebPlayGlyph()
                                .fill(primaryInk)
                                .frame(width: 20, height: 20)
                                .offset(x: 1)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .background(actionDiscBackground)
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(player.isPlaying ? "暂停" : "播放")
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 58)
            .frame(maxWidth: isDetailPage ? 660 : 420)
            .background { miniPlayerBackdrop(track: track) }
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 32, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(useDarkChrome ? 0.30 : 0.72),
                                Color.white.opacity(useDarkChrome ? 0.12 : 0.28),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
            )
            .shadow(
                color: useDarkChrome ? Color.black.opacity(0.32) : Color(hex: "#14141e").opacity(0.11),
                radius: 16,
                y: 6
            )
            .padding(.horizontal, isDetailPage ? 12 : 24)
            .animation(.easeInOut(duration: 0.35), value: track.id)
        }
    }

    private var actionDiscBackground: some View {
        Circle()
            .fill(primaryInk.opacity(useDarkChrome ? 0.10 : 0.07))
            .overlay(
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(useDarkChrome ? 0.14 : 0.45), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                Circle()
                    .strokeBorder(Color.white.opacity(useDarkChrome ? 0.20 : 0.45), lineWidth: 0.65)
            )
    }

    /// Exact Web App layered mini-player backdrop (`mobile.css` lines 1455-1504):
    /// 1) System blur material
    /// 2) Blurred current cover artwork (`blur 16`, `saturation 1.45`, `opacity 0.38`)
    /// 3) Frosted lens tint + 110° center readability veil + 155° top-left specular sheen
    @ViewBuilder
    private func miniPlayerBackdrop(track: Track) -> some View {
        let baseFill: Color = isImmersiveDetail
            ? Color(red: 22 / 255, green: 23 / 255, blue: 31 / 255).opacity(0.72)
            : (colorScheme == .dark
                ? Color(red: 24 / 255, green: 24 / 255, blue: 27 / 255).opacity(0.68)
                : Color(red: 250 / 255, green: 250 / 255, blue: 252 / 255).opacity(0.70))

        let centerVeil: Color = isImmersiveDetail
            ? Color(hex: "#23242b").opacity(0.42)
            : (colorScheme == .dark
                ? Color(hex: "#1b1b1f").opacity(0.45)
                : Color(hex: "#fafafd").opacity(0.48))

        ZStack {
            Rectangle().fill(.ultraThinMaterial)

            // Blurred cover glow sampled directly from current track artwork
            Color.clear
                .overlay {
                    if let cover = player.currentCoverImage {
                        Image(uiImage: cover)
                            .resizable()
                            .scaledToFill()
                            .blur(radius: 16)
                            .saturation(1.45)
                            .opacity(0.38)
                    } else if let url = track.thumbnailCoverURL {
                        AsyncImage(url: url) { phase in
                            if case .success(let image) = phase {
                                image
                                    .resizable()
                                    .scaledToFill()
                                    .blur(radius: 16)
                                    .saturation(1.45)
                                    .opacity(0.38)
                            }
                        }
                    }
                }
                .clipped()

            baseFill

            // 110° center readability band (`mobile.css` line 1468)
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: centerVeil, location: 0.21),
                    .init(color: centerVeil, location: 0.79),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            // 155° top-left glass specular highlight
            LinearGradient(
                colors: [
                    Color.white.opacity(useDarkChrome ? 0.14 : 0.48),
                    .clear,
                ],
                startPoint: .topLeading,
                endPoint: UnitPoint(x: 0.45, y: 0.65)
            )
        }
        .clipped()
    }
}
