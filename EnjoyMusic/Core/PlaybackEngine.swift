import AVFoundation
import Network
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
    private let pathMonitor = NWPathMonitor()
    private var expensive = false
    private var constrained = false
    private var offline = false
    var wifiLossless = UserDefaults.standard.bool(forKey: "wifiLossless") {
        didSet { UserDefaults.standard.set(wifiLossless, forKey: "wifiLossless"); discardPreparation() }
    }
    var cellularLossless = UserDefaults.standard.bool(forKey: "cellularLossless") {
        didSet { UserDefaults.standard.set(cellularLossless, forKey: "cellularLossless"); discardPreparation() }
    }
    var fadeLength = UserDefaults.standard.double(forKey: "mixLength") {
        didSet { UserDefaults.standard.set(fadeLength, forKey: "mixLength"); discardPreparation() }
    }
    var tone = ToneSettings.restore(UserDefaults.standard.data(forKey: "toneSettings")) {
        didSet {
            guard tone != oldValue else { return }
            UserDefaults.standard.set(try? JSONEncoder().encode(tone), forKey: "toneSettings")
            toneUpdate?.cancel()
            if let item = player?.currentItem {
                toneUpdate = Task { [weak self, weak item] in
                    do { try await Task.sleep(for: .milliseconds(140)) } catch { return }
                    guard let self, let item, self.player?.currentItem === item else { return }
                    if let active = self.player?.currentItem { self.applyTone(active) }
                }
            }
        }
    }
    private var toneUpdate: Task<Void, Never>?
    private func applyTone(_ item: AVPlayerItem) {
        guard tone.active else {
            if item.audioMix != nil { item.audioMix = nil }
            return
        }
        guard item.status == .readyToPlay,
              let track = item.tracks.compactMap({ $0.assetTrack }).first(where: { $0.mediaType == .audio }) else { return }
        item.audioMix = tone.gains.withUnsafeBufferPointer { gains in
            guard let base = gains.baseAddress else { return nil }
            return QNMakeMix(track, base)
        }
    }
    private(set) var profile: AudioProfile?
    var normalize = UserDefaults.standard.bool(forKey: "normalizeAudio") {
        didSet {
            UserDefaults.standard.set(normalize, forKey: "normalizeAudio")
            if outgoing == nil { player?.volume = outputGain }
        }
    }
    #if targetEnvironment(macCatalyst)
    var macVolume: Float = min(1, max(0, UserDefaults.standard.object(forKey: "macVolume") as? Float ?? 1)) {
        didSet {
            UserDefaults.standard.set(macVolume, forKey: "macVolume")
            if outgoing == nil { player?.volume = outputGain }
        }
    }
    #endif
    private var outputGain: Float {
        let gain: Float = normalize ? (profile?.gain ?? 1) : 1
        #if targetEnvironment(macCatalyst)
        return gain * macVolume
        #else
        return gain
        #endif
    }
    var networkLabel: String { offline ? "离线" : constrained ? "低数据模式" : expensive ? "蜂窝或热点" : "常规网络" }
    private func wantsOriginal(_ track: Track) -> Bool {
        !offline && !constrained && access?.original != false && (expensive ? cellularLossless : wifiLossless)
            && !downloads.contains { $0.track.id == track.id }
    }
    private let diskQueue = LocalQueue(folder: URL.applicationSupportDirectory.appendingPathComponent("LocalPlayback"))
    private var listRevision = UUID()
    private var listChanged = true
    private var editGeneration = 0
    private var restoringQueue = false
    private(set) var previousQueue: QueueSectionData?
    private(set) var transferring = false
    private var mixRequest: Task<Void, Never>?
    private(set) var radio = false
    private var sleepTask: Task<Void, Never>?
    private(set) var sleepLabel = "关闭"
    private var stopAtEnd = false
    func sleepAfter(_ minutes: Int) {
        sleepTask?.cancel()
        sleepTask = nil
        stopAtEnd = minutes < 0
        sleepLabel = stopAtEnd ? "播完本首" : "关闭"
        if stopAtEnd { discardPreparation() }
        guard minutes > 0 else { return }
        let deadline = Date().addingTimeInterval(Double(minutes * 60))
        sleepLabel = deadline.formatted(date: .omitted, time: .shortened) + " 暂停"
        sleepTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.sleepLabel = "关闭"
            self.setPlaying(false)
        }
    }
    private var started = ContinuousClock.now
    private(set) var diagnostics: [String] = []
    private func note(_ event: String) {
        diagnostics.insert(Date().formatted(date: .omitted, time: .standard) + "  " + event, at: 0)
        diagnostics = Array(diagnostics.prefix(30))
    }

    // Queue & Current Track
    private(set) var queue: [Track] = [] { didSet { listChanged = true } }
    var currentIndex: Int = 0
    var currentTrack: Track? {
        didSet {
            guard oldValue?.id != currentTrack?.id else { return }
            lyricAdjustment = currentTrack.map { LyricCalibration.read($0.id) } ?? 0
            sourceOffsetMs = 0
        }
    }
    private var order = PlaybackOrder()
    var playMode: PlayMode { order.mode }
    var queueIndices: [Int] { order.indices }
    var canGoForward: Bool { order.canGoForward(from: currentIndex) }
    var canGoBack: Bool { order.canGoBack(from: currentIndex) }
    private var consecutiveFailures = 0
    private var recordedCurrentTrack = false
    private var intent: PlaybackIntent = .paused
    private var shouldResume: Bool { intent == .play }
    var showsPauseControl: Bool { isPlaying || shouldResume }
    private var pendingSeek = PlaybackSeek()
    private var metadataGeneration = 0
    private var updatingFavorites: [String: Bool] = [:]
    private var handoff: UIBackgroundTaskIdentifier = .invalid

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
    // Only the full player holds the prior sleeve while a replacement loads.
    // System metadata and the mini player must never inherit that old image.
    private(set) var stageArtwork: UIImage?
    var currentCoverImage: UIImage?
    var currentCoverURL: URL?
    var lyrics: [LyricLine] = []
    private var sourceOffsetMs: Int64 = 0
    private(set) var lyricAdjustment = 0
    private var lyricOffsetMs: Int64 { sourceOffsetMs + Int64(lyricAdjustment) }

    func adjustLyrics(_ ms: Int, for trackID: String) {
        guard currentTrack?.id == trackID, !lyrics.isEmpty else { return }
        lyricAdjustment = LyricCalibration.save(ms, for: trackID)
        rebuildLyricObserver()
        updateLyricFromClock()
    }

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
    private var mixBoundary: Any?
    private var lyricObserver: Any?
    private var itemStatusObserver: NSKeyValueObservation?
    private var itemTimeControlObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    var transition = TransitionStyle(rawValue: UserDefaults.standard.string(forKey: "transitionStyle") ?? "") ?? .normal {
        didSet {
            UserDefaults.standard.set(transition.rawValue, forKey: "transitionStyle")
            discardPreparation()
            endBlend()
        }
    }
    private struct ReadyTrack {
        let player: AVQueuePlayer
        let item: AVPlayerItem
        let url: URL
        let offset: Int64
        let originalAvailable: Bool
        let lossless: Bool
        let profile: AudioProfile?
        var overlap: Double
        var start: Double = .infinity
        var end: Double = .infinity
    }
    private var outgoing: AVPlayer?
    private var fadeTask: Task<Void, Never>?
    private struct Preparation {
        let id: String
        let user: Int64
        let original: Bool
        let started = ContinuousClock.now
        var response: PlaybackResponse?
        var ready: ReadyTrack?
    }
    private var preparation: Preparation?
    private var prepareTask: Task<Void, Never>?

    private var offlineOwner: String? {
        accountStore?.user.map { api.baseURL + "/" + String($0.id) }
    }
    private(set) var access: AudioAccess?
    private var accessKey: String { "offlineAccess." + (offlineOwner ?? "") }
    var canReadDownloads: Bool {
        guard offlineOwner != nil else { return false }
        let age = Date().timeIntervalSince1970 - UserDefaults.standard.double(forKey: accessKey)
        return age >= 0 && age < 7 * 86400
    }
    func reportAccessIssue() { accountStore?.showToast("请联网更新离线授权，或联系管理员检查权限") }
    @discardableResult
    func verifyAccess() async -> Bool {
        guard let owner = offlineOwner, let token = api.token else { return false }
        do {
            let values: [AudioAccess] = try await api.send(path: "/api/account/audio-access")
            guard token == api.token, owner == offlineOwner, let policy = values.first,
                  accountStore?.user?.id == policy.id else { return false }
            access = policy
            UserDefaults.standard.set(policy.limit > 0 ? Date().timeIntervalSince1970 : 0, forKey: accessKey)
            if policy.limit == 0 { cancelDownload(); discardPreparation() }
            if !policy.original && preparation?.original == true { discardPreparation() }
            return true
        } catch let e as APIError where e.status == 401 {
            if token == api.token { UserDefaults.standard.removeObject(forKey: accessKey) }
        } catch { /* Offline use is bounded by the previous successful check. */ }
        return false
    }
    private(set) var downloads: [OfflineLibrary.Entry] = []
    private(set) var unreadable = Set<String>()
    private(set) var savingID: String?
    private var savingTask: Task<Void, Never>?

    func refreshDownloads() async {
        guard !Task.isCancelled, let owner = offlineOwner else { return }
        let entries = await OfflineLibrary.shared.entries(owner)
        if owner == offlineOwner { downloads = entries }
    }

    func downloadThumbnail(_ id: String) async -> UIImage? {
        guard let owner = offlineOwner, let image = await OfflineLibrary.shared.thumbnail(owner, id),
              !Task.isCancelled, offlineOwner == owner else { return nil }
        return UIImage(cgImage: image)
    }

    func cancelDownload() { savingTask?.cancel() }

    func download(_ track: Track) {
        guard let owner = offlineOwner, let token = api.token, savingID == nil, track.id == currentTrack?.id else { return }
        savingID = track.id
        let lines = lyrics
        let cover = currentCoverImage?.jpegData(compressionQuality: 0.9)
        savingTask = Task { [weak self] in
            guard let self else { return }
            defer { if offlineOwner == owner { savingID = nil; savingTask = nil } }
            do {
                let response = try await api.fetchPlayback(source: track.source, trackId: track.trackId, offline: true)
                try Task.checkCancellation()
                guard response.offline == true, response.status == "full", owner == offlineOwner else { throw URLError(.resourceUnavailable) }
                let target = response.track ?? track
                let url = try api.audioURL(track: target, streamId: response.streamId, ticket: response.audioTicket, originalQuality: false, offline: true)
                guard owner == offlineOwner, api.token == token else { throw CancellationError() }
                try await OfflineLibrary.shared.save(owner, track: track, response: response, url: url, token: token, lyrics: lines, cover: cover)
                guard owner == offlineOwner, token == api.token else { return }
                unreadable.remove(track.id)
                await refreshDownloads()
                await verifyAccess()
                if !Task.isCancelled { accountStore?.showToast("已下载到音乐库") }
            } catch let error as APIError {
                if !Task.isCancelled { accountStore?.showToast(error.localizedDescription) }
            } catch {
                if !Task.isCancelled { accountStore?.showToast("下载失败，请检查网络和存储空间") }
            }
        }
    }

    func deleteDownload(_ id: String) async {
        guard let owner = offlineOwner else { return }
        do {
            try await OfflineLibrary.shared.remove(owner, id)
            guard owner == offlineOwner else { return }
            unreadable.remove(id)
            await refreshDownloads()
        } catch { accountStore?.showToast("未能删除下载") }
    }

    private var stallTask: Task<Void, Never>?
    private var failedEndObserver: NSObjectProtocol?
    private var recoveries = 0
    private var reconnectGeneration: Int?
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
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let values = (path.isExpensive, path.isConstrained, path.status != .satisfied)
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard (self.expensive, self.constrained, self.offline) != values else { return }
                (self.expensive, self.constrained, self.offline) = values
                self.discardPreparation()
                if !self.offline, let gen = self.reconnectGeneration {
                    self.reconnectGeneration = nil
                    self.recoverPlayback(gen)
                }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "playback.network"))
        accountStore.onFavoritesChanged = { [weak self] in self?.syncRemoteFavorite() }
        configureAudioSession()
        configureRemoteCommands()
        observeSystemNotifications()
    }

    func restoreSavedQueueIfNeeded() {
        guard currentTrack == nil, !restoringQueue, let owner = offlineOwner else { return }
        restoringQueue = true
        Task {
            defer { restoringQueue = false }
            let restored = await diskQueue.restore(owner: owner)
            guard currentTrack == nil, offlineOwner == owner else { return }
            if let (saved, revision) = restored {
                restorePaused(saved)
                listRevision = revision
                listChanged = false
            } else if let track = accountStore?.recent.first {
                restorePaused(QueueSectionData(tracks: [track], index: 0, positionMs: 0, mode: nil, order: nil))
            }
        }
    }

    private func restorePaused(_ saved: QueueSectionData) {
        replaceQueue(saved.tracks, startIndex: saved.index, restored: saved.playbackOrder)
        let track = queue[currentIndex]
        currentTrack = track
        duration = Double(track.durationMs) / 1000.0
        let position = max(0, Double(saved.positionMs) / 1000.0)
        currentTime = duration > 0 && position >= duration ? 0 : position
        syncRemoteNavigation()
        updateNowPlayingInfo()
        Task {
            await loadMetadataAndLyrics(for: track)
        }
    }

    func resetOnLogout() {
        radio = false
        mixRequest?.cancel()
        sleepAfter(0)
        diagnostics = []
        playGeneration += 1
        metadataGeneration += 1
        intent = .paused
        pendingSeek = PlaybackSeek()
        cancelDownload()
        savingTask = nil
        savingID = nil
        downloads = []
        unreadable.removeAll()
        access = nil
        updatingFavorites.removeAll()
        discardPreparation()
        finishHandoff()
        isLoadingLyrics = false
        flushListeningSample(completed: false, skipped: false)
        stopPlayer()
        queue = []
        previousQueue = nil
        currentIndex = 0
        order = PlaybackOrder()
        consecutiveFailures = 0
        isLoading = false
        isSwitchingQuality = false
        currentTrack = nil
        syncRemoteNavigation()
        currentTime = 0
        duration = 0
        lyrics = []
        stageArtwork = nil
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

    func replaceQueue(_ tracks: [Track], startIndex: Int, restored: PlaybackOrder? = nil) {
        radio = false
        mixRequest?.cancel()
        queue = tracks
        currentIndex = max(0, min(startIndex, tracks.count - 1))
        order = restored ?? PlaybackOrder(mode: playMode, count: tracks.count, current: currentIndex)
    }

    func play(tracks: [Track], startIndex: Int, openPlayer: Bool = false) {
        guard !tracks.isEmpty else { return }
        flushListeningSample(completed: false, skipped: true)
        replaceQueue(tracks, startIndex: startIndex)
        // Desktop selections start in the persistent transport. Only its expand
        // and lyrics commands should take the user out of their browsing context.
        #if !targetEnvironment(macCatalyst)
        if openPlayer && !isPlayerPresented {
            stageArtwork = nil
            isPlayerPresented = true
        }
        #endif
        let track = queue[currentIndex]
        startTrack(track, seekSeconds: 0, autoPlay: true)
        saveLocalQueue(positionMs: 0)
    }

    func playFromQueue(index: Int) {
        guard queue.indices.contains(index) else { return }
        flushListeningSample(completed: false, skipped: true)
        currentIndex = index
        let track = queue[index]
        startTrack(track, seekSeconds: 0, autoPlay: true)
        saveLocalQueue(positionMs: 0)
    }

    func enqueue(_ tracks: [Track], silent: Bool = false) {
        var known = Set(queue.map(\.id))
        let fresh = tracks.filter { known.insert($0.id).inserted }
        guard !fresh.isEmpty else { accountStore?.showToast("已在播放队列中"); return }
        guard queue.count + fresh.count <= 1500 else { accountStore?.showToast("队列最多容纳 1500 首"); return }
        if queue.isEmpty { play(tracks: fresh, startIndex: 0); return }
        discardPreparation()
        let indices = order.indices + Array(queue.count..<(queue.count + fresh.count))
        queue += fresh
        order = PlaybackOrder(mode: playMode, count: queue.count, current: currentIndex, saved: indices)
        saveLocalQueue(positionMs: Int64(currentTime * 1000))
        if !silent { accountStore?.showToast("已添加到队尾") }
    }

    func nextQueueTarget(for index: Int) -> Int? {
        order.targetAfterCurrent(moving: index, current: currentIndex)
    }

    func moveQueue(_ index: Int, to target: Int) {
        guard index != target, let a = order.indices.firstIndex(of: index),
              let b = order.indices.firstIndex(of: target) else { return }
        discardPreparation()
        var rows = order.indices
        rows.remove(at: a)
        rows.insert(index, at: b)
        if playMode != .shuffle {
            currentIndex = rows.firstIndex(of: currentIndex) ?? currentIndex
            queue = rows.map { queue[$0] }
        }
        order = PlaybackOrder(mode: playMode, count: queue.count, current: currentIndex, saved: rows)
        saveLocalQueue(positionMs: Int64(currentTime * 1000))
    }

    func addNext(_ track: Track) {
        if queue.isEmpty {
            play(tracks: [track], startIndex: 0)
            return
        }
        if currentTrack?.id == track.id {
            accountStore?.showToast("正在播放这首歌")
            return
        }
        if queue.count >= 1500 && !queue.contains(where: { $0.id == track.id }) {
            accountStore?.showToast("队列最多容纳 1500 首"); return
        }
        if let idx = queue.firstIndex(where: { $0.id == track.id }) {
            order.remove(at: idx)
            queue.remove(at: idx)
            if idx < currentIndex { currentIndex -= 1 }
        }
        discardPreparation()
        queue.insert(track, at: currentIndex + 1)
        order.insertAfter(currentIndex)
        consecutiveFailures = 0
        saveLocalQueue(positionMs: Int64(currentTime * 1000))
        accountStore?.showToast("已设为下一首播放")
    }

    func removeFromQueue(at index: Int) {
        guard queue.indices.contains(index), index != currentIndex else { return }
        discardPreparation()
        queue.remove(at: index)
        if index < currentIndex { currentIndex -= 1 }
        order.remove(at: index)
        consecutiveFailures = 0
        saveLocalQueue(positionMs: Int64(currentTime * 1000))
    }

    func togglePlayPause() {
        setPlaying(!showsPauseControl)
    }

    // Explicit play/pause commands are idempotent, including while resolving
    // a URL. A second play must not tear down a pending load or restart a song.
    private func setPlaying(_ play: Bool) {
        guard let track = currentTrack else { return }
        intent = play ? .play : .paused
        guard play else {
            pauseOutput()
            checkpoint(currentTime)
            return
        }
        if isLoading { beginHandoffIfNeeded() }
        if isLoading && player == nil { return }
        guard let player, player.currentItem?.status != .failed else {
            startTrack(track, seekSeconds: currentTime, autoPlay: true)
            return
        }
        if player.currentItem?.status == .unknown {
            watchBuffer(playGeneration)
            return
        }
        guard player.currentItem?.status == .readyToPlay, !isPlaying,
              player.timeControlStatus == .paused else { return }
        activateAudioSession()
        player.play()
    }

    private func pauseOutput() {
        reconnectGeneration = nil
        stallTask?.cancel()
        endBlend()
        finishHandoff()
        player?.pause()
        if player?.currentItem?.status == .readyToPlay { isLoading = false }
        isPlaying = false
        lastTickAt = nil
        updateNowPlayingInfo()
    }

    func step(_ delta: Int, fromEnded: Bool = false) {
        if fromEnded && stopAtEnd {
            sleepAfter(0)
            flushListeningSample(completed: true, skipped: false)
            setPlaying(false)
            seek(to: 0)
            return
        }
        guard let next = order.step(delta, from: currentIndex, tracks: queue, ended: fromEnded) else { return }
        let resume = shouldResume
        flushListeningSample(completed: fromEnded, skipped: !fromEnded)
        currentIndex = next
        var ready: ReadyTrack?
        if fromEnded, resume, let prep = preparation, prep.user == accountStore?.user?.id,
           prep.id == queue[next].id, let candidate = prep.ready,
           candidate.item.status == .readyToPlay, candidate.player.currentItem === candidate.item {
            ready = candidate
            preparation?.ready = nil
        }
        startTrack(queue[next], seekSeconds: 0, autoPlay: resume, ready: ready)
        extendRadio()
        saveLocalQueue(positionMs: 0)
    }

    private func handleUnavailable(autoPlay: Bool) {
        let failures = consecutiveFailures + 1
        if autoPlay, !isSwitchingQuality,
           let next = order.step(1, from: currentIndex, tracks: queue, failures: failures) {
            currentIndex = next
            startTrack(queue[next], seekSeconds: 0, autoPlay: true, failures: failures)
            saveLocalQueue(positionMs: 0)
            return
        }
        isLoading = false
        isSwitchingQuality = false
        isPlaying = false
        intent = .paused
        finishHandoff()
        statusMessage = failures > 1 ? "队列中暂无可播放的歌曲" : "这首歌暂时无法播放"
        updateNowPlayingInfo()
    }

    func seek(to seconds: Double) {
        endBlend()
        discardPreparation()
        guard currentTrack != nil,
              let clamped = pendingSeek.request(seconds, duration: duration) else { return }
        currentTime = clamped
        updateActiveLyric()
        updateNowPlayingInfo()
        checkpoint(clamped)
        applyPendingSeek()
    }

    private func applyPendingSeek() {
        guard let player, player.currentItem?.status == .readyToPlay,
              let seconds = pendingSeek.seconds else { return }
        let position = duration > 0 ? min(seconds, duration) : seconds
        let target = CMTime(seconds: position, preferredTimescale: 600)
        let generation = playGeneration
        let revision = pendingSeek.revision
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, self.playGeneration == generation,
                      self.pendingSeek.finish(revision) else { return }
                if finished { self.currentTime = position }
                self.updateActiveLyric()
                self.updateNowPlayingInfo()
            }
        }
    }

    func cycleMode() {
        radio = false
        mixRequest?.cancel()
        discardPreparation()
        order = PlaybackOrder(mode: playMode.next(), count: queue.count, current: currentIndex)
        consecutiveFailures = 0
        saveLocalQueue(positionMs: Int64(currentTime * 1000))
    }

    func switchQuality(to target: AudioQuality) {
        guard target != quality, let track = currentTrack else { return }
        if target == .original && access?.original == false {
            accountStore?.showToast("当前账号未开启无损权限")
            return
        }
        if target == .original && !originalAvailable {
            accountStore?.showToast("当前歌曲暂无无损音质")
            return
        }
        let resumeAt = currentTime
        let resume = shouldResume
        if !constrained && !offline {
            if expensive { cellularLossless = target == .original }
            else { wifiLossless = target == .original }
        }
        recoveries = 0
        quality = target
        isSwitchingQuality = true
        startTrack(track, seekSeconds: resumeAt, autoPlay: resume, preserveMetadata: true)
    }

    // The old item stops before the new URL resolves. Ask iOS for enough
    // time to bridge that silent interval when skipping with the phone locked.
    private func beginHandoffIfNeeded() {
        guard handoff == .invalid, UIApplication.shared.applicationState != .active else { return }
        let generation = playGeneration
        handoff = UIApplication.shared.beginBackgroundTask(withName: "Playback handoff") { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playGeneration == generation else { return }
                self.finishHandoff()
            }
        }
    }

    private func finishHandoff() {
        guard handoff != .invalid else { return }
        let task = handoff
        handoff = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    // MARK: - Core Loading Pipeline

    private func startTrack(
        _ track: Track,
        seekSeconds: Double,
        autoPlay: Bool,
        preserveMetadata: Bool = false,
        failures: Int = 0,
        ready: ReadyTrack? = nil
    ) {
        started = .now
        intent = autoPlay ? .play : .paused
        pendingSeek = PlaybackSeek()
        if seekSeconds > 0 { pendingSeek.request(seekSeconds, duration: 0) }
        consecutiveFailures = failures
        playGeneration += 1
        let gen = playGeneration
        finishHandoff()
        if autoPlay { beginHandoffIfNeeded() }

        currentTrack = track
        statusMessage = nil
        isLoading = true
        if !preserveMetadata {
            metadataGeneration += 1
            isSwitchingQuality = false
            currentTime = seekSeconds
            duration = Double(track.durationMs) / 1000.0
            isLoadingLyrics = true
            lyrics = []
            activeLyricIndex = -1
            sourceOffsetMs = 0
            requestedArtworkURL = nil
            if !isPlayerPresented { stageArtwork = nil }
            currentCoverImage = nil
            currentCoverURL = nil
            coverStyle = nil
            originalAvailable = false
            quality = wantsOriginal(track) ? .original : .standard
            recoveries = 0
            recordedCurrentTrack = false
            beginListeningSession(for: track)
        }

        endBlend()
        let previous = player
        profile = nil
        stopPlayer(retainOutput: ready != nil)
        updateNowPlayingInfo()

        if !preserveMetadata {
            Task {
                await loadMetadataAndLyrics(for: track)
            }
        }

        if let ready {
            discardPreparation()
            sourceOffsetMs = ready.offset
            originalAvailable = ready.originalAvailable
            profile = ready.profile
            quality = ready.lossless ? .original : .standard
            if let previous, previous !== ready.player, previous.timeControlStatus == .playing {
                beginBlend(previous, into: ready.player, seconds: ready.overlap)
            }
            mountAVPlayer(url: ready.url, gen: gen, wasOriginal: ready.lossless, track: track,
                          prepared: !ready.url.isFileURL, reuse: ready.player)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            await self.resolveAndPlay(track: track, gen: gen)
        }
    }

    private func endBlend() {
        fadeTask?.cancel()
        fadeTask = nil
        outgoing?.pause()
        outgoing = nil
        player?.volume = outputGain
    }

    private func beginBlend(_ from: AVPlayer, into to: AVPlayer, seconds: Double) {
        #if targetEnvironment(macCatalyst)
        let originalGain = macVolume > 0 ? from.volume / macVolume : 1
        #else
        let originalGain = from.volume
        let incomingGain = outputGain
        #endif
        outgoing = from
        to.volume = 0
        fadeTask = Task { [weak self] in
            let start = ContinuousClock.now
            while !Task.isCancelled {
                let elapsed = start.duration(to: .now)
                let progress = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
                if progress >= seconds || to.timeControlStatus == .paused && progress > 0.6 { break }
                if to.timeControlStatus != .playing && from.timeControlStatus == .playing {
                    try? await Task.sleep(for: .milliseconds(32))
                    continue
                }
                let (old, new) = MixTiming.levels(progress / seconds)
                #if targetEnvironment(macCatalyst)
                from.volume = old * originalGain * (self?.macVolume ?? 0)
                to.volume = new * (self?.outputGain ?? 0)
                #else
                from.volume = old * originalGain
                to.volume = new * incomingGain
                #endif
                try? await Task.sleep(for: .milliseconds(32))
            }
            if !Task.isCancelled { self?.endBlend() }
        }
    }

    private func stage(_ url: URL, offset: Int64, original: Bool, analysis: AudioProfile?) async {
        guard !Task.isCancelled, transition != .normal, let active = player as? AVQueuePlayer,
              let current = active.currentItem else { return }
        let item = AudioVault.item(url)
        item.preferredForwardBufferDuration = 6
        let target: AVQueuePlayer
        if transition == .seamless {
            guard active.canInsert(item, after: current) else { return }
            active.insert(item, after: current)
            active.actionAtItemEnd = .advance
            target = active
        } else {
            target = AVQueuePlayer(items: [item])
            target.actionAtItemEnd = .pause
        }
        var ready = ReadyTrack(player: target, item: item, url: url, offset: offset,
                               originalAvailable: original, lossless: preparation?.original == true,
                               profile: analysis, overlap: transition == .blend ? (fadeLength > 0 ? fadeLength : 4) : 3)
        if transition == .seamless {
            preparation?.ready = ready
            return
        }
        var cue = 0.0
        if transition == .auto {
            if let silence = analysis?.silenceMs, (350...8000).contains(silence) {
                cue = Double(silence - 120) / 1000
                let position = CMTime(seconds: cue, preferredTimescale: 1000)
                guard await target.seek(to: position, toleranceBefore: .zero, toleranceAfter: .zero) else { return }
            }
            if let a = profile?.tailBeat, let b = analysis?.headBeat {
                ready.overlap = MixTiming.overlap(outgoing: a, incoming: b)
            } else if let old = AudioVault.localURL(current), old.isFileURL, url.isFileURL {
                ready.overlap = await Task.detached(priority: .utility) {
                    MixTiming.overlap(outgoing: AudioVault.beat(old, tail: true), incoming: AudioVault.beat(url, tail: false))
                }.value
            }
        }
        guard !Task.isCancelled, player === active, active.currentItem === current,
              preparation != nil, !stopAtEnd else { return }
        let tail = transition == .auto ? min(5, max(0, Double(profile?.trailingMs ?? 0) / 1000)) : 0
        ready.end = duration - tail
        let targetStart = ready.end - ready.overlap
        ready.start = transition == .auto ? MixTiming.alignedStart(target: targetStart, overlap: ready.overlap,
                        outgoing: profile, incoming: analysis, cue: cue) : targetStart
        preparation?.ready = ready
        guard ready.start > currentTime, ready.start.isFinite, duration > ready.overlap * 2 else { return }
        let generation = playGeneration
        let marker = NSValue(time: CMTime(seconds: ready.start, preferredTimescale: 1000))
        mixBoundary = active.addBoundaryTimeObserver(forTimes: [marker], queue: .main) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playGeneration == generation,
                      let seconds = self.player?.currentTime().seconds else { return }
                _ = self.beginTransition(at: seconds)
            }
        }
    }

    private func beginTransition(at seconds: Double) -> Bool {
        guard let ready = preparation?.ready, ready.player !== player,
              !stopAtEnd, shouldResume, isPlaying, pendingSeek.seconds == nil, seconds.isFinite,
              seconds >= ready.start - 0.005, seconds < ready.end,
              duration > 2 * ready.overlap, ready.item.status == .readyToPlay,
              ready.item.isPlaybackLikelyToKeepUp || ready.item.isPlaybackBufferFull || ready.url.isFileURL
        else { return false }
        preparation?.ready?.overlap = max(0.1, ready.end - seconds)
        step(1, fromEnded: true)
        return true
    }

    private func removeMixBoundary() {
        if let mixBoundary { player?.removeTimeObserver(mixBoundary) }
        mixBoundary = nil
    }

    private func discardPreparation() {
        removeMixBoundary()
        if let ready = preparation?.ready, ready.player === player, ready.player.currentItem !== ready.item {
            ready.player.actionAtItemEnd = .pause
            if ready.player.items().contains(where: { $0 === ready.item }) { ready.player.remove(ready.item) }
        }
        prepareTask?.cancel()
        prepareTask = nil
        preparation = nil
    }

    // Normal mode resolves only the manifest. Other modes may buffer the next track.
    private func prepareNextIfNeeded() {
        guard !stopAtEnd else { return }
        let remaining = duration - currentTime
        if remaining > 15, preparation != nil { discardPreparation() }
        guard remaining > 0, remaining <= 15, shouldResume, isPlaying,
              let user = accountStore?.user?.id else { return }
        if let preparation, preparation.started.duration(to: .now) < .seconds(25) { return }
        discardPreparation()
        guard let index = order.predictableNext(from: currentIndex), queue.indices.contains(index) else { return }
        let next = queue[index]
        guard next.id != currentTrack?.id else { return }
        let original = wantsOriginal(next)
        let owner = offlineOwner
        preparation = Preparation(id: next.id, user: user, original: original)
        prepareTask = Task(priority: .utility) { [weak self, api] in
            if !original, self?.canReadDownloads == true, self?.unreadable.contains(next.id) == false, let owner, let (entry, file) = await OfflineLibrary.shared.local(owner, next.id) {
                if !Task.isCancelled { await self?.stage(file, offset: entry.offset, original: entry.originalAvailable, analysis: entry.analysis) }
                return
            }
            guard !Task.isCancelled, let result = try? await api.fetchPlayback(source: next.source, trackId: next.trackId,
                                                          originalQuality: original),
                  !Task.isCancelled, result.status == "full", result.audioTicket?.isEmpty == false else { return }
            self?.preparation?.response = result
            guard self?.transition != .normal else { return }
            let track = result.track ?? next
            let cached = original ? nil : await AudioCacheManager.shared.cachedFileURL(userId: user, trackKey: track.id, streamId: result.streamId)
            guard !Task.isCancelled, let url = cached ?? (try? api.audioURL(track: track, streamId: result.streamId,
                ticket: result.audioTicket, originalQuality: original)) else { return }
            await self?.stage(url, offset: result.lyricOffsetMs ?? 0, original: result.originalAvailable ?? false, analysis: original ? nil : result.analysis)
        }
    }

    private func takePreparation(for track: Track) -> PlaybackResponse? {
        defer { discardPreparation() }
        guard let preparation, preparation.id == track.id, preparation.user == accountStore?.user?.id,
              preparation.original == (quality == .original),
              preparation.started.duration(to: .now) < .seconds(25) else { return nil }
        return preparation.response
    }

    private func resolveAndPlay(track: Track, gen: Int) async {
        guard gen == playGeneration else { return }
        var wantOriginal = (quality == .original)
        do {
            if !wantOriginal, canReadDownloads, !unreadable.contains(track.id), let owner = offlineOwner,
               let (entry, file) = await OfflineLibrary.shared.local(owner, track.id) {
                guard gen == playGeneration, owner == offlineOwner else { return }
                discardPreparation()
                profile = entry.analysis
                sourceOffsetMs = entry.offset
                originalAvailable = entry.originalAvailable
                mountAVPlayer(url: file, gen: gen, wasOriginal: false, track: track, prepared: false)
                return
            }
            guard gen == playGeneration else { return }
            let prepared = takePreparation(for: track)
            var response: PlaybackResponse
            if let prepared {
                response = prepared
            } else {
                response = try await api.fetchPlayback(source: track.source, trackId: track.trackId, originalQuality: wantOriginal)
            }
            guard gen == playGeneration else { return }

            if response.status == "unavailable", wantOriginal {
                quality = .standard
                wantOriginal = false
                accountStore?.showToast("无损音质暂不可用，已切回标准音质")
                response = try await api.fetchPlayback(source: track.source, trackId: track.trackId, originalQuality: false)
                guard gen == playGeneration else { return }
            }
            if response.status == "unavailable" {
                response = try await api.fetchFallback(source: track.source, trackId: track.trackId)
            }

            guard gen == playGeneration else { return }
            guard response.status != "unavailable" else {
                handleUnavailable(autoPlay: shouldResume)
                return
            }

            if let ms = response.durationMs, ms > 0 {
                duration = Double(ms) / 1000.0
            }
            profile = wantOriginal ? nil : response.analysis
            sourceOffsetMs = response.lyricOffsetMs ?? 0
            updateActiveLyric()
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

            var playbackURL = remoteURL
            var writer: (@Sendable (Data) async -> Void)?
            if !wantOriginal, let user = accountStore?.user?.id {
                let cache = AudioCacheManager.shared
                if let file = await cache.cachedFileURL(userId: user, trackKey: targetTrack.id, streamId: response.streamId) {
                    playbackURL = file
                } else if recoveries == 0, response.status == "full", response.streamId?.isEmpty == false {
                    writer = await cache.writer(userId: user, trackKey: targetTrack.id, streamId: response.streamId)
                }
            }
            guard gen == playGeneration else { return }
            mountAVPlayer(url: playbackURL, gen: gen, wasOriginal: wantOriginal, track: track,
                          prepared: prepared != nil, writer: writer)
        } catch {
            guard gen == playGeneration else { return }
            if offline, recordedCurrentTrack, recoverPlayback(gen) { return }
            if wantOriginal && !Task.isCancelled {
                quality = .standard
                note("无损请求失败，重试标准音质")
                await resolveAndPlay(track: track, gen: gen)
                return
            }
            note("播放请求失败")
            isLoading = false
            isSwitchingQuality = false
            isPlaying = false
            intent = .paused
            finishHandoff()
            statusMessage = error.localizedDescription
            updateNowPlayingInfo()
        }
    }

    // Keep the queue, listening session, lyrics and the latest user seek.
    // A fresh ticket also gives a failed custom loader a native fallback.
    @discardableResult
    private func recoverPlayback(_ gen: Int) -> Bool {
        guard gen == playGeneration, shouldResume, let track = currentTrack, recoveries < 2 else { return false }
        if offline {
            reconnectGeneration = gen
            isPlaying = false
            isLoading = true
            lastTickAt = nil
            updateNowPlayingInfo()
            return true
        }
        recoveries += 1
        let position = pendingSeek.seconds ?? currentTime
        note("网络播放恢复 · 第\(recoveries)次")
        discardPreparation()
        startTrack(track, seekSeconds: position, autoPlay: true, preserveMetadata: true)
        return true
    }

    private func watchBuffer(_ gen: Int) {
        stallTask?.cancel()
        stallTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            guard let self, !Task.isCancelled, gen == self.playGeneration, self.shouldResume,
                  self.player?.timeControlStatus == .waitingToPlayAtSpecifiedRate ||
                  self.player?.currentItem?.status == .unknown else { return }
            if !self.recoverPlayback(gen) {
                self.setPlaying(false)
                self.isLoading = false
                self.statusMessage = "网络不稳定，点播放继续"
            }
        }
    }

    private func mountAVPlayer(url: URL, gen: Int, wasOriginal: Bool, track: Track, prepared: Bool, reuse: AVQueuePlayer? = nil,
                               writer: (@Sendable (Data) async -> Void)? = nil) {
        let item = reuse?.currentItem ?? writer.map { PlaybackStream.item(url, writer: $0) } ?? AudioVault.item(url)
        if !url.isFileURL {
            item.preferredForwardBufferDuration = constrained ? 10 : (expensive ? 30 : 18)
        }
        let avPlayer = reuse ?? AVQueuePlayer(items: [item])
        avPlayer.actionAtItemEnd = .pause
        avPlayer.automaticallyWaitsToMinimizeStalling = true
        self.player = avPlayer
        if outgoing == nil { avPlayer.volume = outputGain }
        if reuse == nil, transition == .auto, pendingSeek.seconds == nil, let silence = profile?.silenceMs,
           (350...8000).contains(silence), currentTime < 0.2 {
            pendingSeek.request(Double(silence - 120) / 1000, duration: duration)
        }
        rebuildLyricObserver()

        itemStatusObserver = observePlayerItemStatus(item) { [weak self] status, itemSeconds, errMessage in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                switch status {
                case .readyToPlay:
                    if self.player?.timeControlStatus != .waitingToPlayAtSpecifiedRate {
                        self.stallTask?.cancel()
                    }
                    if itemSeconds.isFinite && itemSeconds > 0 {
                        self.duration = itemSeconds
                    }
                    if let active = self.player?.currentItem { self.applyTone(active) }
                    self.applyPendingSeek()
                    self.isLoading = false
                    self.isSwitchingQuality = false
                    if self.shouldResume {
                        self.activateAudioSession()
                        self.player?.play()
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    if url.isFileURL && url.lastPathComponent == "audio.qna" {
                        if !self.offline, self.unreadable.insert(track.id).inserted {
                            self.note("离线文件读取失败，改用在线音源")
                            self.accountStore?.showToast("离线文件不可用，已尝试在线播放")
                            self.startTrack(track, seekSeconds: self.currentTime, autoPlay: self.shouldResume, preserveMetadata: true)
                            return
                        }
                        self.isLoading = false
                        self.isSwitchingQuality = false
                        self.isPlaying = false
                        self.intent = .paused
                        self.finishHandoff()
                        self.statusMessage = "离线文件无法读取，请在音乐库删除后重新下载"
                        self.updateNowPlayingInfo()
                    } else if url.isFileURL {
                        // A corrupt or evicted transient cache entry must not
                        // trap repeated starts on the same unreadable file.
                        await AudioCacheManager.shared.removeCached(url)
                        guard gen == self.playGeneration else { return }
                        self.discardPreparation()
                        self.startTrack(track, seekSeconds: self.currentTime, autoPlay: self.shouldResume, preserveMetadata: true)
                    } else if (self.offline || !wasOriginal) && self.recoverPlayback(gen) {
                        return
                    } else if prepared {
                        // A server-side replacement may invalidate even a fresh ticket.
                        self.discardPreparation()
                        self.startTrack(track, seekSeconds: self.currentTime, autoPlay: self.shouldResume, preserveMetadata: true)
                    } else if wasOriginal {
                        self.quality = .standard
                        self.isSwitchingQuality = false
                        self.accountStore?.showToast("无损播放失败，已回退标准音质")
                        self.startTrack(track, seekSeconds: self.currentTime, autoPlay: self.shouldResume, preserveMetadata: true)
                    } else {
                        self.isLoading = false
                        self.isSwitchingQuality = false
                        self.isPlaying = false
                        self.intent = .paused
                        self.finishHandoff()
                        self.statusMessage = errMessage ?? "音频加载失败"
                        self.updateNowPlayingInfo()
                    }
                default:
                    break
                }
            }
        }

        itemTimeControlObserver = observePlayerTimeControl(avPlayer) { [weak self] controlStatus in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                guard self.player?.timeControlStatus == controlStatus else { return }
                if controlStatus != .paused || self.player?.currentItem?.status != .unknown {
                    self.stallTask?.cancel()
                }
                switch controlStatus {
                case .playing:
                    guard self.shouldResume else { self.player?.pause(); return }
                    self.reconnectGeneration = nil
                    self.finishHandoff()
                    self.consecutiveFailures = 0
                    if !self.recordedCurrentTrack {
                        let elapsed = self.started.duration(to: .now).components
                        let ms = elapsed.seconds * 1000 + elapsed.attoseconds / 1_000_000_000_000_000
                        self.note("\(self.networkLabel) · \(self.quality.label) · 起播 \(ms) ms")
                        self.recordedCurrentTrack = true
                        Task { await self.accountStore?.recordRecent(track) }
                    }
                    self.isPlaying = true
                    self.isLoading = false
                    if self.lastTickAt == nil { self.lastTickAt = Date() }
                    self.updateNowPlayingInfo()
                case .waitingToPlayAtSpecifiedRate:
                    if !url.isFileURL && self.shouldResume { self.watchBuffer(gen) }
                    self.isLoading = true
                    self.isPlaying = false
                    self.lastTickAt = nil
                    self.updateNowPlayingInfo()
                case .paused:
                    self.isPlaying = false
                    self.lastTickAt = nil
                    self.updateNowPlayingInfo()
                @unknown default:
                    break
                }
            }
        }

        if !url.isFileURL {
            if shouldResume && item.status == .unknown { watchBuffer(gen) }
            failedEndObserver = addNonisolatedNotificationObserver(name: .AVPlayerItemFailedToPlayToEndTime, object: item) { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.playGeneration == gen, self.shouldResume else { return }
                    if !self.recoverPlayback(gen) {
                        self.setPlaying(false)
                        self.isLoading = false
                        self.statusMessage = "连接中断，点播放继续"
                    }
                }
            }
        }
        endObserver = addNonisolatedNotificationObserver(name: .AVPlayerItemDidPlayToEndTime, object: item) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                guard self.shouldResume else { return }
                self.step(1, fromEnded: true)
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = addNonisolatedPeriodicTimeObserver(to: avPlayer, interval: interval) { [weak self] sec in
            Task { @MainActor [weak self] in
                guard let self, gen == self.playGeneration else { return }
                if sec.isFinite && sec >= 0 && self.pendingSeek.seconds == nil {
                    self.currentTime = sec
                    self.updateLyricFromClock()
                    self.prepareNextIfNeeded()
                    // If buffering delayed the boundary, use the remaining fade window.
                    if self.beginTransition(at: sec) { return }
                    self.accumulateListeningTime()
                    if Date().timeIntervalSince(self.lastProgressSyncAt) >= 12 {
                        self.lastProgressSyncAt = Date()
                        self.checkpoint(sec)
                    }
                }
            }
        }
    }

    private func stopPlayer(retainOutput: Bool = false) {
        reconnectGeneration = nil
        removeMixBoundary()
        if !retainOutput {
            endBlend()
            // Keep only a completed manifest for the incoming track.
            if preparation?.id != currentTrack?.id {
                discardPreparation()
            } else {
                prepareTask?.cancel()
                preparation?.ready = nil
            }
        }
        stallTask?.cancel()
        stallTask = nil
        if let failedEndObserver { NotificationCenter.default.removeObserver(failedEndObserver) }
        failedEndObserver = nil
        if let observer = timeObserver, let player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        if let lyricObserver { player?.removeTimeObserver(lyricObserver) }
        lyricObserver = nil
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil
        itemTimeControlObserver?.invalidate()
        itemTimeControlObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        if !retainOutput {
            player?.pause()
            (player as? AVQueuePlayer)?.removeAllItems()
        }
        player = nil
        isPlaying = false
        lastTickAt = nil
    }

    // MARK: - Metadata & Lyrics

    private func loadMetadataAndLyrics(for track: Track) async {
        guard currentTrack?.id == track.id else { return }
        let generation = metadataGeneration
        isLoadingLyrics = true

        if let owner = offlineOwner, await OfflineLibrary.shared.local(owner, track.id) != nil {
            let (stored, data) = await OfflineLibrary.shared.media(owner, track.id)
            guard generation == metadataGeneration, owner == offlineOwner else { return }
            if let data, let image = UIImage(data: data) {
                currentCoverImage = image
                stageArtwork = image
                currentCoverURL = track.resolvedCoverURL
                updateNowPlayingInfo()
            }
            lyrics = stored
            isLoadingLyrics = false
            rebuildLyricObserver()
            updateLyricFromClock()
            if !stored.isEmpty && data != nil { return }
        }
        guard generation == metadataGeneration else { return }
        async let detailTask = try? api.fetchTrackDetail(source: track.source, trackId: track.trackId)
        async let lyricsTask = try? api.fetchLyrics(source: track.source, trackId: track.trackId)

        let initialURL = track.resolvedCoverURL
        if let url = initialURL, let thumb = track.thumbnailCoverURL,
           let preview = ArtworkStore.shared.cachedImage(url) ?? ArtworkStore.shared.cachedImage(thumb) {
            currentCoverImage = preview
            if stageArtwork == nil { stageArtwork = preview }
        }
        // Run independently of lyrics. Keep the previous stage until a decoded
        // replacement, or a definitive failure of both artwork sources.
        let artwork = Task { @MainActor [weak self] in
            guard let url = initialURL else { return }
            await self?.loadArtworkForNowPlaying(url: url, trackId: track.id, generation: generation)
        }

        let (detail, loadedLyrics) = await (detailTask, lyricsTask)
        guard currentTrack?.id == track.id, generation == metadataGeneration else { return }

        coverStyle = detail?.coverStyle
        if let loadedLyrics {
            lyrics = filterDisplayLyrics(loadedLyrics, title: track.title, artist: track.artist)
            rebuildLyricObserver()
            updateLyricFromClock()
        }

        isLoadingLyrics = false
        await artwork.value
        guard generation == metadataGeneration, currentTrack?.id == track.id else { return }
        if let detailCover = detail?.track.resolvedCoverURL, detailCover != initialURL {
            await loadArtworkForNowPlaying(url: detailCover, trackId: track.id, generation: generation)
        }
        guard generation == metadataGeneration, currentTrack?.id == track.id else { return }
        stageArtwork = currentCoverImage
    }

    var lyricClock: Double {
        let time = player?.currentTime().seconds ?? currentTime
        return ((time.isFinite && pendingSeek.seconds == nil) ? time : currentTime) * 1000 + Double(lyricOffsetMs)
    }

    func lyricLine(at seconds: Double) -> LyricLine? {
        let index = LyricTimeline.index(in: lyrics, at: seconds, offsetMs: lyricOffsetMs)
        return lyrics.indices.contains(index) ? lyrics[index] : nil
    }

    func seekToLyric(_ line: LyricLine) {
        seek(to: LyricTimeline.playbackTime(for: line, offsetMs: lyricOffsetMs))
    }

    // Use media boundaries for cues between progress ticks. The periodic
    // observer still catches seeks and any boundary missed during buffering.
    private func rebuildLyricObserver() {
        guard let player else { return }
        if let lyricObserver { player.removeTimeObserver(lyricObserver) }
        lyricObserver = nil
        let times = LyricTimeline.boundaries(in: lyrics, offsetMs: lyricOffsetMs)
        guard !times.isEmpty else { return }
        let generation = playGeneration
        let values = times.map { NSValue(time: CMTime(value: $0, timescale: 1000)) }
        lyricObserver = player.addBoundaryTimeObserver(forTimes: values, queue: .main) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.playGeneration == generation else { return }
                self.updateLyricFromClock()
            }
        }
    }

    private func updateLyricFromClock() {
        guard pendingSeek.seconds == nil, let seconds = player?.currentTime().seconds,
              seconds.isFinite, seconds >= 0 else {
            updateActiveLyric()
            return
        }
        updateActiveLyric(at: seconds)
    }

    private func updateActiveLyric(at seconds: Double? = nil) {
        let match = LyricTimeline.index(in: lyrics, at: seconds ?? currentTime, offsetMs: lyricOffsetMs)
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
                        self.intent.interrupt()
                        self.pauseOutput()
                    case .ended:
                        let allowed = AVAudioSession.InterruptionOptions(rawValue: rawOptions).contains(.shouldResume)
                        if self.intent.resumeAfterInterruption(permitted: allowed) {
                            self.setPlaying(true)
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
                        self.setPlaying(false)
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
                guard self.updatingFavorites[track.id] == nil else { return }
                self.updatingFavorites[track.id] = saved
                command.isActive = saved
                command.isEnabled = false
                await account.setFavorite(track, saved: saved)
                // Re-read the current track in case the queue advanced during the request.
                self.updatingFavorites[track.id] = nil
                self.syncRemoteFavorite()
            }
        }
        // Queue all transport events on the same serial executor. Fast
        // skip → pause → seek must keep the order sent by Control Center.
        addNonisolatedRemoteTarget(center.playCommand) { [weak self] in self?.setPlaying(true) }
        addNonisolatedRemoteTarget(center.pauseCommand) { [weak self] in self?.setPlaying(false) }
        addNonisolatedRemoteTarget(center.togglePlayPauseCommand) { [weak self] in self?.togglePlayPause() }
        syncRemoteNavigation()
        addNonisolatedRemoteTarget(center.nextTrackCommand) { [weak self] in self?.step(1) }
        addNonisolatedRemoteTarget(center.previousTrackCommand) { [weak self] in self?.step(-1) }
        addNonisolatedPositionTarget(center.changePlaybackPositionCommand) { [weak self] pos in
            self?.seek(to: pos)
        }
    }

    private func syncRemoteFavorite() {
        let command = MPRemoteCommandCenter.shared().likeCommand
        guard let currentTrack, let accountStore, accountStore.isSignedIn else {
            command.isEnabled = false
            command.isActive = false
            return
        }
        if let desired = updatingFavorites[currentTrack.id] {
            command.isActive = desired
            command.isEnabled = false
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
            MPNowPlayingInfoPropertyExternalContentIdentifier: track.id,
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

    private func loadArtworkForNowPlaying(url: URL, trackId: String, generation: Int) async {
        guard generation == metadataGeneration, currentTrack?.id == trackId else { return }
        requestedArtworkURL = url
        guard let image = await ArtworkStore.shared.image(url),
              generation == metadataGeneration, currentTrack?.id == trackId, requestedArtworkURL == url else { return }
        stageArtwork = image
        currentCoverImage = image
        currentCoverURL = url
        updateNowPlayingInfo()
    }

    // MARK: - Helpers

    private func syncRemoteNavigation() {
        let center = MPRemoteCommandCenter.shared()
        let active = currentTrack != nil
        center.playCommand.isEnabled = active
        center.pauseCommand.isEnabled = active
        center.togglePlayPauseCommand.isEnabled = active
        center.changePlaybackPositionCommand.isEnabled = active
        center.previousTrackCommand.isEnabled = canGoBack
        center.nextTrackCommand.isEnabled = canGoForward
    }

    private func checkpoint(_ seconds: Double) {
        guard !listChanged, queue.indices.contains(currentIndex), seconds.isFinite else { return }
        diskQueue.checkpoint(Int64(max(0, seconds) * 1000), revision: listRevision, index: currentIndex)
    }

    private func snapshot(_ ms: Int64) -> QueueSectionData {
        QueueSectionData(tracks: queue, index: currentIndex, positionMs: max(0, ms),
                         mode: playMode.rawValue, order: order.savedOrder)
    }

    private func saveLocalQueue(positionMs: Int64) {
        syncRemoteNavigation()
        editGeneration += 1
        guard !queue.isEmpty, let owner = offlineOwner else { return }
        if listChanged { listRevision = UUID() }
        diskQueue.save(snapshot(positionMs), owner: owner, revision: listRevision, listChanged: listChanged)
        listChanged = false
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
    item.observe(\.status, options: [.initial, .new]) { observed, _ in
        onChange(observed.status, observed.duration.seconds, observed.error?.localizedDescription)
    }
}

private func observePlayerTimeControl(
    _ player: AVPlayer,
    onChange: @escaping @Sendable (AVPlayer.TimeControlStatus) -> Void
) -> NSKeyValueObservation {
    player.observe(\.timeControlStatus, options: [.initial, .new]) { observed, _ in
        onChange(observed.timeControlStatus)
    }
}

private func addNonisolatedRemoteTarget(
    _ command: MPRemoteCommand,
    handler: @escaping @MainActor @Sendable () -> Void
) {
    command.addTarget { _ in
        DispatchQueue.main.async { handler() }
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
    handler: @escaping @MainActor @Sendable (TimeInterval) -> Void
) {
    command.addTarget { event in
        guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent,
              positionEvent.positionTime.isFinite else { return .commandFailed }
        let position = positionEvent.positionTime
        DispatchQueue.main.async { handler(position) }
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

extension PlaybackEngine {
    func handleDevices() async {
        #if targetEnvironment(macCatalyst)
        let kind = "Mac"
        #else
        let kind = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
        var nextCheck = Date.distantPast
        while !Task.isCancelled, let token = api.token {
            if Date() >= nextCheck {
                let refreshed = await verifyAccess()
                nextCheck = Date().addingTimeInterval(refreshed ? 3600 : 60)
                guard !Task.isCancelled && token == api.token else { return }
            }
            let generation = playGeneration
            let pulse = DevicePulse(trackKey: currentTrack?.id ?? "", positionMs: Int64(currentTime * 1000),
                                    kind: kind, title: String((currentTrack?.title ?? "").prefix(100)), playing: isPlaying)
            do {
                let result: DeviceResponse = try await api.send(path: "/api/account/devices", method: "POST", body: pulse)
                guard !Task.isCancelled, token == api.token else { return }
                guard generation == playGeneration else { continue }
                if result.command.hasPrefix("offer:") {
                    await offerQueue(String(result.command.dropFirst(6)), generation: generation)
                    continue
                }
                switch result.command {
                case "play": setPlaying(true)
                case "pause": setPlaying(false)
                case "next": step(1)
                case "previous": step(-1)
                default: break
                }
                if result.waited == true || !result.command.isEmpty { continue }
            } catch APIError.http(status: 401, message: _, code: _) {
                if api.token == token { try? await accountStore?.refreshState(force: true) }
                return
            } catch {
                try? await Task.sleep(for: .seconds(12))
            }
            try? await Task.sleep(for: .seconds(isPlaying ? 4 : 9))
        }
    }
}

extension PlaybackEngine {
    func startMix(_ mode: String, seed: Track? = nil, onStarted: (@MainActor () -> Void)? = nil) {
        let generation = playGeneration
        mixRequest?.cancel()
        mixRequest = Task { [weak self] in
            guard let self, let token = api.token else { return }
            do {
                let result = try await fetchMix(mode, seed: seed)
                guard !Task.isCancelled, token == api.token, generation == playGeneration else { return }
                guard !result.isEmpty else { accountStore?.showToast("没有符合偏好的歌曲"); return }
                if mode == "related" {
                    enqueue(result)
                    return
                }
                play(tracks: result, startIndex: 0, openPlayer: true)
                onStarted?()
                if mode == "radio" {
                    order = PlaybackOrder(mode: .order, count: result.count)
                    radio = true
                    saveLocalQueue(positionMs: 0)
                }
            } catch { if !Task.isCancelled { accountStore?.showToast("暂时无法获取推荐") } }
        }
    }

    private func fetchMix(_ mode: String, seed: Track? = nil) async throws -> [Track] {
        var query = [URLQueryItem(name: "mix", value: mode)]
        if let seed { query.append(URLQueryItem(name: "track", value: seed.trackId)) }
        let home: HomeResponse = try await api.send(path: "/api/account/home", query: query)
        let filters = accountStore?.discovery ?? DiscoveryFilters()
        return home.tracks.filter { filters.allows($0) }
    }

    private func extendRadio() {
        guard radio, queue.count - currentIndex <= 4 else { return }
        mixRequest?.cancel()
        mixRequest = Task { [weak self] in
            guard let self, let token = api.token else { return }
            do {
                let result = try await fetchMix("radio")
                guard !Task.isCancelled, radio, token == api.token else { return }
                if currentIndex > 150 {
                    let count = currentIndex - 80
                    queue.removeFirst(count)
                    currentIndex -= count
                    order = PlaybackOrder(mode: .order, count: queue.count)
                }
                let known = Set(queue.map(\.id))
                let new = result.filter { !known.contains($0.id) }
                if !new.isEmpty { enqueue(new, silent: true) }
            } catch { if !Task.isCancelled { note("漫游续播请求失败") } }
        }
    }
}

extension PlaybackEngine {
    private func transfer(_ request: TransferRequest) async throws -> TransferResponse {
        try await api.send(path: "/api/account/devices/transfer", method: "POST", body: request)
    }

    private func offerQueue(_ id: String, generation: Int) async {
        guard let token = api.token, isPlaying, !transferring,
              let offer = QueueOffer(snapshot(Int64(currentTime * 1000))) else {
            _ = try? await transfer(TransferRequest(action: "abort", id: id))
            return
        }
        let edit = editGeneration
        var paused = false
        do {
            _ = try await transfer(TransferRequest(action: "offer", id: id, queue: offer))
            guard generation == playGeneration, edit == editGeneration, api.token == token,
                  !Task.isCancelled, isPlaying else { throw CancellationError() }
            setPlaying(false)
            paused = true
            _ = try await transfer(TransferRequest(action: "paused", id: id, positionMs: Int64(currentTime * 1000)))
        } catch {
            guard api.token == token else { return }
            if paused, generation == playGeneration, !shouldResume, !Task.isCancelled { setPlaying(true) }
            _ = try? await transfer(TransferRequest(action: "abort", id: id))
        }
    }

    private func useQueue(_ q: QueueSectionData, ms: Int64, ready: ReadyTrack? = nil, play: Bool = true) {
        flushListeningSample(completed: false, skipped: false)
        discardPreparation()
        if ready != nil { player?.pause() }
        replaceQueue(q.tracks, startIndex: q.index, restored: q.playbackOrder)
        startTrack(queue[currentIndex], seekSeconds: Double(ms) / 1000, autoPlay: play, ready: ready)
        saveLocalQueue(positionMs: ms)
    }

    func undoTransfer() {
        guard let q = previousQueue, !transferring else { return }
        previousQueue = nil
        useQueue(q, ms: q.positionMs, play: false)
    }

    func receiveQueue(from device: ListeningDevice) async throws {
        guard !transferring, let key = device.trackKey, let token = api.token else { throw CancellationError() }
        transferring = true
        defer { transferring = false }
        let generation = playGeneration
        let edit = editGeneration
        let response = try await transfer(TransferRequest(action: "begin", device: device.id, key: key))
        guard let id = response.id else { throw CancellationError() }
        var rollback: QueueSectionData?
        var started: Int?
        let wasPlaying = showsPauseControl
        do {
            guard let q = response.queue, q.tracks.count <= 1500, q.tracks.indices.contains(q.index),
                  q.tracks[q.index].id == key, token == api.token else { throw CancellationError() }
            let track = q.tracks[q.index]
            let original = wantsOriginal(track)
            let manifest = try await api.fetchPlayback(source: track.source, trackId: track.trackId, originalQuality: original)
            guard manifest.status == "full", let ticket = manifest.audioTicket, !ticket.isEmpty else {
                throw APIError.http(status: 409, message: "本机暂时无法播放该曲目", code: nil)
            }
            let url = try api.audioURL(track: track, streamId: manifest.streamId, ticket: ticket, originalQuality: original)
            let item = AudioVault.item(url)
            item.preferredForwardBufferDuration = 5
            let target = AVQueuePlayer(items: [item])
            let deadline = ContinuousClock.now.advanced(by: .seconds(7))
            while item.status == .unknown && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(80))
            }
            guard item.status == .readyToPlay, generation == playGeneration, edit == editGeneration,
                  token == api.token, !Task.isCancelled else { throw CancellationError() }
            let ready = ReadyTrack(player: target, item: item, url: url, offset: manifest.lyricOffsetMs ?? 0,
                                   originalAvailable: manifest.originalAvailable ?? original, lossless: original,
                                   profile: original ? nil : manifest.analysis, overlap: 0)
            let result = try await transfer(TransferRequest(action: "ready", id: id))
            guard let ms = result.positionMs, generation == playGeneration, edit == editGeneration,
                  token == api.token, !Task.isCancelled else { throw CancellationError() }
            if !queue.isEmpty { rollback = snapshot(Int64(currentTime * 1000)) }
            useQueue(q, ms: ms, ready: ready)
            started = playGeneration
            let limit = ContinuousClock.now.advanced(by: .seconds(6))
            while started == playGeneration && target.timeControlStatus != .playing && ContinuousClock.now < limit {
                try await Task.sleep(for: .milliseconds(80))
            }
            guard token == api.token, started == playGeneration, target.timeControlStatus == .playing else { throw CancellationError() }
            _ = try await transfer(TransferRequest(action: "done", id: id))
            if token == api.token { previousQueue = rollback }
        } catch {
            if token == api.token {
                if started == playGeneration {
                    if let rollback { useQueue(rollback, ms: rollback.positionMs, play: wasPlaying) }
                    else { setPlaying(false) }
                }
                _ = try? await transfer(TransferRequest(action: "abort", id: id))
            }
            throw error
        }
    }
}
