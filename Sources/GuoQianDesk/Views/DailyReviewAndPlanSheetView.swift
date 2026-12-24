import GuoQianDeskCore
import SwiftUI

// MARK: - 1. 晨间「智能日程安排」时间盒排程珍宝匣（统一 `388pt` `OrchardSheetScaffold`）

public struct DailySmartPlanSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var slots: [DailyPlanSlot] = []
    @ViewState private var isPlanning: Bool = false
    @ViewState private var sourceBadge: String?
    @ViewState private var noticeText: String?
    @ViewState private var hoveredNudgeKey: String? = nil

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
    }

    private var selectedSlotCount: Int {
        slots.filter(\.selected).count
    }

    public var body: some View {
        let timedIcsCount = store.selectedDayIcsEvents.filter { !$0.all_day }.count

        OrchardSheetScaffold(
            title: "自动安排今日时间 · \(store.selectedDayYMD)",
            badgeText: sourceBadge,
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.brand)
            }
        ) {
            VStack(alignment: .leading, spacing: 7) {
                Text(
                    timedIcsCount > 0
                        ? "已自动避开 \(timedIcsCount) 场日历日程，按重要程度自动排入空闲时段"
                        : "按重要程度和预计用时，自动安排到 09:00–21:30 的空闲时间"
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.inkFaint)
                .lineLimit(2)

                HStack(spacing: 6) {
                    OrchardButton(
                        "重新排期",
                        variant: .secondaryPaper,
                        compact: true,
                        isDisabled: isPlanning,
                        palette: palette
                    ) {
                        runPlanning(preferOffline: true)
                    }

                    if store.aiConfig.enabled || (store.storageMode == .online && store.authSession != nil) {
                        OrchardButton(
                            "AI 智能安排",
                            systemImage: "sparkles",
                            variant: .subtleTint,
                            compact: true,
                            isLoading: isPlanning,
                            isDisabled: isPlanning,
                            palette: palette
                        ) {
                            runPlanning(preferOffline: false)
                        }
                    }
                    Spacer()
                }
            }

            if let msg = noticeText {
                Text(msg)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.fruitCat(.lemon))
            }

            // 排程槽位列表（区分加载中与空待办态，零系统灰滚动条）
            if isPlanning && slots.isEmpty {
                VStack(spacing: 8) {
                    OrchardSpinner(color: palette.brand, size: 18)
                    Text("正在根据优先级和日程为你安排时间…")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                }
                .frame(maxWidth: .infinity, minHeight: 146)
                .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else if slots.isEmpty {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        ForEach([FruitKind.tanghulu, .bread]) { fk in
                            FruitEmblemCanvas(kind: fk, size: 17, mode: .flat, solo: true, palette: palette)
                        }
                    }
                    Text("今天还没有需要安排时间的待办")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                    Text("先添加几项今日待办，就能一键安排到时间轴")
                        .font(.system(size: 9.8, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
                .frame(maxWidth: .infinity, minHeight: 146)
                .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($slots) { $slot in
                            planSlotRow(slot: $slot)
                        }
                    }
                    .padding(2)
                }
                .frame(minHeight: 146, maxHeight: 224)
            }

            // 底栏操作
            HStack(spacing: 8) {
                Text("确认后将切换到「时间轴」视图，可随时撤销")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)

                Spacer(minLength: 4)

                OrchardButton("取消", variant: .secondaryPaper, compact: true, palette: palette, action: onClose)

                OrchardButton(
                    "确认安排（\(selectedSlotCount) 项）",
                    variant: .primaryVermilion,
                    compact: true,
                    isDisabled: selectedSlotCount == 0,
                    palette: palette
                ) {
                    HapticsEngine.stamp()
                    _ = store.applyDailyPlanSlots(slots, dateYMD: store.selectedDayYMD)
                    store.triggerInkBloom(normX: 0.5, normY: 0.36, colorHex: palette.brandHex)
                    onClose()
                }
            }
        }
        .onAppear {
            runPlanning(preferOffline: false)
        }
    }

    @ViewBuilder
    private func planSlotRow(slot: Binding<DailyPlanSlot>) -> some View {
        let item = slot.wrappedValue
        let sMin = parseHM(item.startHM) ?? 540
        let eMin = parseHM(item.endHM) ?? 570
        let dur = max(15, eMin - sMin)
        let canMinus = sMin > 6 * 60
        let canPlus = sMin < 23 * 60 - dur
        let minusKey = "\(item.id)-m"
        let plusKey = "\(item.id)-p"

        HStack(spacing: 7) {
            OrchardCheckbox(isOn: slot.selected, palette: palette)

            // 时间段胶囊 + 前后 15m 微调（边界禁用与悬停高亮）
            HStack(spacing: 2) {
                Button {
                    guard canMinus else { return }
                    nudgeSlot(slot, deltaMinutes: -15)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(canMinus ? (hoveredNudgeKey == minusKey ? palette.brand : palette.inkSoft) : palette.lineStrong)
                        .frame(width: 17, height: 18)
                        .background(hoveredNudgeKey == minusKey && canMinus ? palette.cardRaised : Color.clear, in: RoundedRectangle(cornerRadius: 3.5))
                }
                .buttonStyle(.plain)
                .disabled(!canMinus)
                .onHover { h in if h { hoveredNudgeKey = minusKey } else if hoveredNudgeKey == minusKey { hoveredNudgeKey = nil } }
                .help("提前 15 分钟")

                Text("\(item.startHM)–\(item.endHM)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(item.selected ? palette.brand : palette.inkFaint)

                Button {
                    guard canPlus else { return }
                    nudgeSlot(slot, deltaMinutes: 15)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(canPlus ? (hoveredNudgeKey == plusKey ? palette.brand : palette.inkSoft) : palette.lineStrong)
                        .frame(width: 17, height: 18)
                        .background(hoveredNudgeKey == plusKey && canPlus ? palette.cardRaised : Color.clear, in: RoundedRectangle(cornerRadius: 3.5))
                }
                .buttonStyle(.plain)
                .disabled(!canPlus)
                .onHover { h in if h { hoveredNudgeKey = plusKey } else if hoveredNudgeKey == plusKey { hoveredNudgeKey = nil } }
                .help("推后 15 分钟")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(palette.brandSoft.opacity(item.selected ? 0.85 : 0.35), in: RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(item.selected ? palette.brand.opacity(0.38) : palette.line, lineWidth: 0.8)
            )

            VStack(alignment: .leading, spacing: 1.5) {
                Text(item.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(item.selected ? palette.ink : palette.inkFaint)
                    .lineLimit(1)
                if !item.reason.isEmpty {
                    Text(item.reason)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s)
                .strokeBorder(palette.line, lineWidth: 0.9)
        )
    }

    private func nudgeSlot(_ slot: Binding<DailyPlanSlot>, deltaMinutes: Int) {
        HapticsEngine.tick()
        guard let sMin = parseHM(slot.wrappedValue.startHM),
              let eMin = parseHM(slot.wrappedValue.endHM) else { return }
        let dur = max(15, eMin - sMin)
        let nextStart = max(6 * 60, min(23 * 60 - dur, sMin + deltaMinutes))
        let nextEnd = nextStart + dur
        slot.wrappedValue.startHM = formatHM(nextStart)
        slot.wrappedValue.endHM = formatHM(nextEnd)
    }

    private func parseHM(_ hm: String) -> Int? {
        let p = hm.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    private func formatHM(_ mins: Int) -> String {
        String(format: "%02d:%02d", max(0, min(23, mins / 60)), max(0, min(59, mins % 60)))
    }

    private func runPlanning(preferOffline: Bool) {
        if preferOffline {
            let packed = NaturalLanguageBatchEngine.packSmartDailySlots(
                dateYMD: store.selectedDayYMD,
                tasksOnOrForDay: store.selectedDayTasks,
                icsEvents: store.selectedDayIcsEvents,
                todayYMD: store.todayYMD,
                in: store.activeTimeZone
            )
            slots = packed
            sourceBadge = AiAssistantClient.EngineSource.offlineRule.rawValue
            noticeText = nil
            return
        }

        isPlanning = true
        let dayYMD = store.selectedDayYMD
        let dayTasks = store.selectedDayTasks
        let dayIcs = store.selectedDayIcsEvents
        let today = store.todayYMD
        let session = store.storageMode == .online ? store.authSession : nil
        let cfg = store.aiConfig
        let key = store.loadSavedAiApiKey()
        let tz = store.activeTimeZone

        Task { @MainActor in
            let res = await store.aiClient.planDailySchedule(
                dateYMD: dayYMD,
                tasks: dayTasks,
                icsEvents: dayIcs,
                todayYMD: today,
                onlineSession: session,
                directConfig: cfg,
                directApiKey: key,
                in: tz
            )
            slots = res.slots
            sourceBadge = res.source.rawValue
            noticeText = res.fallbackNotice
            isPlanning = false
        }
    }
}

// MARK: - 2. 晚间「今日小结」复盘笺珍宝匣（单行句读指标带 + 未完顺延明日 + 宣纸信笺随笔 `OrchardManuscriptEditor`）

public struct EveningReviewSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onOpenPoster: () -> Void
    public let onClose: () -> Void

    @ViewState private var reflectionText: String = ""
    @ViewState private var deferRemaining: Bool = true
    @ViewState private var isDeferCardHovered: Bool = false

    public init(
        store: WorkspaceCoordinator,
        palette: OrchardPalette,
        onOpenPoster: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.store = store
        self.palette = palette
        self.onOpenPoster = onOpenPoster
        self.onClose = onClose
        self._reflectionText = ViewState(initialValue: store.selectedDayReview?.reflection_text ?? "")
    }

    private var doneTasks: [TaskItem] {
        store.selectedDayTasks.filter { $0.status == .done }
    }

    private var deferrablePendingTasks: [TaskItem] {
        store.selectedDayTasks.filter {
            $0.status == .pending && $0.parent_id == nil && !$0.isSyntheticCompletionRow && $0.recur == nil
        }
    }

    private var recurringPendingCount: Int {
        store.selectedDayTasks.filter {
            $0.status == .pending && $0.parent_id == nil && $0.recur != nil
        }.count
    }

    public var body: some View {
        let alm = SolarAlmanac.compute(for: store.selectedDayYMD)
        let focusMins = store.selectedDayReview?.focus_minutes
            ?? (store.isFocusLocked ? max(0, store.focusDurationMinutes - store.focusRemainingSeconds / 60) : 0)
        let subLine = alm.map { "农历\($0.lunarText) · \($0.currentTerm) · 回顾今天完成了什么，未完事项可移到明天" }
            ?? "回顾今天完成了什么，未完事项可移到明天"

        OrchardSheetScaffold(
            title: "今日小结 · \(store.selectedDayYMD)",
            subtitle: subLine,
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.brand)
            }
        ) {
            // 单行句读式指标带（严守 `AGENTS.md`：不切四格后台仪表盘模板，左起自然句读串联）
            VStack(alignment: .leading, spacing: 7) {
                Text("\(doneTasks.count) 项已完成  ·  \(deferrablePendingTasks.count) 项待办未完  ·  专注 \(focusMins) 分钟")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.ink)

                HStack(spacing: 12) {
                    ForEach(FruitKind.allCases) { fk in
                        let cnt = doneTasks.filter { $0.fruitKind == fk }.count
                        HStack(spacing: 4) {
                            FruitEmblemCanvas(kind: fk, size: 13.5, mode: .flat, solo: true, tiny: true, palette: palette)
                            Text("\(fk.roleTag) \(cnt)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(cnt > 0 ? palette.ink : palette.inkFaint)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m))
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))

            // 未完非循环待办一键顺延明日开关（单按钮点击与悬停态，循环任务自动跳过保护锚点）
            if !deferrablePendingTasks.isEmpty {
                Button {
                    HapticsEngine.tick()
                    deferRemaining.toggle()
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(deferRemaining ? palette.brand.opacity(0.12) : palette.cardRaised)
                                .frame(width: 14, height: 14)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                        .strokeBorder(deferRemaining ? palette.brand : palette.lineStrong, lineWidth: 1.2)
                                )
                            if deferRemaining {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(palette.brand)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("把今天没做完的 \(deferrablePendingTasks.count) 项待办移到明天（保留原定时间）")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .multilineTextAlignment(.leading)
                            if recurringPendingCount > 0 {
                                Text("另有 \(recurringPendingCount) 项循环习惯会按周期自动继续")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .background(isDeferCardHovered ? palette.cardRaised : palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s)
                            .strokeBorder(deferRemaining ? palette.brand.opacity(0.48) : (isDeferCardHovered ? palette.lineStrong : palette.line), lineWidth: 1)
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .onHover { isDeferCardHovered = $0 }
            }

            // 今日三言手札（信笺暗横格宣纸手稿编辑器，自动印入 2x 日课海报题跋）
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("写句今日小结（会同步显示在今日分享卡上）")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Button {
                        HapticsEngine.tick()
                        let template = "今天开心的小事：\n明天最想做好的一件事："
                        let trimmed = reflectionText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            reflectionText = template
                        } else if !reflectionText.contains("今天开心的小事") {
                            reflectionText = trimmed + "\n" + template
                        }
                    } label: {
                        Text("填入提示")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(palette.brandSoft, in: Capsule())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }

                OrchardManuscriptEditor(
                    placeholder: "记录一下今天的收获、心情或想法…",
                    text: $reflectionText,
                    height: 86,
                    serif: true,
                    palette: palette
                )
            }

            // 底部按钮栏（两个保存按钮均如实执行用户勾选的「移到明天」开关！）
            HStack(spacing: 8) {
                OrchardButton(
                    "保存并生成分享卡",
                    systemImage: "photo.artframe",
                    variant: .secondaryPaper,
                    palette: palette
                ) {
                    HapticsEngine.stamp()
                    _ = store.saveEveningReview(
                        dayYMD: store.selectedDayYMD,
                        reflectionText: reflectionText,
                        deferRemainingToTomorrow: deferRemaining && !deferrablePendingTasks.isEmpty
                    )
                    onClose()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        onOpenPoster()
                    }
                }

                Spacer()

                OrchardButton(
                    deferRemaining && !deferrablePendingTasks.isEmpty
                        ? "保存并移到明天（\(deferrablePendingTasks.count) 项）"
                        : "保存小结",
                    variant: .primaryVermilion,
                    palette: palette
                ) {
                    HapticsEngine.stamp()
                    _ = store.saveEveningReview(
                        dayYMD: store.selectedDayYMD,
                        reflectionText: reflectionText,
                        deferRemainingToTomorrow: deferRemaining && !deferrablePendingTasks.isEmpty
                    )
                    store.triggerInkBloom(normX: 0.5, normY: 0.5, colorHex: palette.brandHex)
                    onClose()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
