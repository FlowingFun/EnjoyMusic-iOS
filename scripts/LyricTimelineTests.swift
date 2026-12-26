import Foundation

@main
enum LyricTimelineTests {
    static func main() {
        let lines = [1051, 2517, 5372, 9150].map { LyricLine(timeMs: Int64($0), text: String($0)) }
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
        print("Lyric timeline checks passed")
    }
}
