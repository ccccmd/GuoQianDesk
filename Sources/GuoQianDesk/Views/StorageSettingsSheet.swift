import AppKit
import GuoQianDeskCore
import SwiftUI
import UniformTypeIdentifiers

/// 「四果铺 · 偏好设置工坊」（Boutique Tabbed Settings Studio）：
/// - 彻底告别 ~880pt 单列系统表单堆砌，以 `388 × 528 pt` 珍宝匣分栏收纳于主窗口舞台；
/// - 100% 采用定制宣纸器物控件（`OrchardSegmentedControl`、`OrchardToggle`、`OrchardCheckbox`、`OrchardSlider`、`OrchardTextField`、`OrchardSecureField`、`OrchardButton`、`OrchardKeycapBadge`）；
/// - 内置 `2 × 3` 画廊级六色东方文房实景主题卡，实时呈现纸/釉/漆材质与四果对比度预演。
public struct StorageSettingsSheet: View {
    public enum SettingsTab: String, CaseIterable, Hashable, Sendable {
        case appearance   // 外观与主题
        case desktop      // 桌面与操控
        case storage      // 存储与云端
        case intelligence // AI 与日历
        case giftBox      // ✦ 生辰礼匣（仅特制版或庆生洒金主题激活）
    }

    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public var initialTab: SettingsTab
    public var onOpenBirthdayPoster: (() -> Void)?
    public let onClose: () -> Void

    @ViewState private var activeTab: SettingsTab
    @ViewState private var serverURLInput: String = ""
    @ViewState private var allowPrivateHTTP: Bool = true
    @ViewState private var usernameInput: String = ""
    @ViewState private var passwordInput: String = ""
    @ViewState private var isRegisterTab: Bool = false

    @ViewState private var probeText: String?
    @ViewState private var isProbingServer: Bool = false
    @ViewState private var authStatusMessage: String?
    @ViewState private var backupStatusMessage: String?
    @ViewState private var backupIsError: Bool = false
    @ViewState private var isAuthenticating: Bool = false
    @ViewState private var isMergingCloud: Bool = false
    @ViewState private var confirmMergeCloud: Bool = false
    @ViewState private var confirmLogout: Bool = false
    @ViewState private var mergeReportMessage: String?
    @ViewState private var versionCheckMessage: String?
    @ViewState private var isCheckingUpdate: Bool = false
    @ViewState private var pendingUpdateURL: URL? = nil
    @ViewState private var pendingUpdateTag: String? = nil

    // 灵犀大模型配置（API Key 仅进出 Keychain）与外部 ICS 日历订阅
    @ViewState private var aiApiKeyInput: String = ""
    @ViewState private var aiTestMessage: String?
    @ViewState private var isTestingAi: Bool = false
    @ViewState private var hoveredAiPreset: AiProviderPreset? = nil
    @ViewState private var icsUrlInput: String = ""
    @ViewState private var icsNameInput: String = ""
    @ViewState private var icsStatusMessage: String?
    @ViewState private var isFetchingIcs: Bool = false
    @ViewState private var confirmDeleteIcsID: Int? = nil
    @ViewState private var hoveredFocusPreset: Int? = nil
    @ViewState private var highlightCloudForm: Bool = false
    @ViewState private var birthdayNoticeMessage: String?
    @ViewState private var showBirthdayAdminTools: Bool = false
    @ViewState private var showSenderResealButton: Bool = false
    @ViewState private var pendingConflictFolder: URL? = nil

    private let galleryColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 2)

    public init(
        store: WorkspaceCoordinator,
        palette: OrchardPalette,
        initialTab: SettingsTab = .appearance,
        onOpenBirthdayPoster: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.initialTab = initialTab
        self.onOpenBirthdayPoster = onOpenBirthdayPoster
        self.onClose = onClose
        self._activeTab = ViewState(initialValue: initialTab)
    }

    private var showGiftTab: Bool {
        store.editionManifest.isGiftEdition
    }

    private var tabOptions: [OrchardSegmentedControl<SettingsTab>.Option] {
        if showGiftTab {
            return [
                .init(value: .appearance, title: "外观", icon: "paintpalette.fill"),
                .init(value: .desktop, title: "窗口", icon: "macwindow"),
                .init(value: .storage, title: "同步", icon: "icloud.fill"),
                .init(value: .intelligence, title: "AI与日历", icon: "sparkles"),
                .init(value: .giftBox, title: "生日", icon: "gift.fill", isGildedAccent: true)
            ]
        } else {
            return [
                .init(value: .appearance, title: "外观", icon: "paintpalette.fill"),
                .init(value: .desktop, title: "窗口", icon: "macwindow"),
                .init(value: .storage, title: "数据与同步", icon: "icloud.fill"),
                .init(value: .intelligence, title: "AI与日历", icon: "sparkles")
            ]
        }
    }

    public var body: some View {
        ZStack {
            palette.bg
            OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: true, cornerRadius: OrchardRadius.m)

            VStack(alignment: .leading, spacing: 10) {
                // 1. 工坊顶栏
                HStack(spacing: 7) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 19, mode: .flat, solo: true, palette: palette)
                    Text("果签 · 设置")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.ink)

                    HStack(spacing: 4) {
                        Circle()
                            .fill(store.storageMode == .online ? palette.statusJade : palette.brand)
                            .frame(width: 5.5, height: 5.5)
                        Text(store.storageMode == .online ? "云同步" : "仅本地")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                    }
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2)
                    .background(palette.card, in: Capsule(style: .circular))
                    .overlay(Capsule(style: .circular).strokeBorder(palette.line, lineWidth: 0.9))

                    Spacer()

                    OrchardCloseButton(palette: palette, action: onClose)
                }

                if let banner = store.syncErrorBanner {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(palette.fruitCat(.lemon))
                        Text(banner)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.ink)
                            .lineLimit(2)
                    }
                    .padding(7.5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(palette.fruitTone(.lemon), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s)
                            .strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 1)
                    )
                }

                // 2. 分栏织锦导航条
                OrchardSegmentedControl(
                    selection: $activeTab,
                    options: tabOptions,
                    height: 30,
                    palette: palette
                )

                // 3. 单栏主舞台（常态一屏落定，无冗余厚滚动条）
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 10) {
                        switch activeTab {
                        case .appearance:
                            appearanceStudioPane
                        case .desktop:
                            desktopAndShortcutsPane
                        case .storage:
                            storageAndCloudPane
                        case .intelligence:
                            aiAndCalendarPane
                        case .giftBox:
                            birthdayGiftKeepsakePane
                        }
                    }
                    .padding(.vertical, 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .padding(14)

            // 定制宣纸目录冲突决策卡（彻底取代原生冷灰 `NSAlert()`）
            if let conflictFolder = pendingConflictFolder {
                ZStack {
                    Color.black.opacity(palette.isDark ? 0.54 : 0.24)
                        .onTapGesture {
                            pendingConflictFolder = nil
                        }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "externaldrive.badge.questionmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(palette.brand)
                            Text("文件夹里已有果签数据")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(palette.ink)
                            Spacer()
                            OrchardCloseButton(palette: palette) {
                                pendingConflictFolder = nil
                            }
                        }

                        Text("检测到「\(conflictFolder.lastPathComponent)」中已有待办数据。如果你正在用 iCloud 或网盘同步多台电脑，请选择使用现有数据；如果选择覆盖，系统会先自动备份旧文件。")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)

                        OrchardHairline(palette: palette)

                        VStack(spacing: 6) {
                            OrchardButton(
                                "使用该文件夹现有数据（网盘同步推荐）",
                                systemImage: "arrow.down.doc.fill",
                                variant: .primaryVermilion,
                                palette: palette
                            ) {
                                let target = conflictFolder
                                pendingConflictFolder = nil
                                commitStandaloneDirectoryChange(to: target, copyCurrentData: false)
                            }

                            HStack(spacing: 6) {
                                OrchardButton(
                                    "备份旧文件并用当前数据覆盖",
                                    systemImage: "doc.on.doc",
                                    variant: .secondaryPaper,
                                    compact: true,
                                    palette: palette
                                ) {
                                    let target = conflictFolder
                                    pendingConflictFolder = nil
                                    commitStandaloneDirectoryChange(to: target, copyCurrentData: true)
                                }

                                Spacer()

                                OrchardButton(
                                    "取消",
                                    variant: .secondaryPaper,
                                    compact: true,
                                    palette: palette
                                ) {
                                    pendingConflictFolder = nil
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(width: 336)
                    .background {
                        ZStack {
                            palette.cardRaised
                            OrchardMaterialMotifOverlay(palette: palette)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                            .strokeBorder(palette.brand.opacity(0.55), lineWidth: 1.1)
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 12, y: 4)
                }
                .transition(.opacity)
            }
        }
        .frame(width: 388, height: 544, alignment: .topLeading)
        .clipped()
        .presentationBackground(palette.bg)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
        .onAppear {
            if !showGiftTab && activeTab == .giftBox {
                activeTab = .appearance
            }
            if let existingOrigin = store.authSession?.origin {
                serverURLInput = existingOrigin
            } else if serverURLInput.isEmpty {
                serverURLInput = "http://127.0.0.1:8787"
            }
            aiApiKeyInput = store.loadSavedAiApiKey()
        }
    }

    @ViewBuilder
    private var themeBackdropMotif: some View {
        EmptyView()
    }

    // MARK: - Tab 1: 外观与主题（2×3 画廊级东方文房实景主题卡 + 正向不透明度滑轨 + 专注时长步进器）

    private var appearanceStudioPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionBox(
                title: "外观主题",
                trailingBadge: store.themeStyle.title
            ) {
                LazyVGrid(columns: galleryColumns, spacing: 7.5) {
                    ForEach(Array(WorkspaceCoordinator.ThemeStyle.allCases.enumerated()), id: \.element.rawValue) { idx, style in
                        let col = idx % 2
                        let row = idx / 2
                        ThemeGalleryPreviewCard(
                            style: style,
                            isSelected: store.themeStyle == style,
                            hostPalette: palette
                        ) {
                            HapticsEngine.snap()
                            store.switchThemeWithCurtain(
                                style,
                                originNormX: col == 0 ? 0.28 : 0.72,
                                originNormY: 0.24 + Double(row) * 0.16
                            )
                        }
                    }
                }
            }

            sectionBox(title: "窗口质感与专注时长") {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text("窗口不透明度")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                            .frame(width: 72, alignment: .leading)

                        OrchardSlider(
                            value: $store.paperOpacity,
                            in: 0.72...0.98,
                            palette: palette
                        )

                        Text("\(Int((min(0.98, max(0.72, store.paperOpacity)) * 100.0).rounded()))%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.ink)
                            .frame(width: 34, alignment: .trailing)
                    }

                    HStack(spacing: 8) {
                        Text("界面光影与微动效")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                        Spacer()
                        OrchardSegmentedControl(
                            selection: $store.ambientVisualIntensity,
                            options: WorkspaceCoordinator.AmbientVisualIntensity.allCases.map {
                                .init(value: $0, title: $0.label)
                            },
                            height: 25,
                            palette: palette
                        )
                        .frame(width: 158)
                    }

                    HStack(spacing: 5) {
                        Text("默认专注时长")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)

                        Spacer(minLength: 4)

                        ForEach([15, 25, 45], id: \.self) { mins in
                            let sel = (store.focusDurationMinutes == mins)
                            let hov = (hoveredFocusPreset == mins)
                            Button {
                                HapticsEngine.tick()
                                store.focusDurationMinutes = mins
                            } label: {
                                Text("\(mins)分")
                                    .font(.system(size: 9.5, weight: sel ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(sel ? palette.onBrand : (hov ? palette.ink : palette.inkSoft))
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 3)
                                    .background(
                                        sel ? palette.brand : (hov ? palette.cardRaised : palette.wellBg),
                                        in: Capsule(style: .circular)
                                    )
                                    .overlay(
                                        Capsule(style: .circular).strokeBorder(
                                            sel ? Color.clear : (hov ? palette.lineStrong : palette.line),
                                            lineWidth: 0.85
                                        )
                                    )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .onHover { h in
                                if h { hoveredFocusPreset = mins } else if hoveredFocusPreset == mins { hoveredFocusPreset = nil }
                            }
                        }

                        // 直观步进调节器（5–90 分钟，彻底取代语义混淆的钟盘 + 英文 25m 重复徽标）
                        HStack(spacing: 2) {
                            Button {
                                HapticsEngine.tick()
                                store.focusDurationMinutes = max(5, store.focusDurationMinutes - 5)
                            } label: {
                                Image(systemName: "minus")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(store.focusDurationMinutes > 5 ? palette.inkSoft : palette.lineStrong)
                                    .frame(width: 19, height: 20)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.focusDurationMinutes <= 5)

                            Text("\(store.focusDurationMinutes)分钟")
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(palette.ink)
                                .frame(minWidth: 42)

                            Button {
                                HapticsEngine.tick()
                                store.focusDurationMinutes = min(90, store.focusDurationMinutes + 5)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(store.focusDurationMinutes < 90 ? palette.inkSoft : palette.lineStrong)
                                    .frame(width: 19, height: 20)
                            }
                            .buttonStyle(.plain)
                            .disabled(store.focusDurationMinutes >= 90)
                        }
                        .padding(.horizontal, 2)
                        .background(palette.wellBg, in: Capsule(style: .circular))
                        .overlay(Capsule(style: .circular).strokeBorder(palette.line, lineWidth: 0.85))
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: 桌面与操控（三态层级示意图卡 + 实体键帽矩阵 + 版本通道铭牌）

    private var desktopAndShortcutsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionBox(title: "窗口显示方式") {
                HStack(spacing: 7) {
                    DesktopPinIllustrationCard(
                        mode: .desktopWallpaper,
                        title: "固定在桌面",
                        subtitle: "不遮挡其他窗口",
                        isSelected: store.pinMode == .desktopWallpaper,
                        palette: palette
                    ) {
                        store.pinMode = .desktopWallpaper
                    }

                    DesktopPinIllustrationCard(
                        mode: .floatingTop,
                        title: "始终置顶",
                        subtitle: "始终显示在最前",
                        isSelected: store.pinMode == .floatingTop,
                        palette: palette
                    ) {
                        store.pinMode = .floatingTop
                    }

                    DesktopPinIllustrationCard(
                        mode: .menuBarOnly,
                        title: "仅菜单栏",
                        subtitle: "隐藏桌面窗口",
                        isSelected: store.pinMode == .menuBarOnly,
                        palette: palette
                    ) {
                        store.pinMode = .menuBarOnly
                    }
                }
            }

            sectionBox(title: "快捷键") {
                VStack(alignment: .leading, spacing: 6.5) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("启用全局快捷键")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text("在其他软件里也能随时呼出或隐藏果签")
                                .font(.system(size: 9.5))
                                .foregroundStyle(palette.inkFaint)
                        }
                        Spacer()
                        OrchardToggle(isOn: $store.globalHotkeysEnabled, palette: palette)
                    }

                    VStack(spacing: 4.5) {
                        shortcutRow(label: "显示 / 隐藏桌面窗口（全局）", keys: ["⌃", "⌥", "G"], dimmed: !store.globalHotkeysEnabled)
                        shortcutRow(label: "快速添加待办与搜索（全局）", keys: ["⌃", "⌥", "K"], dimmed: !store.globalHotkeysEnabled)
                    }
                    .padding(6.5)
                    .background(palette.wellBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s))

                    LazyVGrid(columns: galleryColumns, spacing: 5) {
                        compactShortcutPair("新建待办", keys: ["⌘", "N"])
                        compactShortcutPair("搜索与快记", keys: ["⌘", "K"])
                        compactShortcutPair("展开 / 收起", keys: ["⌘", "E"])
                        compactShortcutPair("撤销上一步", keys: ["⌘", "Z"])
                        compactShortcutPair("打开设置", keys: ["⌘", ","])
                    }
                    .padding(.top, 1)
                }
            }

            sectionBox(title: "软件版本与更新") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("\(store.editionManifest.bundleDisplayName) · v\(store.appVersion)")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)

                                Text(store.editionManifest.channel == .giftLocked ? "生日纪念版" : "正式版")
                                    .font(.system(size: 8.8, weight: .bold))
                                    .foregroundStyle(store.editionManifest.channel == .giftLocked ? palette.goldInk : palette.brand)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(store.editionManifest.channel == .giftLocked ? palette.goldSoft : palette.brandSoft, in: Capsule())
                            }
                            Text("GitHub: \(GitHubReleaseChecker.repoSlug)")
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(palette.inkFaint)
                        }

                        Spacer()

                        OrchardButton(
                            isCheckingUpdate ? "检查中…" : "检查更新",
                            systemImage: "arrow.triangle.2.circlepath",
                            variant: .secondaryPaper,
                            compact: true,
                            isLoading: isCheckingUpdate,
                            palette: palette
                        ) {
                            checkGitHubUpdate()
                        }
                    }

                    if let vMsg = versionCheckMessage {
                        HStack(spacing: 6) {
                            Text(vMsg)
                                .font(.system(size: 9.8, weight: .medium))
                                .foregroundStyle(pendingUpdateURL != nil ? palette.brand : palette.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 2)
                            if let dlURL = pendingUpdateURL {
                                OrchardButton(
                                    "前往下载 \(pendingUpdateTag ?? "") ↗",
                                    variant: .primaryVermilion,
                                    compact: true,
                                    palette: palette
                                ) {
                                    NSWorkspace.shared.open(dlURL)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func shortcutRow(label: String, keys: [String], dimmed: Bool) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.inkSoft)
            Spacer()
            OrchardKeycapBadge(keys, palette: palette)
        }
        .opacity(dimmed ? 0.45 : 1.0)
    }

    private func compactShortcutPair(_ label: String, keys: [String]) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 9.8, weight: .medium))
                .foregroundStyle(palette.inkSoft)
                .lineLimit(1)
            Spacer(minLength: 4)
            OrchardKeycapBadge(keys, palette: palette)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(palette.wellBg.opacity(0.75), in: RoundedRectangle(cornerRadius: OrchardRadius.xs))
    }

    // MARK: - Tab 3: 存储与云端（双轨切换 + 本地金库备份 + 云同步舱 + 3D 果币合并槽）

    private var storageAndCloudPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionBox(title: "数据保存方式（可随时切换）") {
                HStack(spacing: 7) {
                    modeSwitchCard(
                        mode: .standalone,
                        title: "仅保存在本机",
                        subtitle: "无需联网 · 可选网盘同步",
                        icon: "internaldrive.fill"
                    )
                    modeSwitchCard(
                        mode: .online,
                        title: "云端同步",
                        subtitle: "连接自有服务器 · 多设备同步",
                        icon: "icloud.and.arrow.up.fill"
                    )
                }
            }

            sectionBox(title: "本地数据文件与备份") {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Text("本地数据保存位置")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(palette.inkSoft)
                        Spacer()
                        Button {
                            HapticsEngine.tick()
                            let dbURL = URL(fileURLWithPath: store.standaloneDBPath)
                            if FileManager.default.fileExists(atPath: dbURL.path) {
                                NSWorkspace.shared.activateFileViewerSelecting([dbURL])
                            } else {
                                NSWorkspace.shared.open(dbURL.deletingLastPathComponent())
                            }
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: "arrow.up.forward.app")
                                    .font(.system(size: 9, weight: .semibold))
                                Text("在访达中显示")
                                    .font(.system(size: 9.8, weight: .medium))
                            }
                            .foregroundStyle(palette.inkSoft)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticsEngine.tick()
                            pickCustomStandaloneDirectory()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "folder")
                                    .font(.system(size: 9.5, weight: .semibold))
                                Text("更改文件夹…")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .foregroundStyle(palette.brand)
                        }
                        .buttonStyle(.plain)
                        .help("可更改到 iCloud Drive 或网盘同步文件夹")
                    }

                    Text(displayFriendlyStandaloneDBPath(store.standaloneDBPath))
                        .font(.system(size: 9.2, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(2)
                        .textSelection(.enabled)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.xs))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.xs)
                                .strokeBorder(palette.line, lineWidth: 0.85)
                        )

                    HStack(spacing: 6) {
                        OrchardButton(
                            "导出备份",
                            systemImage: "square.and.arrow.up",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            exportBackupFile()
                        }

                        OrchardButton(
                            "导入恢复",
                            systemImage: "square.and.arrow.down",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            importBackupFile()
                        }

                        Spacer()

                        OrchardButton(
                            "回收站 (\(store.trashItems.count))",
                            systemImage: "trash",
                            variant: .subtleTint,
                            compact: true,
                            palette: palette
                        ) {
                            onClose()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                                store.isTrashSheetOpen = true
                            }
                        }
                    }

                    if let bMsg = backupStatusMessage {
                        Text(bMsg)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(backupIsError ? palette.brand : palette.statusJade)
                    }
                }
            }

            sectionBox(title: "云同步账号") {
                if let session = store.authSession {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(store.failedOutboxCount > 0 ? palette.fruitFill(.lemon) : palette.statusJade)
                                .frame(width: 7, height: 7)
                            Text("\(session.user.username) @ \(session.origin)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            Spacer()
                            OrchardButton(
                                "立即同步",
                                systemImage: "arrow.clockwise",
                                variant: .secondaryPaper,
                                compact: true,
                                isLoading: store.isSyncing,
                                palette: palette
                            ) {
                                Task { await store.triggerSyncNow() }
                            }

                            OrchardButton(
                                confirmLogout ? "确认退出" : "退出登录",
                                variant: confirmLogout ? .dangerConfirm : .secondaryPaper,
                                compact: true,
                                palette: palette
                            ) {
                                if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                if !confirmLogout {
                                    HapticsEngine.tick()
                                    confirmLogout = true
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                                        confirmLogout = false
                                    }
                                } else {
                                    confirmLogout = false
                                    HapticsEngine.snap()
                                    store.logoutOnlineAccount()
                                }
                            }
                        }

                        Text("\(store.lastSyncText) · 账号时区 \(session.user.timezone ?? "Asia/Shanghai")")
                            .font(.system(size: 9.8))
                            .foregroundStyle(palette.inkFaint)

                        if store.failedOutboxCount > 0 {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("有 \(store.failedOutboxCount) 项离线修改尚未同步：\(store.failedOutboxFirstError ?? "原清单已变更")")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.brand)
                                HStack(spacing: 7) {
                                    OrchardButton(
                                        "移入收集箱并重试",
                                        variant: .primaryVermilion,
                                        compact: true,
                                        palette: palette
                                    ) {
                                        Task { await store.retryFailedOutboxInInbox() }
                                    }
                                    OrchardButton(
                                        "跳过失败项",
                                        variant: .secondaryPaper,
                                        compact: true,
                                        palette: palette
                                    ) {
                                        store.discardFailedOutbox()
                                    }
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        }

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text("合并本机单机数据到云端")
                                    .font(.system(size: 10.2, weight: .semibold))
                                    .foregroundStyle(palette.ink)
                                Text("保留云端已有记录，仅上传本机尚未同步的任务与清单")
                                    .font(.system(size: 9, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                            }
                            Spacer(minLength: 4)
                            OrchardButton(
                                isMergingCloud ? "合并中…" : (confirmMergeCloud ? "确认合并上传" : "合并到云端"),
                                systemImage: "icloud.and.arrow.up",
                                variant: confirmMergeCloud ? .primaryVermilion : .secondaryPaper,
                                compact: true,
                                isLoading: isMergingCloud,
                                isDisabled: store.isSyncing || isMergingCloud,
                                palette: palette
                            ) {
                                if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                guard !isMergingCloud else { return }
                                if !confirmMergeCloud {
                                    HapticsEngine.tick()
                                    confirmMergeCloud = true
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 3_500_000_000)
                                        confirmMergeCloud = false
                                    }
                                    return
                                }
                                confirmMergeCloud = false
                                isMergingCloud = true
                                Task { @MainActor in
                                    defer { isMergingCloud = false }
                                    do {
                                        let report = try await store.mergeLocalDataToCloud()
                                        if report.failedCount > 0 {
                                            mergeReportMessage = "合并完成：上传 \(report.pushedTasks) 项、新建 \(report.createdLists) 清单，\(report.failedCount) 项未通过（\(report.firstError ?? "")）"
                                        } else {
                                            mergeReportMessage = "✓ 合并完成：上传 \(report.pushedTasks) 项任务、新建 \(report.createdLists) 个清单（跳过已存在 \(report.skippedAlreadyMerged) 项）"
                                        }
                                    } catch {
                                        mergeReportMessage = "合并失败：\(error.localizedDescription)"
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .background(palette.wellBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: 0.85)
                        )

                        if let msg = mergeReportMessage {
                            Text(msg)
                                .font(.system(size: 9.8, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("登录云同步服务器")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.inkSoft)
                            Spacer()
                            OrchardSegmentedControl(
                                selection: $isRegisterTab,
                                options: [
                                    .init(value: false, title: "登录"),
                                    .init(value: true, title: "注册")
                                ],
                                height: 24,
                                palette: palette
                            )
                            .frame(width: 108)
                        }

                        HStack(spacing: 6) {
                            OrchardTextField(
                                "https://todo.example.com 或 http://100.64.x.x:8787",
                                text: $serverURLInput,
                                icon: "link",
                                monospaced: true,
                                compact: true,
                                palette: palette,
                                onSubmit: probeServerHealth
                            )

                            OrchardButton(
                                isProbingServer ? "检测中…" : "测试连接",
                                variant: .secondaryPaper,
                                compact: true,
                                isLoading: isProbingServer,
                                isDisabled: isProbingServer || serverURLInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                palette: palette
                            ) {
                                probeServerHealth()
                            }
                        }

                        OrchardCheckbox(
                            "允许局域网或内网连接（HTTP）",
                            isOn: $allowPrivateHTTP,
                            fontSize: 10,
                            palette: palette
                        )

                        if let probe = probeText {
                            Text(probe)
                                .font(.system(size: 9.8, weight: .medium))
                                .foregroundStyle(palette.statusJade)
                        }

                        HStack(spacing: 6) {
                            OrchardTextField(
                                "用户名",
                                text: $usernameInput,
                                icon: "person",
                                compact: true,
                                palette: palette
                            )
                            .frame(width: 104)

                            OrchardSecureField(
                                isRegisterTab ? "密码(≥8位)" : "密码",
                                text: $passwordInput,
                                compact: true,
                                palette: palette,
                                onSubmit: performConnect
                            )

                            OrchardButton(
                                isRegisterTab ? "注册并同步" : "登录并同步",
                                variant: .primaryVermilion,
                                compact: true,
                                isLoading: isAuthenticating,
                                isDisabled: serverURLInput.isEmpty || usernameInput.isEmpty || passwordInput.isEmpty,
                                palette: palette
                            ) {
                                performConnect()
                            }
                        }

                        if let err = authStatusMessage {
                            Text(err)
                                .font(.system(size: 9.8, weight: .medium))
                                .foregroundStyle(palette.brand)
                        }
                    }
                    .padding(highlightCloudForm ? 8 : 0)
                    .background(
                        highlightCloudForm ? palette.brandSoft.opacity(0.45) : Color.clear,
                        in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .strokeBorder(highlightCloudForm ? palette.brand.opacity(0.55) : Color.clear, lineWidth: 1)
                    )
                }
            }
        }
    }

    // MARK: - Tab 4: AI 智能助手与外部日历 ICS 同屏订阅

    private var aiAndCalendarPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionBox(title: "AI 智能助手") {
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("开启 AI 智能识别与拆分")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            Text("用于粘贴大段文字自动生成待办、拆分子任务（密钥仅保存在本机钥匙串）")
                                .font(.system(size: 9.2))
                                .foregroundStyle(palette.inkFaint)
                        }
                        Spacer()
                        OrchardToggle(isOn: $store.aiConfig.enabled, palette: palette)
                    }

                    VStack(alignment: .leading, spacing: 7.5) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(AiProviderPreset.allCases) { preset in
                                    let active = store.aiConfig.preset == preset
                                    let hov = hoveredAiPreset == preset
                                    Button {
                                        HapticsEngine.tick()
                                        var next = store.aiConfig
                                        next.preset = preset
                                        next.protocolKind = preset.defaultProtocol
                                        next.baseURL = preset.defaultBaseURL
                                        next.model = preset.defaultModel
                                        next.enabled = true
                                        store.aiConfig = next
                                    } label: {
                                        Text(preset.label)
                                            .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                            .foregroundStyle(active ? palette.onBrand : (hov ? palette.ink : palette.inkSoft))
                                            .padding(.horizontal, 7.5)
                                            .padding(.vertical, 3)
                                            .background(
                                                active ? palette.brand : (hov ? palette.cardRaised : palette.wellBg),
                                                in: Capsule()
                                            )
                                            .overlay(
                                                Capsule().strokeBorder(
                                                    active ? Color.clear : (hov ? palette.lineStrong : palette.line),
                                                    lineWidth: 0.85
                                                )
                                            )
                                    }
                                    .buttonStyle(OrchardPressScaleStyle())
                                    .onHover { h in
                                        if h { hoveredAiPreset = preset } else if hoveredAiPreset == preset { hoveredAiPreset = nil }
                                    }
                                }
                            }
                        }

                        if store.aiConfig.preset == .custom {
                            HStack(spacing: 6) {
                                Text("接口协议")
                                    .font(.system(size: 9.8, weight: .medium))
                                    .foregroundStyle(palette.inkSoft)
                                Spacer()
                                OrchardSegmentedControl(
                                    selection: $store.aiConfig.protocolKind,
                                    options: AiProtocolKind.allCases.map { .init(value: $0, title: $0.label) },
                                    height: 23,
                                    palette: palette
                                )
                                .frame(width: 176)
                            }
                        }

                        HStack(spacing: 6) {
                            OrchardTextField(
                                "接口地址（如 https://api.deepseek.com/v1）",
                                text: $store.aiConfig.baseURL,
                                monospaced: true,
                                compact: true,
                                palette: palette
                            )
                            OrchardTextField(
                                "模型名称",
                                text: $store.aiConfig.model,
                                monospaced: true,
                                compact: true,
                                palette: palette
                            )
                            .frame(width: 108)
                        }

                        HStack(spacing: 6) {
                            OrchardSecureField(
                                "API 密钥（本地 Ollama 可留空）",
                                text: $aiApiKeyInput,
                                compact: true,
                                palette: palette,
                                onSubmit: testAiConnection
                            )
                            .onChange(of: aiApiKeyInput) { _, nextVal in
                                store.saveAiApiKey(nextVal)
                            }

                            OrchardButton(
                                "测试连接",
                                variant: .secondaryPaper,
                                compact: true,
                                isLoading: isTestingAi,
                                isDisabled: !store.aiConfig.enabled || isTestingAi,
                                palette: palette
                            ) {
                                testAiConnection()
                            }
                        }
                    }
                    .opacity(store.aiConfig.enabled ? 1.0 : 0.52)

                    if let msg = aiTestMessage {
                        Text(msg)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(msg.contains("✓") || msg.contains("成功") ? palette.statusJade : palette.brand)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            sectionBox(title: "订阅其他日历（飞书 / iCloud / Outlook / 课程表）") {
                VStack(alignment: .leading, spacing: 7.5) {
                    HStack(spacing: 6) {
                        OrchardTextField(
                            "日历名",
                            text: $icsNameInput,
                            compact: true,
                            palette: palette
                        )
                        .frame(width: 92)

                        OrchardTextField(
                            "https:// 或 webcal:// 订阅地址",
                            text: $icsUrlInput,
                            monospaced: true,
                            compact: true,
                            palette: palette,
                            onSubmit: addIcsUrlSubscription
                        )
                    }

                    HStack(spacing: 6) {
                        OrchardButton(
                            "添加订阅",
                            systemImage: "plus",
                            variant: .primaryVermilion,
                            compact: true,
                            isLoading: isFetchingIcs,
                            isDisabled: icsUrlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            palette: palette
                        ) {
                            addIcsUrlSubscription()
                        }

                        OrchardButton(
                            "导入日历文件…",
                            systemImage: "doc.badge.plus",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            pickLocalIcsFile()
                        }

                        if !store.calendarSubscriptions.isEmpty {
                            Spacer()
                            OrchardButton(
                                "刷新全部",
                                systemImage: "arrow.clockwise",
                                variant: .subtleTint,
                                compact: true,
                                isLoading: isFetchingIcs,
                                palette: palette
                            ) {
                                isFetchingIcs = true
                                Task { @MainActor in
                                    await store.refreshCalendarSubscriptions()
                                    isFetchingIcs = false
                                    icsStatusMessage = "✓ 已刷新 \(store.calendarSubscriptions.count) 个外部日历"
                                }
                            }
                        }
                    }

                    if let imsg = icsStatusMessage {
                        Text(imsg)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                    }

                    ForEach(store.calendarSubscriptions) { sub in
                        HStack(spacing: 6) {
                            // 严守 `AGENTS.md` 形状规矩：非果子归属一律用圆角小方矿物色签，不用圆点
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(Color(hex: sub.color))
                                .frame(width: 9, height: 9)

                            Text(sub.name)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)

                            Spacer()

                            if let err = sub.last_error {
                                Text(err)
                                    .font(.system(size: 9))
                                    .foregroundStyle(palette.brand)
                                    .lineLimit(1)
                            }

                            let isConfirmingIcsDel = (confirmDeleteIcsID == sub.id)
                            Button {
                                if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                if !isConfirmingIcsDel {
                                    HapticsEngine.tick()
                                    confirmDeleteIcsID = sub.id
                                    let sid = sub.id
                                    Task { @MainActor in
                                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                                        if confirmDeleteIcsID == sid { confirmDeleteIcsID = nil }
                                    }
                                } else {
                                    confirmDeleteIcsID = nil
                                    HapticsEngine.snap()
                                    store.removeCalendarSubscription(id: sub.id)
                                }
                            } label: {
                                if isConfirmingIcsDel {
                                    Text("确认移除")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(palette.onSeal)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(palette.sealVermilion, in: Capsule())
                                } else {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.inkSoft)
                                        .frame(width: 22, height: 20)
                                }
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .help("两步确认取消订阅此外部日历")
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(palette.wellBg, in: RoundedRectangle(cornerRadius: OrchardRadius.xs))
                    }
                }
            }
        }
    }

    // MARK: - Tab 5: 生辰礼匣特席（泥金手书藏宝阁）

    private var birthdayGiftKeepsakePane: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("✦ \(store.birthdayProfile.scrollHeadline)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(palette.brand)
                    Spacer()
                    Text("专属印章「\(store.birthdayProfile.sealText)」")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.goldInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(palette.goldSoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.goldAccent.opacity(0.65), lineWidth: 0.85))
                }

                VStack(alignment: .leading, spacing: 4) {
                    ForEach(store.birthdayProfile.blessingLines, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.goldSoft.opacity(palette.isDark ? 0.45 : 0.65), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s)
                        .strokeBorder(palette.goldAccent.opacity(0.55), lineWidth: 0.9)
                )

                HStack {
                    Text("—— \(store.birthdayProfile.senderSignature)")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Text("✦ \(store.birthdayProfile.formattedBirthdayLabel) · 生日特别定制")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.goldInk)
                }

                HStack(spacing: 8) {
                    OrchardButton(
                        "重温生日贺卡",
                        systemImage: "gift.fill",
                        variant: .primaryVermilion,
                        palette: palette
                    ) {
                        HapticsEngine.stamp()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            store.replayBirthdayOpeningCeremony()
                        }
                    }

                    if let openPoster = onOpenBirthdayPoster {
                        OrchardButton(
                            "保存生日纪念卡",
                            systemImage: "photo.artframe",
                            variant: .goldKeepsake,
                            palette: palette
                        ) {
                            onClose()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                                openPoster()
                            }
                        }
                    }

                    Spacer()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .strokeBorder(palette.goldAccent.opacity(0.75), lineWidth: 1.15)
            )

            sectionBox(title: "生日心愿待办") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        OrchardButton(
                            "添加生日心愿",
                            systemImage: "sparkles",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            let added = store.seedBirthdayRitualTasks(force: true)
                            birthdayNoticeMessage = added > 0
                                ? "✓ 已添加 \(added) 项生日心愿"
                                : "今天的生日心愿已经在列表里啦"
                        }

                        OrchardButton(
                            "移除未完心愿",
                            systemImage: "tray.and.arrow.down",
                            variant: .secondaryPaper,
                            compact: true,
                            palette: palette
                        ) {
                            let removed = store.archivePendingBirthdayRitualTasks()
                            birthdayNoticeMessage = removed > 0
                                ? "✓ 已移除 \(removed) 项未完生日心愿（可撤销）"
                                : "当前没有未完成的生日心愿"
                        }

                        Spacer()

                        if showSenderResealButton || NSEvent.modifierFlags.contains(.option) {
                            Button {
                                HapticsEngine.tick()
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    showBirthdayAdminTools.toggle()
                                    showSenderResealButton = true
                                }
                            } label: {
                                HStack(spacing: 2) {
                                    Text("送礼设置")
                                        .font(.system(size: 9.5, weight: .medium))
                                    Image(systemName: showBirthdayAdminTools ? "chevron.up" : "chevron.down")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .foregroundStyle(palette.inkFaint)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if showBirthdayAdminTools && showSenderResealButton {
                        OrchardButton(
                            "重置首次开屏动画（送礼者专用）",
                            systemImage: "envelope.badge.shield.half.filled",
                            variant: .goldKeepsake,
                            compact: true,
                            palette: palette
                        ) {
                            store.resealBirthdayGiftForFirstOpen(presentImmediately: false)
                            birthdayNoticeMessage = "✓ 已重置：下次打开应用时将自动播放三幕生日贺卡"
                        }
                    }

                    if let msg = birthdayNoticeMessage {
                        Text(msg)
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.brand)
                    }
                }
            }
        }
    }

    // MARK: - 通用器物卡片容器

    @ViewBuilder
    private func sectionBox<Content: View>(
        title: String,
        trailingBadge: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7.5) {
            HStack {
                Text(title)
                    .font(.system(size: 10.8, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                Spacer()
                if let badge = trailingBadge {
                    Text(badge)
                        .font(.system(size: 9.2, weight: .semibold))
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.brandSoft, in: Capsule())
                }
            }
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }

    private func modeSwitchCard(mode: StorageMode, title: String, subtitle: String, icon: String) -> some View {
        let selected = (store.storageMode == mode)
        return Button {
            HapticsEngine.snap()
            if mode == .online && store.authSession == nil {
                withAnimation(OrchardMotion.snappy) {
                    highlightCloudForm = true
                    authStatusMessage = "请在下方填写果签服务地址并登录账号，登录成功后将自动启用云端同步"
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_800_000_000)
                    withAnimation(.easeOut(duration: 0.25)) {
                        highlightCloudForm = false
                    }
                }
            } else {
                highlightCloudForm = false
                store.switchStorageMode(mode)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4.5) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selected ? palette.brand : palette.inkFaint)
                    Text(title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.brand)
                    }
                }
                Text(subtitle)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }
            .padding(8.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.brandSoft : palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s)
                    .strokeBorder(selected ? palette.brand : palette.line, lineWidth: selected ? 1.25 : 0.95)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
    }

    // MARK: - 文件面板与网络动作

    private func pickCustomStandaloneDirectory() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        panel.title = "选择本地数据保存文件夹（可选 iCloud Drive 或网盘同步文件夹）"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择此目录"
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        if store.standaloneDatabaseExists(in: folder) {
            withAnimation(.easeOut(duration: 0.16)) {
                pendingConflictFolder = folder
            }
            return
        }
        commitStandaloneDirectoryChange(to: folder, copyCurrentData: true)
    }

    private func displayFriendlyStandaloneDBPath(_ rawPath: String) -> String {
        let tmpRoot = FileManager.default.temporaryDirectory.path
        if rawPath.hasPrefix(tmpRoot) || rawPath.hasPrefix("/var/folders/") || rawPath.hasPrefix("/private/var/folders/") {
            let fname = URL(fileURLWithPath: rawPath).lastPathComponent
            return "~/Library/Application Support/GuoQianDesk/\(fname.isEmpty ? "standalone.sqlite" : fname)"
        }
        return (rawPath as NSString).abbreviatingWithTildeInPath
    }

    private func commitStandaloneDirectoryChange(to folder: URL, copyCurrentData: Bool) {
        do {
            try store.changeStandaloneDirectory(
                to: folder,
                copyCurrentData: copyCurrentData,
                backupExistingFirst: true
            )
            backupIsError = false
            backupStatusMessage = copyCurrentData
                ? "✓ 已将本地数据迁移至 \(folder.lastPathComponent)"
                : "✓ 已加载 \(folder.lastPathComponent) 中的现有数据"
        } catch {
            backupIsError = true
            backupStatusMessage = "切换目录失败：\(error.localizedDescription)"
        }
    }

    private func exportBackupFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSSavePanel()
        panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        panel.title = "导出果签数据备份"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "guoqian-desk-backup-\(store.todayYMD).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try store.exportStandaloneJSON(to: url)
            backupIsError = false
            backupStatusMessage = "✓ 已导出备份至 \(url.lastPathComponent)"
        } catch {
            backupIsError = true
            backupStatusMessage = "导出备份失败：\(error.localizedDescription)"
        }
    }

    private func importBackupFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        panel.title = "选择要恢复的果签备份文件"
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let counts = try store.importStandaloneJSON(from: url)
            backupIsError = false
            backupStatusMessage = "✓ 已恢复 \(counts.taskCount) 项任务与 \(counts.completionCount) 条完成记录"
        } catch {
            backupIsError = true
            backupStatusMessage = "导入备份失败：\(error.localizedDescription)"
        }
    }

    private func probeServerHealth() {
        isProbingServer = true
        Task { @MainActor in
            defer { isProbingServer = false }
            do {
                let clean = try GuoQianAPIClient.normalizeOrigin(serverURLInput, allowPrivateHTTP: allowPrivateHTTP)
                let (h, ms) = try await store.apiClient.checkHealth(origin: clean)
                probeText = "✓ 服务在线（版本 \(h.version ?? "v1") · 延迟 \(ms)ms）"
                authStatusMessage = nil
            } catch {
                probeText = nil
                authStatusMessage = error.localizedDescription
            }
        }
    }

    private func performConnect() {
        isAuthenticating = true
        authStatusMessage = nil
        Task { @MainActor in
            defer { isAuthenticating = false }
            do {
                try await store.connectOnlineAccount(
                    rawOrigin: serverURLInput,
                    allowPrivateHTTP: allowPrivateHTTP,
                    username: usernameInput,
                    password: passwordInput,
                    isRegister: isRegisterTab
                )
                passwordInput = ""
            } catch {
                authStatusMessage = error.localizedDescription
            }
        }
    }

    private func checkGitHubUpdate() {
        isCheckingUpdate = true
        pendingUpdateURL = nil
        pendingUpdateTag = nil
        versionCheckMessage = "正在检查 GitHub 最新版本…"
        Task { @MainActor in
            defer { isCheckingUpdate = false }
            do {
                let manifest = store.editionManifest
                let (latest, hasNewer) = try await GitHubReleaseChecker.checkLatest(
                    currentVersion: store.appVersion,
                    channel: manifest.channel,
                    releaseTagPrefix: manifest.releaseTagPrefix
                )
                if hasNewer {
                    pendingUpdateTag = latest.tagName
                    pendingUpdateURL = URL(string: latest.htmlURL)
                    versionCheckMessage = "发现新版本 \(latest.tagName)"
                } else if manifest.channel == .giftLocked {
                    versionCheckMessage = "✓ 当前已是 \(manifest.bundleDisplayName) v\(store.appVersion) 专属纪念版"
                } else {
                    versionCheckMessage = "✓ 当前 v\(store.appVersion) 已是最新发布版本（\(latest.tagName)）"
                }
            } catch {
                if store.editionManifest.channel == .giftLocked {
                    versionCheckMessage = "✓ 当前已是 \(store.editionManifest.bundleDisplayName) v\(store.appVersion) 专属纪念版"
                } else {
                    versionCheckMessage = error.localizedDescription
                }
            }
        }
    }

    private func testAiConnection() {
        isTestingAi = true
        aiTestMessage = nil
        store.saveAiApiKey(aiApiKeyInput)
        Task { @MainActor in
            defer { isTestingAi = false }
            do {
                let msg = try await store.aiClient.testDirectConnection(config: store.aiConfig, apiKey: aiApiKeyInput)
                aiTestMessage = "✓ \(msg)"
            } catch {
                aiTestMessage = "✕ \(error.localizedDescription)"
            }
        }
    }

    private func addIcsUrlSubscription() {
        let rawURL = icsUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else { return }
        isFetchingIcs = true
        icsStatusMessage = nil
        Task { @MainActor in
            let err = await store.addAndFetchCalendarSubscription(url: rawURL, name: icsNameInput)
            isFetchingIcs = false
            if let e = err {
                icsStatusMessage = "✕ \(e)"
            } else {
                icsUrlInput = ""
                icsNameInput = ""
                icsStatusMessage = "✓ 日历已同步（当天共 \(store.selectedDayIcsEvents.count) 项日程）"
            }
        }
    }

    private func pickLocalIcsFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        panel.prompt = "导入日历文件"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let data = try? Data(contentsOf: url),
           let content = String(data: data, encoding: .utf8) {
            let name = icsNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? url.deletingPathExtension().lastPathComponent
                : icsNameInput
            store.importLocalIcsContent(icsText: content, name: name)
            icsNameInput = ""
            icsStatusMessage = "✓ 已导入本地日历「\(name)」"
        } else {
            icsStatusMessage = "✕ 读取日历文件失败"
        }
    }
}

// MARK: - 画廊级东方文房实景主题预演卡（`ThemeGalleryPreviewCard` — 去冗余嵌套框、纸墨直呈）

private struct ThemeGalleryPreviewCard: View {
    let style: WorkspaceCoordinator.ThemeStyle
    let isSelected: Bool
    let hostPalette: OrchardPalette
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    var body: some View {
        let tp = OrchardPalette.resolve(style)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 5.5) {
                HStack(spacing: 4.5) {
                    Image(systemName: style.iconName)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(tp.brand)
                    Text(style.title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(tp.ink)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    if isSelected {
                        Text("当前")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(tp.onBrand)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(tp.brand, in: Capsule())
                    }
                }

                // 单层极简界面色阶与四果对比度采样条（不再套内层小卡片框）
                HStack(spacing: 5) {
                    HStack(spacing: 3) {
                        Circle()
                            .strokeBorder(tp.islandGlowEnd, lineWidth: 1.5)
                            .frame(width: 6.5, height: 6.5)
                        Capsule()
                            .fill(tp.islandInk.opacity(0.65))
                            .frame(width: 14, height: 2.5)
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 12)
                    .background(tp.islandBg, in: Capsule())

                    Spacer(minLength: 0)

                    HStack(spacing: 3.5) {
                        ForEach(FruitKind.allCases) { fk in
                            Circle()
                                .fill(tp.fruitFill(fk))
                                .overlay(Circle().strokeBorder(tp.isDark ? tp.fruitDeep(fk) : tp.fruitLine.opacity(0.55), lineWidth: 0.6))
                                .frame(width: 6, height: 6)
                        }
                    }
                }

                Text(style.materialSubtitle)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(tp.inkSoft)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .fill(tp.bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(
                        isSelected ? hostPalette.brand : (isHovered ? tp.lineStrong : tp.line),
                        lineWidth: isSelected ? 1.5 : 0.95
                    )
            )
            .shadow(color: isSelected ? hostPalette.raisedShadowColor.opacity(0.14) : .clear, radius: 4, y: 1.5)
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
    }
}

// MARK: - 三态桌面层级微缩插画卡（`DesktopPinIllustrationCard` — 清晰红绿灯普通窗口 vs 朱砂果签窗口对比）

private struct DesktopPinIllustrationCard: View {
    let mode: WorkspaceCoordinator.WindowPinMode
    let title: String
    let subtitle: String
    let isSelected: Bool
    let palette: OrchardPalette
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    private var simulatedOtherAppWindow: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 1.5) {
                Circle().fill(palette.inkFaint.opacity(0.55)).frame(width: 2.4, height: 2.4)
                Circle().fill(palette.inkFaint.opacity(0.45)).frame(width: 2.4, height: 2.4)
                Circle().fill(palette.inkFaint.opacity(0.35)).frame(width: 2.4, height: 2.4)
                Spacer()
            }
            Capsule().fill(palette.lineStrong.opacity(0.45)).frame(width: 18, height: 2)
            Capsule().fill(palette.line.opacity(0.55)).frame(width: 13, height: 2)
        }
        .padding(3.5)
        .frame(width: 34, height: 21)
        .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: 2.8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 2.8, style: .continuous).strokeBorder(palette.lineStrong, lineWidth: 0.85))
    }

    private func simulatedStickerCard(elevated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 2) {
                Circle().fill(palette.brand).frame(width: 3.4, height: 3.4)
                Capsule().fill(palette.brand.opacity(0.55)).frame(width: 10, height: 2)
            }
            Capsule().fill(palette.brand.opacity(0.32)).frame(width: 15, height: 1.8)
            Capsule().fill(palette.brand.opacity(0.24)).frame(width: 12, height: 1.8)
        }
        .padding(3.5)
        .frame(width: 24, height: 22)
        .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 2.8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 2.8, style: .continuous).strokeBorder(palette.brand, lineWidth: elevated ? 1.15 : 0.9))
        .shadow(color: elevated ? palette.raisedShadowColor.opacity(0.22) : .clear, radius: 2.5, y: 1)
    }

    var body: some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            VStack(spacing: 5) {
                // 微缩桌面剖面示意图（带三圆点普通软件窗口 vs 带朱砂果标果签卡）
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(palette.wellBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .strokeBorder(palette.line, lineWidth: 0.8)
                        )

                    // 顶部模拟菜单栏细带
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(mode == .menuBarOnly ? palette.brand : palette.inkFaint.opacity(0.45))
                                .frame(width: 9, height: 3.5)
                                .padding(.trailing, 4)
                        }
                        .frame(height: 6)
                        .background(palette.line.opacity(0.35))
                        Spacer()
                    }

                    switch mode {
                    case .desktopWallpaper:
                        // 果签贴在壁纸层右侧，带三圆点的其他软件窗口叠在左前不遮挡视线
                        simulatedStickerCard(elevated: false)
                            .offset(x: 15, y: 3)
                        simulatedOtherAppWindow
                            .offset(x: -7, y: 2)

                    case .floatingTop:
                        // 其他软件窗口在后，果签窗口浮于最前
                        simulatedOtherAppWindow
                            .opacity(0.75)
                            .offset(x: -8, y: 2)
                        simulatedStickerCard(elevated: true)
                            .offset(x: 12, y: 3)

                    case .menuBarOnly:
                        // 菜单栏垂下签匣，桌面净空
                        simulatedStickerCard(elevated: true)
                            .frame(height: 19)
                            .offset(x: 14, y: -1)
                    }
                }
                .frame(height: 38)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

                Text(title)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .semibold))
                    .foregroundStyle(isSelected ? palette.ink : palette.inkSoft)
                    .lineLimit(1)

                Text(subtitle)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }
            .padding(7)
            .frame(maxWidth: .infinity)
            .background(
                isSelected ? palette.brandSoft.opacity(0.65) : (isHovered ? palette.cardRaised : palette.card),
                in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(isSelected ? palette.brand : (isHovered ? palette.lineStrong : palette.line), lineWidth: isSelected ? 1.25 : 0.9)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
    }
}
