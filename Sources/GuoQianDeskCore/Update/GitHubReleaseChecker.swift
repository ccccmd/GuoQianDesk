import Foundation

/// GitHub Releases 多版本更新检查器（支持标准版 `standard` 与专属礼匣版 `gift-locked` 严格通道隔离）。
/// - 标准版仅匹配 `v*` 正式发布版本；
/// - 专属礼匣版（`.giftLocked`）严禁被标准版 `/releases/latest` 覆盖，仅匹配同一定制前缀（如 `birthday-v*`）。
public enum GitHubReleaseChecker {
    public struct ReleaseInfo: Codable, Equatable, Sendable {
        public let tagName: String
        public let htmlURL: String
        public let body: String?
        public let publishedAt: String?
        public let prerelease: Bool?

        public init(
            tagName: String,
            htmlURL: String,
            body: String? = nil,
            publishedAt: String? = nil,
            prerelease: Bool? = nil
        ) {
            self.tagName = tagName
            self.htmlURL = htmlURL
            self.body = body
            self.publishedAt = publishedAt
            self.prerelease = prerelease
        }

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case publishedAt = "published_at"
            case prerelease
        }

        public var cleanVersion: String {
            extractSemver(usingPrefix: nil)
        }

        public func extractSemver(usingPrefix prefix: String?) -> String {
            if let p = prefix, !p.isEmpty, tagName.hasPrefix(p) {
                return String(tagName.dropFirst(p.count))
            }
            if tagName.hasPrefix("birthday-v") {
                return String(tagName.dropFirst("birthday-v".count))
            }
            if tagName.hasPrefix("v") {
                return String(tagName.dropFirst())
            }
            return tagName
        }
    }

    public static let repoSlug = "ccccmd/GuoQianDesk"
    public static let releasesPageURL = "https://github.com/ccccmd/GuoQianDesk/releases"

    /// 纯函数通道过滤与版本比对（供单元测试确定性校验通道隔离）
    public static func selectMatchingRelease(
        from releases: [ReleaseInfo],
        currentVersion: String,
        channel: EditionManifest.UpdateChannel,
        releaseTagPrefix: String?
    ) -> (latest: ReleaseInfo?, hasNewer: Bool) {
        switch channel {
        case .giftLocked:
            let prefix = (releaseTagPrefix?.isEmpty == false) ? releaseTagPrefix! : "birthday-v"
            let matching = releases.filter { $0.tagName.hasPrefix(prefix) }
            guard let best = matching.max(by: {
                compareSemver($1.extractSemver(usingPrefix: prefix), isNewerThan: $0.extractSemver(usingPrefix: prefix))
            }) else {
                return (nil, false)
            }
            let candVer = best.extractSemver(usingPrefix: prefix)
            return (best, compareSemver(candVer, isNewerThan: currentVersion))

        case .standard:
            let matching = releases.filter { info in
                if info.prerelease == true { return false }
                return info.tagName.hasPrefix("v")
            }
            guard let best = matching.max(by: {
                compareSemver($1.extractSemver(usingPrefix: "v"), isNewerThan: $0.extractSemver(usingPrefix: "v"))
            }) else {
                return (nil, false)
            }
            return (best, compareSemver(best.extractSemver(usingPrefix: "v"), isNewerThan: currentVersion))
        }
    }

    public static func checkLatest(
        currentVersion: String,
        channel: EditionManifest.UpdateChannel = .standard,
        releaseTagPrefix: String? = nil
    ) async throws -> (latest: ReleaseInfo, hasNewer: Bool) {
        if channel == .giftLocked {
            let prefix = (releaseTagPrefix?.isEmpty == false) ? releaseTagPrefix! : "birthday-v"
            guard let url = URL(string: "https://api.github.com/repos/\(repoSlug)/releases?per_page=20") else {
                throw URLError(.badURL)
            }
            var req = URLRequest(url: url)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("GuoQianDesk/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 10

            let (data, resp) = try await URLSession.shared.data(for: req)
            let statusCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if statusCode == 404 {
                // 独立私人仓库未配置 Token 时匿名访问返回 404：静默返回当前已是最新，不弹报错
                let pinnedSelf = ReleaseInfo(
                    tagName: "\(prefix)\(currentVersion)",
                    htmlURL: releasesPageURL,
                    body: "生日特别版"
                )
                return (pinnedSelf, false)
            }
            guard (200...299).contains(statusCode) else {
                throw NSError(domain: "GitHubReleaseChecker", code: statusCode, userInfo: [
                    NSLocalizedDescriptionKey: "当前已是最新生日特别版 v\(currentVersion)"
                ])
            }
            let list = try JSONDecoder().decode([ReleaseInfo].self, from: data)
            let picked = selectMatchingRelease(
                from: list,
                currentVersion: currentVersion,
                channel: .giftLocked,
                releaseTagPrefix: prefix
            )
            if let info = picked.latest {
                return (info, picked.hasNewer)
            }
            let pinnedSelf = ReleaseInfo(
                tagName: "\(prefix)\(currentVersion)",
                htmlURL: releasesPageURL,
                body: "生日特别版"
            )
            return (pinnedSelf, false)
        }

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
