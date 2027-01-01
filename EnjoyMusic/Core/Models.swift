import Foundation

// MARK: - Account & Auth

struct UserProfile: Codable, Equatable, Sendable {
    let id: Int64
    let username: String
    let role: String
    var nickname: String?
    var avatarVersion: String?

    var displayName: String {
        let trimmed = nickname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? username : trimmed
    }

    var isSuperAdmin: Bool {
        role == "superadmin"
    }

    var initial: String {
        displayName.first.map { String($0).uppercased() } ?? "轻"
    }
}

struct AuthResponse: Codable, Sendable {
    let user: UserProfile
    let token: String
}

struct InviteResponse: Codable, Sendable {
    let id: String
    let code: String
    let createdAt: Int64
    let expiresAt: Int64
}

struct InviteHistory: Codable, Sendable {
    let invites: [InviteRecord]
}

struct InviteRecord: Codable, Identifiable, Sendable {
    enum Status: String, Codable, Sendable {
        case active, used, revoked, expired
        var label: String {
            switch self {
            case .active: return "未使用"
            case .used: return "已使用"
            case .revoked: return "已撤销"
            case .expired: return "已过期"
            }
        }
    }
    let id: String
    let createdAt: Int64
    let expiresAt: Int64
    let usedAt: Int64?
    let usedBy: String?
    var status: Status

    func state(at now: Date) -> Status {
        status == .active && now.timeIntervalSince1970 >= Double(expiresAt) ? .expired : status
    }
}

struct NicknameResponse: Codable, Sendable {
    let nickname: String
}

struct AvatarVersionResponse: Codable, Sendable {
    let avatarVersion: String
}

struct APIErrorBody: Codable, Sendable {
    let error: String
    let code: String?
}

// MARK: - Music Catalog Models

struct ArtistRef: Codable, Equatable, Hashable, Sendable {
    let id: String?
    let name: String
}

struct TrackCatalog: Codable, Equatable, Hashable, Sendable {
    let source: String
    let albumId: String
    let artists: [ArtistRef]
}

struct Track: Codable, Identifiable, Equatable, Hashable, Sendable {
    let source: String
    let trackId: String
    let title: String
    let artist: String
    let artists: [ArtistRef]?
    let album: String
    let albumId: String?
    let coverUrl: String?
    let coverUrlLarge: String?
    let durationMs: Int64
    let rank: Int?
    let catalog: TrackCatalog?

    var id: String { "\(source)/\(trackId)" }

    func matches(_ other: Track?) -> Bool {
        guard let other else { return false }
        return source == other.source && trackId == other.trackId
    }

    var resolvedCoverURL: URL? {
        if let raw = coverUrlLarge, !raw.isEmpty, let u = URL(string: raw) { return u }
        if let raw = coverUrl, !raw.isEmpty, let u = URL(string: raw) { return u }
        return nil
    }

    var thumbnailCoverURL: URL? {
        if let raw = coverUrl, !raw.isEmpty, let u = URL(string: raw) { return u }
        return resolvedCoverURL
    }

    var catalogSource: String {
        catalog?.source ?? source
    }

    var resolvedAlbumId: String? {
        let candidate = catalog?.albumId ?? albumId
        guard let candidate, !candidate.isEmpty else { return nil }
        return candidate
    }

    var artworkAlbum: CollectionRoute? {
        guard let id = resolvedAlbumId, !catalogSource.isEmpty else { return nil }
        return .album(source: catalogSource, id: id, title: nil)
    }

    var resolvedArtists: [ArtistRef] {
        if let list = catalog?.artists, !list.isEmpty { return list }
        if let list = artists, !list.isEmpty { return list }
        return []
    }

    // Match only the artist portion. A name in an album title is not a credit.
    func creditLinks(in text: String, excluding current: CollectionRoute?) -> AttributedString? {
        let credit = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !credit.isEmpty, text.hasPrefix(credit) || text.hasPrefix(artist) else { return nil }
        var result = AttributedString()
        var linked = false
        let refs = resolvedArtists
        guard !refs.isEmpty else { return nil }
        var remaining = credit[...]
        let separators = CharacterSet(charactersIn: "/、，,;&；／＆").union(.whitespacesAndNewlines)
        while !remaining.isEmpty {
            let prefix = remaining.prefix { $0.unicodeScalars.allSatisfy(separators.contains) }
            result += AttributedString(String(prefix))
            remaining = remaining.dropFirst(prefix.count)
            guard !remaining.isEmpty else { break }
            // Longest exact name first, including band names containing separators.
            let match = refs.indices.filter { i in
                let name = refs[i].name
                guard !name.isEmpty, remaining.hasPrefix(name) else { return false }
                let tail = remaining.dropFirst(name.count)
                return tail.first?.unicodeScalars.allSatisfy(separators.contains) ?? true
            }.max { refs[$0].name.count < refs[$1].name.count }
            if let i = match {
                let ref = refs[i]
                var name = AttributedString(ref.name)
                if let id = ref.id, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   !(current?.kind == "artist" && current?.source == catalogSource && current?.id == id) {
                    name.link = URL(string: "enjoy-artist://credit/\(i)")
                    linked = true
                }
                result += name
                remaining = remaining.dropFirst(ref.name.count)
            } else {
                let unknown = remaining.prefix { !$0.unicodeScalars.allSatisfy(separators.contains) }
                result += AttributedString(String(unknown))
                remaining = remaining.dropFirst(unknown.count)
            }
        }
        guard linked else { return nil }
        let length = text.hasPrefix(artist) ? artist.count : credit.count
        result += AttributedString(String(text.dropFirst(length)))
        return result
    }

    var formattedDuration: String {
        Track.formatTime(ms: durationMs)
    }

    static func formatTime(ms: Int64) -> String {
        guard ms > 0 else { return "—" }
        let totalSeconds = Int(ms / 1000)
        return clockString(totalSeconds)
    }

    static func formatSeconds(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return clockString(total)
    }

    private static func clockString(_ total: Int) -> String {
        let remainder = total % 60
        return "\(total / 60):\(remainder < 10 ? "0" : "")\(remainder)"
    }
}

/// Rebuild on section replacement, never while rendering individual rows.
struct FavoriteIndex {
    private let ids: Set<String>

    init(_ tracks: [Track] = []) {
        ids = Set(tracks.lazy.map(\.id))
    }

    func contains(_ track: Track) -> Bool {
        ids.contains(track.id)
    }
}

struct TrackDetailResponse: Codable, Sendable {
    let source: String
    let trackId: String
    let title: String
    let artist: String
    let artists: [ArtistRef]?
    let album: String
    let albumId: String?
    let coverUrl: String?
    let coverUrlLarge: String?
    let durationMs: Int64
    let rank: Int?
    let catalog: TrackCatalog?
    let coverStyle: CoverStyle?

    var track: Track {
        Track(
            source: source,
            trackId: trackId,
            title: title,
            artist: artist,
            artists: artists,
            album: album,
            albumId: albumId,
            coverUrl: coverUrl,
            coverUrlLarge: coverUrlLarge,
            durationMs: durationMs,
            rank: rank,
            catalog: catalog
        )
    }
}

struct CoverThemePalette: Codable, Equatable, Sendable {
    let top: String
    let accent: String
    let bottom: String
}

struct CoverBackdropTexture: Codable, Equatable, Sendable {
    let background: String?
    let shadeStyle: String?
}

struct CoverClassicBackdrops: Codable, Equatable, Sendable {
    let dark: CoverBackdropTexture?
    let light: CoverBackdropTexture?
}

struct CoverStyle: Codable, Equatable, Sendable {
    let coverUrl: String?
    let light: CoverThemePalette?
    let dark: CoverThemePalette?
    let classic: CoverClassicBackdrops?
}

struct FeaturedAlbum: Codable, Identifiable, Equatable, Hashable, Sendable {
    let source: String
    let id: String
    let name: String
    let artist: String
    let coverUrl: String
}

struct PlaylistSummary: Codable, Identifiable, Equatable, Hashable, Sendable {
    let source: String
    let id: String
    let name: String
    let coverUrl: String?
}

struct HomeResponse: Codable, Sendable {
    let tracks: [Track]
    let featuredAlbums: [FeaturedAlbum]
    let playlists: [PlaylistSummary]
}

struct SearchCollection: Codable, Identifiable, Equatable, Hashable, Sendable {
    let source: String
    let id: String
    let name: String
    let coverUrl: String?
    let artist: String?
    let releaseDate: String?
}

struct CatalogSearchResponse: Codable, Sendable {
    let tracks: [Track]
    let artists: [SearchCollection]?
    let albums: [SearchCollection]?
    let failedSources: [String]?
}

struct AlbumRef: Codable, Identifiable, Equatable, Hashable, Sendable {
    let source: String?
    let id: String
    let name: String
    let coverUrl: String?
    let releaseDate: String?
}

struct CatalogPage: Codable, Equatable, Sendable {
    let source: String
    let id: String
    let name: String
    let coverUrl: String?
    let bannerUrl: String?
    let releaseDate: String?
    let description: String?
    let artists: [ArtistRef]?
    let tracks: [Track]
    let hotTrackIds: [String]?
    let albums: [AlbumRef]?
    let albumsFailed: Bool?
    let trackCount: Int?
    let coverStyle: CoverStyle?
    let portraitReviewed: Bool?
}

struct ChartsResponse: Codable, Sendable {
    let charts: [CatalogPage]
    let partial: Bool?
}

struct LyricWord: Codable, Equatable, Sendable {
    let timeMs: Int64
    let text: String
}

struct LyricLine: Codable, Identifiable, Equatable, Sendable {
    let timeMs: Int64
    let text: String
    var words: [LyricWord]? = nil
    var translation: String? = nil
    var romanization: String? = nil
    var backing: String? = nil
    var alternate: Bool? = nil
    var id: String { "\(timeMs)-\(text)" }
}

enum PlayerPreview {
    static let key = "playerLyricPreviewLines"
    static let defaultCount = 3
    static let choices = 0...5

    /// Keep the current lyric near the middle; fill spare slots at both ends.
    static func window(count: Int, current: Int, limit: Int) -> Range<Int> {
        let size = min(count, max(0, min(choices.upperBound, limit)))
        guard size > 0 else { return 0..<0 }
        let start = min(count - size, max(0, current - (size - 1) / 2))
        return start..<(start + size)
    }
}

/// Playback highlighting, slider previews and line taps must share the same clock.
enum LyricCalibration {
    static let limit = 10_000
    static let step = 100

    static func read(_ id: String, defaults: UserDefaults = .standard) -> Int {
        let ms = defaults.integer(forKey: "lyricTiming." + id)
        return (-limit...limit).contains(ms) ? ms : 0
    }

    @discardableResult
    static func save(_ ms: Int, for id: String, defaults: UserDefaults = .standard) -> Int {
        let value = min(limit, max(-limit, ms))
        let key = "lyricTiming." + id
        if value == 0 { defaults.removeObject(forKey: key) }
        else { defaults.set(value, forKey: key) }
        return value
    }
}

enum LyricTimeline {
    static func boundaries(in lines: [LyricLine], offsetMs: Int64) -> [Int64] {
        var result: [Int64] = []
        for line in lines {
            let (time, overflow) = line.timeMs.subtractingReportingOverflow(offsetMs)
            if !overflow && time > (result.last ?? 0) { result.append(time) }
        }
        return result
    }

    static func index(in lines: [LyricLine], at seconds: Double, offsetMs: Int64) -> Int {
        guard !lines.isEmpty, seconds.isFinite else { return -1 }
        let time = (seconds * 1000).rounded() + Double(offsetMs)
        var lower = 0, upper = lines.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if Double(lines[middle].timeMs) <= time {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower - 1
    }

    static func playbackTime(for line: LyricLine, offsetMs: Int64) -> Double {
        max(0, (Double(line.timeMs) - Double(offsetMs)) / 1000)
    }
}

struct LyricsResponse: Codable, Sendable {
    let lines: [LyricLine]
}

struct AudioProfile: Codable, Sendable {
    var headPhaseMs: Int? = nil
    var tailPhaseMs: Int? = nil
    let headMs, tailMs, silenceMs, trailingMs, rate, kbps: Int
    let lufs: Double
    let bytes: Int64

    var gain: Float { Float(pow(10, max(-18, min(0, -16 - lufs)) / 20)) }
    var headBeat: Double? { (330...850).contains(headMs) ? Double(headMs) / 1000 : nil }
    var tailBeat: Double? { (330...850).contains(tailMs) ? Double(tailMs) / 1000 : nil }
}

struct PlaybackResponse: Codable, Sendable {
    var analysis: AudioProfile? = nil
    var offline: Bool? = nil
    let status: String
    let durationMs: Int64?
    let lyricOffsetMs: Int64?
    let streamId: String?
    let audioTicket: String?
    let originalAvailable: Bool?
    let track: Track?
}

// MARK: - Account State Sync Models

struct SavedCollection: Codable, Identifiable, Equatable, Hashable, Sendable {
    let kind: String // "album" | "artist" | "playlist"
    let source: String
    let id: String
    let name: String
    let coverUrl: String?
    let artist: String?

    var uniqueKey: String { "\(kind)/\(source)/\(id)" }
}

struct UserPlaylist: Codable, Identifiable, Equatable, Hashable, Sendable {
    var coverTrack: String? = nil
    var coverSong: Track? {
        if let coverTrack, let choice = tracks.first(where: { $0.id == coverTrack }), choice.resolvedCoverURL != nil {
            return choice
        }
        return tracks.first { $0.resolvedCoverURL != nil }
    }
    let id: String
    var name: String
    var tracks: [Track]
}

/// Preserve server order in each library tab. Rebuild only on library writes.
struct CollectionIndex: Sendable {
    private struct Key: Hashable {
        let kind: String
        let source: String
        let id: String
    }

    private let groups: [String: [SavedCollection]]
    private let keys: Set<Key>

    init(_ items: [SavedCollection] = []) {
        groups = Dictionary(grouping: items, by: \.kind)
        keys = Set(items.lazy.map { Key(kind: $0.kind, source: $0.source, id: $0.id) })
    }

    subscript(kind: String) -> [SavedCollection] { groups[kind] ?? [] }

    func contains(kind: String, source: String, id: String) -> Bool {
        keys.contains(Key(kind: kind, source: source, id: id))
    }
}

struct LibrarySectionData: Codable, Equatable, Sendable {
    var collections: [SavedCollection]
    var playlists: [UserPlaylist]

    init(collections: [SavedCollection] = [], playlists: [UserPlaylist] = []) {
        self.collections = collections
        self.playlists = playlists
    }
}

// The requested state survives buffering and quick queue changes. An audio
// interruption is resumable only until another user or route command arrives.
enum PlaybackIntent: Sendable {
    case paused, play, interrupted

    mutating func interrupt() {
        if self == .play { self = .interrupted }
    }

    mutating func resumeAfterInterruption(permitted: Bool) -> Bool {
        guard self == .interrupted else { return false }
        self = permitted ? .play : .paused
        return permitted
    }
}

// A slider change can arrive before AVPlayerItem is ready or during a prior
// seek. Reject old completions, even for two seeks to the same time.
struct PlaybackSeek: Sendable {
    private(set) var seconds: Double?
    private(set) var revision: UInt = 0

    @discardableResult
    mutating func request(_ position: Double, duration: Double) -> Double? {
        guard position.isFinite, position < Double(Int32.max) else { return nil }
        revision &+= 1
        seconds = max(0, duration > 0 ? min(position, duration) : position)
        return seconds
    }

    mutating func finish(_ token: UInt) -> Bool {
        guard revision == token, seconds != nil else { return false }
        seconds = nil
        return true
    }
}

enum PlayMode: String, Codable, CaseIterable, Sendable {
    case order = "repeat"
    case one
    case shuffle

    var label: String {
        switch self {
        case .order: return "列表循环"
        case .one: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }

    var symbolName: String {
        switch self {
        case .order: return "repeat"
        case .one: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    func next() -> PlayMode {
        switch self {
        case .order: return .one
        case .one: return .shuffle
        case .shuffle: return .order
        }
    }
}

/// Entries are indices in the original queue, including when two rows have the same song.
struct PlaybackOrder: Sendable {
    let mode: PlayMode
    private(set) var indices: [Int]
    private var previous: [Int]?
    private var upcoming: [Int]?

    init(mode: PlayMode = .order, count: Int = 0, current: Int = 0, saved: [Int]? = nil) {
        self.mode = mode
        indices = Array(0..<count)
        guard mode == .shuffle, indices.indices.contains(current) else { return }
        if let saved, saved.count == count, Set(saved) == Set(indices) {
            indices = saved
        } else {
            indices.remove(at: current)
            indices.shuffle()
            indices.insert(current, at: 0)
        }
    }

    var savedOrder: [Int]? { mode == .shuffle ? indices : nil }

    func canGoBack(from current: Int) -> Bool {
        !indices.isEmpty && (mode == .order || indices.first != current || previous != nil)
    }

    func canGoForward(from current: Int) -> Bool {
        !indices.isEmpty && (mode != .one || indices.last != current)
    }

    // Never generate a new random round just to guess its first song.
    func predictableNext(from current: Int) -> Int? {
        guard indices.count > 1, indices.indices.contains(current) else { return nil }
        switch mode {
        case .one: return nil
        case .order: return (current + 1) % indices.count
        case .shuffle:
            guard let position = indices.firstIndex(of: current) else { return nil }
            return position + 1 < indices.count ? indices[position + 1] : upcoming?.first
        }
    }

    /// moveQueue inserts at the destination's original *display* position.
    /// Removing a row above the current song shifts that song up by one.
    func targetAfterCurrent(moving index: Int, current: Int) -> Int? {
        guard index != current, let source = indices.firstIndex(of: index),
              let playing = indices.firstIndex(of: current) else { return nil }
        let destination = source < playing ? playing : playing + 1
        guard source != destination else { return nil }
        return indices[destination]
    }

    mutating func remove(at index: Int) {
        previous = nil
        upcoming = nil
        indices = indices.compactMap { $0 == index ? nil : ($0 > index ? $0 - 1 : $0) }
    }

    /// The caller inserts into the original queue immediately after current.
    mutating func insertAfter(_ current: Int) {
        previous = nil
        upcoming = nil
        guard let position = indices.firstIndex(of: current) else { return }
        indices = indices.map { $0 > current ? $0 + 1 : $0 }
        indices.insert(current + 1, at: position + 1)
    }

    mutating func step(_ direction: Int, from current: Int, tracks: [Track],
                       ended: Bool = false, failures: Int = 0) -> Int? {
        guard tracks.indices.contains(current), tracks.count == indices.count,
              direction == 1 || direction == -1, failures < tracks.count else { return nil }
        if mode == .one {
            if failures > 0 { return nil }
            if ended { return current }
            return tracks.indices.contains(current + direction) ? current + direction : nil
        }
        guard mode == .shuffle else {
            return (current + direction + tracks.count) % tracks.count
        }
        guard let position = indices.firstIndex(of: current) else { return nil }
        let target = position + direction
        if indices.indices.contains(target) { return indices[target] }
        if direction < 0 {
            guard let previous else { return nil }
            upcoming = indices
            indices = previous
            self.previous = nil
            return indices.last
        }

        // Keep one round on each side so back → forward returns to the exact same song.
        var next = upcoming ?? indices.shuffled()
        if failures > 0 {
            let failed = Set(indices.suffix(failures))
            next = next.filter { !failed.contains($0) } + next.filter { failed.contains($0) }
        } else if upcoming == nil {
            let lastID = tracks[current].id
            if tracks[next[0]].id == lastID,
               let other = next.firstIndex(where: { tracks[$0].id != lastID }) {
                next.swapAt(0, other)
            }
            if next.count > 2, next == indices { next.swapAt(1, 2) }
        }
        previous = indices
        upcoming = nil
        indices = next
        return indices.first
    }
}

struct QueueSectionData: Codable, Equatable, Sendable {
    var tracks: [Track]
    var index: Int
    var positionMs: Int64
    var mode: String?
    var order: [Int]?

    var playbackOrder: PlaybackOrder {
        PlaybackOrder(mode: mode.flatMap(PlayMode.init(rawValue:)) ?? .order,
                      count: tracks.count, current: index, saved: order)
    }
}

enum AppThemePreference: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

enum PlayerAppearance: String, Codable, CaseIterable, Sendable {
    case classic
    case immersive

    var label: String {
        switch self {
        case .classic: return "经典封面"
        case .immersive: return "沉浸封面"
        }
    }
}

struct SettingsSectionData: Codable, Equatable, Sendable {
    var theme: String?
    var accentColor: String?
    var playerAppearance: String?

    init(theme: String? = "system", accentColor: String? = "blue", playerAppearance: String? = "immersive") {
        self.theme = theme
        self.accentColor = accentColor
        self.playerAppearance = playerAppearance
    }
}

struct SectionEnvelope<T: Codable & Sendable>: Codable, Sendable {
    let revision: Int64
    let data: T?
}

struct AccountSectionsResponse: Codable, Sendable {
    let favorites: SectionEnvelope<[Track]>?
    let recent: SectionEnvelope<[Track]>?
    let library: SectionEnvelope<LibrarySectionData>?
    let settings: SectionEnvelope<SettingsSectionData>?
}

struct AccountStateResponse: Codable, Sendable {
    let user: UserProfile
    let sections: AccountSectionsResponse
}

struct RevisionResponse: Codable, Sendable {
    let revision: Int64
}

// MARK: - Listening Statistics

struct ListeningConfig: Codable, Equatable, Sendable {
    let revision: Int64
    let enabled: Bool
}

struct ListeningTotals: Codable, Equatable, Sendable {
    let ms: Int64
    let plays: Int
    let completed: Int
    let skipped: Int
}

struct ListeningRank: Codable, Identifiable, Equatable, Sendable {
    let name: String
    let artist: String
    let ms: Int64
    let plays: Int
    let completed: Int
    let skipped: Int

    var id: String { "\(name)-\(artist)-\(plays)" }
}

struct ListeningPoint: Codable, Sendable {
    let name: String
    let ms: Int64
}

struct ListeningReportResponse: Codable, Sendable {
    let config: ListeningConfig
    let totals: ListeningTotals
    let days: Int
    let tracks: [ListeningRank]?
    let artists: [ListeningRank]?
    let albums: [ListeningRank]?
    let months: [ListeningRank]?
    var trend: [ListeningPoint]? = nil
}

struct ListeningSample: Codable, Sendable {
    let id: String
    let day: String
    let source: String
    let trackId: String
    let title: String
    let artist: String
    let album: String
    let heardMs: Int64
    let completed: Bool
    let skipped: Bool
}

// MARK: - Navigation Routes

// Freeze the artwork seen at tap time, even if the catalog rotates during navigation.
struct PlaylistArtwork: Hashable, Sendable {
    let front: URL?
    let companions: [URL]

    init(cover: URL?, tracks: [Track]) {
        var lead = cover
        var used = Set([cover].compactMap { $0 })
        var rear: [URL] = []
        for track in tracks.prefix(40) {
            guard let thumb = track.thumbnailCoverURL else { continue }
            let large = track.resolvedCoverURL ?? thumb
            let duplicate = used.contains(thumb) || used.contains(large)
            used.formUnion([thumb, large])
            guard !duplicate else { continue }
            if lead == nil { lead = large }
            else { rear.append(thumb) }
            if rear.count == 2 { break }
        }
        front = lead
        companions = rear
    }
}

enum CollectionRoute: Hashable, Sendable {
    case album(source: String, id: String, title: String?, cover: String? = nil)
    case artist(source: String, id: String, title: String?, cover: String? = nil)
    case playlist(source: String, id: String, title: String?, cover: String? = nil, artwork: PlaylistArtwork? = nil)

    var playlistArtwork: PlaylistArtwork? {
        if case .playlist(_, _, _, _, let artwork) = self { return artwork }
        return nil
    }
    case chart(source: String, id: String, title: String?, cover: String? = nil)

    var kind: String {
        switch self {
        case .album: return "album"
        case .artist: return "artist"
        case .playlist: return "playlist"
        case .chart: return "chart"
        }
    }

    var source: String {
        switch self {
        case .album(let s, _, _, _), .artist(let s, _, _, _), .playlist(let s, _, _, _, _), .chart(let s, _, _, _):
            return s
        }
    }

    var id: String {
        switch self {
        case .album(_, let i, _, _), .artist(_, let i, _, _), .playlist(_, let i, _, _, _), .chart(_, let i, _, _):
            return i
        }
    }

    var initialTitle: String {
        switch self {
        case .album(_, _, let t, _), .artist(_, _, let t, _), .playlist(_, _, let t, _, _), .chart(_, _, let t, _):
            return t ?? ""
        }
    }
    var initialCover: URL? {
        switch self {
        case .album(_, _, _, let raw), .artist(_, _, _, let raw),
             .playlist(_, _, _, let raw, _), .chart(_, _, _, let raw):
            guard let raw, !raw.isEmpty else { return nil }
            return URL(string: raw)
        }
    }
}

enum TransitionStyle: String, CaseIterable {
    case normal = "普通播放"
    case seamless = "无缝播放"
    case blend = "交叉淡化 · 4 秒"
    case auto = "AutoMix"
}

// A 100 Hz onset envelope is enough for estimating tempo without retaining PCM.
enum MixTiming {
    static func beat(_ energy: [Double]) -> Double? {
        guard energy.count >= 400 else { return nil }
        let differences = zip(energy.dropFirst(), energy).map { max(0, $0 - $1) }
        let mean = differences.reduce(0, +) / Double(differences.count)
        let onset = differences.map { $0 - mean }
        let total = onset.reduce(0.0) { $0 + $1 * $1 }
        guard total > 0.000001 else { return nil }
        var best = 0.20
        var period: Double?
        for lag in 33...85 {
            var sum = 0.0
            for i in lag..<onset.count { sum += onset[i] * onset[i - lag] }
            if sum / total > best {
                best = sum / total
                period = Double(lag) / 100
            }
        }
        return period
    }

    // The next track is cued before its first audible sample. Align the two
    // grids at the midpoint of the fade, minimizing drift without pitch changes.
    static func alignedStart(target: Double, overlap: Double, outgoing: AudioProfile?, incoming: AudioProfile?,
                             cue: Double) -> Double {
        guard let a = outgoing, let b = incoming, let period = a.tailBeat,
              let next = b.headBeat, abs(next - period) / period <= 0.04,
              let oldPhase = a.tailPhaseMs, (0..<a.tailMs).contains(oldPhase),
              let newPhase = b.headPhaseMs, (0..<b.headMs).contains(newPhase) else { return target }
        let incomingOrigin = Double(newPhase) / 1000 - cue
        let incomingBeat = incomingOrigin + ((overlap / 2 - incomingOrigin) / next).rounded() * next
        let origin = Double(oldPhase) / 1000
        let oldBeat = origin + ((target + incomingBeat - origin) / period).rounded() * period
        return max(0, oldBeat - incomingBeat)
    }

    static func overlap(outgoing: Double?, incoming: Double?) -> Double {
        guard let a = outgoing, let b = incoming else { return 3 }
        return abs(a - b) / max(a, b) < 0.09 ? 8 * a : 4 * a
    }

    static func levels(_ fraction: Double) -> (Float, Float) {
        let angle = min(1, max(0, fraction)) * Double.pi / 2
        return (Float(cos(angle)), Float(sin(angle)))
    }
}

struct ListeningDevice: Codable, Identifiable, Sendable {
    let id: String
    let kind: String
    let title: String
    let playing: Bool
    let current: Bool
    let online: Bool
    let trackKey: String?
    let positionMs: Int64
    var label: String { (kind.isEmpty ? "登录会话" : kind) + " · " + String(id.suffix(4)) }
}

struct DevicePulse: Encodable {
    let wait = true
    let trackKey: String
    let positionMs: Int64
    let kind: String
    let title: String
    let playing: Bool
}

struct DeviceResponse: Decodable {
    let waited: Bool?
    let command: String
}

struct ListeningRule: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var artists = ""
    var favoritesOnly = false
    var excludeRecent = false
    var excludeLive = false
    var downloadsOnly = false
    var limit = 50

    func results(favorites: [Track], recent: [Track], library: [Track], offline: [Track]) -> [Track] {
        let credits = artists.components(separatedBy: CharacterSet(charactersIn: ",，、/"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let played = Set(recent.map(\.id))
        let saved = Set(offline.map(\.id))
        let pool = favoritesOnly ? favorites : favorites + library + offline + recent
        var seen = Set<String>()
        var result: [Track] = []
        for track in pool where seen.insert(track.id).inserted {
            if excludeRecent && played.contains(track.id) { continue }
            if downloadsOnly && !saved.contains(track.id) { continue }
            if excludeLive && track.isLiveRecording { continue }
            if !credits.isEmpty && !credits.contains(where: { track.artist.localizedCaseInsensitiveContains($0) }) { continue }
            result.append(track)
            if result.count >= limit { break }
        }
        return result
    }
}

extension Track {
    var isLiveRecording: Bool {
        let name = (title + " " + album).lowercased()
        return name.contains("现场") || name.contains("演唱会") ||
            name.range(of: #"\blive\b"#, options: .regularExpression) != nil
    }
}

struct DiscoveryFilters: Codable {
    var hidden = Set<String>()
    var muted = Set<String>()
    var excludeLive = false
    var hideRecent = false
    var hideLists = false
    func allows(_ track: Track) -> Bool {
        !hidden.contains(track.id) && !muted.contains(track.artist) && !(excludeLive && track.isLiveRecording)
    }
}

struct AudioAccess: Codable, Identifiable, Sendable {
    let id: Int64
    let name: String
    var limit: Int
    var original: Bool
    let used: Int
    let bytes: Int64
}

struct AudioAccessUpdate: Encodable {
    let id: Int64
    let limit: Int
    let original: Bool
}

extension Track {
    var versionTitle: String {
        let name = title.lowercased().replacingOccurrences(
            of: #"[\s\-]*[（(【\[][^)）】\]]*(?:live|remix|remaster|version|acoustic|伴奏|现场|版|翻唱|重制)[^)）】\]]*[）)】\]]\s*$"#,
            with: "", options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? title.lowercased() : name
    }
}

struct ToneSettings: Codable, Sendable, Equatable {
    static let labels = ["31", "63", "125", "250", "500", "1k", "2k", "4k", "8k", "16k"]
    static let presets: [(name: String, values: [Float])] = [
        ("平直", [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        ("人声", [-2, -1, 0, -1, 1, 2, 3, 2, 0, 0]),
        ("低频", [3, 4, 3, 1, 0, 0, 0, 0, 0, 0]),
        ("柔和", [0, 1, 1, 0, 0, 0, -1, -2, -2, -1])
    ]
    var enabled = false
    var gains = presets[0].values
    var active: Bool { enabled && gains.count == Self.labels.count && gains.contains { $0 != 0 } }
    var label: String {
        if !enabled { return "关闭" }
        return Self.presets.first { $0.values == gains }?.name ?? "自定"
    }
    static func restore(_ data: Data?) -> Self {
        guard let data, let valid = try? JSONDecoder().decode(Self.self, from: data),
              valid.gains.count == labels.count,
              valid.gains.allSatisfy({ $0.isFinite && abs($0) <= 9 }) else { return Self() }
        return valid
    }
}

// Only public library IDs cross the device boundary. Metadata is resolved
// by the receiving account's catalog, never by following a sender URL.
struct QueueOffer: Encodable, Sendable {
    let ids: [String]
    let mode: String
    let index: Int
    let order: [Int]?
    let positionMs: Int64

    init?(_ q: QueueSectionData) {
        guard q.tracks.count <= 1500, q.tracks.indices.contains(q.index),
              q.tracks.allSatisfy({ $0.source == "local" && !$0.trackId.isEmpty && $0.trackId.utf8.count <= 128 })
        else { return nil }
        ids = q.tracks.map(\.trackId)
        let playback = q.playbackOrder
        mode = playback.mode.rawValue
        index = q.index
        order = playback.savedOrder
        positionMs = max(0, q.positionMs)
    }
}

struct TransferRequest: Encodable {
    let action: String
    var id: String?
    var device: String?
    var key: String?
    var queue: QueueOffer?
    var positionMs: Int64?
}

struct TransferResponse: Decodable {
    let id: String?
    let queue: QueueSectionData?
    let positionMs: Int64?
}

// A single local library snapshot, a small cursor and a separate checkpoint.
// Binary plists deduplicate recurring strings. No audio data or playback tickets.
final class LocalQueue: Sendable {
    private let io = DispatchQueue(label: "music.queue", qos: .utility)
    private let folder: URL

    init(folder: URL) { self.folder = folder }

    private struct List: Codable {
        let owner: String
        let revision: UUID
        let tracks: [Track]
    }
    private struct Cursor: Codable {
        let revision: UUID
        let index: Int
        let order: [Int]?
        let mode: String?
        let positionMs: Int64
    }
    private struct Checkpoint: Codable {
        let revision: UUID
        let index: Int
        let positionMs: Int64
    }

    private func read<T: Decodable>(_ name: String, maxBytes: Int) -> T? {
        let url = folder.appendingPathComponent(name)
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maxBytes, let data = try? Data(contentsOf: url) else { return nil }
        return try? PropertyListDecoder().decode(T.self, from: data)
    }
    private func write(_ value: some Encodable, name: String, maxBytes: Int) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try encoder.encode(value)
        guard data.count <= maxBytes else { throw CocoaError(.fileWriteOutOfSpace) }
        try data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    func save(_ q: QueueSectionData, owner: String, revision: UUID, listChanged: Bool) {
        guard q.tracks.indices.contains(q.index), q.tracks.count <= 1500 else { return }
        io.async { [self] in
            do {
                if listChanged {
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    var path = folder
                    var flags = URLResourceValues()
                    flags.isExcludedFromBackup = true
                    try? path.setResourceValues(flags)
                    try write(List(owner: owner, revision: revision, tracks: q.tracks), name: "tracks", maxBytes: 1024*1024)
                }
                try write(Cursor(revision: revision, index: q.index, order: q.order, mode: q.mode,
                                 positionMs: q.positionMs), name: "cursor", maxBytes: 32768)
                try? FileManager.default.removeItem(at: folder.appendingPathComponent("progress"))
            } catch {
                // A failed save must not resurrect an unrelated queue.
                try? FileManager.default.removeItem(at: folder.appendingPathComponent("cursor"))
            }
        }
    }

    func checkpoint(_ ms: Int64, revision: UUID, index: Int) {
        io.async { [self] in
            try? write(Checkpoint(revision: revision, index: index, positionMs: ms), name: "progress", maxBytes: 512)
        }
    }

    func restore(owner: String) async -> (QueueSectionData, UUID)? {
        await withCheckedContinuation { continuation in
            io.async { [self] in
                guard let list: List = read("tracks", maxBytes: 1024*1024), owner == list.owner,
                      let cursor: Cursor = read("cursor", maxBytes: 32768), list.revision == cursor.revision,
                      list.tracks.count <= 1500, list.tracks.indices.contains(cursor.index)
                else { continuation.resume(returning: nil); return }
                var ms = cursor.positionMs
                if let last: Checkpoint = read("progress", maxBytes: 512),
                   last.revision == list.revision, last.index == cursor.index { ms = last.positionMs }
                let q = QueueSectionData(tracks: list.tracks, index: cursor.index, positionMs: max(0, ms),
                                         mode: cursor.mode, order: cursor.order)
                continuation.resume(returning: (q, list.revision))
            }
        }
    }
}

// Byte positions are absolute in the ticket's stream revision. A seek may
// leave holes. Never respond with a hole or persist an incomplete stream.
struct PlaybackBytes {
    private(set) var bytes = Data()
    private var received = IndexSet()
    var size: Int { bytes.count }
    var complete: Bool { size > 0 && received.count == size }

    mutating func accept(_ header: String?, start: Int, end: Int?) -> Bool {
        guard let header, let total = Int(header.split(separator: "/").last ?? ""),
              (1...(50 << 20)).contains(total), size == 0 || total == size,
              start >= 0, start < (end ?? total), (end ?? total) <= total,
              header == "bytes \(start)-\((end ?? total) - 1)/\(total)" else { return false }
        if size == 0 { bytes = Data(count: total) }
        return true
    }

    mutating func append(_ data: Data, at start: Int) -> Bool {
        guard start >= 0, start <= size, data.count <= size - start else { return false }
        let range = start..<(start + data.count)
        bytes.replaceSubrange(range, with: data)
        received.insert(integersIn: range)
        return true
    }

    func available(_ offset: Int, through end: Int) -> Range<Int>? {
        guard offset < end, let span = received.rangeView.first(where: { $0.contains(offset) }) else { return nil }
        return offset..<min(span.upperBound, end)
    }

    func nextBoundary(_ offset: Int) -> Int? {
        size == 0 ? nil : (received.integerGreaterThanOrEqualTo(offset) ?? size)
    }
}
