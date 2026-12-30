import Foundation
import Observation
import SwiftUI
import UIKit

@Observable
@MainActor
final class AccountStore {
    var onIdentityChanged: ((Int64?) -> Void)?
    var user: UserProfile? {
        didSet {
            if oldValue?.id != user?.id { onIdentityChanged?(user?.id) }
        }
    }
    var avatarImage: UIImage?
    var isBootstrapping = true
    var isSyncing = false

    // Synced sections
    @ObservationIgnored var onFavoritesChanged: (() -> Void)?
    private var preferenceRevision = 0
    var discovery: DiscoveryFilters {
        get {
            _ = preferenceRevision
            guard let data = UserDefaults.standard.data(forKey: "discovery." + preferencesKey),
                  let filters = try? JSONDecoder().decode(DiscoveryFilters.self, from: data) else { return DiscoveryFilters() }
            return filters
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "discovery." + preferencesKey)
            preferenceRevision += 1
        }
    }
    private var favoriteIndex = FavoriteIndex()
    private(set) var favorites: [Track] = [] {
        didSet {
            favoriteIndex = FavoriteIndex(favorites)
            onFavoritesChanged?()
        }
    }
    var recent: [Track] = []
    private(set) var collectionIndex = CollectionIndex()
    var library = LibrarySectionData() {
        didSet { collectionIndex = CollectionIndex(library.collections) }
    }
    var savedQueue: QueueSectionData?
    private(set) var remoteQueueChanged = false

    func acceptQueue() { remoteQueueChanged = false }
    var settings = SettingsSectionData()

    // Section revisions for optimistic concurrency (409 conflict retry)
    private var revisions: [String: Int64] = [:]
    private var lastLoadedAt: Date = .distantPast

    // Listening stats revision
    var listeningConfig: ListeningConfig?

    // Per-account local search history
    var searchHistory: [String] = []

    // Toast banner
    var toastMessage: String?
    private var toastTask: Task<Void, Never>?

    let api = APIClient.shared

    var isSignedIn: Bool { user != nil }

    var themePreference: AppThemePreference {
        AppThemePreference(rawValue: settings.theme ?? "system") ?? .system
    }

    var preferredColorScheme: ColorScheme? {
        switch themePreference {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var accentPreset: AccentPreset {
        EnjoyTheme.preset(for: settings.accentColor)
    }

    var playerAppearance: PlayerAppearance {
        PlayerAppearance(rawValue: settings.playerAppearance ?? "immersive") ?? .immersive
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        toastMessage = message
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }

    // Startup and the first visible HomeView share the same network request.
    private(set) var homePage: HomeResponse?
    @ObservationIgnored private var homeRequest: Task<HomeResponse, Error>?
    @ObservationIgnored private var profileTask: Task<Void, Never>?

    private func prefetchHome() {
        guard homeRequest == nil, let token = api.token else { return }
        let server = api.baseURL
        let key = [server, "home", token]
        homeRequest = Task { [weak self, api] in
            defer {
                if !Task.isCancelled && api.token == token && api.baseURL == server {
                    self?.homeRequest = nil
                }
            }
            async let fresh = api.fetchHome()
            if self?.homePage == nil, let saved = await PageSnapshots.shared.read(HomeResponse.self, key: key),
               !Task.isCancelled, api.token == token, api.baseURL == server {
                self?.homePage = saved
            }
            let page = try await fresh
            try Task.checkCancellation()
            guard api.token == token, api.baseURL == server else { throw CancellationError() }
            self?.homePage = page
            Task(priority: .utility) { await PageSnapshots.shared.save(page, key: key) }
            if let first = page.featuredAlbums.first, let url = URL(string: first.coverUrl) {
                Task(priority: .userInitiated) {
                    _ = await ArtworkStore.shared.image(url, pixels: ArtworkSizing.homeCoverPixels)
                }
            }
            return page
        }
    }

    func loadHome() async throws {
        prefetchHome()
        guard let request = homeRequest else { throw CancellationError() }
        do {
            _ = try await request.value
        } catch {
            if homeRequest == request { homeRequest = nil }
            throw error
        }
    }

    private func loadProfileInBackground() {
        profileTask?.cancel()
        profileTask = Task { [weak self] in
            guard let self else { return }
            async let avatar: Void = self.loadAvatar()
            async let config: Void = self.loadListeningConfig()
            _ = await (avatar, config)
        }
    }

    // MARK: - Bootstrap & Auth

    func bootstrap() async {
        defer { isBootstrapping = false }
        guard let token = KeychainStore.loadToken() else {
            return
        }
        api.token = token
        if let cached = KeychainStore.loadUser() {
            self.user = cached
            // The launch screen still enforces its minimum duration. A slow
            // full-library sync should not also block a returning listener.
            isBootstrapping = false
            loadSearchHistory(for: cached.id)
        }
        prefetchHome()
        do {
            try await refreshState(force: true)
            loadProfileInBackground()
        } catch {
            // Keep cached user on temporary network outage; allow retry later.
        }
    }

    func login(username: String, password: String) async throws {
        let resp = try await api.login(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        applyAuthenticated(resp)
        try? await refreshState(force: true)
        loadProfileInBackground()
    }

    func register(username: String, password: String, inviteCode: String) async throws {
        let resp = try await api.register(
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password,
            inviteCode: inviteCode.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        applyAuthenticated(resp)
        try? await refreshState(force: true)
        loadProfileInBackground()
    }

    func logout() async {
        let session = api.token
        try? await api.logout()
        if api.token == session { clearLocalSession() }
    }

    private func applyAuthenticated(_ resp: AuthResponse) {
        clearSessionTasks()
        api.token = resp.token
        prefetchHome()
        KeychainStore.save(token: resp.token, user: resp.user)
        self.user = resp.user
        loadSearchHistory(for: resp.user.id)
    }

    private func clearSessionTasks() {
        queueWriter?.cancel()
        queueWriter = nil
        pendingQueue = nil
        pendingPosition = nil
        profileTask?.cancel()
        profileTask = nil
        if let token = api.token {
            let key = [api.baseURL, "home", token]
            Task { await PageSnapshots.shared.remove(key) }
        }
        homeRequest?.cancel()
        homeRequest = nil
        homePage = nil
        lastLoadedAt = .distantPast
    }

    private func clearLocalSession() {
        clearSessionTasks()
        api.token = nil
        KeychainStore.clear()
        user = nil
        avatarImage = nil
        favorites = []
        recent = []
        library = LibrarySectionData()
        savedQueue = nil
        remoteQueueChanged = false
        settings = SettingsSectionData()
        revisions = [:]
        listeningConfig = nil
        searchHistory = []
    }

    // MARK: - State Sync

    func refreshStateIfStale() async {
        guard api.token != nil else { return }
        if isSyncing || Date().timeIntervalSince(lastLoadedAt) < 15 { return }
        try? await refreshState(force: true)
    }

    func refreshState(force: Bool = false) async throws {
        guard let token = api.token else { return }
        if !force && isSyncing { return }
        isSyncing = true
        defer { isSyncing = false }

        let server = api.baseURL
        let known = revisions
        let response: AccountStateResponse
        do {
            response = try await api.fetchAccountState(known: known)
        } catch let error as APIError where error.status == 401 {
            // A late rejection for a previous login must not sign out a new one.
            if token == api.token && server == api.baseURL { clearLocalSession() }
            throw error
        }
        guard token == api.token, server == api.baseURL else { throw CancellationError() }
        if user != response.user {
            user = response.user
            KeychainStore.save(token: token, user: response.user)
        }
        applySections(response.sections, requested: known)
        lastLoadedAt = Date()
    }

    private func applySections(_ sections: AccountSectionsResponse, requested: [String: Int64]) {
        // An omitted section is unchanged. A late response must not undo a local
        // write or a newer refresh that finished while this request was in flight.
        func shouldApply(_ key: String, _ revision: Int64) -> Bool {
            let current = revisions[key] ?? 0
            return revision > current || (revision != current && revisions[key] == requested[key])
        }
        if let env = sections.favorites, shouldApply("favorites", env.revision) {
            revisions["favorites"] = env.revision
            favorites = env.data ?? []
        }
        if let env = sections.recent, shouldApply("recent", env.revision) {
            revisions["recent"] = env.revision
            recent = env.data ?? []
        }
        if let env = sections.library, shouldApply("library", env.revision) {
            revisions["library"] = env.revision
            library = env.data ?? LibrarySectionData()
        }
        if let env = sections.queue, shouldApply("queue", env.revision) {
            revisions["queue"] = env.revision
            if savedQueue != nil && savedQueue != env.data {
                remoteQueueChanged = true
                pendingPosition = nil
            }
            savedQueue = env.data
        }
        if let env = sections.settings, shouldApply("settings", env.revision) {
            revisions["settings"] = env.revision
            settings = env.data ?? SettingsSectionData()
        }
    }

    private func commitSection<T: Encodable>(key: String, buildNext: () -> T, applyLocal: (T) -> Void) async throws {
        guard isSignedIn else { throw APIError.http(status: 401, message: "请先登录", code: nil) }
        let session = api.token
        for attempt in 0..<3 {
            guard session == api.token, isSignedIn else { throw CancellationError() }
            let next = buildNext()
            let rev = revisions[key] ?? 0
            do {
                let res = try await api.putSection(key: key, revision: rev, data: next)
                guard session == api.token, isSignedIn else { throw CancellationError() }
                revisions[key] = res.revision
                applyLocal(next)
                return
            } catch let err as APIError where err.status == 409 && attempt < 2 {
                try await refreshState(force: true)
            }
        }
    }

    // MARK: - Favorites & Recent

    func isFavorite(_ track: Track) -> Bool {
        favoriteIndex.contains(track)
    }

    func toggleFavorite(_ track: Track) async {
        await setFavorite(track, saved: !isFavorite(track))
    }

    // Remote feedback conveys a desired state. A duplicate event or a conflict
    // retry must never undo a change already accepted on another device.
    func setFavorite(_ track: Track, saved: Bool) async {
        guard isSignedIn, isFavorite(track) != saved else { return }
        do {
            try await commitSection(key: "favorites", buildNext: { [self] in
                var list = favorites
                if saved {
                    guard !isFavorite(track) else { return list }
                    list.insert(track, at: 0)
                    if list.count > 1500 { list.removeLast(list.count - 1500) }
                } else {
                    list.removeAll { $0.id == track.id }
                }
                return list
            }, applyLocal: { [self] list in
                favorites = list
            })
            showToast(isFavorite(track) ? "已加入收藏" : "已取消收藏")
        } catch is CancellationError {
            return
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func recordRecent(_ track: Track) async {
        guard isSignedIn else { return }
        do {
            try await commitSection(key: "recent", buildNext: { [self] in
                var list = recent.filter { $0.id != track.id }
                list.insert(track, at: 0)
                if list.count > 200 { list = Array(list.prefix(200)) }
                return list
            }, applyLocal: { [self] list in
                recent = list
            })
        } catch {
            // Non-blocking recent play update.
        }
    }

    // MARK: - Library (Playlists & Saved Collections)

    func isCollectionSaved(kind: String, source: String, id: String) -> Bool {
        collectionIndex.contains(kind: kind, source: source, id: id)
    }

    func toggleSavedCollection(_ item: SavedCollection) async {
        do {
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                if let idx = next.collections.firstIndex(where: { $0.uniqueKey == item.uniqueKey }) {
                    next.collections.remove(at: idx)
                } else {
                    next.collections.insert(item, at: 0)
                }
                return next
            }, applyLocal: { [self] next in
                library = next
            })
            let saved = isCollectionSaved(kind: item.kind, source: item.source, id: item.id)
            showToast(saved ? "已收藏到音乐库" : "已取消收藏")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func createPlaylist(name: String, initialTrack: Track? = nil) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40 else {
            throw APIError.http(status: 400, message: "歌单名称需为 1–40 个字符", code: nil)
        }
        let newID = "pl-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6).lowercased())"
        let playlist = UserPlaylist(id: newID, name: trimmed, tracks: initialTrack.map { [$0] } ?? [])
        try await commitSection(key: "library", buildNext: { [self] in
            var next = library
            next.playlists.insert(playlist, at: 0)
            return next
        }, applyLocal: { [self] next in
            library = next
        })
        showToast("已创建歌单「\(trimmed)」")
    }

    func chooseCover(_ track: String?, playlist id: String) async {
        do {
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                if let index = next.playlists.firstIndex(where: { $0.id == id }) {
                    next.playlists[index].coverTrack = track
                }
                return next
            }, applyLocal: { [self] next in library = next })
        } catch { showToast(error.localizedDescription) }
    }

    func renamePlaylist(id: String, name: String) async throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40 else {
            throw APIError.http(status: 400, message: "歌单名称需为 1–40 个字符", code: nil)
        }
        try await commitSection(key: "library", buildNext: { [self] in
            var next = library
            if let idx = next.playlists.firstIndex(where: { $0.id == id }) {
                next.playlists[idx].name = trimmed
            }
            return next
        }, applyLocal: { [self] next in
            library = next
        })
        showToast("歌单已重命名")
    }

    func deletePlaylist(id: String) async {
        do {
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                next.playlists.removeAll { $0.id == id }
                return next
            }, applyLocal: { [self] next in
                library = next
            })
            showToast("歌单已删除")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func addTrack(_ track: Track, toPlaylist playlistId: String) async {
        do {
            var alreadyExists = false
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                if let idx = next.playlists.firstIndex(where: { $0.id == playlistId }) {
                    if next.playlists[idx].tracks.contains(where: { $0.id == track.id }) {
                        alreadyExists = true
                    } else {
                        next.playlists[idx].tracks.insert(track, at: 0)
                    }
                }
                return next
            }, applyLocal: { [self] next in
                library = next
            })
            showToast(alreadyExists ? "歌曲已在歌单中" : "已加入歌单")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func removeTrack(_ track: Track, fromPlaylist playlistId: String) async {
        do {
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                if let idx = next.playlists.firstIndex(where: { $0.id == playlistId }) {
                    next.playlists[idx].tracks.removeAll { $0.id == track.id }
                    if next.playlists[idx].coverTrack == track.id { next.playlists[idx].coverTrack = nil }
                }
                return next
            }, applyLocal: { [self] next in
                library = next
            })
            showToast("已移出歌单")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    // MARK: - Queue & Progress Sync

    // Queue and progress share one server revision. Only the latest pending selection
    // should follow an in-flight save, even if the user cycles modes very quickly.
    @ObservationIgnored private var queueWriter: Task<Void, Never>?
    @ObservationIgnored private var pendingQueue: QueueSectionData?
    @ObservationIgnored private var pendingPosition: Int64?

    func saveQueue(_ queue: QueueSectionData) {
        guard isSignedIn, !queue.tracks.isEmpty else { return }
        remoteQueueChanged = false
        pendingQueue = queue
        pendingPosition = nil
        drainQueueWrites()
    }

    func saveQueueProgress(positionMs: Int64) {
        guard isSignedIn, !remoteQueueChanged else { return }
        if pendingQueue != nil {
            pendingQueue?.positionMs = max(0, positionMs)
        } else {
            pendingPosition = positionMs
        }
        drainQueueWrites()
    }

    private func drainQueueWrites() {
        guard queueWriter == nil else { return }
        queueWriter = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                if let queue = pendingQueue {
                    pendingQueue = nil
                    await writeQueue(queue)
                } else if let position = pendingPosition {
                    pendingPosition = nil
                    await writeQueueProgress(positionMs: position)
                } else {
                    queueWriter = nil
                    return
                }
            }
        }
    }

    private func writeQueue(_ queue: QueueSectionData) async {
        do {
            try await commitSection(key: "queue", buildNext: { queue }, applyLocal: { [self] saved in
                savedQueue = saved
                remoteQueueChanged = false
            })
        } catch {
            // Queue sync is best-effort.
        }
    }

    private func writeQueueProgress(positionMs: Int64) async {
        guard isSignedIn, let rev = revisions["queue"], rev > 0 else { return }
        do {
            let res = try await api.putQueueProgress(revision: rev, positionMs: max(0, positionMs))
            guard !Task.isCancelled, revisions["queue"] == rev else { return }
            revisions["queue"] = res.revision
            savedQueue?.positionMs = max(0, positionMs)
        } catch let err as APIError where err.status == 409 {
            try? await refreshState(force: true)
        } catch {
            // Ignore transient progress errors.
        }
    }

    // MARK: - Settings

    func updateTheme(_ theme: AppThemePreference) async {
        let prev = settings.theme
        settings.theme = theme.rawValue
        do {
            try await commitSection(key: "settings", buildNext: { [self] in
                var next = settings
                next.theme = theme.rawValue
                return next
            }, applyLocal: { [self] next in
                settings = next
            })
        } catch {
            settings.theme = prev
            showToast(error.localizedDescription)
        }
    }

    func updateAccentColor(_ value: String) async {
        let prev = settings.accentColor
        settings.accentColor = value
        do {
            try await commitSection(key: "settings", buildNext: { [self] in
                var next = settings
                next.accentColor = value
                return next
            }, applyLocal: { [self] next in
                settings = next
            })
        } catch {
            settings.accentColor = prev
            showToast(error.localizedDescription)
        }
    }

    func updatePlayerAppearance(_ appearance: PlayerAppearance) async {
        let prev = settings.playerAppearance
        settings.playerAppearance = appearance.rawValue
        do {
            try await commitSection(key: "settings", buildNext: { [self] in
                var next = settings
                next.playerAppearance = appearance.rawValue
                return next
            }, applyLocal: { [self] next in
                settings = next
            })
        } catch {
            settings.playerAppearance = prev
            showToast(error.localizedDescription)
        }
    }

    // MARK: - Profile & Avatar

    func updateNickname(_ nickname: String) async throws {
        let res = try await api.updateNickname(nickname)
        user?.nickname = res.nickname
        if let token = api.token, let user {
            KeychainStore.save(token: token, user: user)
        }
        showToast("昵称已更新")
    }

    func changePassword(current: String, next: String) async throws {
        try await api.changePassword(current: current, next: next)
        showToast("密码已修改")
    }

    func loadAvatar() async {
        guard isSignedIn else { return }
        do {
            let session = api.token
            let version = user?.avatarVersion
            let data = try await api.fetchAvatarData()
            guard !Task.isCancelled, api.token == session, user?.avatarVersion == version else { return }
            avatarImage = data.flatMap { UIImage(data: $0) }
        } catch {
            // Keep existing initial fallback.
        }
    }

    func uploadAvatar(_ data: Data) async throws {
        let res = try await api.uploadAvatar(data)
        user?.avatarVersion = res.avatarVersion
        avatarImage = UIImage(data: data)
        if let token = api.token, let user {
            KeychainStore.save(token: token, user: user)
        }
        showToast("头像已更新")
    }

    func removeAvatar() async throws {
        let res = try await api.deleteAvatar()
        user?.avatarVersion = res.avatarVersion
        avatarImage = nil
        if let token = api.token, let user {
            KeychainStore.save(token: token, user: user)
        }
        showToast("头像已移除")
    }

    func generateInvite() async throws -> InviteResponse {
        try await api.createInvite()
    }

    // MARK: - Listening Stats

    func loadListeningConfig() async {
        guard isSignedIn else { return }
        let session = api.token
        if let cfg = try? await api.fetchListeningConfig(), !Task.isCancelled, api.token == session {
            listeningConfig = cfg
        }
    }

    func submitListeningSample(_ sample: ListeningSample) async {
        guard isSignedIn else { return }
        if listeningConfig == nil {
            await loadListeningConfig()
        }
        guard let cfg = listeningConfig, cfg.enabled else { return }
        do {
            try await api.recordListening(revision: cfg.revision, samples: [sample])
        } catch let err as APIError where err.status == 409 {
            await loadListeningConfig()
        } catch {
            // Best-effort telemetry.
        }
    }

    // MARK: - Search History (Per-Account Local)

    private func historyKey(for userId: Int64) -> String {
        "enjoymusic.searchHistory.\(userId)"
    }

    private func loadSearchHistory(for userId: Int64) {
        searchHistory = UserDefaults.standard.stringArray(forKey: historyKey(for: userId)) ?? []
    }

    func addSearchHistory(_ query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let userId = user?.id else { return }
        var list = searchHistory.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        list.insert(trimmed, at: 0)
        if list.count > 10 { list = Array(list.prefix(10)) }
        searchHistory = list
        UserDefaults.standard.set(list, forKey: historyKey(for: userId))
    }

    func removeSearchHistory(_ query: String) {
        guard let userId = user?.id else { return }
        searchHistory.removeAll { $0 == query }
        UserDefaults.standard.set(searchHistory, forKey: historyKey(for: userId))
    }

    func clearSearchHistory() {
        guard let userId = user?.id else { return }
        searchHistory = []
        UserDefaults.standard.removeObject(forKey: historyKey(for: userId))
    }
}

extension AccountStore {
    var preferencesKey: String { api.baseURL + "." + String(user?.id ?? -1) }
    func addMany(_ tracks: [Track], playlist id: String) async {
        do {
            var added = 0
            try await commitSection(key: "library", buildNext: { [self] in
                var next = library
                added = 0
                guard let index = next.playlists.firstIndex(where: { $0.id == id }) else { return next }
                var known = Set(next.playlists[index].tracks.map(\.id))
                let batch = tracks.filter { known.insert($0.id).inserted }
                added = batch.count
                next.playlists[index].tracks.insert(contentsOf: batch, at: 0)
                return next
            }, applyLocal: { [self] in library = $0 })
            showToast("已加入 \(added) 首")
        } catch { showToast(error.localizedDescription) }
    }
}
