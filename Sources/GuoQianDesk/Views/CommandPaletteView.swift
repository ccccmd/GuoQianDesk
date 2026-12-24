import Foundation
import GuoQianDeskCore
import SwiftUI

/// 「寻签令」双栖弹簧检索与速记面板（`⌘K` 窗口内叠加 / `⌃⌥K` 屏幕中央独立唤出）：
/// - 六色东方文房器物底纹 + 双层立体竹节导轨 + 朱砂游珠弹簧追随 + 底部机械键帽指引栏。
public struct CommandPaletteOverlayView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onOpenSealCabinet: () -> Void
    public let onOpenDayPoster: () -> Void
    public var onOpenSettings: (() -> Void)?
    public let onSelectTask: (TaskItem) -> Void
    public var onBeforePresentStoreModal: ((WorkspaceCoordinator.CardStage?) -> Void)?
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var vermilionBeadNS
    @ViewState private var query: String = ""
    @ViewState private var selectedIndex: Int = 0
    @ViewState private var suppressHoverUntilPointerMoves: Bool = false
    @ViewState private var lastPointerLocation: CGPoint? = nil
    @FocusState private var isSearchFocused: Bool

    public enum PaletteEntry: Identifiable {
        case quickCreateHint
        case quickCreate(raw: String)
        case command(id: String, title: String, subtitle: String, icon: String, action: () -> Void)
        case task(TaskItem)

        public var id: String {
            switch self {
            case .quickCreateHint: return "create-hint"
            case .quickCreate(let raw): return "create:\(raw)"
            case .command(let cid, _, _, _, _): return "cmd:\(cid)"
            case .task(let item): return "task:\(item.id)"
            }
        }
    }

    public init(
        store: WorkspaceCoordinator,
        palette: OrchardPalette,
        onOpenSealCabinet: @escaping () -> Void,
        onOpenDayPoster: @escaping () -> Void,
        onOpenSettings: (() -> Void)? = nil,
        onSelectTask: @escaping (TaskItem) -> Void,
        onBeforePresentStoreModal: ((WorkspaceCoordinator.CardStage?) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onOpenSealCabinet = onOpenSealCabinet
        self.onOpenDayPoster = onOpenDayPoster
        self.onOpenSettings = onOpenSettings
        self.onSelectTask = onSelectTask
        self.onBeforePresentStoreModal = onBeforePresentStoreModal
        self.onClose = onClose
    }

    private var entries: [PaletteEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: [PaletteEntry] = []

        if trimmed == "+" || trimmed == "＋" {
            list.append(.quickCreateHint)
            return list
        }

        if !trimmed.isEmpty {
            let cleanCreate = (trimmed.hasPrefix("+") || trimmed.hasPrefix("＋"))
                ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                : trimmed
            if !cleanCreate.isEmpty {
                list.append(.quickCreate(raw: cleanCreate))
            }
        }

        var allCommands: [(id: String, title: String, sub: String, icon: String, run: () -> Void)] = [
            ("ai-composer", "AI 智能创建与任务拆解", "粘贴通知、会议纪要或目标，自动生成多条待办", "sparkles", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                store.aiComposerSeedText = ""
                store.isAiComposerOpen = true
            }),
            ("daily-plan", "自动排时间（今日空闲时段）", "自动避开日历会议，将待办排入今天空闲时段", "wand.and.stars", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                store.isDailyPlanSheetOpen = true
            }),
            ("evening-review", "今日小结与未完移至明天", "回顾今日完成情况，把没做完的事移到明天", "moon.stars.fill", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                store.isDailyReviewSheetOpen = true
            }),
            ("quadrant", store.taskListDisplayMode == .quadrantMatrix ? "切回待办列表视图" : "切换到四象限视图（重要 × 紧急）", "按重要与紧急程度分组，支持拖拽调整优先级", "square.grid.2x2.fill", {
                let nextMode: WorkspaceCoordinator.TaskListDisplayMode = (store.taskListDisplayMode == .quadrantMatrix) ? .stream : .quadrantMatrix
                store.primaryTab = .today
                store.taskListDisplayMode = nextMode
                if nextMode == .quadrantMatrix {
                    store.desktopStage = .expanded
                    store.popoverStage = .expanded
                }
                onClose()
                onBeforePresentStoreModal?(nextMode == .quadrantMatrix ? .expanded : nil)
            }),
            ("upcoming", "查看未来 14 天日程与待办", "按日期浏览未来两周全部安排", "calendar.badge.clock", {
                store.primaryTab = .schedule
                store.scheduleLens = .upcoming14
                store.desktopStage = .expanded
                store.popoverStage = .expanded
                onClose()
                onBeforePresentStoreModal?(.expanded)
            }),
            ("someday", "打开待定事项（\(store.somedayTasks.count) 项）", "查看暂未定日期的待办，随时安排到今天", "archivebox", {
                store.primaryTab = .lists
                store.basketFilter = .someday
                store.desktopStage = .expanded
                store.popoverStage = .expanded
                onClose()
                onBeforePresentStoreModal?(.expanded)
            }),
            ("trash", "打开回收站（最近删除 \(store.trashItems.count) 项）", "还原误删任务或清空回收站", "trash", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                store.isTrashSheetOpen = true
            }),
            ("countdown", "管理倒数日与纪念日", "查看和添加生日、纪念日与截止日（当前 \(store.countdowns.count) 项）", "hourglass", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                store.isCountdownCabinetOpen = true
            }),
            ("seals", "查看二十四节气徽章", "已点亮 \(store.unlockedSealCount)/24 枚节气徽章", "seal.fill", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                onOpenSealCabinet()
            }),
            ("poster", "生成今日分享卡", "一键复制高清图片或保存为 PNG", "photo.artframe", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                onOpenDayPoster()
            }),
            ("focus", store.isFocusLocked ? "打开全屏专注界面" : "开始专注计时", "每次专注 \(store.focusDurationMinutes) 分钟", "flame.fill", {
                onClose()
                onBeforePresentStoreModal?(nil)
                if !store.isFocusLocked {
                    store.toggleFocusZipper(locked: true)
                }
                store.isIncenseCurtainOpen = true
            }),
            ("timeline", "切换到时间轴视图", "按小时查看全天日程安排，支持拖拽调整时间", "sun.horizon", {
                store.primaryTab = .schedule
                store.scheduleLens = .timeline
                store.desktopStage = .expanded
                store.popoverStage = .expanded
                onClose()
                onBeforePresentStoreModal?(.expanded)
            }),
            ("hide-desktop", store.isDesktopStickerHidden ? "显示桌面窗口" : "隐藏桌面窗口到菜单栏", "可随时从顶部菜单栏或快捷键打开", store.isDesktopStickerHidden ? "eye" : "eye.slash", {
                onClose()
                store.toggleDesktopStickerVisibility()
            }),
            ("theme", "切换外观主题（当前：\(store.themeStyle.title)）", "在多款浅色与深色护眼主题之间切换", "paintpalette.fill", {
                let all = WorkspaceCoordinator.ThemeStyle.allCases
                let idx = all.firstIndex(of: store.themeStyle) ?? 0
                let next = all[(idx + 1) % all.count]
                onClose()
                onBeforePresentStoreModal?(nil)
                store.switchThemeWithCurtain(next, originNormX: 0.5, originNormY: 0.14)
            })
        ]

        if let openSettings = onOpenSettings {
            allCommands.append(("settings", "打开设置与云同步（⌘,）", "管理云同步账号、本地数据备份、日历订阅、AI 助手与快捷键", "gearshape.fill", {
                onClose()
                openSettings()
            }))
        } else {
            allCommands.append(("settings", "打开设置与云同步（⌘,）", "管理云同步账号、本地数据备份、日历订阅、AI 助手与快捷键", "gearshape.fill", {
                onClose()
                onBeforePresentStoreModal?(.expanded)
                NotificationCenter.default.post(name: .gqPresentSurfaceSheet, object: SurfaceSheetRequest.settings.rawValue)
            }))
        }

        for cmd in allCommands {
            if trimmed.isEmpty
                || cmd.title.localizedCaseInsensitiveContains(trimmed)
                || cmd.sub.localizedCaseInsensitiveContains(trimmed) {
                list.append(.command(id: cmd.id, title: cmd.title, subtitle: cmd.sub, icon: cmd.icon, action: cmd.run))
            }
        }

        if !store.overdueTriageQueue.isEmpty && (trimmed.isEmpty || "逾期整理快速处理柠檬".localizedCaseInsensitiveContains(trimmed) || "快速整理逾期任务".localizedCaseInsensitiveContains(trimmed)) {
            list.insert(.command(
                id: "triage",
                title: "快速整理逾期任务（\(store.overdueTriageQueue.count) 项）",
                subtitle: "逐张快速处理逾期任务：一键改期、设为待定或完成",
                icon: "rectangle.stack.fill",
                action: {
                    onClose()
                    onBeforePresentStoreModal?(nil)
                    store.isOverdueTriageOpen = true
                }
            ), at: min(1, list.count))
        }

        let matchedTasks = store.searchTasks(query: trimmed, limit: trimmed.isEmpty ? 4 : 8)
        for t in matchedTasks {
            list.append(.task(t))
        }

        return list
    }

    private func executeEntry(_ entry: PaletteEntry) {
        switch entry {
        case .quickCreateHint:
            HapticsEngine.tick()
        case .quickCreate(let raw):
            HapticsEngine.snap()
            store.quickAdd(rawInput: raw)
            onClose()
        case .command(_, _, _, _, let action):
            HapticsEngine.snap()
            action()
        case .task(let item):
            HapticsEngine.snap()
            onClose()
            onSelectTask(item)
        }
    }

    public var body: some View {
        let currentEntries = entries
        let safeIndex = min(max(0, selectedIndex), max(0, currentEntries.count - 1))

        ZStack {
            palette.card
            OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: true, cornerRadius: OrchardRadius.m)

            VStack(alignment: .leading, spacing: 8) {
                // 顶部搜索与自然语言输入框
                HStack(spacing: 8) {
                    Image(systemName: "sparkle.magnifyingglass")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(isSearchFocused ? palette.brand : palette.inkSoft)

                    TextField(
                        "",
                        text: $query,
                        prompt: Text("搜索任务、功能，或直接输入新待办（如：明早 9 点开会）")
                            .foregroundColor(palette.inkFaint)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .focused($isSearchFocused)
                    .onChange(of: query) { _, _ in
                        selectedIndex = 0
                    }
                    .onSubmit {
                        guard !currentEntries.isEmpty else { return }
                        executeEntry(currentEntries[safeIndex])
                    }

                    if !query.isEmpty {
                        Button {
                            HapticsEngine.tick()
                            query = ""
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(palette.inkSoft)
                                .frame(width: 16, height: 16)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    OrchardCloseButton(palette: palette, action: onClose)
                }
                .padding(.horizontal, 10)
                .frame(height: 34)
                .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(isSearchFocused ? palette.brand.opacity(0.75) : palette.lineStrong, lineWidth: 1.05)
                )

                // 干净列表 + 左侧 2.5pt 朱砂弹簧游标 + 键盘上下键自动滚动定位
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(currentEntries.enumerated()), id: \.element.id) { idx, entry in
                                let isSelected = (idx == safeIndex)
                                Button {
                                    executeEntry(entry)
                                } label: {
                                    HStack(spacing: 8) {
                                        ZStack {
                                            if isSelected {
                                                Capsule()
                                                    .fill(palette.brand)
                                                    .frame(width: 2.8, height: 18)
                                                    .matchedGeometryEffect(id: "vermilionPaletteBead", in: vermilionBeadNS)
                                            }
                                        }
                                        .frame(width: 4)

                                        entryRowContent(entry: entry, isSelected: isSelected)
                                        Spacer(minLength: 4)
                                    }
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                            .fill(isSelected ? palette.brandSoft.opacity(0.85) : Color.clear)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                            .strokeBorder(isSelected ? palette.brand.opacity(0.32) : Color.clear, lineWidth: 0.85)
                                    )
                                }
                                .buttonStyle(.plain)
                                .id(entry.id)
                                .onHover { hovering in
                                    guard !suppressHoverUntilPointerMoves else { return }
                                    if hovering && selectedIndex != idx {
                                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                            selectedIndex = idx
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 214)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let pt):
                            if let prev = lastPointerLocation, hypot(pt.x - prev.x, pt.y - prev.y) > 2.5 {
                                suppressHoverUntilPointerMoves = false
                            }
                            lastPointerLocation = pt
                        case .ended:
                            lastPointerLocation = nil
                        }
                    }
                    .onChange(of: safeIndex) { _, nextIdx in
                        guard nextIdx >= 0 && nextIdx < currentEntries.count else { return }
                        let targetID = currentEntries[nextIdx].id
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            scrollProxy.scrollTo(targetID, anchor: nil)
                        }
                    }
                }

                OrchardHairline(palette: palette, opacity: 0.72)

                // 底部文房键帽导引栏
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        OrchardKeycapBadge(["↑", "↓"], palette: palette)
                        Text("选择")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    }
                    HStack(spacing: 4) {
                        OrchardKeycapBadge(["↵"], palette: palette)
                        Text("打开 / 创建")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        OrchardKeycapBadge(["Esc"], palette: palette)
                        Text("关闭")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(11)
        }
        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1.1)
        )
        .shadow(color: palette.popoverShadowColor, radius: 16, y: 6)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
            }
        }
        .onKeyPress(.downArrow) {
            guard !currentEntries.isEmpty else { return .ignored }
            suppressHoverUntilPointerMoves = true
            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                selectedIndex = (safeIndex + 1) % currentEntries.count
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !currentEntries.isEmpty else { return .ignored }
            suppressHoverUntilPointerMoves = true
            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                selectedIndex = (safeIndex - 1 + currentEntries.count) % currentEntries.count
            }
            return .handled
        }
        .onExitCommand {
            onClose()
        }
    }

    @ViewBuilder
    private func entryRowContent(entry: PaletteEntry, isSelected: Bool) -> some View {
        switch entry {
        case .quickCreateHint:
            HStack(spacing: 7) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.brand)
                    .frame(width: 22, height: 22)
                    .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 1.5) {
                    Text("继续输入待办内容，按回车即可直接创建")
                        .font(.system(size: 11.2, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("可直接写时间与分类：如 明早 9 点 / 每周一三五 / @项目 / #标签")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                }
            }

        case .quickCreate(let raw):
            HStack(spacing: 7) {
                Image(systemName: "plus")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(palette.onBrand)
                    .frame(width: 22, height: 22)
                    .background(palette.brand, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text("新建待办：「\(raw)」")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("自动识别时间、@清单、#标签、!重要 / !!紧急")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.brand)
                }
            }

        case .command(_, let title, let subtitle, let icon, _):
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.brand : palette.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(
                        isSelected ? palette.cardRaised : palette.trayBg,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(isSelected ? palette.brand.opacity(0.38) : palette.line, lineWidth: 0.8)
                    )
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }
            }

        case .task(let item):
            let isDone = (item.status == .done)
            HStack(spacing: 7) {
                ZStack {
                    if let fk = item.fruitKind {
                        FruitEmblemCanvas(
                            kind: fk,
                            size: 15,
                            mode: isDone ? .flat : .line,
                            solo: true,
                            tiny: true,
                            palette: palette
                        )
                    } else {
                        PlainRingOrStampView(
                            size: 14,
                            isDone: isDone,
                            customColorHex: item.list?.color,
                            palette: palette
                        )
                    }
                }
                .frame(width: 22, height: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                        .strikethrough(isDone, color: palette.inkFaint)
                        .lineLimit(1)
                    Text("\(item.list?.shortName ?? "收集箱") · \(isDone ? "已完成" : "待办（回车定位）")")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            }
        }
    }
}
