import Foundation

// swiftc -swift-version 6 -O EnjoyMusic/Core/Models.swift scripts/StateBenchmark.swift -o /tmp/state-bench
@main
enum StateBenchmark {
    static func main() throws {
        let collections = (0..<500).map {
            SavedCollection(kind: ["artist", "album", "playlist"][$0 % 3], source: "local",
                            id: String($0), name: "收藏", coverUrl: nil, artist: nil)
        }
        let index = CollectionIndex(collections)
        for item in collections {
            precondition(index.contains(kind: item.kind, source: item.source, id: item.id))
            precondition(!index.contains(kind: item.kind, source: "other", id: item.id))
        }
        for kind in ["artist", "album", "playlist", "other"] {
            precondition(index[kind] == collections.filter { $0.kind == kind })
        }

        // Mirror the server fixture. Compare JSON decoding only, excluding network and UI.
        let tracks = (0..<1000).map {
            Track(source: "local", trackId: String($0), title: "歌曲\($0)", artist: "歌手", artists: nil,
                  album: "专辑", albumId: nil, coverUrl: "https://example.com/\($0).jpg", coverUrlLarge: nil,
                  durationMs: 180000, rank: nil, catalog: nil)
        }
        let user = UserProfile(id: 1, username: "listener", role: "member")
        let recent = SectionEnvelope(revision: 1, data: Array(tracks.prefix(100)))
        let library = LibrarySectionData(playlists: [UserPlaylist(id: "1", name: "列表", tracks: tracks)])
        let queue = QueueSectionData(tracks: tracks, index: 0, positionMs: 0, mode: "repeat")
        let full = AccountSectionsResponse(favorites: SectionEnvelope(revision: 1, data: tracks),
            recent: recent, library: SectionEnvelope(revision: 1, data: library),
            queue: SectionEnvelope(revision: 1, data: queue), settings: SectionEnvelope(revision: 1, data: .init()))
        let partial = AccountSectionsResponse(favorites: nil, recent: recent, library: nil, queue: nil, settings: nil)
        let empty = AccountSectionsResponse(favorites: nil, recent: nil, library: nil, queue: nil, settings: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        for (name, sections, runs) in [("full", full, 12), ("recent", partial, 160), ("unchanged", empty, 10000)] {
            let data = try encoder.encode(AccountStateResponse(user: user, sections: sections))
            var samples: [Duration] = []
            for _ in 0..<3 {
                let start = ContinuousClock.now
                for _ in 0..<runs {
                    let result = try JSONDecoder().decode(AccountStateResponse.self, from: data)
                    precondition(result.user == user && result.sections.recent?.data?.count == sections.recent?.data?.count)
                    precondition(result.sections.queue?.data?.tracks.count == sections.queue?.data?.tracks.count)
                    precondition(result.sections.library?.data?.playlists.count == sections.library?.data?.playlists.count)
                }
                samples.append(start.duration(to: .now) / runs)
            }
            print(name, data.count, "bytes, median decode", samples.sorted()[1])
        }
    }
}
