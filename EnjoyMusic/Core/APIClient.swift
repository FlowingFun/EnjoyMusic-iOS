import CryptoKit
import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case http(status: Int, message: String, code: String?)
    case decoding(Error)
    case network(Error)

    var status: Int? {
        if case .http(let status, _, _) = self { return status }
        return nil
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "接口地址无效"
        case .http(_, let message, _): return message
        case .decoding: return "数据解析失败"
        case .network(let err):
            let failure = err as NSError
            guard failure.domain == NSURLErrorDomain else { return err.localizedDescription }
            switch failure.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost:
                return "网络已断开，连接后请重试。"
            case NSURLErrorTimedOut:
                return "连接超时，请稍后重试。"
            case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
                return "暂时无法连接服务器，请稍后重试。"
            default: return err.localizedDescription
            }
        }
    }
}

final class APIClient: @unchecked Sendable {
    static let shared = APIClient()

    static var bundledBaseURL: String {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "EnjoyMusicAPIBaseURL") as? String) ?? ""
        return normalizeBaseURL(raw)
    }

    static func normalizeBaseURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ \n\r\t"))
        guard trimmed.hasPrefix("https://") || trimmed.hasPrefix("http://") else { return "" }
        return trimmed
    }

    private let session: URLSession
    private let lock = NSLock()
    private var _token: String?
    private var _baseURL: String

    init(baseURL: String? = nil) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        self.session = URLSession(configuration: config)
        let saved = UserDefaults.standard.string(forKey: "enjoymusic.apiBaseURL").map(Self.normalizeBaseURL) ?? ""
        let initial = baseURL.map(Self.normalizeBaseURL) ?? (saved.isEmpty ? Self.bundledBaseURL : saved)
        self._baseURL = initial
    }

    var isConfigured: Bool {
        !baseURL.isEmpty
    }

    var baseURL: String {
        get { lock.withLock { _baseURL } }
        set {
            let normalized = Self.normalizeBaseURL(newValue)
            let resolved = normalized.isEmpty ? Self.bundledBaseURL : normalized
            lock.withLock { _baseURL = resolved }
            if normalized.isEmpty {
                UserDefaults.standard.removeObject(forKey: "enjoymusic.apiBaseURL")
            } else {
                UserDefaults.standard.set(normalized, forKey: "enjoymusic.apiBaseURL")
            }
        }
    }

    var token: String? {
        get { lock.withLock { _token } }
        set { lock.withLock { _token = newValue } }
    }

    // MARK: - URL Construction

    func url(for path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(string: baseURL + path) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else {
            throw APIError.invalidURL
        }
        return url
    }

    func audioURL(track: Track, streamId: String?, ticket: String?, originalQuality: Bool, offline: Bool = false) throws -> URL {
        let encodedID = track.trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? track.trackId
        var query: [URLQueryItem] = []
        if offline { query.append(URLQueryItem(name: "offline", value: "1")) }
        if let streamId, !streamId.isEmpty {
            query.append(URLQueryItem(name: "streamId", value: streamId))
        }
        if let ticket, !ticket.isEmpty {
            query.append(URLQueryItem(name: "ticket", value: ticket))
        }
        if originalQuality {
            query.append(URLQueryItem(name: "quality", value: "original"))
        }
        return try url(for: "/api/tracks/local/\(encodedID)/audio", query: query)
    }

    // MARK: - Core Requests

    private func makeRequest(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Data? = nil,
        contentType: String? = "application/json",
        authenticated: Bool = true
    ) throws -> URLRequest {
        let endpoint = try url(for: path, query: query)
        var request = URLRequest(url: endpoint)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let body {
            request.httpBody = body
            if let contentType {
                request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
        }
        if authenticated, let token = self.token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    func send<T: Decodable>(
        path: String,
        method: String = "GET",
        query: [URLQueryItem] = [],
        body: Encodable? = nil,
        authenticated: Bool = true
    ) async throws -> T {
        let dataBody: Data?
        if let body {
            dataBody = try JSONEncoder().encode(AnyEncodable(body))
        } else {
            dataBody = nil
        }
        let request = try makeRequest(path: path, method: method, query: query, body: dataBody, authenticated: authenticated)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.http(status: 0, message: "响应无效", code: nil)
        }
        if !(200...299).contains(http.statusCode) {
            if let errBody = try? JSONDecoder().decode(APIErrorBody.self, from: data) {
                throw APIError.http(status: http.statusCode, message: errBody.error, code: errBody.code)
            }
            throw APIError.http(status: http.statusCode, message: "请求失败（\(http.statusCode)）", code: nil)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error)
        }
    }

    func sendNoContent(
        path: String,
        method: String = "POST",
        query: [URLQueryItem] = [],
        body: Encodable? = nil,
        authenticated: Bool = true
    ) async throws {
        let dataBody: Data?
        if let body {
            dataBody = try JSONEncoder().encode(AnyEncodable(body))
        } else {
            dataBody = nil
        }
        let request = try makeRequest(path: path, method: method, query: query, body: dataBody, authenticated: authenticated)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.http(status: 0, message: "响应无效", code: nil)
        }
        if !(200...299).contains(http.statusCode) {
            if let errBody = try? JSONDecoder().decode(APIErrorBody.self, from: data) {
                throw APIError.http(status: http.statusCode, message: errBody.error, code: errBody.code)
            }
            throw APIError.http(status: http.statusCode, message: "请求失败（\(http.statusCode)）", code: nil)
        }
    }

    // MARK: - Account APIs

    func login(username: String, password: String) async throws -> AuthResponse {
        struct Payload: Encodable { let username: String; let password: String }
        return try await send(path: "/api/account/login", method: "POST", body: Payload(username: username, password: password), authenticated: false)
    }

    func register(username: String, password: String, inviteCode: String) async throws -> AuthResponse {
        struct Payload: Encodable { let username: String; let password: String; let inviteCode: String }
        return try await send(path: "/api/account/register", method: "POST", body: Payload(username: username, password: password, inviteCode: inviteCode), authenticated: false)
    }

    func logout() async throws {
        try await sendNoContent(path: "/api/account/logout", method: "POST")
    }

    func fetchAccountState(known: [String: Int64]) async throws -> AccountStateResponse {
        let query = known.keys.sorted().compactMap { key -> URLQueryItem? in
            guard let revision = known[key], revision > 0 else { return nil }
            return URLQueryItem(name: key, value: String(revision))
        }
        return try await send(path: "/api/account/state", query: query + [URLQueryItem(name: "localQueue", value: "1")])
    }

    func putSection<T: Encodable>(key: String, revision: Int64, data: T) async throws -> RevisionResponse {
        return try await send(path: "/api/account/state/\(key)", method: "PUT", body: SectionPayload(revision: revision, data: data))
    }

    func updateNickname(_ nickname: String) async throws -> NicknameResponse {
        struct Payload: Encodable { let nickname: String }
        return try await send(path: "/api/account/profile", method: "PUT", body: Payload(nickname: nickname))
    }

    func changePassword(current: String, next: String) async throws {
        struct Payload: Encodable { let currentPassword: String; let newPassword: String }
        try await sendNoContent(path: "/api/account/password", method: "PUT", body: Payload(currentPassword: current, newPassword: next))
    }

    func inviteHistory() async throws -> InviteHistory {
        try await send(path: "/api/account/invites")
    }

    func revokeInvite(id: String) async throws {
        guard id.range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil else {
            throw APIError.invalidURL
        }
        try await sendNoContent(path: "/api/account/invites/" + id, method: "DELETE")
    }

    func createInvite() async throws -> InviteResponse {
        try await send(path: "/api/account/invites", method: "POST")
    }

    func fetchAvatarData() async throws -> Data? {
        let request = try makeRequest(path: "/api/account/avatar", method: "GET", contentType: nil)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { return nil }
        if http.statusCode == 404 { return nil }
        guard http.statusCode == 200 else {
            throw APIError.http(status: http.statusCode, message: "头像加载失败", code: nil)
        }
        return data
    }

    func uploadAvatar(_ imageData: Data) async throws -> AvatarVersionResponse {
        let request = try makeRequest(
            path: "/api/account/avatar",
            method: "POST",
            body: imageData,
            contentType: "application/octet-stream"
        )
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.http(status: 0, message: "上传失败", code: nil)
        }
        if !(200...299).contains(http.statusCode) {
            if let err = try? JSONDecoder().decode(APIErrorBody.self, from: data) {
                throw APIError.http(status: http.statusCode, message: err.error, code: err.code)
            }
            throw APIError.http(status: http.statusCode, message: "上传失败（\(http.statusCode)）", code: nil)
        }
        return try JSONDecoder().decode(AvatarVersionResponse.self, from: data)
    }

    func deleteAvatar() async throws -> AvatarVersionResponse {
        try await send(path: "/api/account/avatar", method: "DELETE")
    }

    // MARK: - Listening Report APIs

    func fetchListeningConfig() async throws -> ListeningConfig {
        try await send(path: "/api/account/listening")
    }

    func fetchListeningReport(period: String) async throws -> ListeningReportResponse {
        try await send(path: "/api/account/listening", query: [URLQueryItem(name: "period", value: period)])
    }

    func configureListening(revision: Int64, action: String) async throws -> ListeningConfig {
        struct Payload: Encodable { let revision: Int64; let action: String }
        return try await send(path: "/api/account/listening", method: "PUT", body: Payload(revision: revision, action: action))
    }

    func recordListening(revision: Int64, samples: [ListeningSample]) async throws {
        struct Payload: Encodable { let revision: Int64; let samples: [ListeningSample] }
        try await sendNoContent(path: "/api/account/listening", method: "POST", body: Payload(revision: revision, samples: samples))
    }

    // MARK: - Music & Playback APIs

    func fetchHome() async throws -> HomeResponse {
        try await send(path: "/api/account/home")
    }

    func search(query text: String) async throws -> CatalogSearchResponse {
        try await send(
            path: "/api/search",
            query: [URLQueryItem(name: "q", value: text), URLQueryItem(name: "catalog", value: "1")],
            authenticated: false
        )
    }

    func fetchCharts() async throws -> ChartsResponse {
        try await send(path: "/api/charts", authenticated: false)
    }

    func artistPortrait(source: String, id: String) async throws -> String? {
        struct Profile: Decodable { let coverUrl: String? }
        let segment = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))
        guard let source = source.addingPercentEncoding(withAllowedCharacters: segment),
              let id = id.addingPercentEncoding(withAllowedCharacters: segment) else { throw APIError.invalidURL }
        let profile: Profile = try await send(path: "/api/artists/\(source)/\(id)/profile", authenticated: false)
        return profile.coverUrl
    }

    func fetchCatalog(kind: String, source: String, id: String) async throws -> CatalogPage {
        let encSource = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source
        let encID = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await send(path: "/api/catalog/\(kind)/\(encSource)/\(encID)", authenticated: false)
    }

    func fetchTrackDetail(source: String = "local", trackId: String) async throws -> TrackDetailResponse {
        let encSource = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source
        let encID = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        return try await send(path: "/api/tracks/\(encSource)/\(encID)", authenticated: false)
    }

    func fetchLyrics(source: String = "local", trackId: String) async throws -> [LyricLine] {
        let encSource = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source
        let encID = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        let response: LyricsResponse = try await send(path: "/api/tracks/\(encSource)/\(encID)/lyrics", authenticated: false)
        return response.lines
    }

    func fetchPlayback(source: String = "local", trackId: String, originalQuality: Bool = false, offline: Bool = false) async throws -> PlaybackResponse {
        let encSource = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source
        let encID = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        var query = originalQuality ? [URLQueryItem(name: "quality", value: "original")] : []
        if offline { query.append(URLQueryItem(name: "offline", value: "1")) }
        return try await send(path: "/api/tracks/\(encSource)/\(encID)/play", query: query, authenticated: true)
    }

    func fetchFallback(source: String = "local", trackId: String) async throws -> PlaybackResponse {
        let encSource = source.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? source
        let encID = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        return try await send(path: "/api/tracks/\(encSource)/\(encID)/fallback", authenticated: true)
    }
}

private struct SectionPayload<D: Encodable>: Encodable {
    let revision: Int64
    let data: D
}

private struct AnyEncodable: Encodable {
    private let encodeClosure: (Encoder) throws -> Void

    init(_ wrapped: Encodable) {
        self.encodeClosure = wrapped.encode
    }

    func encode(to encoder: Encoder) throws {
        try encodeClosure(encoder)
    }
}

// One small, disposable snapshot per page. Scope private recommendations to
// the authenticated session and never include credentials in file names.
actor PageSnapshots {
    static let shared = PageSnapshots()
    private let directory = URL.cachesDirectory.appending(path: "PageSnapshots-v1", directoryHint: .isDirectory)
    private let files = FileManager.default

    private func file(_ key: [String]) -> URL {
        let bytes = SHA256.hash(data: Data(key.joined(separator: "\u{0}").utf8))
        return directory.appending(path: bytes.map { String(format: "%02x", $0) }.joined())
    }

    func read<T: Decodable & Sendable>(_ type: T.Type, key: [String]) -> T? {
        let url = file(key)
        guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              (0..<86400).contains(Date().timeIntervalSince(date)),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func save<T: Encodable & Sendable>(_ value: T, key: [String]) {
        guard let data = try? JSONEncoder().encode(value), data.count <= 1_500_000 else { return }
        try? files.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: [.atomic, .completeFileProtection])
        let urls = (try? files.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        if urls.count > 32 {
            let dated = urls.map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
            for item in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(32) { try? files.removeItem(at: item.0) }
        }
    }

    func remove(_ key: [String]) { try? files.removeItem(at: file(key)) }
}

/// Public catalog data only. Bound memory by both result count and track count.
actor CatalogCache {
    static let shared = CatalogCache()
    private struct Key: Hashable {
        let server: String
        let kind: String
        let source: String
        let id: String
    }
    private var pages: [Key: (page: CatalogPage, fetched: ContinuousClock.Instant)] = [:]
    private var pending: [Key: Task<CatalogPage, Error>] = [:]

    private var portraits: [Key: (url: String, fetched: ContinuousClock.Instant)] = [:]

    func portrait(for artist: SearchCollection) async -> String? {
        let api = APIClient.shared
        let key = Key(server: api.baseURL, kind: "artist", source: artist.source, id: artist.id)
        if let cached = portraits[key], cached.fetched.duration(to: .now) < .seconds(600) {
            return cached.url
        }
        guard !Task.isCancelled, let url = try? await api.artistPortrait(source: artist.source, id: artist.id),
              !url.isEmpty, api.baseURL == key.server, !Task.isCancelled else { return nil }
        if portraits.count >= 128, let oldest = portraits.min(by: { $0.value.fetched < $1.value.fetched }) {
            portraits.removeValue(forKey: oldest.key)
        }
        portraits[key] = (url, .now)
        return url
    }

    func snapshot(for route: CollectionRoute) async -> CatalogPage? {
        let server = APIClient.shared.baseURL
        let key = Key(server: server, kind: route.kind, source: route.source, id: route.id)
        if let cached = pages[key] { return cached.page }
        let saved = await PageSnapshots.shared.read(CatalogPage.self, key: [server, route.kind, route.source, route.id])
        guard server == APIClient.shared.baseURL else { return nil }
        return pages[key]?.page ?? saved
    }

    func warm(_ route: CollectionRoute) async {
        guard !Task.isCancelled, !route.id.isEmpty else { return }
        _ = try? await page(for: route)
    }

    func page(for route: CollectionRoute, force: Bool = false) async throws -> CatalogPage {
        let api = APIClient.shared
        let key = Key(server: api.baseURL, kind: route.kind, source: route.source, id: route.id)
        if let task = pending[key] { return try await task.value }
        if !force, let cached = pages[key], cached.fetched.duration(to: .now) < .seconds(90) {
            return cached.page
        }
        let task = Task { try await api.fetchCatalog(kind: route.kind, source: route.source, id: route.id) }
        pending[key] = task
        defer { pending[key] = nil }
        let result = try await task.value
        guard api.baseURL == key.server else { throw CancellationError() }
        pages[key] = (result, .now)
        if result.tracks.count <= 1500 && result.albumsFailed != true {
            Task(priority: .utility) {
                await PageSnapshots.shared.save(result, key: [key.server, key.kind, key.source, key.id])
            }
        }
        while pages.count > 10 || pages.values.reduce(0, { $0 + $1.page.tracks.count }) > 4000 {
            guard let oldest = pages.min(by: { $0.value.fetched < $1.value.fetched }) else { break }
            pages.removeValue(forKey: oldest.key)
        }
        return result
    }
}
