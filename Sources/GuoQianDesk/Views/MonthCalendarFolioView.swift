import GuoQianDeskCore
import SwiftUI

/// 现代极简无网格框 `6 × 7` 月历视图：
/// - 去除单格边框堆叠与 3D 翻页噪音，仅对选中日/今日/悬停日渲染柔和底色；
/// - 保留农历/节气浅灰辅助小字、法定休班微标与四果分类微点。
public struct MonthCalendarFolioView: View {
    public let year: Int
    public let month: Int
    public let gridDays: [String]
    public let selectedDayYMD: String
    public let todayYMD: String
    public let summaries: [String: LocalTaskRepository.DaySummary]
    public let icsEventsByDay: [String: [SubscribedCalendarEvent]]
    public let palette: OrchardPalette
    public var showBirthdayHighlight: Bool = false
    public var isEmbeddedInScheduleStage: Bool = false
    public var dragSession: StickerDragSession?
    public var onSwitchToTimeline: (() -> Void)?
    public let onSelectDay: (String) -> Void
    public let onShiftMonth: (Int) -> Void
    public let onJumpToday: () -> Void
    public let onCollapse: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var activeFruitFilter: FruitKind? = nil
    @ViewState private var hoveredDayYMD: String? = nil
    @ViewState private var hoveredFruitFilter: FruitKind? = nil
    @ViewState private var monthSlideDir: CGFloat = 1

    private let weekHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2.5), count: 7)

    public init(
        year: Int,
        month: Int,
        gridDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        summaries: [String: LocalTaskRepository.DaySummary],
        icsEventsByDay: [String: [SubscribedCalendarEvent]] = [:],
        palette: OrchardPalette,
        showBirthdayHighlight: Bool = false,
        isEmbeddedInScheduleStage: Bool = false,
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
        self.showBirthdayHighlight = showBirthdayHighlight
        self.isEmbeddedInScheduleStage = isEmbeddedInScheduleStage
        self.dragSession = dragSession
        self.onSwitchToTimeline = onSwitchToTimeline
        self.onSelectDay = onSelectDay
        self.onShiftMonth = onShiftMonth
        self.onJumpToday = onJumpToday
        self.onCollapse = onCollapse
    }

    private func performMonthShift(_ delta: Int) {
        HapticsEngine.tick()
        monthSlideDir = delta >= 0 ? 1 : -1
        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
            onShiftMonth(delta)
        }
    }

    private func handleCellTap(_ ymd: String) {
        HapticsEngine.tick()
        if let parsed = TimeZoneHelper.parseYMD(ymd) {
            let delta = (parsed.0 - year) * 12 + (parsed.1 - month)
            if delta != 0 {
                monthSlideDir = delta > 0 ? 1 : -1
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    onShiftMonth(delta)
                    onSelectDay(ymd)
                }
                return
            }
        }
        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
            onSelectDay(ymd)
        }
    }

    private var monthHeaderBar: some View {
        HStack(spacing: 5) {
            Button {
                performMonthShift(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(OrchardPressScaleStyle())
            .help("上一月")

            Text(String(format: "%04d年%d月", year, month))
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(reduceMotion ? .identity : .numericText())

            Button {
                performMonthShift(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(OrchardPressScaleStyle())
            .help("下一月")

            Button {
                HapticsEngine.snap()
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    onJumpToday()
                }
            } label: {
                Text("今天")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 7)
                    .frame(height: 20)
                    .background(palette.trayBg, in: Capsule())
            }
            .buttonStyle(OrchardPressScaleStyle())
            .help("回到今天")

            Spacer(minLength: 4)

            // 右侧紧凑四果筛选微标（严守 `AGENTS.md`：日历里四果叫果名 糖葫芦 / 网球 / 面包 / 柠檬）
            HStack(spacing: 3) {
                ForEach(FruitKind.allCases) { fk in
                    let active = (activeFruitFilter == fk)
                    let hov = (hoveredFruitFilter == fk)
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            activeFruitFilter = active ? nil : fk
                        }
                    } label: {
                        HStack(spacing: 2.5) {
                            FruitEmblemCanvas(kind: fk, size: 10.5, mode: .flat, solo: true, tiny: true, palette: palette)
                            if active {
                                Text(fk.label)
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(palette.ink)
                            }
                        }
                        .padding(.horizontal, active ? 6 : 4)
                        .frame(height: 20)
                        .background(
                            active ? palette.fruitTone(fk) : (hov ? palette.cardRaised : palette.wellBg),
                            in: Capsule(style: .circular)
                        )
                        .overlay(
                            Capsule(style: .circular)
                                .strokeBorder(
                                    active ? palette.fruitCat(fk).opacity(0.58) : (hov ? palette.lineStrong : Color.clear),
                                    lineWidth: 0.9
                                )
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in hoveredFruitFilter = h ? fk : (hoveredFruitFilter == fk ? nil : hoveredFruitFilter) }
                    .help("按「\(fk.label)」筛选月历标记")
                }
            }

            if !isEmbeddedInScheduleStage {
                Button {
                    HapticsEngine.tick()
                    onCollapse()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 20, height: 20)
                        .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(OrchardPressScaleStyle())
                .help("收起月历")
            }
        }
    }

    private var weekdayHeaderRow: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(weekHeaders.enumerated()), id: \.offset) { idx, w in
                Text(w)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(idx >= 5 ? palette.inkSoft : palette.inkFaint)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 2)
    }

    private var monthGridBody: some View {
        LazyVGrid(columns: columns, spacing: 2) {
            ForEach(gridDays, id: \.self) { ymd in
                MonthDayCellView(
                    ymd: ymd,
                    viewingYear: year,
                    viewingMonth: month,
                    isSelected: ymd == selectedDayYMD,
                    isToday: ymd == todayYMD,
                    isCellHovered: hoveredDayYMD == ymd,
                    isDropHovered: dragSession?.hoveredDayYMD == ymd,
                    activeFruitFilter: activeFruitFilter,
                    summary: summaries[ymd],
                    icsEvents: icsEventsByDay[ymd] ?? [],
                    palette: palette,
                    dragSession: dragSession
                ) {
                    handleCellTap(ymd)
                }
                .onHover { h in
                    if h {
                        hoveredDayYMD = ymd
                    } else if hoveredDayYMD == ymd {
                        hoveredDayYMD = nil
                    }
                }
            }
        }
    }

    private var selectedAgendaSubbar: some View {
        let parsed = TimeZoneHelper.parseYMD(selectedDayYMD) ?? (year, month, 1)
        let dow = TimeZoneHelper.weekday0Sun(forYMD: selectedDayYMD)
        let cnWeeks = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let alm = SolarAlmanac.compute(for: selectedDayYMD)
        let sum = summaries[selectedDayYMD]
        let pendingCnt = sum?.dots.filter { !$0.isDone }.count ?? 0
        let doneCnt = sum?.doneCount ?? 0

        return HStack(spacing: 6) {
            Text("\(parsed.1)月\(parsed.2)日 \(cnWeeks[max(0, min(6, dow))])")
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(palette.ink)

            if let alm = alm {
                Text("· \(alm.lunarText) \(alm.isExactTermDay ? alm.currentTerm : "")")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(alm.isExactTermDay ? palette.statusJade : palette.inkFaint)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if pendingCnt > 0 || doneCnt > 0 {
                Text(doneCnt > 0 ? "待办 \(pendingCnt) · 已完成 \(doneCnt)" : "待办 \(pendingCnt) 项")
                    .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(palette.inkSoft)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3.5)
        .background(palette.wellBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    public var body: some View {
        VStack(spacing: 4) {
            monthHeaderBar
            weekdayHeaderRow
            monthGridBody
                .id("\(year)-\(month)")
                .transition(
                    .asymmetric(
                        insertion: .opacity.combined(with: .offset(x: monthSlideDir * 12)),
                        removal: .opacity.combined(with: .offset(x: -monthSlideDir * 12))
                    )
                )
            selectedAgendaSubbar
                .padding(.top, 2)
        }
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
    let isCellHovered: Bool
    let isDropHovered: Bool
    let activeFruitFilter: FruitKind?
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

    private func dotColor(_ dot: LocalTaskRepository.CalendarCellDot) -> Color {
        if let fk = dot.listKind.fruit {
            return palette.fruitFill(fk)
        }
        if !dot.colorHex.isEmpty {
            return Color(hex: dot.colorHex)
        }
        return palette.inkSoft
    }

    var body: some View {
        let sub = SolarAlmanac.calendarSubLabel(for: ymd)
        let holidayBadge = CnHolidayCalendar.badge(for: ymd)
        let rawDots = summary?.dots ?? []
        let filteredDots: [LocalTaskRepository.CalendarCellDot] = {
            guard let fk = activeFruitFilter else { return rawDots }
            return rawDots.filter { $0.listKind.fruit == fk }
        }()
        let dots = Array(filteredDots.prefix(5))
        let doneCount = summary?.doneCount ?? 0

        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 1) {
                    Text("\(parsed.day)")
                        .font(.system(size: 10.5, weight: isToday || isSelected ? .bold : .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(
                            isSelected
                                ? (palette.isDark ? palette.ink : palette.brandDeep)
                                : (isToday ? palette.brand : palette.ink)
                        )
                    Spacer(minLength: 0)
                    if doneCount > 0 {
                        Text("✓\(doneCount)")
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(
                                isSelected
                                    ? (palette.isDark ? palette.brandDeep : palette.brand)
                                    : palette.inkFaint
                            )
                    } else if let hb = holidayBadge {
                        Text(hb.rawValue)
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(
                                isSelected
                                    ? (palette.isDark ? palette.brandDeep : palette.brand)
                                    : (hb == .rest ? palette.statusJade : palette.inkFaint)
                            )
                    }
                }

                HStack(spacing: 2) {
                    Text(sub.text)
                        .font(.system(size: 8.5, weight: sub.isSolarTermOrFestival ? .semibold : .regular))
                        .foregroundStyle(
                            isSelected
                                ? (palette.isDark ? palette.inkSoft : palette.brandDeep.opacity(0.85))
                                : (sub.isSolarTermOrFestival ? palette.statusJade : palette.inkFaint)
                        )
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let firstIcs = icsEvents.first {
                        Capsule()
                            .fill(Color(hex: firstIcs.color))
                            .frame(width: 6, height: 2)
                    }
                }

                HStack(spacing: 2) {
                    if dots.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        ForEach(dots) { dot in
                            CalendarMicroMarkerView(dot: dot, size: 4.8, palette: palette)
                        }
                    }
                }
                .frame(height: 5.5)
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2.5)
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? palette.brandSoft
                            : (isToday
                                ? palette.trayBg
                                : (isCellHovered ? palette.trayBg.opacity(0.75) : Color.clear))
                    )
            )
            .overlay(
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(palette.brand.opacity(palette.isDark ? 0.52 : 0.36), lineWidth: 1)
                    } else if isToday {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: 0.85)
                    }
                    if isDropHovered {
                        MagneticDropTargetHalo(color: palette.statusJade, cornerRadius: 7)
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
            .opacity(isCurrentMonth ? 1.0 : 0.38)
        }
        .buttonStyle(.plain)
    }
}
