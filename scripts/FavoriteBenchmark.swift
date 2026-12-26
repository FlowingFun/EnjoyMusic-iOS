import Foundation

// Compile with Core/Models.swift using swiftc -O.
@main
struct FavoriteBenchmark {
    static func track(_ n: Int, source: String = "test") -> Track {
        Track(source: source, trackId: String(n), title: "Track \(n)", artist: "Artist",
              artists: nil, album: "", albumId: nil, coverUrl: nil, coverUrlLarge: nil,
              durationMs: 180000, rank: nil, catalog: nil)
    }

    static func main() {
        for count in [50, 500, 1500] {
            compare(count: count)
        }
    }

    static func compare(count: Int) {
        let favorites = (0..<count).map { track($0) }
        let queries = (0..<1000).map { track(($0 * 7919) % (count * 2)) }
        let clock = ContinuousClock()
        var old = [Bool]()
        var new = [Bool]()
        let linear = clock.measure {
            old = queries.map { query in favorites.contains { $0.id == query.id } }
        }
        let indexed = clock.measure {
            let index = FavoriteIndex(favorites)
            new = queries.map { index.contains($0) }
        }
        precondition(old == new && old.contains(true) && old.contains(false))
        precondition(!FavoriteIndex().contains(track(0)))
        precondition(!FavoriteIndex([track(1)]).contains(track(1, source: "other")))
        precondition(FavoriteIndex([track(1), track(1)]).contains(track(1)))
        print("\(count) favorites, 1000 queries, \(new.filter { $0 }.count) hits")
        print("Linear \(linear), indexed (including construction) \(indexed), ratio \(linear / indexed)")
    }
}
