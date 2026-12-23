import Foundation

/// 配置驱动的版本清单（Edition Manifest）：
/// - 将标准版（`standard`）与专属定制礼匣版（`gift-locked`）彻底解耦，无需硬分叉代码主干；
/// - 定制版通过打包注入 `Contents/Resources/edition.json`（或环境变量 `GUOQIAN_EDITION_MANIFEST`）激活；
/// - `gift-locked` 通道在检查更新时严禁拉取标准版 `/releases/latest`，杜绝标准版升级覆盖定制礼匣。
public struct EditionManifest: Codable, Equatable, Sendable {
    public enum UpdateChannel: String, Codable, Equatable, Sendable {
        case standard = "standard"
        case giftLocked = "gift-locked"
    }

    public let editionID: String
    public let channel: UpdateChannel
    public let bundleDisplayName: String
    public let releaseTagPrefix: String?
    public let defaultThemeRaw: String?
    public let birthdayGift: BirthdayEditionProfile?

    public init(
        editionID: String,
        channel: UpdateChannel,
        bundleDisplayName: String,
        releaseTagPrefix: String? = nil,
        defaultThemeRaw: String? = nil,
        birthdayGift: BirthdayEditionProfile? = nil
    ) {
        self.editionID = editionID
        self.channel = channel
        self.bundleDisplayName = bundleDisplayName
        self.releaseTagPrefix = releaseTagPrefix
        self.defaultThemeRaw = defaultThemeRaw
        self.birthdayGift = birthdayGift
    }

    public var isGiftEdition: Bool {
        channel == .giftLocked || birthdayGift != nil
    }

    /// 纯净标准版默认清单
    public static let standardEdition = EditionManifest(
        editionID: "standard",
        channel: .standard,
        bundleDisplayName: "果签",
        releaseTagPrefix: "v",
        defaultThemeRaw: "solarPaper",
        birthdayGift: nil
    )

    /// 可选纪念特制版清单模板（通过外部 `edition.json` 注入激活，主线默认不启用）
    public static let customGiftEdition = EditionManifest(
        editionID: "gift-custom",
        channel: .giftLocked,
        bundleDisplayName: "果签 · 纪念特别版",
        releaseTagPrefix: "birthday-v",
        defaultThemeRaw: "festiveGilded",
        birthdayGift: .embeddedGift
    )

    /// 按优先级加载当前运行实例的 EditionManifest：
    /// 1. 环境变量 `GUOQIAN_EDITION_MANIFEST` 指定的 JSON 路径；
    /// 2. `Bundle.main` 内的 `Contents/Resources/edition.json`；
    /// 3. 默认返回纯净通用标准版 `standardEdition`。
    public static func loadCurrent(
        bundle: Bundle = .main,
        fallbackToBirthdayGift: Bool = false
    ) -> EditionManifest {
        let decoder = JSONDecoder()
        if let envPath = ProcessInfo.processInfo.environment["GUOQIAN_EDITION_MANIFEST"],
           !envPath.isEmpty,
           let data = try? Data(contentsOf: URL(fileURLWithPath: envPath)),
           let decoded = try? decoder.decode(EditionManifest.self, from: data) {
            return decoded
        }
        if let url = bundle.url(forResource: "edition", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? decoder.decode(EditionManifest.self, from: data) {
            return decoded
        }
        return fallbackToBirthdayGift ? .customGiftEdition : .standardEdition
    }
}
