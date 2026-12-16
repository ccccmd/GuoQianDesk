import Foundation

/// GitHub Releases 多版本更新检查器（查询 `ccccmd/GuoQianDesk` 公开仓库最新发版信息）。
public enum GitHubReleaseChecker {
    public struct ReleaseInfo: Codable, Equatable, Sendable {
        public let tagName: String
        public let htmlURL: String
        public let body: String?
        public let publishedAt: String?

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case publishedAt = "published_at"
        }

        public var cleanVersion: String {
            tagName.hasPrefix("v") ? String(tagName.dropFirst()) : tagName
        }
    }

    public static let repoSlug = "ccccmd/GuoQianDesk"
    public static let releasesPageURL = "https://github.com/ccccmd/GuoQianDesk/releases"

    public static func checkLatest(currentVersion: String) async throws -> (latest: ReleaseInfo, hasNewer: Bool) {
        guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases/latest") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("GuoQianDesk/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw NSError(domain: "GitHubReleaseChecker", code: (resp as? HTTPURLResponse)?.statusCode ?? 0, userInfo: [
                NSLocalizedDescriptionKey: "暂未查询到已发布的 GitHub Release 版本"
            ])
        }
        let info = try JSONDecoder().decode(ReleaseInfo.self, from: data)
        return (info, compareSemver(info.cleanVersion, isNewerThan: currentVersion))
    }

    public static func compareSemver(_ candidate: String, isNewerThan current: String) -> Bool {
        let a = candidate.split(separator: "-")[0].split(separator: ".").compactMap { Int($0) }
        let b = current.split(separator: "-")[0].split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for idx in 0..<count {
            let av = idx < a.count ? a[idx] : 0
            let bv = idx < b.count ? b[idx] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}
