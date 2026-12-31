import CryptoKit
import Foundation
import AVFoundation
import AudioToolbox
import UniformTypeIdentifiers
import CoreGraphics

actor AudioCacheManager {
    static let shared = AudioCacheManager()

    private let fileManager = FileManager.default
    private let limitKey = "enjoymusic.audioCacheLimitMB"
    private let cacheDirectory: URL
    private var generation = 0

    init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        self.cacheDirectory = base.appendingPathComponent("EnjoyMusicAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let old = (try? FileManager.default.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in old where file.pathExtension == "mp3" || file.lastPathComponent.hasPrefix(".partial-") { try? FileManager.default.removeItem(at: file) }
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

    func writer(userId: Int64, trackKey: String, streamId: String?) -> (@Sendable (Data) async -> Void)? {
        guard limitMB > 0 else { return nil }
        let target = fileURL(userId: userId, trackKey: trackKey, streamId: streamId)
        let started = generation
        return { data in await self.store(data, at: target, generation: started) }
    }

    private func store(_ data: Data, at target: URL, generation started: Int) {
        guard started == generation, data.count > 16384, data.count <= limitMB * 1024 * 1024,
              !fileManager.fileExists(atPath: target.path) else { return }
        do {
            try AudioVault.write(data, to: target)
            evictIfNeeded()
        } catch { /* Playback is independent of disk space and keychain availability. */ }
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

    func removeCached(_ file: URL) {
        guard file.deletingLastPathComponent().standardizedFileURL.path == cacheDirectory.standardizedFileURL.path,
              file.pathExtension == "qna" else { return }
        try? fileManager.removeItem(at: file)
    }

    func clearAll() {
        generation += 1
        guard let items = try? fileManager.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: nil) else { return }
        for item in items {
            try? fileManager.removeItem(at: item)
        }
    }

    private func fileURL(userId: Int64, trackKey: String, streamId: String?) -> URL {
        let raw = APIClient.shared.baseURL + "|\(userId)|\(trackKey)|\(streamId ?? "std")"
        let digest = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        return cacheDirectory.appendingPathComponent("\(digest).qna")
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

// Explicit downloads have a separate lifecycle from the size-limited streaming cache.
actor OfflineLibrary {
    static let shared = OfflineLibrary()
    struct Entry: Codable, Sendable {
        let track: Track
        let offset: Int64
        let originalAvailable: Bool
        var analysis: AudioProfile? = nil
        let bytes: Int64
        let saved: Date
    }
    private let fm = FileManager.default
    private func directory(_ owner: String) -> URL {
        let hash = SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "Offline").appending(path: hash)
    }
    private func folder(_ owner: String, _ id: String) -> URL {
        directory(owner).appending(path: SHA256.hash(data: Data(id.utf8)).map { String(format: "%02x", $0) }.joined())
    }
    func entries(_ owner: String) -> [Entry] {
        let urls = (try? fm.contentsOfDirectory(at: directory(owner), includingPropertiesForKeys: nil)) ?? []
        for folder in urls where folder.lastPathComponent.hasPrefix(".partial-") { try? fm.removeItem(at: folder) }
        return urls.compactMap { url -> Entry? in
            guard let data = try? Data(contentsOf: url.appending(path: "entry.json")),
                  fm.fileExists(atPath: url.appending(path: "audio.qna").path) else { return nil }
            return try? JSONDecoder().decode(Entry.self, from: data)
        }.sorted { $0.saved > $1.saved }
    }
    func local(_ owner: String, _ id: String) -> (Entry, URL)? {
        let base = folder(owner, id)
        let audio = base.appending(path: "audio.qna")
        guard fm.fileExists(atPath: audio.path),
              let data = try? Data(contentsOf: base.appending(path: "entry.json")),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.track.id == id else { return nil }
        return (entry, audio)
    }
    // List rows only need thumbnail pixels, never the lyrics or audio.
    func thumbnail(_ owner: String, _ id: String) -> CGImage? {
        guard let data = try? Data(contentsOf: folder(owner, id).appending(path: "cover.jpg")) else { return nil }
        return ArtworkSizing.thumbnail(data, pixels: ArtworkSizing.tilePixels)
    }
    func media(_ owner: String, _ id: String) -> ([LyricLine], Data?) {
        let base = folder(owner, id)
        let lines = try? JSONDecoder().decode([LyricLine].self, from: Data(contentsOf: base.appending(path: "lyrics.json")))
        return (lines ?? [], try? Data(contentsOf: base.appending(path: "cover.jpg")))
    }
    func remove(_ owner: String, _ id: String) throws {
        try fm.removeItem(at: folder(owner, id))
    }
    func save(_ owner: String, track: Track, response: PlaybackResponse, url: URL, token: String,
              lyrics: [LyricLine], cover: Data?) async throws {
        let base = folder(owner, track.id)
        var root = directory(owner)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try root.setResourceValues(flags)
        let data = try await AudioVault.fetch(url, token: token)
        try Task.checkCancellation()
        let bytes = Int64(data.count)
        // No await below this point. Other writes in this actor cannot overlap.
        let tmp = root.appending(path: ".partial-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: tmp) }
        try AudioVault.write(data, to: tmp.appending(path: "audio.qna"), identity: base.lastPathComponent)
        let entry = Entry(track: track, offset: response.lyricOffsetMs ?? 0, originalAvailable: response.originalAvailable ?? false, analysis: response.analysis, bytes: bytes, saved: Date())
        try JSONEncoder().encode(entry).write(to: tmp.appending(path: "entry.json"))
        try JSONEncoder().encode(lyrics).write(to: tmp.appending(path: "lyrics.json"))
        try cover?.write(to: tmp.appending(path: "cover.jpg"))
        try Task.checkCancellation()
        if fm.fileExists(atPath: base.path) {
            _ = try fm.replaceItemAt(base, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: base)
        }
    }
}

// AVFoundation requests ranges on a serial queue. Authenticate each block
// against its file identity, clear length and position before handing it out.
final class AudioVault: NSObject, AVAssetResourceLoaderDelegate {
    private static let chunk = 128 * 1024
    private static let overhead = 28 // AES.GCM combined nonce and tag
    private static let network = URLSession(configuration: .ephemeral)
    private let file: URL
    private let queue = DispatchQueue(label: "music.local-audio", qos: .userInitiated)
    private var reader: LocalReader?

    init(file: URL) { self.file = file }

    static func fetch(_ url: URL, token: String? = nil) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await network.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        if http.statusCode == 429 {
            let message = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw APIError.http(status: 429, message: message ?? "下载已达到限额，请稍后再试", code: nil)
        }
        guard http.statusCode == 200, ["audio/mpeg","audio/mp3"].contains(http.mimeType ?? ""),
              data.count > 16384, response.expectedContentLength < 0 || Int64(data.count) == response.expectedContentLength
        else { throw URLError(.badServerResponse) }
        return data
    }

    private static func context(_ name: String, _ length: Int, _ index: Int) -> Data {
        Data("local-v1|\(name)|\(length)|\(index)".utf8)
    }

    static func write(_ data: Data, to url: URL, identity: String? = nil) throws {
        let key = try KeychainStore.audioKey()
        let name = identity ?? url.lastPathComponent
        // Stage only authenticated ciphertext next to its destination. Keep
        // one sealed block in memory and publish only after a complete write.
        let fm = FileManager.default
        let tmp = url.deletingLastPathComponent().appending(path: ".partial-" + UUID().uuidString)
        try Data().write(to: tmp, options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication])
        defer { try? fm.removeItem(at: tmp) }
        let output = try FileHandle(forWritingTo: tmp)
        defer { try? output.close() }
        for start in stride(from: 0, to: data.count, by: chunk) {
            try Task.checkCancellation()
            let bytes = data[start..<min(data.count, start + chunk)]
            let sealed = try AES.GCM.seal(bytes, using: key, authenticating: context(name, data.count, start / chunk))
            guard let combined = sealed.combined else { throw URLError(.cannotCreateFile) }
            try output.write(contentsOf: combined)
        }
        try output.close()
        try Task.checkCancellation()
        if fm.fileExists(atPath: url.path) {
            _ = try fm.replaceItemAt(url, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: url)
        }
    }

    @MainActor static func localURL(_ item: AVPlayerItem) -> URL? {
        (item as? LocalAudioItem)?.vault?.file
    }

    // Decode only the requested edge of an encrypted, locally available MP3.
    // AudioToolbox reads authenticated ranges from memory, never a clear file.
    static func beat(_ url: URL, tail: Bool) -> Double? {
        guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              let key = try? KeychainStore.audioKey() else { return nil }
        let source = LocalReader(bytes, url, key)
        var audio: AudioFileID?
        let status = AudioFileOpenWithCallbacks(Unmanaged.passUnretained(source).toOpaque(), { ref, position, count, target, actual in
            let source = Unmanaged<LocalReader>.fromOpaque(ref).takeUnretainedValue()
            do {
                let part = try source.read(Int(position), Int(count))
                part.copyBytes(to: target.assumingMemoryBound(to: UInt8.self), count: part.count)
                actual.pointee = UInt32(part.count)
                return noErr
            } catch { return kAudioFileUnspecifiedError }
        }, nil, { ref in
            Int64(Unmanaged<LocalReader>.fromOpaque(ref).takeUnretainedValue().length)
        }, nil, kAudioFileMP3Type, &audio)
        guard status == noErr, let audio else { return nil }
        defer { AudioFileClose(audio); withExtendedLifetime(source) {} }
        var ext: ExtAudioFileRef?
        guard ExtAudioFileWrapAudioFileID(audio, false, &ext) == noErr, let ext else { return nil }
        defer { ExtAudioFileDispose(ext) }
        var fmt = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout.size(ofValue: fmt))
        guard ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileDataFormat, &size, &fmt) == noErr,
              let pcm = AVAudioFormat(standardFormatWithSampleRate: fmt.mSampleRate, channels: fmt.mChannelsPerFrame) else { return nil }
        var client = pcm.streamDescription.pointee
        guard ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat, size, &client) == noErr else { return nil }
        if tail {
            var length: Int64 = 0
            var lengthSize = UInt32(MemoryLayout.size(ofValue: length))
            guard ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileLengthFrames, &lengthSize, &length) == noErr,
                  ExtAudioFileSeek(ext, max(0, length - Int64(fmt.mSampleRate * 12))) == noErr else { return nil }
        }
        let frames = UInt32(fmt.mSampleRate / 100)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: frames) else { return nil }
        var levels: [Double] = []
        for _ in 0..<1200 {
            var count = frames
            buffer.frameLength = frames
            guard ExtAudioFileRead(ext, &count, buffer.mutableAudioBufferList) == noErr, count == frames,
                  let samples = buffer.floatChannelData?[0] else { break }
            var power: Float = 0
            for i in 0..<Int(frames) { power += samples[i] * samples[i] }
            levels.append(sqrt(Double(power) / Double(frames)))
        }
        return MixTiming.beat(levels)
    }

    final class LocalReader {
        private let data: Data
        private let key: SymmetricKey
        private let id: String
        private let stride = AudioVault.chunk + AudioVault.overhead
        private var last = -1
        private var clear = Data()
        let length: Int

        init(_ bytes: Data, _ file: URL, _ key: SymmetricKey) {
            data = bytes
            self.key = key
            id = file.lastPathComponent == "audio.qna" ? file.deletingLastPathComponent().lastPathComponent : file.lastPathComponent
            length = bytes.count - ((bytes.count + stride - 1) / stride) * AudioVault.overhead
        }

        func read(_ start: Int, _ count: Int) throws -> Data {
            guard start >= 0, length > 0 else { throw URLError(.cannotDecodeContentData) }
            var result = Data()
            var cursor = start
            while cursor < length && result.count < count {
                let index = cursor / AudioVault.chunk
                if last != index {
                    let pos = index * stride
                    let box = try AES.GCM.SealedBox(combined: data.subdata(in: pos..<min(data.count, pos + stride)))
                    clear = try AES.GCM.open(box, using: key, authenticating: AudioVault.context(id, length, index))
                    last = index
                }
                let offset = cursor % AudioVault.chunk
                let amount = min(count - result.count, clear.count - offset)
                guard amount > 0 else { throw URLError(.cannotDecodeContentData) }
                result.append(clear[offset..<(offset + amount)])
                cursor += amount
            }
            return result
        }
    }

    @MainActor static func item(_ url: URL) -> AVPlayerItem {
        guard url.isFileURL && url.pathExtension == "qna" else { return AVPlayerItem(url: url) }
        let vault = AudioVault(file: url)
        let asset = AVURLAsset(url: URL(string: "local-audio://vault/" + UUID().uuidString + ".mp3")!)
        asset.resourceLoader.setDelegate(vault, queue: vault.queue)
        let item = LocalAudioItem(asset: asset)
        item.vault = vault
        return item
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        do {
            if reader == nil {
                reader = try LocalReader(Data(contentsOf: file, options: .mappedIfSafe), file, KeychainStore.audioKey())
            }
            guard let reader, reader.length > 0 else { throw URLError(.cannotDecodeContentData) }
            let size = reader.length
            if let info = request.contentInformationRequest {
                info.contentType = UTType.mp3.identifier
                info.isByteRangeAccessSupported = true
                info.contentLength = Int64(size)
            }
            if let data = request.dataRequest {
                var cursor = Int(max(data.requestedOffset, data.currentOffset))
                guard cursor >= 0, cursor <= size else { throw URLError(.badServerResponse) }
                let end = data.requestsAllDataToEndOfResource ? size : min(size, Int(data.requestedOffset) + min(data.requestedLength, size))
                while cursor < end && !request.isCancelled {
                    let part = try reader.read(cursor, min(end - cursor, Self.chunk))
                    data.respond(with: part)
                    cursor += part.count
                }
            }
            if !request.isCancelled { request.finishLoading() }
        } catch {
            if !request.isCancelled { request.finishLoading(with: error) }
        }
        return true
    }
}

private final class LocalAudioItem: AVPlayerItem, @unchecked Sendable {
    var vault: AudioVault?
}

// All mutable state belongs to queue, shared by AVFoundation and the
// single-transfer URLSession delegate. No plaintext or ticket goes to disk.
final class PlaybackStream: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate, @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "music.playback.stream", qos: .userInitiated)
    private var session: URLSession?
    private var transfer: URLSessionDataTask?
    private var requests: [AVAssetResourceLoadingRequest] = []
    private var buffer = PlaybackBytes()
    private var offset = 0
    private var end: Int?
    private var retries = 0
    private var retryScheduled = false
    private var writer: (@Sendable (Data) async -> Void)?

    private init(url: URL, writer: @escaping @Sendable (Data) async -> Void) {
        self.url = url
        self.writer = writer
    }

    @MainActor static func item(_ url: URL, writer: @escaping @Sendable (Data) async -> Void) -> AVPlayerItem {
        let stream = PlaybackStream(url: url, writer: writer)
        let asset = AVURLAsset(url: URL(string: "stream-audio://play/\(UUID().uuidString).mp3")!)
        asset.resourceLoader.setDelegate(stream, queue: stream.queue)
        let item = StreamingItem(asset: asset)
        item.stream = stream
        return item
    }

    func close() {
        queue.async {
            self.session?.invalidateAndCancel()
            self.session = nil
            self.transfer = nil
            self.requests.removeAll()
        }
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        requests.append(request)
        pump()
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest) {
        requests.removeAll { $0 === request }
        pump()
    }

    private func pump() {
        requests.removeAll { $0.isCancelled || $0.isFinished }
        var needed: Int?
        for request in requests {
            guard buffer.size > 0 else { needed = 0; break }
            if let info = request.contentInformationRequest {
                info.contentType = UTType.mp3.identifier
                info.contentLength = Int64(buffer.size)
                info.isByteRangeAccessSupported = true
            }
            guard let data = request.dataRequest else { request.finishLoading(); continue }
            var pos = Int(max(data.requestedOffset, data.currentOffset))
            guard pos >= 0, pos <= buffer.size else {
                request.finishLoading(with: URLError(.badServerResponse))
                continue
            }
            let stop = data.requestsAllDataToEndOfResource ? buffer.size :
                min(buffer.size, Int(data.requestedOffset) + min(data.requestedLength, buffer.size))
            if let span = buffer.available(pos, through: stop) {
                data.respond(with: buffer.bytes.subdata(in: span))
                pos = span.upperBound
            }
            if pos >= stop { request.finishLoading() }
            else if needed == nil { needed = pos }
        }
        requests.removeAll { $0.isCancelled || $0.isFinished }
        guard let needed, !retryScheduled else { return }
        if transfer != nil {
            if needed == offset { return }
            transfer?.cancel()
        }
        if session == nil {
            let callbacks = OperationQueue()
            callbacks.maxConcurrentOperationCount = 1
            callbacks.underlyingQueue = queue
            let config = URLSessionConfiguration.ephemeral
            config.urlCache = nil
            config.timeoutIntervalForRequest = 8
            session = URLSession(configuration: config, delegate: self, delegateQueue: callbacks)
        }
        offset = needed
        end = buffer.nextBoundary(needed)
        var request = URLRequest(url: url)
        request.setValue("bytes=\(needed)-" + (end.map { String($0 - 1) } ?? ""), forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        transfer = session?.dataTask(with: request)
        transfer?.resume()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        guard transfer === dataTask else { completionHandler(.cancel); return }
        guard let http = response as? HTTPURLResponse, http.statusCode == 206,
              ["audio/mpeg", "audio/mp3"].contains(http.mimeType ?? ""),
              buffer.accept(http.value(forHTTPHeaderField: "Content-Range"), start: offset, end: end) else {
            completionHandler(.cancel)
            if let status = (response as? HTTPURLResponse)?.statusCode, (500...599).contains(status) {
                retry()
            } else { fail() }
            return
        }
        end = end ?? buffer.size
        completionHandler(.allow)
        pump()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard transfer === dataTask else { return }
        guard let end, data.count <= end - offset, buffer.append(data, at: offset) else { fail(); return }
        offset += data.count
        pump()
        if buffer.complete, let writer {
            self.writer = nil
            let bytes = buffer.bytes
            Task(priority: .utility) { await writer(bytes) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard transfer === task else { return }
        if offset != end { retry(); return }
        transfer = nil
        pump()
    }

    private func retry() {
        transfer = nil
        guard retries < 2 else { fail(); return }
        retries += 1
        retryScheduled = true
        queue.asyncAfter(deadline: .now() + .milliseconds(300 * retries)) {
            self.retryScheduled = false
            self.pump()
        }
    }

    private func fail() {
        transfer?.cancel()
        transfer = nil
        for request in requests where !request.isCancelled && !request.isFinished {
            request.finishLoading(with: URLError(.networkConnectionLost))
        }
        requests.removeAll()
    }
}

private final class StreamingItem: AVPlayerItem, @unchecked Sendable {
    var stream: PlaybackStream?
    deinit { stream?.close() }
}
