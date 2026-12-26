import CryptoKit
import Foundation

actor AudioCacheManager {
    static let shared = AudioCacheManager()

    private let fileManager = FileManager.default
    private let limitKey = "enjoymusic.audioCacheLimitMB"
    private let cacheDirectory: URL
    private var generation = 0
    private var pending: Set<URL> = []

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = base.appendingPathComponent("EnjoyMusicAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    var limitMB: Int {
        max(0, UserDefaults.standard.object(forKey: limitKey) as? Int ?? 100)
    }

    func setLimitMB(_ mb: Int) {
        UserDefaults.standard.set(max(0, mb), forKey: limitKey)
        if mb == 0 {
            clearAll()
        } else {
            evictIfNeeded()
        }
    }

    func cachedFileURL(userId: Int64, trackKey: String, streamId: String?) -> URL? {
        guard limitMB > 0 else { return nil }
        let url = fileURL(userId: userId, trackKey: trackKey, streamId: streamId)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return url
    }

    func cacheInBackground(from remoteURL: URL, userId: Int64, trackKey: String, streamId: String?) async {
        let maxBytes = Int64(limitMB) * 1024 * 1024
        guard maxBytes > 0 else { return }
        let target = fileURL(userId: userId, trackKey: trackKey, streamId: streamId)
        guard !Task.isCancelled, !fileManager.fileExists(atPath: target.path),
              pending.insert(target).inserted else { return }
        defer { pending.remove(target) }
        let started = generation
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: remoteURL)
            guard !Task.isCancelled, started == generation, limitMB > 0,
                  let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let contentType = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
                  contentType.contains("audio/mpeg") || contentType.contains("audio/mp3") else {
                try? fileManager.removeItem(at: tempURL)
                return
            }
            let attrs = try fileManager.attributesOfItem(atPath: tempURL.path)
            let size = (attrs[.size] as? Int64) ?? 0
            guard size > 16 * 1024, size <= maxBytes else {
                try? fileManager.removeItem(at: tempURL)
                return
            }
            try? fileManager.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: target.path) {
                try? fileManager.removeItem(at: target)
            }
            try fileManager.moveItem(at: tempURL, to: target)
            evictIfNeeded()
        } catch {
            // Caching is best-effort and never blocks playback.
        }
    }

    func totalBytes() -> Int64 {
        guard let items = try? fileManager.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        return items.reduce(Int64(0)) { partial, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return partial + Int64(size)
        }
    }

    func clearAll() {
        generation += 1
        guard let items = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fileManager.removeItem(at: item)
        }
    }

    private func fileURL(userId: Int64, trackKey: String, streamId: String?) -> URL {
        let raw = "\(userId)|\(trackKey)|\(streamId ?? "std")"
        let digest = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(digest).mp3")
    }

    private func evictIfNeeded() {
        let maxBytes = Int64(limitMB) * 1024 * 1024
        guard maxBytes > 0,
              let items = try? fileManager.contentsOfDirectory(
                  at: cacheDirectory,
                  includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else { return }

        var entries: [(url: URL, size: Int64, modified: Date)] = items.compactMap { url in
            guard let vals = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (url, Int64(vals.fileSize ?? 0), vals.contentModificationDate ?? .distantPast)
        }
        entries.sort { $0.modified < $1.modified }
        var current = entries.reduce(Int64(0)) { $0 + $1.size }
        for entry in entries where current > maxBytes {
            try? fileManager.removeItem(at: entry.url)
            current -= entry.size
        }
    }
}
