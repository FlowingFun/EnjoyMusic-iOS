import Foundation

@main
enum PlaybackOrderTests {
    static func track(_ id: Int) -> Track {
        Track(source: "local", trackId: String(id), title: "Track", artist: "Artist",
              artists: nil, album: "", albumId: nil, coverUrl: nil, coverUrlLarge: nil,
              durationMs: 180000, rank: nil, catalog: nil)
    }

    static func main() async throws {
        var media = PlaybackBytes()
        precondition(!media.accept("bytes 0-3/999999999", start: 0, end: nil))
        precondition(media.accept("bytes 0-9/10", start: 0, end: nil))
        precondition(media.append(Data([0, 1, 2]), at: 0))
        precondition(media.accept("bytes 7-9/10", start: 7, end: nil))
        precondition(media.append(Data([7, 8, 9]), at: 7))
        precondition(media.available(1, through: 9) == 1..<3 && !media.complete)
        precondition(media.nextBoundary(3) == 7)
        precondition(!media.accept("bytes 3-6/11", start: 3, end: 7))
        precondition(!media.accept("bytes 0-6/10", start: 3, end: 7))
        precondition(media.accept("bytes 3-6/10", start: 3, end: 7))
        precondition(media.append(Data([3, 4, 5, 6]), at: 3))
        precondition(!media.append(Data([10]), at: 10))
        precondition(media.complete && media.bytes == Data(0...9))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let local = LocalQueue(folder: folder)
        let revision = UUID()
        let all = (0..<1500).map(track)
        let q = QueueSectionData(tracks: all, index: 7, positionMs: 7000, mode: "shuffle", order: Array(all.indices.reversed()))
        local.save(q, owner: "one", revision: revision, listChanged: true)
        local.checkpoint(12100, revision: revision, index: 7)
        let loaded = await local.restore(owner: "one")
        precondition(loaded?.0.positionMs == 12100 && loaded?.0.order == q.order && loaded?.0.tracks == all)
        let other = await local.restore(owner: "two")
        precondition(other == nil)
        local.checkpoint(99000, revision: UUID(), index: 7)
        let staleQueue = await local.restore(owner: "one")
        precondition(staleQueue?.0.positionMs == 7000)
        let payload = try JSONEncoder().encode(QueueOffer(q))
        precondition(!String(decoding: payload, as: UTF8.self).contains("title"))
        let bytes = try Data(contentsOf: folder.appendingPathComponent("progress")).count
        print("1500 items, transfer bytes", payload.count, "checkpoint bytes", bytes)
        let oldJSON = Data(#"{"id":"1","name":"sample","tracks":[]}"#.utf8)
        let legacy = try JSONDecoder().decode(UserPlaylist.self, from: oldJSON)
        precondition(legacy.coverSong == nil && legacy.coverTrack == nil)
        let sample = Track(source: "local", trackId: "id", title: "Demo (2019 Live)",
                           artist: "", artists: nil, album: "", albumId: nil,
                           coverUrl: nil, coverUrlLarge: nil, durationMs: 1, rank: nil, catalog: nil)
        precondition(sample.versionTitle == "demo")
        let pool = [track(1), track(2), track(1), track(3)]
        let rule = ListeningRule(artists: "artist", favoritesOnly: true, excludeRecent: true)
        precondition(rule.results(favorites: pool, recent: [track(2)], library: [], offline: []).map(\.trackId) == ["1","3"])
        var previous = AudioProfile(headMs: 500, tailMs: 500, silenceMs: 0, trailingMs: 0,
                                    rate: 44100, kbps: 320, lufs: -13, bytes: 500)
        var incoming = previous
        previous.tailPhaseMs = 200
        incoming.headPhaseMs = 100
        let aligned = MixTiming.alignedStart(target: 96, overlap: 4, outgoing: previous, incoming: incoming, cue: 0.5)
        precondition(abs(aligned - 96.1) < 0.0001)
        incoming.headPhaseMs = nil
        precondition(MixTiming.alignedStart(target: 96, overlap: 4, outgoing: previous, incoming: incoming, cue: 0) == 96)
        precondition(!ToneSettings.restore(Data("{}".utf8)).active)
        let values = ToneSettings(enabled: true, gains: ToneSettings.presets[1].values)
        let savedTone = try JSONEncoder().encode(values)
        precondition(ToneSettings.restore(savedTone) == values && values.active)
        let profile = AudioProfile(headMs: 500, tailMs: 0, silenceMs: 0, trailingMs: 0, rate: 48000, kbps: 320, lufs: -10, bytes: 1000)
        precondition(profile.headBeat == 0.5 && profile.tailBeat == nil && abs(profile.gain - 0.5012) < 0.001)
        // A call ending must not override pause, unplug or a later command.
        var intent = PlaybackIntent.paused
        intent.interrupt()
        precondition(!intent.resumeAfterInterruption(permitted: true) && intent == .paused)
        intent = .play
        intent.interrupt()
        intent.interrupt()
        precondition(intent.resumeAfterInterruption(permitted: true) && intent == .play)
        intent.interrupt()
        precondition(!intent.resumeAfterInterruption(permitted: false) && intent == .paused)
        intent = .play
        intent.interrupt()
        intent = .paused
        precondition(!intent.resumeAfterInterruption(permitted: true))

        var pending = PlaybackSeek()
        precondition(pending.request(-5, duration: 180) == 0)
        precondition(pending.request(145, duration: 0) == 145)
        let stale = pending.revision
        precondition(pending.request(240, duration: 180) == 180)
        precondition(!pending.finish(stale) && pending.seconds == 180)
        precondition(pending.request(.nan, duration: 0) == nil && pending.seconds == 180)
        precondition(pending.request(.infinity, duration: 180) == nil)
        precondition(pending.finish(pending.revision) && pending.seconds == nil)
        print("Interruption and pending seek checks passed")

        let pulses = (0..<1200).map { $0 % 50 == 0 ? 1.0 : 0.0 }
        precondition(MixTiming.beat(pulses) == 0.5)
        precondition(MixTiming.beat(Array(repeating: 0, count: 1200)) == nil)
        precondition(MixTiming.overlap(outgoing: 0.5, incoming: 0.51) == 4)
        precondition(MixTiming.overlap(outgoing: nil, incoming: nil) == 3)
        for fraction in 0...100 {
            let (a, b) = MixTiming.levels(Double(fraction) / 100)
            precondition(abs(a * a + b * b - 1) < 0.00001)
        }
        let tracks = (0..<5).map(track)
        for mode in PlayMode.allCases {
            var test = PlaybackOrder(mode: mode, count: tracks.count, saved: [0, 3, 2, 1, 4])
            for current in tracks.indices {
                let next = test.predictableNext(from: current)
                if mode == .one || (mode == .shuffle && current == 4) {
                    precondition(next == nil)
                } else {
                    precondition(next == test.step(1, from: current, tracks: tracks, ended: true))
                }
            }
        }
        precondition(PlaybackOrder(count: 1).predictableNext(from: 0) == nil)
        precondition(PlayMode.order.next() == .one && PlayMode.one.next() == .shuffle)
        precondition(PlayMode.shuffle.next().rawValue == "repeat")
        var empty = PlaybackOrder()
        precondition(empty.step(1, from: 0, tracks: []) == nil)
        var list = PlaybackOrder(count: 5)
        precondition(list.step(-1, from: 0, tracks: tracks) == 4)
        precondition(list.step(1, from: 4, tracks: tracks, ended: true) == 0)
        precondition(list.step(1, from: 4, tracks: tracks, failures: 1) == 0)
        precondition(list.step(1, from: 4, tracks: tracks, failures: 5) == nil)
        var single = PlaybackOrder(mode: .one, count: 5)
        precondition(single.step(1, from: 4, tracks: tracks, ended: true) == 4)
        precondition(single.step(1, from: 2, tracks: tracks) == 3)
        precondition(single.step(-1, from: 2, tracks: tracks) == 1)
        precondition(!single.canGoForward(from: 4) && !single.canGoBack(from: 0))
        precondition(single.step(1, from: 4, tracks: tracks) == nil)
        precondition(single.step(-1, from: 0, tracks: tracks) == nil)
        precondition(single.step(1, from: 2, tracks: tracks, failures: 1) == nil)

        let saved = [2, 0, 4, 1, 3]
        var snapshot = QueueSectionData(tracks: tracks, index: 0, positionMs: 4900,
                                        mode: "shuffle", order: saved)
        let data = try JSONEncoder().encode(snapshot)
        let restored = try JSONDecoder().decode(QueueSectionData.self, from: data)
        var order = restored.playbackOrder
        precondition(restored == snapshot && order.indices == saved)
        precondition(order.step(1, from: 0, tracks: tracks) == 4)
        precondition(order.step(-1, from: 2, tracks: tracks) == nil)
        for bad in [[2, 2, 4, 1, 3], [2, 0, 4, 1, 5], [2, 0], []] {
            snapshot.order = bad
            let rebuilt = snapshot.playbackOrder
            precondition(rebuilt.indices.first == 0 && rebuilt.indices.sorted() == Array(0..<5))
        }
        snapshot.mode = nil
        precondition(snapshot.playbackOrder.mode == .order && snapshot.playbackOrder.savedOrder == nil)

        // Move an existing track from before current, then add a new one, without reshuffling.
        order.remove(at: 0)
        order.insertAfter(1)
        precondition(order.indices == [1, 2, 4, 0, 3])
        order.insertAfter(1)
        precondition(order.indices == [1, 2, 3, 5, 0, 4])
        order.remove(at: 2)
        precondition(order.indices == [1, 2, 4, 0, 3])
        precondition(order.step(1, from: 1, tracks: tracks, ended: true) == 2)

        for n in 1...12 {
            let items = (0..<n).map(track)
            var shuffle = PlaybackOrder(mode: .shuffle, count: n, current: n - 1)
            var index = n - 1
            precondition(shuffle.indices.first == index && !shuffle.canGoBack(from: index))
            for round in 0..<100 {
                let before = shuffle.indices
                for expected in before.dropFirst() {
                    index = shuffle.step(1, from: index, tracks: items)!
                    precondition(index == expected)
                }
                let last = index
                index = shuffle.step(1, from: last, tracks: items, ended: round.isMultiple(of: 2))!
                let next = shuffle.indices
                precondition(next.sorted() == Array(0..<n) && next.first == index)
                precondition(n == 1 || index != last)
                precondition(n <= 2 || next != before)
                precondition(shuffle.step(-1, from: index, tracks: items) == last)
                precondition(shuffle.indices == before)
                precondition(shuffle.step(1, from: last, tracks: items) == index)
                precondition(shuffle.indices == next)
            }

            for start in 0..<n {
                var broken = PlaybackOrder(mode: .shuffle, count: n)
                var cursor = broken.indices[start]
                var attempted = Set([cursor])
                while let next = broken.step(1, from: cursor, tracks: items, failures: attempted.count) {
                    precondition(attempted.insert(next).inserted)
                    cursor = next
                }
                precondition(attempted.count == n)
            }
        }
        let duplicates = [track(0), track(1), track(0)]
        for _ in 0..<100 {
            var duplicated = PlaybackOrder(mode: .shuffle, count: 3, saved: [0, 1, 2])
            precondition(duplicated.step(1, from: 2, tracks: duplicates) == 1)
        }
        print("Playback order passed: modes, queue edits, restoration, 1200 rounds, unavailable and duplicate entries")
    }
}
