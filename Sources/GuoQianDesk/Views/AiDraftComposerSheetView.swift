import AppKit
import GuoQianDeskCore
import SwiftUI

/// 「灵犀拟签台」珍宝匣模态工坊（统一 `388pt` 黄金宽度、信笺手稿输入框、竖竹签子步骤串与全清单归属快选）。
public struct AiDraftComposerSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var rawInput: String = ""
    @ViewState private var drafts: [ProposedTaskDraft] = []
    @ViewState private var isGenerating: Bool = false
    @ViewState private var engineBadge: String?
    @ViewState private var noticeText: String?
    @ViewState private var activeListPickerDraftID: String? = nil
    @ViewState private var confirmOverwriteExampleKey: String? = nil
    @ViewState private var hoveredExampleKey: String? = nil
    @ViewState private var hoveredRemoveDraftID: String? = nil
    @ViewState private var isSelectAllHovered: Bool = false

    private static let builtInExamples: [String: String] = [
        "day": "明早9点半开周会 提前15分钟提醒 #工作 !!；下午2点半整理报销单 30m，晚上8点慢跑30分钟",
        "goal": "周五下午3点项目汇报（梳理汇报提纲、准备演示PPT、核对数据图表、提前试讲一遍） 提前30分钟提醒 !!",
        "list": """
        1. 周五前完成旅行出行准备 @项目 !
          - 预订往返车票和酒店
          - 整理随身行李清单
        2. 每天早上8点半喝杯温水 @习惯
        3. 下午顺路取快递并买份水果 @日常
        """
    ]

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
        self._rawInput = ViewState(initialValue: store.aiComposerSeedText)
    }

    private var selectedCount: Int {
        drafts.filter { $0.selected && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var isInputEmpty: Bool {
        rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var isCloudOrLocalAiActive: Bool {
        store.aiConfig.enabled || (store.storageMode == .online && store.authSession != nil)
    }

    private var hasCustomUnsavedInput: Bool {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !Self.builtInExamples.values.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines) == trimmed }
    }

    public var body: some View {
        OrchardSheetScaffold(
            title: isCloudOrLocalAiActive ? "AI 批量添加待办" : "智能批量添加待办",
            subtitle: "粘贴聊天消息、工作安排或目标，自动识别时间、提醒与子任务",
            badgeText: engineBadge,
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "sparkles")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.brand)
            }
        ) {
            // 一键填入示例灵感胶囊（有自定义输入时二次确认防误覆盖）
            HStack(spacing: 5) {
                exampleChip(key: "day", label: "示例：一天多件事") {
                    rawInput = Self.builtInExamples["day"] ?? ""
                    runOfflineInstantParse()
                }
                exampleChip(key: "goal", label: "示例：目标拆子任务") {
                    rawInput = Self.builtInExamples["goal"] ?? ""
                    if isCloudOrLocalAiActive { runSmartParse() } else { runOfflineInstantParse() }
                }
                exampleChip(key: "list", label: "示例：多行清单") {
                    rawInput = Self.builtInExamples["list"] ?? ""
                    runOfflineInstantParse()
                }
                Spacer(minLength: 0)
            }

            // 多行宣纸信笺输入区（彻底淘汰原生裸 `TextEditor`）
            OrchardManuscriptEditor(
                placeholder: "在这里粘贴聊天通知、会议安排或多行待办文字…",
                text: $rawInput,
                height: 84,
                palette: palette
            )
            .onChange(of: rawInput) { _, _ in
                confirmOverwriteExampleKey = nil
            }

            // 操作按钮栏（AI 开启时双引擎可选；未配 AI 时诚实呈现单一「智能识别待办」主按钮 + 直达 AI 设置标签页）
            HStack(spacing: 8) {
                if isCloudOrLocalAiActive {
                    OrchardButton(
                        isGenerating ? "正在识别…" : "AI 智能识别",
                        systemImage: "sparkles",
                        variant: .primaryVermilion,
                        compact: true,
                        isLoading: isGenerating,
                        isDisabled: isInputEmpty,
                        palette: palette
                    ) {
                        runSmartParse()
                    }

                    OrchardButton(
                        "按行快速识别",
                        systemImage: "bolt.fill",
                        variant: .secondaryPaper,
                        compact: true,
                        isDisabled: isInputEmpty,
                        palette: palette
                    ) {
                        runOfflineInstantParse()
                    }
                } else {
                    OrchardButton(
                        "智能识别待办",
                        systemImage: "bolt.fill",
                        variant: .primaryVermilion,
                        compact: true,
                        isDisabled: isInputEmpty,
                        palette: palette
                    ) {
                        runOfflineInstantParse()
                    }
                }

                Spacer(minLength: 2)

                if !isCloudOrLocalAiActive {
                    Button {
                        HapticsEngine.tick()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                            NotificationCenter.default.post(
                                name: .gqPresentSurfaceSheet,
                                object: SurfaceSheetRequest.settingsAI.rawValue
                            )
                        }
                    } label: {
                        Text("去设置开启 AI ▸")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let note = noticeText {
                Text(note)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.fruitCat(.lemon))
                    .lineLimit(2)
            }

            // 拟签审阅列表
            if drafts.isEmpty {
                VStack(spacing: 7) {
                    // 严守 `AGENTS.md`：展示/装饰位果子一律实色 `.flat`
                    HStack(spacing: 8) {
                        ForEach([FruitKind.tanghulu, .tennis, .bread]) { fk in
                            FruitEmblemCanvas(kind: fk, size: 20, mode: .flat, solo: true, palette: palette)
                        }
                    }
                    Text("粘贴文字后点上方识别按钮，就能在这里预览、调整日期并批量添加")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 146)
                .background(palette.wellBg.opacity(0.65), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: 1)
                )
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach($drafts) { $draft in
                            draftCardRow(draft: $draft)
                        }
                    }
                    .padding(2)
                }
                .frame(maxHeight: 212)

                // 底部批量确认栏
                HStack(spacing: 8) {
                    Button {
                        HapticsEngine.tick()
                        let selectAll = selectedCount < drafts.count
                        for idx in drafts.indices {
                            drafts[idx].selected = selectAll
                        }
                    } label: {
                        Text(selectedCount == drafts.count ? "取消全选" : "全选 (\(drafts.count))")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(isSelectAllHovered ? palette.ink : palette.inkSoft)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(isSelectAllHovered ? palette.wellBg : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { isSelectAllHovered = $0 }

                    Spacer()

                    OrchardButton("取消", variant: .secondaryPaper, compact: true, palette: palette, action: onClose)

                    OrchardButton(
                        "确认添加（\(selectedCount) 项）",
                        variant: .primaryVermilion,
                        compact: true,
                        isDisabled: selectedCount == 0,
                        palette: palette
                    ) {
                        HapticsEngine.stamp()
                        _ = store.commitProposedBatch(drafts)
                        onClose()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .onAppear {
            if !isInputEmpty && drafts.isEmpty {
                runOfflineInstantParse()
            }
        }
    }

    private func exampleChip(key: String, label: String, action: @escaping () -> Void) -> some View {
        let isConfirming = (confirmOverwriteExampleKey == key)
        let isHovered = (hoveredExampleKey == key)
        return Button {
            if hasCustomUnsavedInput && !isConfirming {
                HapticsEngine.tick()
                confirmOverwriteExampleKey = key
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    if confirmOverwriteExampleKey == key { confirmOverwriteExampleKey = nil }
                }
                return
            }
            confirmOverwriteExampleKey = nil
            HapticsEngine.tick()
            action()
        } label: {
            Text(isConfirming ? "点击替换当前文字" : label)
                .font(.system(size: 9.5, weight: isConfirming ? .bold : .medium))
                .foregroundStyle(isConfirming ? palette.onBrand : (isHovered ? palette.ink : palette.inkSoft))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    isConfirming ? palette.brand : (isHovered ? palette.cardRaised : palette.card),
                    in: Capsule(style: .circular)
                )
                .overlay(
                    Capsule(style: .circular).strokeBorder(
                        isConfirming ? Color.clear : (isHovered ? palette.lineStrong : palette.line),
                        lineWidth: 1
                    )
                )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { h in
            if h { hoveredExampleKey = key } else if hoveredExampleKey == key { hoveredExampleKey = nil }
        }
    }

    @ViewBuilder
    private func draftCardRow(draft: Binding<ProposedTaskDraft>) -> some View {
        let item = draft.wrappedValue
        let tz = store.activeTimeZone
        let resolvedList = item.listId.flatMap { id in store.lists.first(where: { $0.id == id }) }
        let resolvedFruit = resolvedList?.kind.fruit ?? item.fruitKind
        let activeISO = item.dueISO ?? item.planISO
        let parsedDate = activeISO.flatMap { TimeZoneHelper.parseISO($0, defaultTimeZone: tz) }
        let hasClockTime: Bool = {
            guard let iso = activeISO, let hm = TimeZoneHelper.hm(of: iso, in: tz) else { return false }
            return hm != "00:00"
        }()

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                OrchardCheckbox(isOn: draft.selected, palette: palette)

                // 清单归属选择（支持收集箱空心方框 + 三大四果 + 自建矿物色签清单）
                Button {
                    HapticsEngine.tick()
                    activeListPickerDraftID = (activeListPickerDraftID == item.id) ? nil : item.id
                } label: {
                    HStack(spacing: 2.5) {
                        if let fk = resolvedFruit {
                            FruitEmblemCanvas(kind: fk, size: 14, mode: .flat, solo: true, tiny: true, palette: palette)
                        } else if let lst = resolvedList {
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .fill(Color(hex: lst.color))
                                .frame(width: 9.5, height: 9.5)
                        } else {
                            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                .strokeBorder(palette.inkSoft, lineWidth: 1.15)
                                .frame(width: 9.5, height: 9.5)
                        }
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(palette.inkFaint)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 3)
                    .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: 0.8)
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .popover(
                    isPresented: Binding(
                        get: { activeListPickerDraftID == item.id },
                        set: { if !$0 && activeListPickerDraftID == item.id { activeListPickerDraftID = nil } }
                    ),
                    arrowEdge: .bottom
                ) {
                    VStack(alignment: .leading, spacing: 3) {
                        OrchardMenuRow("收集箱", systemImage: "tray", palette: palette) {
                            draft.wrappedValue.listId = nil
                            draft.wrappedValue.fruitKind = nil
                            activeListPickerDraftID = nil
                        }
                        ForEach(store.lists.filter { $0.kind != .lemon }) { lst in
                            OrchardMenuRow(
                                lst.shortName,
                                systemImage: lst.kind.fruit != nil ? "circle.fill" : "square.fill",
                                accentTint: lst.kind.fruit.map { palette.fruitCat($0) } ?? Color(hex: lst.color),
                                palette: palette
                            ) {
                                draft.wrappedValue.listId = lst.id
                                draft.wrappedValue.fruitKind = lst.kind.fruit
                                activeListPickerDraftID = nil
                            }
                        }
                    }
                    .padding(7)
                    .frame(width: 154)
                    .orchardPopoverChrome(palette: palette)
                }

                OrchardTextField("待办标题", text: draft.title, compact: true, fontWeight: .semibold, palette: palette)

                // 优先级循环胶囊
                Button {
                    HapticsEngine.tick()
                    draft.wrappedValue.priority = (item.priority + 1) % 3
                } label: {
                    let pLabel = item.priority == 2 ? "紧急" : (item.priority == 1 ? "重要" : "普通")
                    let pInk = item.priority == 2 ? palette.brand : (item.priority == 1 ? palette.priorityImportantInk : palette.inkFaint)
                    Text(pLabel)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(pInk)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(item.priority > 0 ? palette.brandSoft : palette.wellBg, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(OrchardPressScaleStyle())

                let isRemHov = (hoveredRemoveDraftID == item.id)
                Button {
                    HapticsEngine.tick()
                    drafts.removeAll { $0.id == item.id }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(isRemHov ? palette.brand : palette.inkSoft)
                        .frame(width: 18, height: 18)
                        .background(isRemHov ? palette.brandSoft : palette.wellBg, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(OrchardPressScaleStyle())
                .onHover { h in
                    if h { hoveredRemoveDraftID = item.id } else if hoveredRemoveDraftID == item.id { hoveredRemoveDraftID = nil }
                }
                .help("移除此条草稿")
            }

            // 可交互日期/时刻微调与标签摘要行（同年份紧凑显示 MM-dd，一屏完整排下 5 枚胶囊零截断）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    if let currentDt = parsedDate {
                        OrchardDatePill(
                            selection: Binding(
                                get: { currentDt },
                                set: { nextDt in
                                    updateDraftDateTime(draft: draft, newDate: nextDt, keepClock: hasClockTime, tz: tz)
                                }
                            ),
                            timeZone: tz,
                            todayYMD: store.todayYMD,
                            compactSameYear: true,
                            palette: palette
                        )

                        if hasClockTime {
                            OrchardTimePill(
                                selection: Binding(
                                    get: { currentDt },
                                    set: { nextDt in
                                        updateDraftDateTime(draft: draft, newDate: nextDt, keepClock: true, tz: tz)
                                    }
                                ),
                                timeZone: tz,
                                palette: palette
                            )
                        } else {
                            Button("+ 时间") {
                                HapticsEngine.tick()
                                let wp = TimeZoneHelper.wallParts(of: currentDt, in: tz)
                                let seeded = TimeZoneHelper.instant(year: wp.year, month: wp.month, day: wp.day, hour: 9, minute: 0, in: tz)
                                updateDraftDateTime(draft: draft, newDate: seeded, keepClock: true, tz: tz)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.2, weight: .medium))
                            .foregroundStyle(palette.inkSoft)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(palette.wellBg, in: Capsule())
                        }
                    } else {
                        Button("+ 设日期") {
                            HapticsEngine.tick()
                            if let (y, m, d) = TimeZoneHelper.parseYMD(store.selectedDayYMD) {
                                let seeded = TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, in: tz)
                                draft.wrappedValue.dueISO = TimeZoneHelper.formatISO(seeded)
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(palette.wellBg, in: Capsule())
                    }

                    if let rem = item.reminderISO, let rhm = TimeZoneHelper.hm(of: rem, in: tz) {
                        metaBadge("提醒 \(rhm)", tint: palette.brand, bg: palette.brandSoft)
                    }
                    if let dur = item.durationMin {
                        metaBadge("\(dur)分钟", tint: palette.inkSoft, bg: palette.wellBg)
                    }
                    ForEach(item.tagNames, id: \.self) { tg in
                        metaBadge("#\(tg)", tint: palette.inkSoft, bg: palette.wellBg)
                    }
                    if !item.subtasks.isEmpty {
                        metaBadge("子任务 \(item.subtasks.count) 项", tint: palette.fruitCat(.tanghulu), bg: palette.fruitTone(.tanghulu))
                    }
                }
            }
            .padding(.leading, 20)

            // 嵌套子任务串预览（严守 `AGENTS.md`：凡是表达「串」的地方用竹签串果，不用孤立圆点！）
            if !item.subtasks.isEmpty {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(palette.stickCore)
                        .frame(width: 2)
                        .padding(.leading, 5.5)
                        .padding(.vertical, 3)

                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(item.subtasks.enumerated()), id: \.offset) { sIdx, subTitle in
                            HStack(spacing: 5.5) {
                                if let fk = resolvedFruit {
                                    FruitEmblemCanvas(kind: fk, size: 12.5, mode: .line, solo: true, tiny: true, palette: palette)
                                } else {
                                    PlainRingOrStampView(size: 11.5, isDone: false, customColorHex: resolvedList?.color, palette: palette)
                                }
                                Text(subTitle)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(palette.inkSoft)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    HapticsEngine.tick()
                                    draft.wrappedValue.subtasks.remove(at: sIdx)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(palette.inkSoft)
                                        .frame(width: 15, height: 15)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.leading, 20)
                .padding(.top, 1)
            }
        }
        .padding(8)
        .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(item.selected ? palette.brand.opacity(0.42) : palette.line, lineWidth: 1)
        )
    }

    private func updateDraftDateTime(draft: Binding<ProposedTaskDraft>, newDate: Date, keepClock: Bool, tz: TimeZone) {
        let wp = TimeZoneHelper.wallParts(of: newDate, in: tz)
        let prevClock: (h: Int, m: Int) = {
            guard keepClock,
                  let oldISO = draft.wrappedValue.dueISO ?? draft.wrappedValue.planISO,
                  let oldDt = TimeZoneHelper.parseISO(oldISO, defaultTimeZone: tz) else {
                return (keepClock ? wp.hour : 0, keepClock ? wp.minute : 0)
            }
            // 若是刚通过时间选择器改动了时分，直接使用 newDate 的时分；若是仅改了日期，保留原时分
            if wp.hour != 12 || wp.minute != 0 {
                return (wp.hour, wp.minute)
            }
            let owp = TimeZoneHelper.wallParts(of: oldDt, in: tz)
            return (owp.hour, owp.minute)
        }()
        let updated = TimeZoneHelper.instant(
            year: wp.year,
            month: wp.month,
            day: wp.day,
            hour: keepClock ? wp.hour : prevClock.h,
            minute: keepClock ? wp.minute : prevClock.m,
            in: tz
        )
        let iso = TimeZoneHelper.formatISO(updated)
        if draft.wrappedValue.dueISO != nil || draft.wrappedValue.planISO == nil {
            draft.wrappedValue.dueISO = iso
        } else {
            draft.wrappedValue.planISO = iso
        }
    }

    private func metaBadge(_ text: String, tint: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(bg, in: RoundedRectangle(cornerRadius: 4))
    }

    private func runOfflineInstantParse() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.tick()
        drafts = NaturalLanguageBatchEngine.parseBatch(
            rawText: trimmed,
            lists: store.lists,
            tags: store.tags,
            in: store.activeTimeZone
        )
        engineBadge = AiAssistantClient.EngineSource.offlineRule.rawValue
        noticeText = nil
    }

    private func runSmartParse() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.snap()
        isGenerating = true
        noticeText = nil
        let key = store.loadSavedAiApiKey()
        Task { @MainActor in
            let res = await store.aiClient.generateBatchDrafts(
                rawText: trimmed,
                preferOfflineOnly: false,
                onlineSession: store.storageMode == .online ? store.authSession : nil,
                directConfig: store.aiConfig,
                directApiKey: key,
                lists: store.lists,
                tags: store.tags,
                todayYMD: store.todayYMD,
                in: store.activeTimeZone
            )
            drafts = res.drafts
            engineBadge = res.source.rawValue
            noticeText = res.fallbackNotice
            isGenerating = false
        }
    }
}
