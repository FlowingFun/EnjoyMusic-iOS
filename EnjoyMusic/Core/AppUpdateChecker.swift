import Foundation

struct AltSourceFeed: Codable, Sendable {
    let name: String
    let apps: [AltSourceApp]
}

struct AltSourceApp: Codable, Sendable {
    let name: String
    let bundleIdentifier: String
    let versions: [AltSourceVersion]?
    let version: String?
    let downloadURL: String?
    let versionDescription: String?
}

struct AltSourceVersion: Codable, Sendable {
    let version: String
    let date: String?
    let localizedDescription: String?
    let downloadURL: String
    let size: Int64?
}

struct AvailableUpdate: Equatable, Sendable {
    let version: String
    let notes: String
    let downloadURL: URL
    let sourcePageURL: URL
}

enum AppUpdateChecker {
    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static func check() async throws -> AvailableUpdate? {
        let base = APIClient.shared.baseURL
        guard !base.isEmpty,
              let feedURL = URL(string: "\(base)/ios/source.json"),
              let pageURL = URL(string: "\(base)/ios/") else {
            return nil
        }
        var request = URLRequest(url: feedURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            return nil
        }
        let feed = try JSONDecoder().decode(AltSourceFeed.self, from: data)
        guard let app = feed.apps.first else { return nil }
        let latestVersion = app.versions?.first?.version ?? app.version ?? currentVersion
        let downloadString = app.versions?.first?.downloadURL ?? app.downloadURL ?? ""
        let notes = app.versions?.first?.localizedDescription ?? app.versionDescription ?? ""
        guard isNewer(latestVersion, than: currentVersion),
              let dl = URL(string: downloadString) else {
            return nil
        }
        return AvailableUpdate(version: latestVersion, notes: notes, downloadURL: dl, sourcePageURL: pageURL)
    }

    static func isNewer(_ remote: String, than local: String) -> Bool {
        let r = remote.split(separator: ".").compactMap { Int($0) }
        let l = local.split(separator: ".").compactMap { Int($0) }
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }
}
