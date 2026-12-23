import GuoQianDeskCore
import SwiftUI

/// 顶栏 `⚙️` 专属宣纸快捷控制匣（彻底取代系统默认冷灰 `NSMenu` 下拉菜单）：
/// - 顶部 `3 × 2` 六色文房纸样微缩色卡，支持不关闭弹窗实时连点预览全局换肤；
/// - 中段三态桌面驻留触感卡（`贴在桌面` / `浮于最前` / `仅菜单栏`）；
/// - `2 × 4` 精品功能便当格（`今日小结` / `纪念卡片` / `倒数纪念日` / `节气印章` / `智能排程` / `新建清单` / `回收站` / `贴边小条`）；
/// - 底栏醒目直达 `偏好设置与云同步… ⌘,` 与桌面显隐切换。
public struct OrchardControlCenterPopover: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let isMenuBarPopover: Bool
    public let shouldShowBirthdayFeatures: Bool

    public let onDismiss: () -> Void
    public let onOpenEveningReview: () -> Void
    public let onOpenDayPoster: () -> Void
    public let onOpenCountdownCabinet: () -> Void
    public let onOpenSealCabinet: () -> Void
    public let onOpenSmartPlanner: () -> Void
    public let onCreateNewCustomList: () -> Void
    public let onOpenTrash: () -> Void
    public let onOpenSettings: () -> Void

    private let themeColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)
    private let bentoColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 2)

    public init(
        store: WorkspaceCoordinator,
        palette: OrchardPalette,
        isMenuBarPopover: Bool,
        shouldShowBirthdayFeatures: Bool,
        onDismiss: @escaping () -> Void,
        onOpenEveningReview: @escaping () -> Void,
        onOpenDayPoster: @escaping () -> Void,
        onOpenCountdownCabinet: @escaping () -> Void,
        onOpenSealCabinet: @escaping () -> Void,
        onOpenSmartPlanner: @escaping () -> Void,
        onCreateNewCustomList: @escaping () -> Void,
        onOpenTrash: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.isMenuBarPopover = isMenuBarPopover
        self.shouldShowBirthdayFeatures = shouldShowBirthdayFeatures
        self.onDismiss = onDismiss
        self.onOpenEveningReview = onOpenEveningReview
        self.onOpenDayPoster = onOpenDayPoster
        self.onOpenCountdownCabinet = onOpenCountdownCabinet
        self.onOpenSealCabinet = onOpenSealCabinet
        self.onOpenSmartPlanner = onOpenSmartPlanner
        self.onCreateNewCustomList = onCreateNewCustomList
        self.onOpenTrash = onOpenTrash
        self.onOpenSettings = onOpenSettings
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // 1. 顶部铭牌与状态徽标
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        store.failedOutboxCount > 0
                            ? palette.fruitFill(.lemon)
                            : (store.storageMode == .online ? palette.statusJade : palette.brand)
                    )
                    .frame(width: 6.5, height: 6.5)

                Text("果签 · 快捷设置")
                    .font(.system(size: 12, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)

                Text(store.storageMode == .online ? "云同步" : "仅本地")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(palette.trayBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.8))

                Spacer(minLength: 4)

                if shouldShowBirthdayFeatures {
                    Button {
                        HapticsEngine.stamp()
                        dismissThen {
                            store.replayBirthdayOpeningCeremony()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "gift.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            Text("生日贺卡")
                                .font(.system(size: 9.5, weight: .bold, design: .serif))
                        }
                        .foregroundStyle(palette.goldInk)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(palette.goldSoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.goldAccent.opacity(0.68), lineWidth: 0.85))
                    }
                    .buttonStyle(.plain)
                }
            }

            OrchardHairline(palette: palette)

            // 2. 六色东方文房纸样实时切换带（点击不关弹层，方便连点对比六套材质）
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("外观主题")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Text(store.themeStyle.materialSubtitle)
                        .font(.system(size: 9.5, weight: .medium, design: .serif))
                        .foregroundStyle(palette.inkFaint)
                }

                LazyVGrid(columns: themeColumns, spacing: 5) {
                    ForEach(WorkspaceCoordinator.ThemeStyle.allCases, id: \.rawValue) { style in
                        MiniPaperSwatchTile(
                            style: style,
                            isSelected: store.themeStyle == style,
                            hostPalette: palette
                        ) {
                            HapticsEngine.snap()
                            store.switchThemeWithCurtain(style, originNormX: 0.88, originNormY: 0.08)
                        }
                    }
                }
            }

            // 3. 三态桌面驻留触感选择器
            VStack(alignment: .leading, spacing: 5) {
                Text("桌面显示模式")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSoft)

                HStack(spacing: 5) {
                    pinModeTile(
                        mode: .desktopWallpaper,
                        title: "固定在桌面",
                        subtitle: "不挡窗口",
                        icon: "menubar.dock.rectangle"
                    )
                    pinModeTile(
                        mode: .floatingTop,
                        title: "始终置顶",
                        subtitle: "总在最前",
                        icon: "pin.fill"
                    )
                    pinModeTile(
                        mode: .menuBarOnly,
                        title: "仅菜单栏",
                        subtitle: "隐藏窗口",
                        icon: "menubar.rectangle"
                    )
                }
            }

            // 4. 2 × 4 精品功能便当格
            VStack(alignment: .leading, spacing: 5) {
                Text("常用功能")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSoft)

                LazyVGrid(columns: bentoColumns, spacing: 5.5) {
                    ControlBentoTile(
                        icon: "moon.stars.fill",
                        title: "今日小结",
                        subtitle: "回顾与移到明天",
                        accent: palette.brand,
                        palette: palette
                    ) {
                        dismissThen(onOpenEveningReview)
                    }

                    ControlBentoTile(
                        icon: "photo.artframe",
                        title: "今日分享图",
                        subtitle: "保存高清图片",
                        accent: palette.goldAccent,
                        palette: palette
                    ) {
                        dismissThen(onOpenDayPoster)
                    }

                    ControlBentoTile(
                        icon: "hourglass",
                        title: "倒数日",
                        subtitle: "共 \(store.countdowns.count) 个日子",
                        accent: palette.fruitCat(.tanghulu),
                        palette: palette
                    ) {
                        dismissThen(onOpenCountdownCabinet)
                    }

                    ControlBentoTile(
                        icon: "seal.fill",
                        title: "节气徽章",
                        subtitle: "已解锁 \(store.unlockedSealCount)/24",
                        accent: palette.brand,
                        palette: palette
                    ) {
                        dismissThen(onOpenSealCabinet)
                    }

                    ControlBentoTile(
                        icon: "wand.and.stars",
                        title: "自动排时间",
                        subtitle: "安排今日空闲",
                        accent: palette.fruitCat(.tennis),
                        palette: palette
                    ) {
                        dismissThen(onOpenSmartPlanner)
                    }

                    ControlBentoTile(
                        icon: "folder.badge.plus",
                        title: "新建清单",
                        subtitle: "自定义分类与颜色",
                        accent: palette.fruitCat(.bread),
                        palette: palette
                    ) {
                        dismissThen(onCreateNewCustomList)
                    }

                    ControlBentoTile(
                        icon: "trash",
                        title: "回收站",
                        subtitle: store.trashItems.isEmpty ? "当前为空" : "\(store.trashItems.count) 项可还原",
                        accent: palette.inkSoft,
                        palette: palette
                    ) {
                        dismissThen(onOpenTrash)
                    }

                    if isMenuBarPopover {
                        ControlBentoTile(
                            icon: store.isDesktopStickerHidden ? "macwindow.badge.plus" : "eye.slash",
                            title: store.isDesktopStickerHidden ? "显示桌面窗口" : "隐藏桌面窗口",
                            subtitle: store.isDesktopStickerHidden ? "放回桌面" : "仅留菜单栏",
                            accent: palette.inkSoft,
                            palette: palette
                        ) {
                            dismissThen {
                                store.toggleDesktopStickerVisibility()
                            }
                        }
                    } else {
                        ControlBentoTile(
                            icon: "sidebar.right",
                            title: "收起为侧边栏",
                            subtitle: "停靠屏幕边缘",
                            accent: palette.inkSoft,
                            palette: palette
                        ) {
                            dismissThen {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                                    store.desktopStage = .edgeRibbon
                                }
                            }
                        }
                    }
                }
            }

            OrchardHairline(palette: palette)

            // 5. 底栏：设置与云同步主入口 + 桌面显隐快切
            HStack(spacing: 6) {
                FooterSettingsMainButton(
                    hasAlert: store.failedOutboxCount > 0 || store.syncErrorBanner != nil,
                    palette: palette
                ) {
                    dismissThen(onOpenSettings)
                }

                if !isMenuBarPopover {
                    OrchardButton(
                        "隐藏窗口",
                        systemImage: "eye.slash",
                        variant: .secondaryPaper,
                        compact: true,
                        palette: palette
                    ) {
                        dismissThen {
                            store.hideDesktopSticker()
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 294)
        .orchardPopoverChrome(palette: palette)
    }

    private func dismissThen(_ block: @escaping () -> Void) {
        onDismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            block()
        }
    }

    private func pinModeTile(
        mode: WorkspaceCoordinator.WindowPinMode,
        title: String,
        subtitle: String,
        icon: String
    ) -> some View {
        let active = (store.pinMode == mode)
        return Button {
            HapticsEngine.tick()
            if mode == .menuBarOnly && !isMenuBarPopover {
                dismissThen {
                    store.pinMode = .menuBarOnly
                }
            } else {
                store.pinMode = mode
            }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 3.5) {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(active ? palette.brand : palette.inkSoft)
                    Text(title)
                        .font(.system(size: 10, weight: active ? .bold : .semibold))
                        .foregroundStyle(active ? palette.ink : palette.inkSoft)
                        .lineLimit(1)
                }
                Text(subtitle)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(
                active ? palette.brandSoft : palette.card,
                in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(active ? palette.brand : palette.line, lineWidth: active ? 1.15 : 0.9)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
    }
}

private struct MiniPaperSwatchTile: View {
    let style: WorkspaceCoordinator.ThemeStyle
    let isSelected: Bool
    let hostPalette: OrchardPalette
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    var body: some View {
        let tp = OrchardPalette.resolve(style)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: style.iconName)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(tp.brand)
                    Spacer(minLength: 2)
                    if isSelected {
                        ZStack {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(tp.brand)
                                .frame(width: 11, height: 11)
                            Text("✓")
                                .font(.system(size: 7.5, weight: .bold, design: .serif))
                                .foregroundStyle(tp.onBrand)
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(tp.card)
                            .frame(width: 12, height: 8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .strokeBorder(tp.lineStrong, lineWidth: 0.75)
                            )
                    }
                }

                Text(style.title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .semibold))
                    .foregroundStyle(tp.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .fill(tp.bg)
                    if style == .festiveGilded {
                        RoundedRectangle(cornerRadius: OrchardRadius.s - 2, style: .continuous)
                            .strokeBorder(tp.goldAccent.opacity(0.45), lineWidth: 0.75)
                            .padding(1.8)
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(
                        isSelected ? hostPalette.brand : (isHovered ? tp.lineStrong : tp.line),
                        lineWidth: isSelected ? 1.45 : 0.95
                    )
            )
            .shadow(color: isSelected ? hostPalette.brand.opacity(0.18) : .clear, radius: 4, y: 1.5)
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
        .help("\(style.title) · \(style.materialSubtitle)")
    }
}

private struct ControlBentoTile: View {
    let icon: String
    let title: String
    let subtitle: String
    let accent: Color
    let palette: OrchardPalette
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    var body: some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
                    .background(
                        palette.trayBg,
                        in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 8.8, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7.5)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isHovered ? palette.cardRaised : palette.card,
                in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(isHovered ? palette.lineStrong : palette.line, lineWidth: 0.9)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
    }
}

/// 顶部状态栏图标右键呼出的「四果铺 · 状态栏快控匣」（彻底根除 20 项原生冷灰 `NSMenu`）：
/// - 支持在顶部状态栏直接不关窗连点预览 6 套东方文房材质主题；
/// - 一键切换桌面驻留模式（贴在桌面 / 浮于最前 / 仅菜单栏）与本地/云端存储；
/// - 直达寻签令速记、生日贺卡重温、偏好设置工坊与两步防误触退出。
public struct OrchardMenuBarQuickPopoverView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let onDismiss: () -> Void
    public let onToggleSticker: () -> Void
    public let onOpenQuickCapture: () -> Void
    public let onReplayBirthdayGift: () -> Void
    public let onOpenSettings: () -> Void
    public let onQuitApp: () -> Void

    @ViewState private var confirmQuit: Bool = false

    private let themeColumns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)
    private let bentoColumns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 2)

    public init(
        store: WorkspaceCoordinator,
        onDismiss: @escaping () -> Void,
        onToggleSticker: @escaping () -> Void,
        onOpenQuickCapture: @escaping () -> Void,
        onReplayBirthdayGift: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuitApp: @escaping () -> Void
    ) {
        self.store = store
        self.onDismiss = onDismiss
        self.onToggleSticker = onToggleSticker
        self.onOpenQuickCapture = onOpenQuickCapture
        self.onReplayBirthdayGift = onReplayBirthdayGift
        self.onOpenSettings = onOpenSettings
        self.onQuitApp = onQuitApp
    }

    private var palette: OrchardPalette {
        OrchardPalette.resolve(store.themeStyle)
    }

    private var shouldShowBirthday: Bool {
        store.editionManifest.isGiftEdition
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // 1. 顶部铭牌与同步徽章
            HStack(spacing: 6) {
                FruitEmblemCanvas(kind: .tanghulu, size: 16, mode: .flat, solo: true, tiny: true, palette: palette)
                Text("果签 · 快捷菜单")
                    .font(.system(size: 12, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)

                Spacer(minLength: 4)

                if store.authSession != nil {
                    OrchardButton(
                        store.storageMode == .online ? "立即同步" : "开启云同步",
                        systemImage: "arrow.triangle.2.circlepath",
                        variant: .subtleTint,
                        compact: true,
                        palette: palette
                    ) {
                        if store.storageMode == .online {
                            Task { await store.triggerSyncNow() }
                        } else {
                            store.switchStorageMode(.online)
                        }
                    }
                } else {
                    Text("仅本地")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.trayBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.8))
                }
            }

            OrchardHairline(palette: palette)

            // 2. 六色文房纸样实时换肤格
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("外观主题")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Text(store.themeStyle.materialSubtitle)
                        .font(.system(size: 9.2, weight: .medium, design: .serif))
                        .foregroundStyle(palette.inkFaint)
                }

                LazyVGrid(columns: themeColumns, spacing: 5) {
                    ForEach(WorkspaceCoordinator.ThemeStyle.allCases, id: \.rawValue) { style in
                        MiniPaperSwatchTile(
                            style: style,
                            isSelected: store.themeStyle == style,
                            hostPalette: palette
                        ) {
                            HapticsEngine.snap()
                            store.switchThemeWithCurtain(style, originNormX: 0.88, originNormY: 0.08)
                        }
                    }
                }
            }

            // 3. 三态桌面显示方式
            VStack(alignment: .leading, spacing: 5) {
                Text("窗口显示方式")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSoft)

                HStack(spacing: 5) {
                    menuPinTile(.desktopWallpaper, title: "固定在桌面", icon: "menubar.dock.rectangle")
                    menuPinTile(.floatingTop, title: "始终置顶", icon: "pin.fill")
                    menuPinTile(.menuBarOnly, title: "仅菜单栏", icon: "menubar.rectangle")
                }
            }

            // 4. 常用操控便当格
            LazyVGrid(columns: bentoColumns, spacing: 5.5) {
                ControlBentoTile(
                    icon: store.isDesktopStickerHidden ? "macwindow.badge.plus" : "eye.slash",
                    title: store.isDesktopStickerHidden ? "显示桌面窗口" : "隐藏桌面窗口",
                    subtitle: store.globalHotkeysEnabled ? "⌃⌥G 快捷键" : "在桌面显示",
                    accent: palette.brand,
                    palette: palette
                ) {
                    dismissThen(onToggleSticker)
                }

                ControlBentoTile(
                    icon: "sparkle.magnifyingglass",
                    title: "搜索与快记",
                    subtitle: store.globalHotkeysEnabled ? "⌃⌥K 随时打开" : "搜索与快速添加",
                    accent: palette.fruitCat(.tennis),
                    palette: palette
                ) {
                    dismissThen(onOpenQuickCapture)
                }

                if shouldShowBirthday {
                    ControlBentoTile(
                        icon: "gift.fill",
                        title: "\(store.birthdayProfile.recipientName)生日贺卡",
                        subtitle: "重温生日祝福",
                        accent: palette.goldAccent,
                        palette: palette
                    ) {
                        dismissThen(onReplayBirthdayGift)
                    }
                }

                if store.authSession != nil {
                    ControlBentoTile(
                        icon: store.storageMode == .online ? "externaldrive" : "icloud",
                        title: store.storageMode == .online ? "切为本地保存" : "切为云同步",
                        subtitle: store.storageMode == .online ? "仅保存在本机" : "多设备实时同步",
                        accent: palette.fruitCat(.bread),
                        palette: palette
                    ) {
                        store.switchStorageMode(store.storageMode == .online ? .standalone : .online)
                    }
                }
            }

            OrchardHairline(palette: palette)

            // 5. 底栏：偏好设置与防误触退出
            HStack(spacing: 6) {
                FooterSettingsMainButton(
                    hasAlert: store.failedOutboxCount > 0 || store.syncErrorBanner != nil,
                    palette: palette
                ) {
                    dismissThen(onOpenSettings)
                }

                OrchardButton(
                    confirmQuit ? "确认退出" : "退出",
                    systemImage: "power",
                    variant: confirmQuit ? .primaryVermilion : .secondaryPaper,
                    compact: true,
                    palette: palette
                ) {
                    if !confirmQuit {
                        confirmQuit = true
                        Task { @MainActor in
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            confirmQuit = false
                        }
                    } else {
                        confirmQuit = false
                        onQuitApp()
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 294)
        .orchardPopoverChrome(palette: palette)
    }

    private func menuPinTile(
        _ mode: WorkspaceCoordinator.WindowPinMode,
        title: String,
        icon: String
    ) -> some View {
        let active = (store.pinMode == mode)
        return Button {
            HapticsEngine.tick()
            store.pinMode = mode
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(active ? palette.brand : palette.inkSoft)
                Text(title)
                    .font(.system(size: 9.8, weight: active ? .bold : .semibold))
                    .foregroundStyle(active ? palette.ink : palette.inkSoft)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(
                active ? palette.brandSoft : palette.card,
                in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(active ? palette.brand : palette.line, lineWidth: active ? 1.15 : 0.9)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
    }

    private func dismissThen(_ block: @escaping () -> Void) {
        onDismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            block()
        }
    }
}

private struct FooterSettingsMainButton: View {
    let hasAlert: Bool
    let palette: OrchardPalette
    let action: () -> Void

    @ViewState private var isHovered: Bool = false

    var body: some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.brand)
                Text("设置与云同步…")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
                if hasAlert {
                    Circle()
                        .fill(palette.fruitFill(.lemon))
                        .frame(width: 6, height: 6)
                }
                Spacer(minLength: 4)
                OrchardKeycapBadge(["⌘", ","], palette: palette)
            }
            .padding(.horizontal, 9.5)
            .padding(.vertical, 5.5)
            .frame(maxWidth: .infinity)
            .background(
                isHovered ? palette.cardRaised : palette.card,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isHovered ? palette.brand.opacity(0.6) : palette.lineStrong, lineWidth: 1.1)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
    }
}
