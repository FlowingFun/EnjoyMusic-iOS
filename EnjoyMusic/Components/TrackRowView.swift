import SwiftUI

struct TrackRowView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    let track: Track
    var indexNumber: Int? = nil
    var showCover: Bool = true
    var showDuration: Bool = true
    var onDarkSurface: Bool = false
    var onTap: () -> Void
    var onAddToPlaylist: ((Track) -> Void)? = nil
    var onOpenCollection: ((CollectionRoute) -> Void)? = nil
    var onRemoveFromPlaylist: (() -> Void)? = nil

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    private var primaryColor: Color {
        if isCurrent { return onDarkSurface ? .white : Color.accentColor }
        return onDarkSurface ? .white : Color.primary
    }

    private var secondaryColor: Color {
        onDarkSurface ? .white.opacity(0.66) : Color.secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            if let num = indexNumber {
                ZStack {
                    if isCurrent && player.isPlaying {
                        AudioWaveView(color: onDarkSurface ? .white : .accentColor, height: 14)
                    } else {
                        Text("\(num)")
                            .font(.subheadline.monospacedDigit().weight(isCurrent ? .bold : .medium))
                            .foregroundStyle(isCurrent ? primaryColor : secondaryColor)
                    }
                }
                .frame(width: 26, alignment: .center)
            }

            if showCover {
                ZStack {
                    CoverImage(url: track.thumbnailCoverURL, cornerRadius: 9)
                        .frame(width: 44, height: 44)
                    if isCurrent && player.isPlaying && indexNumber == nil {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(.black.opacity(0.42))
                            .frame(width: 44, height: 44)
                        AudioWaveView(color: .white, height: 15)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(primaryColor)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(secondaryColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if showDuration {
                Text(track.formattedDuration)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(secondaryColor)
            }

            Menu {
                if !isCurrent {
                    Button {
                        player.addNext(track)
                    } label: {
                        Label("下一首播放", systemImage: "text.insert")
                    }
                }
                Button {
                    Task { await account.toggleFavorite(track) }
                } label: {
                    let fav = account.isFavorite(track)
                    Label(fav ? "取消收藏" : "收藏歌曲", systemImage: fav ? "heart.slash" : "heart")
                }
                if let onAddToPlaylist {
                    Button {
                        onAddToPlaylist(track)
                    } label: {
                        Label("加入歌单", systemImage: "text.badge.plus")
                    }
                }
                if let onOpenCollection, let albumId = track.resolvedAlbumId {
                    Button {
                        onOpenCollection(.album(source: track.catalogSource, id: albumId, title: track.album))
                    } label: {
                        Label("查看专辑", systemImage: "square.stack")
                    }
                }
                if let onOpenCollection {
                    let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
                    if artists.count == 1, let first = artists.first, let aid = first.id {
                        Button {
                            onOpenCollection(.artist(source: track.catalogSource, id: aid, title: first.name))
                        } label: {
                            Label("查看歌手：\(first.name)", systemImage: "person")
                        }
                    } else if artists.count > 1 {
                        Menu("查看歌手") {
                            ForEach(artists, id: \.name) { artist in
                                if let aid = artist.id {
                                    Button(artist.name) {
                                        onOpenCollection(.artist(source: track.catalogSource, id: aid, title: artist.name))
                                    }
                                }
                            }
                        }
                    }
                }
                if let onRemoveFromPlaylist {
                    Divider()
                    Button(role: .destructive) {
                        onRemoveFromPlaylist()
                    } label: {
                        Label("移出此歌单", systemImage: "minus.circle")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(secondaryColor)
                    .frame(width: 38, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var subtitle: String {
        if !track.album.isEmpty && showCover {
            return "\(track.artist) · \(track.album)"
        }
        return track.artist
    }
}
