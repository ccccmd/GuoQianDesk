import GuoQianDeskCore
import SwiftUI

// MARK: - 1. 晨间「朝理辰光」智能时间盒排程笺（Daily Smart Time-Box Planner）

/// 对标时光序智能日程排布：
/// 结合固定钟点任务、外部 `.ics` 订阅会议与优先级/预计耗时，由灵犀 AI 或本地 `SmartSlotPacker` 自动排出全天时间盒，
/// 支持逐项勾选、前后 `±15m` 微调与一键写入十二时辰光轴（带单张整批可撤销凭条）。
public struct DailySmartPlanSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var slots: [DailyPlanSlot] = []
    @ViewState private var isPlanning: Bool = false
    @ViewState private var sourceBadge: String?
    @ViewState private var noticeText: String?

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

        VStack(alignment: .leading, spacing: 10) {
            // 标题栏
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sun.horizon.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.brand)
                    Text("朝理辰光 · \(store.selectedDayYMD) 智能时间盒")
                        .font(.system(size: 13.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    if let badge = sourceBadge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.brandSoft, in: Capsule())
                    }
                }
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Text(
                    timedIcsCount > 0
                        ? "已自动避开 \(timedIcsCount) 场外部日历日程，按重要紧急度与预计耗时穿插排入空闲时段"
                        : "按重要紧急度与预计耗时自动排入 09:00–21:30 空闲时段，留出呼吸间隙"
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.inkFaint)
                .lineLimit(2)

                Spacer(minLength: 4)

                Button {
                    HapticsEngine.tick()
                    runPlanning(preferOffline: true)
                } label: {
                    Text("离线秒排")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(palette.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isPlanning)

                Button {
                    HapticsEngine.snap()
                    runPlanning(preferOffline: false)
                } label: {
                    HStack(spacing: 3) {
                        if isPlanning {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        Text("智能推演")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(palette.brand)
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 4)
                    .background(palette.brandSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isPlanning)
            }

            if let msg = noticeText {
                Text(msg)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.fruitCat(.lemon))
            }

            // 排程槽位列表
            if slots.isEmpty && !isPlanning {
                VStack(spacing: 6) {
                    Text("当前日期暂无可排程的未完成非循环待办")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Text("先在列表中记入几颗果签，即可一键排入十二时辰光轴")
                        .font(.system(size: 9.5))
                        .foregroundStyle(palette.inkFaint.opacity(0.8))
                }
                .frame(maxWidth: .infinity, minHeight: 130)
                .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($slots) { $slot in
                            planSlotRow(slot: $slot)
                        }
                    }
                    .padding(8)
                }
                .frame(minHeight: 150, maxHeight: 250)
                .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            }

            // 底栏操作
            HStack {
                Text("采纳后自动切至「十二时辰光轴」并支持一键整批撤销")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)

                Spacer()

                Button("取消") {
                    onClose()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.inkSoft)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)

                Button {
                    HapticsEngine.stamp()
                    _ = store.applyDailyPlanSlots(slots, dateYMD: store.selectedDayYMD)
                    store.triggerInkBloom(normX: 0.5, normY: 0.36, colorHex: "#C23A2E")
                    onClose()
                } label: {
                    Text("一键采纳排布（\(selectedSlotCount) 项）")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(palette.onBrand)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(selectedSlotCount > 0 ? palette.brand : palette.inkFaint, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(selectedSlotCount == 0)
            }
        }
        .padding(14)
        .frame(width: 388)
        .background(palette.bg)
        .onAppear {
            runPlanning(preferOffline: false)
        }
    }

    @ViewBuilder
    private func planSlotRow(slot: Binding<DailyPlanSlot>) -> some View {
        let item = slot.wrappedValue

        HStack(spacing: 7) {
            // 朱砂描边+朱砂勾多选框（不填满红底，严守 `AGENTS.md`）
            Button {
                HapticsEngine.tick()
                slot.wrappedValue.selected.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(item.selected ? palette.brand : palette.lineStrong, lineWidth: 1.3)
                        .frame(width: 14, height: 14)
                    if item.selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(palette.brand)
                    }
                }
            }
            .buttonStyle(.plain)

            // 时间段胶囊 + 前后 15m 微调
            HStack(spacing: 3) {
                Button {
                    nudgeSlot(slot, deltaMinutes: -15)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 14, height: 16)
                }
                .buttonStyle(.plain)
                .help("提前 15 分钟")

                Text("\(item.startHM)–\(item.endHM)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(item.selected ? palette.brand : palette.inkFaint)

                Button {
                    nudgeSlot(slot, deltaMinutes: 15)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 14, height: 16)
                }
                .buttonStyle(.plain)
                .help("推后 15 分钟")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(palette.brandSoft.opacity(item.selected ? 0.85 : 0.35), in: RoundedRectangle(cornerRadius: 5))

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
        .padding(.vertical, 5.5)
        .background(palette.cardRaised.opacity(0.75), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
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

// MARK: - 2. 晚间「夕拾复盘笺」——日结统计、未完一键顺延明日与三言手札（联动 2x 日课海报题跋）

public struct EveningReviewSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onOpenPoster: () -> Void
    public let onClose: () -> Void

    @ViewState private var reflectionText: String = ""
    @ViewState private var deferRemaining: Bool = true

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

        VStack(alignment: .leading, spacing: 11) {
            // 顶部标题
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(palette.brand)
                        Text("夕拾复盘笺 · \(store.selectedDayYMD)")
                            .font(.system(size: 13.5, weight: .bold, design: .serif))
                            .foregroundStyle(palette.ink)
                    }
                    if let alm {
                        Text("\(alm.lunarText) · \(alm.currentTerm)\(alm.pentadOrder) · 日课归卷与明日顺延")
                            .font(.system(size: 10, weight: .medium, design: .serif))
                            .foregroundStyle(palette.inkFaint)
                    } else {
                        Text("日课归卷与明日顺延")
                            .font(.system(size: 10, weight: .medium, design: .serif))
                            .foregroundStyle(palette.inkFaint)
                    }
                }
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

            // 单行句读式指标带（严守 `AGENTS.md`：不切四格后台仪表盘模板，左起自然句读串联）
            VStack(alignment: .leading, spacing: 7) {
                Text("\(doneTasks.count) 项已完成  ·  \(deferrablePendingTasks.count) 项未完待办  ·  焚香专注 \(focusMins) 分钟")
                    .font(.system(size: 11.5, weight: .semibold, design: .serif))
                    .foregroundStyle(palette.ink)

                HStack(spacing: 12) {
                    ForEach(FruitKind.allCases) { fk in
                        let cnt = doneTasks.filter { $0.fruitKind == fk }.count
                        HStack(spacing: 4) {
                            FruitEmblemCanvas(kind: fk, size: 13.5, mode: .flat, solo: true, tiny: true, palette: palette)
                            Text("\(fk.label) \(cnt)")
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

            // 未完非循环待办一键顺延明日开关（循环任务自动跳过保护锚点）
            if !deferrablePendingTasks.isEmpty {
                Button {
                    HapticsEngine.tick()
                    deferRemaining.toggle()
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .strokeBorder(deferRemaining ? palette.brand : palette.lineStrong, lineWidth: 1.3)
                                .frame(width: 14, height: 14)
                            if deferRemaining {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(palette.brand)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("将本页未完的 \(deferrablePendingTasks.count) 项非循环待办一键顺延至明日（保留原时刻）")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.ink)
                            if recurringPendingCount > 0 {
                                Text("另有 \(recurringPendingCount) 项循环网球签将自动保留原周期锚点，不作挪动")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(9)
                    .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s)
                            .strokeBorder(deferRemaining ? palette.brand.opacity(0.45) : palette.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }

            // 今日三言手札（自动印入 2x 日课海报题跋）
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("今日三言手札（将同步钤印于 2x 宣纸日课海报题跋）")
                        .font(.system(size: 10.5, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Button("填入题记引子") {
                        HapticsEngine.tick()
                        if reflectionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            reflectionText = "今日所得：\n明日首务："
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.brand)
                }

                TextEditor(text: $reflectionText)
                    .font(.system(size: 11.5, design: .serif))
                    .foregroundStyle(palette.ink)
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .frame(height: 82)
                    .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s)
                            .strokeBorder(palette.line, lineWidth: 1)
                    )
            }

            // 底部按钮栏
            HStack(spacing: 8) {
                Button {
                    HapticsEngine.tick()
                    _ = store.saveEveningReview(
                        dayYMD: store.selectedDayYMD,
                        reflectionText: reflectionText,
                        deferRemainingToTomorrow: false
                    )
                    onClose()
                    onOpenPoster()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "photo.artframe")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("保存并预览 2x 海报")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(palette.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    HapticsEngine.stamp()
                    _ = store.saveEveningReview(
                        dayYMD: store.selectedDayYMD,
                        reflectionText: reflectionText,
                        deferRemainingToTomorrow: deferRemaining && !deferrablePendingTasks.isEmpty
                    )
                    store.triggerInkBloom(normX: 0.5, normY: 0.5, colorHex: "#C23A2E")
                    onClose()
                } label: {
                    Text(
                        deferRemaining && !deferrablePendingTasks.isEmpty
                            ? "封存复盘并顺延 \(deferrablePendingTasks.count) 项"
                            : "封存今日复盘"
                    )
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.onBrand)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(palette.brand, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 384)
        .background(palette.bg)
    }
}
