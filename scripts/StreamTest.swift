import Foundation
import AVFoundation
actor Sink {
    var count = 0
    func write(_ bytes: Data) {
        precondition(bytes.count == 417 * 1200)
        for i in 0..<1200 { precondition(bytes[i*417] == 255 && bytes[i*417+1] == 251) }
        count += 1
    }
}
@main struct Probe {
    @MainActor static func main() {
        Task { @MainActor in
            try await run()
            exit(0)
        }
        RunLoop.main.run()
    }
    @MainActor static func run() async throws {
        
        let sink = Sink()
        let item = PlaybackStream.item(URL(string:"http://127.0.0.1:18479/fixture")!) { bytes in await sink.write(bytes) }
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.play()
        Task { @MainActor in
            let playable = try await item.asset.load(.isPlayable)
            print("playable",playable)
        }
        for _ in 0..<280 {
            try await Task.sleep(for:.milliseconds(100))
            if item.status == .failed { print("item failed",item.error as Any);break }
            if item.status == .readyToPlay, await sink.count == 1 {
                let ok = await player.seek(to: CMTime(seconds: 14, preferredTimescale: 600))
                print("ready, complete encrypted-cache input, seek",ok,player.currentTime().seconds)
                precondition(ok)
                return
            }
        }
        print("count",await sink.count,"state",item.status.rawValue,player.currentTime().seconds)
        exit(1)
    }
}
