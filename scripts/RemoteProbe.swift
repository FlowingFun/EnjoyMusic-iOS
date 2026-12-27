// Appended to PlaybackEngine in the disposable simulator copy only.
extension PlaybackEngine {
    func checkSystemPlayback() async {
        let log = URL.documentsDirectory.appending(path: "remote-checks.txt")
        func check(_ condition: Bool, _ label: String) {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            try? (text + (condition ? "PASS " : "FAIL ") + label + "\n").write(to: log, atomically: true, encoding: .utf8)
        }
        configureRemoteCommands()
        let center = MPRemoteCommandCenter.shared()
        let info = MPNowPlayingInfoCenter.default()
        updateNowPlayingInfo()
        check(center.nextTrackCommand.isEnabled && center.previousTrackCommand.isEnabled, "loop navigation")
        cycleMode()
        check(!center.previousTrackCommand.isEnabled && center.nextTrackCommand.isEnabled, "first boundary")
        step(1)
        check(!shouldResume && currentIndex == 1, "skip while paused")
        setPlaying(true)
        step(1)
        step(-1)
        let generation = playGeneration
        check(currentIndex == 1 && shouldResume, "rapid next previous")
        setPlaying(true)
        check(playGeneration == generation, "idempotent play during loading")
        setPlaying(false)
        seek(to: 2)
        seek(to: 7.25)
        check(!shouldResume && pendingSeek.seconds == 7.25, "pause and seek before ready")
        for _ in 0..<160 {
            if player?.currentItem?.status == .readyToPlay && pendingSeek.seconds == nil { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        check(player?.rate == 0 && !isPlaying, "ready remains paused")
        check(abs((player?.currentTime().seconds ?? 0) - 7.25) < 0.15, "AVPlayer position 7.25")
        check((info.nowPlayingInfo?[MPMediaItemPropertyTitle] as? String) == currentTrack?.title, "system title")
        check((info.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double) == 0, "paused rate")
        check(abs((info.nowPlayingInfo?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? Double ?? 0) - 7.25) < 0.15, "system elapsed")
        setPlaying(true)
        for _ in 0..<90 {
            if isPlaying { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        check(isPlaying && (info.nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackRate] as? Double) == 1, "playing rate")
        setPlaying(false)
        resetOnLogout()
        check(!center.playCommand.isEnabled && !center.nextTrackCommand.isEnabled && info.nowPlayingInfo == nil, "logout")
        try? Data().write(to: URL.documentsDirectory.appending(path: "passed-remote"))
    }
}
