import GuoQianDeskCore
import SwiftUI

/// 展卷态 `6 × 7` 拟物翻页节气月历（严守 `AGENTS.md` 月视图全部规矩）：
/// - 星期表头独立紧凑不参与等分拉伸；
/// - 非本月日期真实淡色展示，点击平滑翻到对应月；
/// - 每格右上显示节气/农历/节日或完成数 `✓N`，下方最多画 5 颗四果小点（线稿未做 / 实色已做且满不透明度）；
/// - 切月时搭载拟物台历 3D 翻页微透视过渡。
public struct MonthCalendarFolioView: View {
    public let year: Int
    public let month: Int
    public let gridDays: [String]
    public let selectedDayYMD: String
    public let todayYMD: String
    public let summaries: [String: LocalTaskRepository.DaySummary]
    public let icsEventsByDay: [String: [SubscribedCalendarEvent]]
    public let palette: OrchardPalette
    public var dragSession: StickerDragSession?
    public var onSwitchToTimeline: (() -> Void)?
    public let onSelectDay: (String) -> Void
    public let onShiftMonth: (Int) -> Void
    public let onJumpToday: () -> Void
    public let onCollapse: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var flipDirection: Int = 1
    @ViewState private var waveRevealed: Bool = true

    private let weekHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    public init(
        year: Int,
        month: Int,
        gridDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        summaries: [String: LocalTaskRepository.DaySummary],
        icsEventsByDay: [String: [SubscribedCalendarEvent]] = [:],
        palette: OrchardPalette,
        dragSession: StickerDragSession? = nil,
        onSwitchToTimeline: (() -> Void)? = nil,
        onSelectDay: @escaping (String) -> Void,
        onShiftMonth: @escaping (Int) -> Void,
        onJumpToday: @escaping () -> Void,
        onCollapse: @escaping () -> Void
    ) {
        self.year = year
        self.month = month
        self.gridDays = gridDays
        self.selectedDayYMD = selectedDayYMD
        self.todayYMD = todayYMD
        self.summaries = summaries
        self.icsEventsByDay = icsEventsByDay
        self.palette = palette
        self.dragSession = dragSession
        self.onSwitchToTimeline = onSwitchToTimeline
        self.onSelectDay = onSelectDay
        self.onShiftMonth = onShiftMonth
        self.onJumpToday = onJumpToday
        self.onCollapse = onCollapse
    }

    private func performMonthShift(_ delta: Int) {
        flipDirection = delta
        HapticsEngine.tick()
        if reduceMotion {
            waveRevealed = true
            onShiftMonth(delta)
            return
        }
        // 先将旧帧瞬间置为待翻牌初态，再切换月份数据并推进对角多米诺波浪，彻底根绝切月首帧平铺闪现
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) {
            waveRevealed = false
            onShiftMonth(delta)
        }
        DispatchQueue.main.async {
            waveRevealed = true
        }
    }

    private var monthHeaderBar: some View {
        HStack(spacing: 4.5) {
            Button {
                performMonthShift(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 21, height: 21)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
            .buttonStyle(.plain)

            Text(String(format: "%04d年%d月", year, month))
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(reduceMotion ? .identity : .numericText())

            Button {
                performMonthShift(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 21, height: 21)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
            .buttonStyle(.plain)

            Button("今") {
                HapticsEngine.snap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                    onJumpToday()
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(palette.brand)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))

            if let toTimeline = onSwitchToTimeline {
                Button {
                    HapticsEngine.tick()
                    toTimeline()
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "sun.horizon")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("辰光")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .background(
                    GeometryReader { btnGeo in
                        Color.clear
                            .onAppear {
                                dragSession?.registerSpringTrigger(
                                    id: "month-to-timeline",
                                    frame: btnGeo.frame(in: .named("StickerCardSpace")),
                                    action: toTimeline
                                )
                            }
                            .onChange(of: btnGeo.frame(in: .named("StickerCardSpace"))) { _, nf in
                                dragSession?.registerSpringTrigger(id: "month-to-timeline", frame: nf, action: toTimeline)
                            }
                            .onDisappear {
                                dragSession?.unregisterSpringTrigger(id: "month-to-timeline")
                            }
                    }
                )
                .help("切换至十二时辰刻度光轴（拖着任务悬停此处可自动展开）")
            }

            Spacer(minLength: 4)

            Text("淡未做 · 亮已成")
                .font(.system(size: 9.2, weight: .medium))
                .foregroundStyle(palette.inkFaint)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            Button {
                HapticsEngine.tick()
                onCollapse()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: "rectangle.compress.vertical")
                        .font(.system(size: 9, weight: .semibold))
                    Text("收历")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(palette.inkSoft)
                .padding(.horizontal, 5.5)
                .frame(height: 21)
                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
            .help("将 6×7 月历折叠为单行周历，给下方待办列表或四象限腾出首屏空间")
        }
    }

    private var weekdayHeaderRow: some View {
        HStack(spacing: 3) {
            ForEach(Array(weekHeaders.enumerated()), id: \.offset) { idx, w in
                Text(w)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(idx >= 5 ? palette.brand.opacity(0.85) : palette.inkFaint)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 1)
    }

    private var monthGridBody: some View {
        LazyVGrid(columns: columns, spacing: 3) {
            ForEach(Array(gridDays.enumerated()), id: \.element) { idx, ymd in
                let row = idx / 7
                let col = idx % 7
                let waveDelay = Double(row + col) * 0.014

                MonthDayCellView(
                    ymd: ymd,
                    viewingYear: year,
                    viewingMonth: month,
                    isSelected: ymd == selectedDayYMD,
                    isToday: ymd == todayYMD,
                    isDropHovered: dragSession?.hoveredDayYMD == ymd,
                    summary: summaries[ymd],
                    icsEvents: icsEventsByDay[ymd] ?? [],
                    palette: palette,
                    dragSession: dragSession
                ) {
                    HapticsEngine.tick()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                        onSelectDay(ymd)
                    }
                }
                .rotation3DEffect(
                    .degrees((waveRevealed || reduceMotion) ? 0 : Double(flipDirection) * 62),
                    axis: (x: 1, y: -0.25, z: 0),
                    perspective: 0.48
                )
                .scaleEffect((waveRevealed || reduceMotion) ? 1.0 : 0.86)
                .opacity((waveRevealed || reduceMotion) ? 1.0 : 0.15)
                .animation(
                    reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.82).delay(waveDelay),
                    value: waveRevealed
                )
            }
        }
    }

    public var body: some View {
        VStack(spacing: 5) {
            monthHeaderBar
            weekdayHeaderRow
            monthGridBody
        }
        .padding(8)
        .background(palette.card.opacity(0.84), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
        .onDisappear {
            dragSession?.unregisterAllDayCells(source: "month")
            dragSession?.unregisterSpringTrigger(id: "month-to-timeline")
        }
    }
}

private struct MonthDayCellView: View {
    let ymd: String
    let viewingYear: Int
    let viewingMonth: Int
    let isSelected: Bool
    let isToday: Bool
    let isDropHovered: Bool
    let summary: LocalTaskRepository.DaySummary?
    let icsEvents: [SubscribedCalendarEvent]
    let palette: OrchardPalette
    let dragSession: StickerDragSession?
    let onTap: () -> Void

    private var parsed: (year: Int, month: Int, day: Int) {
        TimeZoneHelper.parseYMD(ymd) ?? (viewingYear, viewingMonth, 1)
    }

    private var isCurrentMonth: Bool {
        parsed.year == viewingYear && parsed.month == viewingMonth
    }

    var body: some View {
        let sub = SolarAlmanac.calendarSubLabel(for: ymd)
        let holidayBadge = CnHolidayCalendar.badge(for: ymd)
        let dots = Array((summary?.dots ?? []).prefix(5)) // 一格最多画 5 颗果子（遵循 `AGENTS.md`）
        let doneCount = summary?.doneCount ?? 0

        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                // 第一行：公历日期 + 右侧完成数 `✓N` 或法定休/班标
                HStack(spacing: 1) {
                    Text("\(parsed.day)")
                        .font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium, design: .rounded))
                        .foregroundStyle(
                            isToday ? palette.brand : (isSelected ? palette.ink : palette.ink)
                        )
                    Spacer(minLength: 0)
                    if doneCount > 0 {
                        Text("✓\(doneCount)")
                            .font(.system(size: 9.2, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                    } else if let hb = holidayBadge {
                        Text(hb.rawValue)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(hb == .rest ? palette.brand : palette.inkSoft)
                    }
                }

                // 第二行：节气 / 节日 / 农历日
                Text(sub.text)
                    .font(.system(size: 9.2, weight: sub.isSolarTermOrFestival ? .semibold : .medium))
                    .foregroundStyle(sub.isSolarTermOrFestival ? palette.brand : palette.inkFaint)
                    .lineLimit(1)

                // 第三行：最多 5 颗四果小点（满不透明度，尺寸 ≥9.6pt 保障清晰辨识）+ 外部 ICS 订阅日历微横标
                HStack(spacing: 1.2) {
                    if dots.isEmpty && icsEvents.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        ForEach(dots) { dot in
                            CalendarFruitDotView(
                                listKind: dot.listKind,
                                colorHex: dot.colorHex,
                                isDone: dot.isDone,
                                size: 9.4,
                                palette: palette
                            )
                        }
                        if let firstIcs = icsEvents.first {
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(Color(hex: firstIcs.color))
                                .frame(width: 6, height: 2.5)
                        }
                    }
                }
                .frame(height: 9)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2.5)
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected
                            ? palette.brandSoft
                            : (isToday ? palette.brandSoft.opacity(0.42) : palette.cardRaised.opacity(isCurrentMonth ? 0.55 : 0.20))
                    )
            )
            .overlay(
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isSelected ? palette.brand : (isToday ? palette.brand.opacity(0.45) : palette.line.opacity(isCurrentMonth ? 0.6 : 0.25)),
                            lineWidth: isSelected ? 1.2 : 0.8
                        )
                    if isDropHovered {
                        MagneticDropTargetHalo(color: palette.brand, cornerRadius: 6)
                    }
                }
            )
            .background(
                GeometryReader { cellGeo in
                    Color.clear
                        .onAppear {
                            dragSession?.registerDayCell(
                                ymd: ymd,
                                source: "month",
                                frame: cellGeo.frame(in: .named("StickerCardSpace"))
                            )
                        }
                        .onChange(of: cellGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                            dragSession?.registerDayCell(ymd: ymd, source: "month", frame: next)
                        }
                        .onChange(of: ymd) { oldVal, newVal in
                            dragSession?.unregisterDayCell(ymd: oldVal, source: "month")
                            dragSession?.registerDayCell(
                                ymd: newVal,
                                source: "month",
                                frame: cellGeo.frame(in: .named("StickerCardSpace"))
                            )
                        }
                        .onDisappear {
                            dragSession?.unregisterDayCell(ymd: ymd, source: "month")
                        }
                }
            )
            .opacity(isCurrentMonth ? 1.0 : 0.44)
        }
        .buttonStyle(.plain)
    }
}
