import AVFoundation
import Foundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit

enum AudioQuality: String, CaseIterable, Sendable {
    case standard
    case original

    var label: String {
        switch self {
        case .standard: return "标准品质"
        case .original: return "高品质"
        }
    }

    var shortBadge: String {
        switch self {
        case .standard: return "标准品质"
        case .original: return "高品质"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "MP3 · 最高 320 kbps"
        case .original: return "FLAC · 无损"
        }
    }
}

@Observable
@MainActor
final class PlaybackEngine {
    // Queue & Current Track
    var queue: [Track] = []
    var currentIndex: Int = 0
    var currentTrack: Track?
    var playMode: PlayMode = .order
    private var shuffleOrder: [Int] = []

    // Playback State
    var isPlaying = false
    var isLoading = false
    var currentTime: Double = 0
    var duration: Double = 0
    var statusMessage: String?

    // Quality
    var quality: AudioQuality = .standard
    var originalAvailable = false
    var isSwitchingQuality = false

    // Decoded artwork and lyrics
    var coverStyle: CoverStyle?
    var currentCoverImage: UIImage?
    var currentCoverURL: URL?
    var lyrics: [LyricLine] = []
    var lyricOffsetMs: Int64 = 0
    var isLoadingLyrics = false
    var activeLyricIndex: Int = -1
    var showsLockScreenLyrics = UserDefaults.standard.bool(forKey: "showsLockScreenLyrics") {
        didSet {
            UserDefaults.standard.set(showsLockScreenLyrics, forKey: "showsLockScreenLyrics")
            updateNowPlayingSubtitle()
        }
    }

    // UI Sheet state
    var isPlayerPresented = false

    // Internals
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var itemStatusObserver: NSKeyValueObservation?
    private var itemTimeControlObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    private var cacheTask: Task<Void, Never>?
    private var playGeneration: Int = 0
    private var lastProgressSyncAt: Date = .distantPast
    private var requestedArtworkURL: URL?

    // Active play listening telemetry
    private var activePlayId: String?
    private var activePlayTrack: Track?
    private var activePlayHeardMs: Int64 = 0
    private var lastTickAt: Date?

    private weak var accountStore: AccountStore?
    private let api = APIClient.shared

    func attach(accountStore: AccountStore) {
        guard self.accountStore == nil else { return }
        self.accountStore = accountStore
        accountStore.onFavoritesChanged = { [weak self] in self?.syncRemoteFavorite() }
        configureAudioSession()
        configureRemoteCommands()
        observeSystemNotifications()
    }

    func restoreSavedQueueIfNeeded() {
        guard currentTrack == nil, let saved = accountStore?.savedQueue, !saved.tracks.isEmpty else { return }
        queue = saved.tracks
        currentIndex = min(max(0, saved.index), saved.tracks.count - 1)
        if let rawMode = saved.mode, let parsed = PlayMode(rawValue: rawMode) {
            playMode = parsed
        }
        let track = queue[currentIndex]
        currentTrack = track
        duration = Double(track.durationMs) / 1000.0
        currentTime = min(duration, Double(saved.positionMs) / 1000.0)
        rebuildShuffleOrder(startingAt: currentIndex)
        updateNowPlayingInfo()
        Task {
            await loadMetadataAndLyrics(for: track)
        }
    }

    func resetOnLogout() {
        playGeneration += 1
        flushListeningSample(completed: false, skipped: false)
        stopPlayer()
        queue = []
        currentIndex = 0
        currentTrack = nil
        currentTime = 0
        duration = 0
        lyrics = []
        currentCoverImage = nil
        currentCoverURL = nil
        coverStyle = nil
        requestedArtworkURL = nil
        activeLyricIndex = -1
        statusMessage = nil
        isPlayerPresented = false
        syncRemoteFavorite()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Playback Controls

    func play(tracks: [Track], startIndex: Int, openPlayer: Bool = false) {
        guard !tracks.isEmpty else { return }
        flushListeningSample(completed: false, skipped: true)
        queue = tracks
        currentIndex = min(max(0, startIndex), tracks.count - 1)
        rebuildShuffleOrder(startingAt: currentIndex)
        if openPlayer { isPlayerPresented = true }
        let track = queue[currentIndex]
        startTrack(track, seekSeconds: 0, autoPlay: true)
        syncQueueToAccount(positionMs: 0)
    }

    func playFromQueue(index: Int) {
        guard queue.indices.contains(index) else { return }
        flushListeningSample(completed: false, skipped: true)
        currentIndex = index
        let track = queue[index]
        startTrack(track, seekSeconds: 0, autoPlay: true)
        syncQueueToAccount(positionMs: 0)
    }

    func addNext(_ track: Track) {
        if queue.isEmpty {
            play(tracks: [track], startIndex: 0)
            return
        }
        let existing = queue.firstIndex { $0.id == track.id }
        if existing == currentIndex {
            accountStore?.showToast("正在播放这首歌")
            return
        }
        if let idx = existing {
            queue.remove(at: idx)
            if idx < currentIndex { currentIndex -= 1 }
        }
        let insertAt = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertAt)
        rebuildShuffleOrder(startingAt: currentIndex)
        syncQueueToAccount(positionMs: Int64(currentTime * 1000))
        accountStore?.showToast("已设为下一首播放")
    }

    func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index), index != currentIndex else { return }
        queue.remove(at: index)
        if index < currentIndex { currentIndex -= 1 }
        rebuildShuffleOrder(startingAt: currentIndex)
        syncQueueToAccount(positionMs: Int64(currentTime * 1000))
    }

    func togglePlayPause() {
        guard let track = currentTrack else { return }
        if player == nil {
            startTrack(track, seekSeconds: currentTime, autoPlay: true)
            return
        }
        if isPlaying {
            player?.pause()
            isPlaying = false
            lastTickAt = nil
            updateNowPlayingInfo()
            Task { await accountStore?.saveQueueProgress(positionMs: Int64(currentTime * 1000)) }
        } else {
            activateAudioSession()
            player?.play()
            isPlaying = true
            lastTickAt = Date()
            updateNowPlayingInfo()
        }
    }

    func step(_ delta: Int, fromEnded: Bool = false) {
        guard !queue.isEmpty else { return }
        flushListeningSample(completed: fromEnded, skipped: !fromEnded)

        if fromEnded && playMode == .one, let track = currentTrack {
            startTrack(track, seekSeconds: 0, autoPlay: true)
            return
        }

        let nextIdx: Int
        if playMode == .shuffle && queue.count > 1 {
            if shuffleOrder.count != queue.count {
                rebuildShuffleOrder(startingAt: currentIndex)
            }
            let pos = shuffleOrder.firstIndex(of: currentIndex) ?? 0
            let nextPos = (pos + delta + shuffleOrder.count) % shuffleOrder.count
            if fromEnded && delta > 0 && nextPos == 0 {
                let lastPlayed = currentIndex
                rebuildShuffleOrder(startingAt: nil, avoidFirst: lastPlayed)
                nextIdx = shuffleOrder.first ?? 0
            } else {
                nextIdx = shuffleOrder[nextPos]
            }
        } else {
            nextIdx = (currentIndex + delta + queue.count) % queue.count
        }

        currentIndex = nextIdx
        let track = queue[nextIdx]
        startTrack(track, seekSeconds: 0, autoPlay: true)
        syncQueueToAccount(positionMs: 0)
    }

    func seek(to seconds: Double) {
        let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
        currentTime = clamped
        updateActiveLyric()
        guard let player else {
            updateNowPlayingInfo()
            return
        }
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateNowPlayingInfo()
                await self.accountStore?.saveQueueProgress(positionMs: Int64(clamped * 1000))
            }
        }
    }

    func cycleMode() {
        playMode = playMode.next()
        if playMode == .shuffle {
            rebuildShuffleOrder(startingAt: currentIndex)
        }
        accountStore?.showToast("播放模式：\(playMode.label)")
        syncQueueToAccount(positionMs: Int64(currentTime * 1000))
    }

    func switchQuality(to target: AudioQuality) {
        guard target != quality, let track = currentTrack else { return }
        if target == .original && !originalAvailable {
            accountStore?.showToast("当前歌曲暂无无损音质")
            return
        }
        let resumeAt = currentTime
        let shouldResume = isPlaying || isLoading
        quality = target
        isSwitchingQuality = true
        startTrack(track, seekSeconds: resumeAt, autoPlay: shouldResume, preserveMetadata: true)
    }

    // MARK: - Core Loading Pipeline

    private func startTrack(
        _ track: Track,
        seekSeconds: Double,
        autoPlay: Bool,
        preserveMetadata: Bool = false
    ) {
        playGeneration += 1
        let gen = playGeneration

        currentTrack = track
        statusMessage = nil
        isLoading = true
        if !preserveMetadata {
            currentTime = seekSeconds
            duration = Double(track.durationMs) / 1000.0
            lyrics = []
            activeLyricIndex = -1
            lyricOffsetMs = 0
            requestedArtworkURL = nil
            currentCoverImage = nil
            currentCoverURL = nil
            coverStyle = nil
            originalAvailable = false
            quality = .standard
            beginListeningSession(for: track)
        }

        stopPlayer()
        updateNowPlayingInfo()

        if !preserveMetadata {
            Task {
                await loadMetadataAndLyrics(for: track)
                await accountStore?.recordRecent(track)
            }
        }

        Task { [weak self] in
            guard let self else { return }
            await self.resolveAndPlay(track: track, gen: gen, seekSeconds: seekSeconds, autoPlay: autoPlay)
        }
    }

    private func resolveAndPlay(track: Track, gen: Int, seekSeconds: Double, autoPlay: Bool) async {
        var wantOriginal = (quality == .original)
        do {
            var response = try await api.fetchPlayback(source: track.source, trackId: track.trackId, originalQuality: wantOriginal)
            guard gen == playGeneration else { return }

            if response.status == "unavailable" {
                if wantOriginal {
                    quality = .standard
                    wantOriginal = false
                    isSwitchingQuality = false
                    accountStore?.showToast("无损音质暂不可用，已切回标准音质")
                    response = try await api.fetchPlayback(source: track.source, trackId: track.trackId, originalQuality: false)
                    guard gen == playGeneration else { return }
                } else {
                    if let fallback = try? await api.fetchFallback(source: track.source, trackId: track.trackId), fallback.status != "unavailable" {
                        response = fallback
                    }
                }
            }

            guard gen == playGeneration else { return }
            guard response.status != "unavailable" else {
                isLoading = false
                isSwitchingQuality = false
                isPlaying = false
                statusMessage = "这首歌暂时无法播放"
                return
            }

            if let ms = response.durationMs, ms > 0 {
                duration = Double(ms) / 1000.0
            }
            lyricOffsetMs = response.lyricOffsetMs ?? 0
            originalAvailable = response.originalAvailable ?? wantOriginal
            if response.status == "preview" {
                statusMessage = "当前为试听片段"
            }

            let targetTrack = response.track ?? track
            let remoteURL = try api.audioURL(
                track: targetTrack,
                streamId: response.streamId,
                ticket: response.audioTicket,
                originalQuality: wantOriginal
            )

            // Prefer local cached MP3 for standard quality.
            let playbackURL: URL
            if !wantOriginal,
               let userId = accountStore?.user?.id,
               let cached = await AudioCacheManager.shared.cachedFileURL(userId: userId, trackKey: targetTrack.id, streamId: response.streamId) {
                playbackURL = cached
            } else {
                playbackURL = remoteURL
                guard gen == playGeneration else { return }
                if !wantOriginal, let userId = accountStore?.user?.id {
                    let streamId = response.streamId
                    cacheTask = Task(priority: .utility) { [weak self] in
                        // Never race the initial playback buffer or cache a quick skip.
                        do { try await Task.sleep(for: .seconds(4)) } catch { return }
                        guard self?.playGeneration == gen, self?.player?.timeControlStatus == .playing else { return }
                        await AudioCacheManager.shared.cacheInBackground(
                            from: remoteURL,
                            userId: userId,
                            trackKey: targetTrack.id,
                            streamId: streamId
                        )
                    }
                }
            }

            guard gen == playGeneration else { return }
            mountAVPlayer(url: playbackURL, seekSeconds: seekSeconds, autoPlay: autoPlay, gen: gen, wasOriginal: wantOriginal, track: track)
        } catch {
            guard gen == playGeneration else { return }
            isLoading = false
            isSwitchingQuality = false
            isPlaying = false
            statusMessage = error.localizedDescription
        }
    }

    private func mountAVPlayer(url: URL, seekSeconds: Double, autoPlay: Bool, gen: Int, wasOriginal: Bool, track: Track) {
        activateAudioSession()
        let item = AVPlayerItem(url: url)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = avPlayer

        itemStatusObserver = observePlayerItemStatus(item) { [weak self] status, itemSeconds, errMessage in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                switch status {
                case .readyToPlay:
                    if itemSeconds.isFinite && itemSeconds > 0 {
                        self.duration = itemSeconds
                    }
                    if seekSeconds > 0.5 {
                        let target = CMTime(seconds: seekSeconds, preferredTimescale: 600)
                        self.player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
                    }
                    self.isLoading = false
                    self.isSwitchingQuality = false
                    if autoPlay {
                        self.player?.play()
                        self.isPlaying = true
                        self.lastTickAt = Date()
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    if wasOriginal {
                        self.quality = .standard
                        self.isSwitchingQuality = false
                        self.accountStore?.showToast("无损播放失败，已回退标准音质")
                        self.startTrack(track, seekSeconds: self.currentTime, autoPlay: autoPlay, preserveMetadata: true)
                    } else {
                        self.isLoading = false
                        self.isSwitchingQuality = false
                        self.isPlaying = false
                        self.statusMessage = errMessage ?? "音频加载失败"
                    }
                default:
                    break
                }
            }
        }

        itemTimeControlObserver = observePlayerTimeControl(avPlayer) { [weak self] controlStatus in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                switch controlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isLoading = false
                    if self.lastTickAt == nil { self.lastTickAt = Date() }
                    self.updateNowPlayingInfo()
                case .waitingToPlayAtSpecifiedRate:
                    self.isLoading = true
                case .paused:
                    self.isPlaying = false
                    self.lastTickAt = nil
                    self.updateNowPlayingInfo()
                @unknown default:
                    break
                }
            }
        }

        endObserver = addNonisolatedNotificationObserver(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                self.step(1, fromEnded: true)
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = addNonisolatedPeriodicTimeObserver(to: avPlayer, interval: interval) { [weak self] sec in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    self.updateActiveLyric()
                    self.accumulateListeningTime()
                    if Date().timeIntervalSince(self.lastProgressSyncAt) >= 12 {
                        self.lastProgressSyncAt = Date()
                        await self.accountStore?.saveQueueProgress(positionMs: Int64(sec * 1000))
                    }
                }
            }
        }

        if autoPlay {
            avPlayer.play()
        }
    }

    private func stopPlayer() {
        cacheTask?.cancel()
        cacheTask = nil
        if let observer = timeObserver, let player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        itemTimeControlObserver?.invalidate()
        itemTimeControlObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        isPlaying = false
        lastTickAt = nil
    }

    // MARK: - Metadata & Lyrics

    private func loadMetadataAndLyrics(for track: Track) async {
        guard currentTrack?.id == track.id else { return }
        isLoadingLyrics = true
        defer { if currentTrack?.id == track.id { isLoadingLyrics = false } }

        async let detailTask = try? api.fetchTrackDetail(source: track.source, trackId: track.trackId)
        async let lyricsTask = try? api.fetchLyrics(source: track.source, trackId: track.trackId)

        // Start fetching high-res cover image concurrently so artwork + backdrop crossfade swiftly.
        if let coverURL = track.resolvedCoverURL {
            requestedArtworkURL = coverURL
            Task { @MainActor [weak self] in
                guard self?.requestedArtworkURL == coverURL else { return }
                await self?.loadArtworkForNowPlaying(url: coverURL, trackId: track.id)
            }
        } else {
            currentCoverImage = nil
            currentCoverURL = nil
        }

        let (detail, loadedLyrics) = await (detailTask, lyricsTask)
        guard currentTrack?.id == track.id else { return }

        coverStyle = detail?.coverStyle
        if let loadedLyrics {
            lyrics = filterDisplayLyrics(loadedLyrics, title: track.title, artist: track.artist)
            updateActiveLyric()
        }

        if let detailCover = detail?.track.resolvedCoverURL, detailCover != track.resolvedCoverURL {
            await loadArtworkForNowPlaying(url: detailCover, trackId: track.id)
        }
    }

    func lyricLine(at seconds: Double) -> LyricLine? {
        guard !lyrics.isEmpty else { return nil }
        let positionMs = Int64(seconds * 1000) + lyricOffsetMs
        var lo = 0
        var hi = lyrics.count - 1
        var match = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lyrics[mid].timeMs <= positionMs {
                match = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard match >= 0, lyrics.indices.contains(match) else { return nil }
        return lyrics[match]
    }

    private func updateActiveLyric() {
        guard !lyrics.isEmpty else {
            if activeLyricIndex != -1 {
                activeLyricIndex = -1
                if showsLockScreenLyrics { updateNowPlayingSubtitle() }
            }
            return
        }
        let positionMs = Int64(currentTime * 1000) + lyricOffsetMs
        var lo = 0
        var hi = lyrics.count - 1
        var match = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lyrics[mid].timeMs <= positionMs {
                match = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        if activeLyricIndex != match {
            activeLyricIndex = match
            if showsLockScreenLyrics { updateNowPlayingSubtitle() }
        }
    }

    // MARK: - Audio Session & System Now Playing / Remote Commands

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [])
        } catch {
            // Audio session configuration error is non-fatal at launch.
        }
    }

    private func activateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
    }

    private func observeSystemNotifications() {
        if interruptionObserver == nil {
            interruptionObserver = addNonisolatedAudioInterruptionObserver { [weak self] rawType, rawOptions in
                Task { @MainActor [weak self] in
                    guard let self,
                          let rawType,
                          let type = AVAudioSession.InterruptionType(rawValue: rawType) else { return }
                    switch type {
                    case .began:
                        self.player?.pause()
                        self.isPlaying = false
                        self.lastTickAt = nil
                        self.updateNowPlayingInfo()
                    case .ended:
                        if AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume) {
                            self.activateAudioSession()
                            self.player?.play()
                            self.isPlaying = true
                            self.lastTickAt = Date()
                            self.updateNowPlayingInfo()
                        }
                    @unknown default:
                        break
                    }
                }
            }
        }
        if routeObserver == nil {
            routeObserver = addNonisolatedRouteChangeObserver { [weak self] rawReason in
                Task { @MainActor [weak self] in
                    guard let self,
                          let rawReason,
                          let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else { return }
                    if reason == .oldDeviceUnavailable {
                        self.player?.pause()
                        self.isPlaying = false
                        self.lastTickAt = nil
                        self.updateNowPlayingInfo()
                    }
                }
            }
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        syncRemoteFavorite()
        addFavoriteTarget(center.likeCommand) { [weak self] saved in
            Task { @MainActor [weak self] in
                guard let self, let track = self.currentTrack,
                      let account = self.accountStore, account.isSignedIn else { return }
                let command = MPRemoteCommandCenter.shared().likeCommand
                command.isActive = saved
                command.isEnabled = false
                await account.setFavorite(track, saved: saved)
                // Re-read the current track in case the queue advanced during the request.
                self.syncRemoteFavorite()
            }
        }
        center.playCommand.isEnabled = true
        addNonisolatedRemoteTarget(center.playCommand) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.isPlaying { self.togglePlayPause() }
            }
        }
        center.pauseCommand.isEnabled = true
        addNonisolatedRemoteTarget(center.pauseCommand) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.isPlaying { self.togglePlayPause() }
            }
        }
        center.togglePlayPauseCommand.isEnabled = true
        addNonisolatedRemoteTarget(center.togglePlayPauseCommand) { [weak self] in
            Task { @MainActor [weak self] in
                self?.togglePlayPause()
            }
        }
        center.nextTrackCommand.isEnabled = true
        addNonisolatedRemoteTarget(center.nextTrackCommand) { [weak self] in
            Task { @MainActor [weak self] in
                self?.step(1)
            }
        }
        center.previousTrackCommand.isEnabled = true
        addNonisolatedRemoteTarget(center.previousTrackCommand) { [weak self] in
            Task { @MainActor [weak self] in
                self?.step(-1)
            }
        }
        center.changePlaybackPositionCommand.isEnabled = true
        addNonisolatedPositionTarget(center.changePlaybackPositionCommand) { [weak self] pos in
            Task { @MainActor [weak self] in
                self?.seek(to: pos)
            }
        }
    }

    private func syncRemoteFavorite() {
        let command = MPRemoteCommandCenter.shared().likeCommand
        guard let currentTrack, let accountStore, accountStore.isSignedIn else {
            command.isEnabled = false
            command.isActive = false
            return
        }
        let saved = accountStore.isFavorite(currentTrack)
        command.localizedTitle = saved ? "取消收藏" : "收藏歌曲"
        command.localizedShortTitle = saved ? "取消收藏" : "收藏"
        command.isActive = saved
        command.isEnabled = true
    }

    // Now Playing has no separate lyric field. Only replace its subtitle on
    // explicit opt-in, preserving artwork, title, playback rate and duration.
    private func updateNowPlayingSubtitle() {
        let center = MPNowPlayingInfoCenter.default()
        guard let track = currentTrack, var info = center.nowPlayingInfo else { return }
        let subtitle = nowPlayingSubtitle(for: track)
        guard (info[MPMediaItemPropertyArtist] as? String) != subtitle else { return }
        info[MPMediaItemPropertyArtist] = subtitle
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        center.nowPlayingInfo = info
    }

    private func nowPlayingSubtitle(for track: Track) -> String {
        guard showsLockScreenLyrics, lyrics.indices.contains(activeLyricIndex) else { return track.artist }
        let line = lyrics[activeLyricIndex].text.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? track.artist : line
    }

    private func updateNowPlayingInfo() {
        syncRemoteFavorite()
        guard let track = currentTrack else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: nowPlayingSubtitle(for: track),
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        if currentCoverURL != nil, let image = currentCoverImage {
            info[MPMediaItemPropertyArtwork] = makeNonisolatedArtwork(image: image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func loadArtworkForNowPlaying(url: URL, trackId: String) async {
        guard currentTrack?.id == trackId else { return }
        requestedArtworkURL = url
        guard let image = await ArtworkStore.shared.image(url),
              currentTrack?.id == trackId, requestedArtworkURL == url else { return }
        currentCoverImage = image
        currentCoverURL = url
        updateNowPlayingInfo()
    }

    // MARK: - Helpers

    private func rebuildShuffleOrder(startingAt start: Int?, avoidFirst: Int? = nil) {
        var indices = Array(queue.indices)
        indices.shuffle()
        if let start, let idx = indices.firstIndex(of: start) {
            indices.remove(at: idx)
            indices.insert(start, at: 0)
        } else if let avoidFirst, indices.count > 1, indices.first == avoidFirst {
            indices.swapAt(0, 1)
        }
        shuffleOrder = indices
    }

    private func syncQueueToAccount(positionMs: Int64) {
        guard !queue.isEmpty else { return }
        let snapshot = QueueSectionData(
            tracks: queue,
            index: currentIndex,
            positionMs: max(0, positionMs),
            mode: playMode.rawValue
        )
        Task { await accountStore?.saveQueue(snapshot) }
    }

    // MARK: - Listening Telemetry

    private func beginListeningSession(for track: Track) {
        let raw = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        activePlayId = String(raw.prefix(20))
        activePlayTrack = track
        activePlayHeardMs = 0
        lastTickAt = nil
    }

    private func accumulateListeningTime() {
        guard isPlaying, let last = lastTickAt else { return }
        let now = Date()
        let delta = now.timeIntervalSince(last)
        lastTickAt = now
        if delta > 0 && delta < 3 {
            activePlayHeardMs += Int64(delta * 1000)
        }
    }

    private func flushListeningSample(completed: Bool, skipped: Bool) {
        guard let playId = activePlayId,
              let track = activePlayTrack,
              activePlayHeardMs >= 3000 else {
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone(secondsFromGMT: 8 * 3600)
        let day = formatter.string(from: Date())
        let sample = ListeningSample(
            id: playId,
            day: day,
            source: track.source,
            trackId: track.trackId,
            title: track.title,
            artist: track.artist,
            album: track.album,
            heardMs: activePlayHeardMs,
            completed: completed,
            skipped: !completed && skipped
        )
        activePlayId = nil
        activePlayTrack = nil
        activePlayHeardMs = 0
        Task { await accountStore?.submitListeningSample(sample) }
    }
}

// MARK: - Nonisolated System Callback Helpers (Swift 6 Safe)
// Closures constructed inside a @MainActor type implicitly inherit @MainActor isolation in Swift 6,
// causing `_dispatch_assert_queue_fail` when MediaPlayer / AVFoundation invokes them on background queues.

private func makeNonisolatedArtwork(image: UIImage) -> MPMediaItemArtwork {
    MPMediaItemArtwork(boundsSize: image.size) { _ in image }
}

private func observePlayerItemStatus(
    _ item: AVPlayerItem,
    onChange: @escaping @Sendable (AVPlayerItem.Status, Double, String?) -> Void
) -> NSKeyValueObservation {
    item.observe(\.status, options: [.new]) { observed, _ in
        onChange(observed.status, observed.duration.seconds, observed.error?.localizedDescription)
    }
}

private func observePlayerTimeControl(
    _ player: AVPlayer,
    onChange: @escaping @Sendable (AVPlayer.TimeControlStatus) -> Void
) -> NSKeyValueObservation {
    player.observe(\.timeControlStatus, options: [.new]) { observed, _ in
        onChange(observed.timeControlStatus)
    }
}

private func addNonisolatedRemoteTarget(
    _ command: MPRemoteCommand,
    handler: @escaping @Sendable () -> Void
) {
    command.addTarget { _ in
        handler()
        return .success
    }
}

private func addFavoriteTarget(
    _ command: MPFeedbackCommand,
    handler: @escaping @Sendable (Bool) -> Void
) {
    command.addTarget { event in
        guard let feedback = event as? MPFeedbackCommandEvent else { return .commandFailed }
        handler(!feedback.isNegative)
        return .success
    }
}

private func addNonisolatedPositionTarget(
    _ command: MPChangePlaybackPositionCommand,
    handler: @escaping @Sendable (TimeInterval) -> Void
) {
    command.addTarget { event in
        guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
            return .commandFailed
        }
        handler(positionEvent.positionTime)
        return .success
    }
}

private func addNonisolatedPeriodicTimeObserver(
    to player: AVPlayer,
    interval: CMTime,
    onTick: @escaping @Sendable (Double) -> Void
) -> Any {
    player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { cmTime in
        onTick(cmTime.seconds)
    }
}

private func addNonisolatedNotificationObserver(
    name: Notification.Name,
    object: Any?,
    onFire: @escaping @Sendable () -> Void
) -> NSObjectProtocol {
    NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { _ in
        onFire()
    }
}

private func addNonisolatedAudioInterruptionObserver(
    onFire: @escaping @Sendable (UInt?, UInt) -> Void
) -> NSObjectProtocol {
    NotificationCenter.default.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: nil,
        queue: .main
    ) { note in
        let rawType = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        let rawOptions = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
        onFire(rawType, rawOptions)
    }
}

private func addNonisolatedRouteChangeObserver(
    onFire: @escaping @Sendable (UInt?) -> Void
) -> NSObjectProtocol {
    NotificationCenter.default.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: nil,
        queue: .main
    ) { note in
        let rawReason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        onFire(rawReason)
    }
}

/// Decodes server-provided `url(data:image/png;base64,...)` backdrop textures into `UIImage`.
func decodeCSSDataURLImage(_ raw: String?) -> UIImage? {
    guard var str = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else {
        return nil
    }
    if str.hasPrefix("url(") && str.hasSuffix(")") {
        str = String(str.dropFirst(4).dropLast(1)).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
    }
    guard let markerRange = str.range(of: "base64,") else { return nil }
    let base64 = String(str[markerRange.upperBound...])
    guard let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else { return nil }
    return UIImage(data: data)
}

/// Filters leading lyric credit lines matching Web App `frontend/player-interaction.js` `displayLyrics`.
private func filterDisplayLyrics(_ lines: [LyricLine], title: String, artist: String) -> [LyricLine] {
    let creditPrefixes = [
        "作词", "作曲", "编曲", "演唱", "制作人", "音乐制作", "监制", "录音师", "混音师", "母带处理",
        "词", "曲", "lyrics by", "lyrics", "music by", "music", "arranged by"
    ]
    func normalize(_ text: String) -> String {
        let folded = text.precomposedStringWithCompatibilityMapping.lowercased()
        let stripped = folded.unicodeScalars.filter { scalar in
            !CharacterSet.whitespacesAndNewlines.contains(scalar)
                && scalar != "/" && scalar != "、" && scalar != "," && scalar != "，" && scalar != "&"
        }
        return String(String.UnicodeScalarView(stripped))
    }
    let heading = normalize(title + "-" + artist)

    return lines.enumerated().compactMap { index, line in
        let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        for prefix in creditPrefixes {
            if lower.hasPrefix(prefix) {
                let after = lower.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
                if after.hasPrefix(":") || after.hasPrefix("：") {
                    return nil
                }
            }
        }
        if !artist.isEmpty && index <= 4 {
            let dashed = trimmed.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
            let norm = normalize(dashed)
            if norm == heading { return nil }
            if let open = norm.lastIndex(of: "("), norm.hasSuffix(")"),
               String(norm[..<open]) == heading {
                return nil
            }
        }
        return line
    }
}


