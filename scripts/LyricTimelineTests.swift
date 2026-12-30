import Foundation

@main
enum LyricTimelineTests {
    static func main() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for ms in [-12000, -100, 100, 12000, 0] {
            LyricCalibration.save(ms, for: "a/1", defaults: defaults)
            precondition(LyricCalibration.read("a/1", defaults: defaults) == min(10000, max(-10000, ms)))
            precondition(LyricCalibration.read("b/1", defaults: defaults) == 0)
        }
        precondition(defaults.object(forKey: "lyricTiming.a/1") == nil)
        let lines = [1051, 2517, 5372, 9150].map { LyricLine(timeMs: Int64($0), text: String($0)) }
        precondition(LyricTimeline.boundaries(in: lines + [lines[3]], offsetMs: 2517) == [2855, 6633])
        precondition(LyricTimeline.boundaries(in: lines, offsetMs: -100).first == 1151)
        precondition(LyricTimeline.boundaries(in: lines, offsetMs: 10000).isEmpty)
        for offset: Int64 in [-1375, -100, 0, 125, 1000] {
            for (index, line) in lines.enumerated() {
                let time = LyricTimeline.playbackTime(for: line, offsetMs: offset)
                precondition(LyricTimeline.index(in: lines, at: time, offsetMs: offset) == index)
                precondition(LyricTimeline.index(in: lines, at: time - 0.001, offsetMs: offset) == index - 1)
            }
        }
        precondition(LyricTimeline.index(in: [], at: 1, offsetMs: 0) == -1)
        precondition(LyricTimeline.index(in: lines, at: .nan, offsetMs: 0) == -1)
        precondition(LyricTimeline.index(in: lines, at: 60, offsetMs: 0) == 3)
        precondition(LyricTimeline.index(in: lines + [lines[3]], at: 9.15, offsetMs: 0) == 4)
        precondition(LyricTimeline.playbackTime(for: lines[0], offsetMs: 1400) == 0)
        for count in 0...12 {
            for limit in 0...6 {
                for current in -1...count {
                    let window = PlayerPreview.window(count: count, current: current, limit: limit)
                    precondition(window.count == min(count, limit, 5))
                    precondition(window.lowerBound >= 0 && window.upperBound <= count)
                    if limit > 0 && (0..<count).contains(current) {
                        precondition(window.contains(current))
                    }
                }
            }
        }
        precondition(PlayerPreview.window(count: 10, current: 5, limit: 3) == 4..<7)
        precondition(PlayerPreview.window(count: 10, current: 9, limit: 5) == 5..<10)
        print("Lyric timeline and preview checks passed")
    }
}
