import Foundation
import GuoQianDeskCore
import SwiftUI

/// 「寻签令」双栖弹簧检索与速记面板（`⌘K` 窗口内叠加 / `⌃⌥K` 屏幕中央独立唤出）：
/// - 支持「一句话自然语言立签」与「全文检索任务 / 快捷命令动作」双栖同框；
/// - 左侧竖立一根细竹签，一枚发光「朱砂游珠」带弹簧惯性实时追随键盘上下键或鼠标悬停选中的行。
public struct CommandPaletteOverlayView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onOpenSealCabinet: () -> Void
    public let onOpenDayPoster: () -> Void
    public let onSelectTask: (TaskItem) -> Void
    public var onBeforePresentStoreModal: ((WorkspaceCoordinator.CardStage?) -> Void)?
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var vermilionBeadNS
    @ViewState private var query: String = ""
    @ViewState private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    public enum PaletteEntry: Identifiable {
        case quickCreate(raw: String)
        case command(id: String, title: String, subtitle: String, icon: String, action: () -> Void)
        case task(TaskItem)

        public var id: String {
            switch self {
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
        onSelectTask: @escaping (TaskItem) -> Void,
        onBeforePresentStoreModal: ((WorkspaceCoordinator.CardStage?) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onOpenSealCabinet = onOpenSealCabinet
        self.onOpenDayPoster = onOpenDayPoster
        self.onSelectTask = onSelectTask
        self.onBeforePresentStoreModal = onBeforePresentStoreModal
        self.onClose = onClose
    }

    private var entries: [PaletteEntry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: [PaletteEntry] = []

        if !trimmed.isEmpty {
            let cleanCreate = trimmed.hasPrefix("+")
                ? String(trimmed.dropFirst()).trimmingCharacters(in: .whitespaces)
                : trimmed
            if !cleanCreate.isEmpty {
                list.append(.quickCreate(raw: cleanCreate))
            }
        }

        let allCommands: [(id: String, title: String, sub: String, icon: String, run: () -> Void)] = [
            ("ai-composer", "打开「灵犀拟签」自然语言批量生签与拆解", "粘贴会议纪要或输入大目标自动提炼多条待办", "sparkles", {
                onClose()
                onBeforePresentStoreModal?(nil)
                store.aiComposerSeedText = ""
                store.isAiComposerOpen = true
            }),
            ("daily-plan", "开启「朝理辰光」智能时间盒排程", "避开外部日历会议，智能排入空闲时段", "sun.horizon.fill", {
                onClose()
                onBeforePresentStoreModal?(nil)
                store.isDailyPlanSheetOpen = true
            }),
            ("evening-review", "打开「夕拾复盘笺」日结与未完顺延", "汇总今日收果、未完一键顺延明日并题写海报手札", "moon.stars.fill", {
                onClose()
                onBeforePresentStoreModal?(nil)
                store.isDailyReviewSheetOpen = true
            }),
            ("quadrant", store.taskListDisplayMode == .quadrantMatrix ? "切回经典待办列表流视图" : "切换至「科学四象限（重要 × 紧急）」宫格", "自动展卷并开启跨象限拖拽调优先级与排期", "square.grid.2x2.fill", {
                let nextMode: WorkspaceCoordinator.TaskListDisplayMode = (store.taskListDisplayMode == .quadrantMatrix) ? .stream : .quadrantMatrix
                store.taskListDisplayMode = nextMode
                if nextMode == .quadrantMatrix {
                    store.desktopStage = .expanded
                    store.popoverStage = .expanded
                }
                onClose()
                onBeforePresentStoreModal?(nextMode == .quadrantMatrix ? .expanded : nil)
            }),
            ("countdown", "打开「吉日倒数签」纪念日管理匣", "倒数日、正数纪念日与每年循环生日置顶（当前 \(store.countdowns.count) 项）", "hourglass", {
                onClose()
                onBeforePresentStoreModal?(nil)
                store.isCountdownCabinetOpen = true
            }),
            ("seals", "掀开「二十四节气藏印匣」", "已解锁 \(store.unlockedSealCount)/24 枚金石方印", "seal.fill", {
                onClose()
                onOpenSealCabinet()
            }),
            ("poster", "生成「今日宣纸日课 2x 海报」", "一键复制高清图或导出 PNG", "photo.artframe", {
                onClose()
                onOpenDayPoster()
            }),
            ("focus", store.isFocusLocked ? "展开「宋式焚香」破风青烟幕" : "拉上封签 · 开启宋式焚香专注", "\(store.focusDurationMinutes) 分钟一炷香", "flame.fill", {
                onClose()
                onBeforePresentStoreModal?(nil)
                if !store.isFocusLocked {
                    store.toggleFocusZipper(locked: true)
                }
                store.isIncenseCurtainOpen = true
            }),
            ("timeline", store.calendarDisplayMode == .daylightTimeline ? "切回折页周历 / 月历" : "切换至 08:00–22:00 十二时辰光轴", "支持真实时长块、ICS 同屏与 15m 磁吸排期", "sun.horizon", {
                store.calendarDisplayMode = (store.calendarDisplayMode == .daylightTimeline) ? .weekOrMonth : .daylightTimeline
                onClose()
                onBeforePresentStoreModal?(nil)
            }),
            ("hide-desktop", store.isDesktopStickerHidden ? "唤回桌面贴纸窗口" : "隐藏桌面贴纸至顶部菜单栏", "保留顶部状态栏签匣与全局快捷键随时唤出", store.isDesktopStickerHidden ? "eye" : "eye.slash", {
                onClose()
                store.toggleDesktopStickerVisibility()
            }),
            ("theme", "切换昼夜主题（当前：\(store.themeStyle.title)）", "圆形破晓帷幕过渡", "sparkles", {
                let all = WorkspaceCoordinator.ThemeStyle.allCases
                let idx = all.firstIndex(of: store.themeStyle) ?? 0
                let next = all[(idx + 1) % all.count]
                onClose()
                onBeforePresentStoreModal?(nil)
                store.switchThemeWithCurtain(next, originNormX: 0.5, originNormY: 0.14)
            })
        ]

        for cmd in allCommands {
            if trimmed.isEmpty
                || cmd.title.localizedCaseInsensitiveContains(trimmed)
                || cmd.sub.localizedCaseInsensitiveContains(trimmed) {
                list.append(.command(id: cmd.id, title: cmd.title, subtitle: cmd.sub, icon: cmd.icon, action: cmd.run))
            }
        }

        if !store.overdueTriageQueue.isEmpty && (trimmed.isEmpty || "清酸柠檬逾期".contains(trimmed)) {
            list.insert(.command(
                id: "triage",
                title: "掀开 3D 扑克「清酸台」（\(store.overdueTriageQueue.count) 颗酸柠檬）",
                subtitle: "左右甩卡极速分拣积压任务",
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
        HapticsEngine.snap()
        switch entry {
        case .quickCreate(let raw):
            store.quickAdd(rawInput: raw)
            onClose()
        case .command(_, _, _, _, let action):
            action()
        case .task(let item):
            onClose()
            onSelectTask(item)
        }
    }

    public var body: some View {
        let currentEntries = entries
        let safeIndex = min(max(0, selectedIndex), max(0, currentEntries.count - 1))

        VStack(alignment: .leading, spacing: 8) {
            // 顶部搜索与自然语言输入框
            HStack(spacing: 8) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(palette.brand)

                TextField(
                    "",
                    text: $query,
                    prompt: Text("寻签或立签：搜任务 / 切节气印谱 / + 明早9点组会 @糖葫芦")
                        .foregroundColor(palette.inkFaint)
                )
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.ink)
                .focused($isSearchFocused)
                .onChange(of: query) { _, _ in
                    selectedIndex = 0
                }
                .onSubmit {
                    guard !currentEntries.isEmpty else { return }
                    executeEntry(currentEntries[safeIndex])
                }

                Text("ESC")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.inkFaint)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4))
                    .onTapGesture { onClose() }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(palette.brand.opacity(0.65), lineWidth: 1.1)
            )

            // 左侧竹签轨 + 朱砂游珠惯性跟随列表
            ScrollView(.vertical, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    // 贯穿左侧的立体细竹签导轨
                    Capsule()
                        .fill(palette.stickCore.opacity(0.65))
                        .frame(width: 2.2)
                        .padding(.leading, 8)
                        .padding(.vertical, 6)

                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(currentEntries.enumerated()), id: \.element.id) { idx, entry in
                            let isSelected = (idx == safeIndex)
                            Button {
                                executeEntry(entry)
                            } label: {
                                HStack(spacing: 9) {
                                    // 竹签上的朱砂游珠槽位
                                    ZStack {
                                        Circle()
                                            .fill(Color.clear)
                                            .frame(width: 11, height: 11)
                                        if isSelected {
                                            Circle()
                                                .fill(palette.brand)
                                                .overlay(Circle().strokeBorder(Color(hex: "#FFE7A3"), lineWidth: 1.1))
                                                .frame(width: 9.5, height: 9.5)
                                                .shadow(color: palette.brand.opacity(0.55), radius: 4)
                                                .matchedGeometryEffect(id: "vermilionPaletteBead", in: vermilionBeadNS)
                                        }
                                    }
                                    .frame(width: 14)

                                    entryRowContent(entry: entry, isSelected: isSelected)
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 4)
                                .padding(.vertical, 5.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? palette.brandSoft.opacity(0.85) : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering && selectedIndex != idx {
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68)) {
                                        selectedIndex = idx
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 214)
        }
        .padding(11)
        .background(palette.card.opacity(0.98), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1.1)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.52 : 0.20), radius: 16, y: 6)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
            }
        }
        .onKeyPress(.downArrow) {
            guard !currentEntries.isEmpty else { return .ignored }
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68)) {
                selectedIndex = (safeIndex + 1) % currentEntries.count
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !currentEntries.isEmpty else { return .ignored }
            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.68)) {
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
        case .quickCreate(let raw):
            HStack(spacing: 6) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.brand)
                VStack(alignment: .leading, spacing: 1) {
                    Text("立即串入新果签：「\(raw)」")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text("自动解析日期 / @清单 / #标签 / !! 优先级")
                        .font(.system(size: 9.5))
                        .foregroundStyle(palette.brand)
                }
            }

        case .command(_, let title, let subtitle, let icon, _):
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(isSelected ? palette.brand : palette.inkSoft)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 9.5))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }
            }

        case .task(let item):
            let isDone = (item.status == .done)
            HStack(spacing: 7) {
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
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                        .strikethrough(isDone, color: palette.inkFaint)
                        .lineLimit(1)
                    Text("\(item.list?.shortName ?? "收集箱") · \(isDone ? "已完成" : "待办（回车定位）")")
                        .font(.system(size: 9.5))
                        .foregroundStyle(palette.inkFaint)
                }
            }
        }
    }
}
