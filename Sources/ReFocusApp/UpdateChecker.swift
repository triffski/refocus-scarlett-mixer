import Foundation
import Observation

/// Looks for a newer release on GitHub, at most once a day, when Check for updates is on.
@MainActor
@Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Equatable {
        var version: String
        var url: URL
    }

    /// A release newer than the running version, if one was found.
    private(set) var available: Release?

    private static let lastCheckKey = "lastUpdateCheck"
    private static let latestURL = URL(string: "https://api.github.com/repos/\(AboutView.repositoryPath)/releases/latest")!

    func check(force: Bool = false) async {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: AppSettings.checkForUpdatesKey) as? Bool ?? true,
              Snapshot.directory == nil else { return }
        if !force, let last = defaults.object(forKey: Self.lastCheckKey) as? Date,
           Date.now.timeIntervalSince(last) < 24 * 60 * 60 { return }
        defaults.set(Date.now, forKey: Self.lastCheckKey)

        var request = URLRequest(url: Self.latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // No release yet, no network or rate limited: say nothing.
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let page = (json["html_url"] as? String).flatMap(URL.init(string:))
        else { return }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        available = Self.isNewer(version, than: AboutView.shortVersion) ? Release(version: version, url: page) : nil
    }

    /// Compares dotted version numbers: "0.10.0" is newer than "0.9.1".
    nonisolated static func isNewer(_ version: String, than current: String?) -> Bool {
        guard let current else { return false }
        let a = version.split(separator: ".").map { Int($0) ?? 0 }
        let b = current.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
