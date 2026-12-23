import GuoQianDeskCore
import SwiftUI

/// 展卷态 `6 × 7` 拟物翻页节气月历（严守 `AGENTS.md` 月视图全部规矩）：
/// - 星期表头独立紧凑不参与等分拉伸；
/// - 非本月日期真实淡色展示，点击触发 3D 多米诺翻页波浪并平滑翻到对应月；
/// - 四果筛选一律叫真果名（糖葫芦 / 网球 / 面包 / 柠檬），标签位果子一律实色 `.flat`；
/// - 每格右上显示完成数 `✓N` 或法定休/班标，下方最多画 5 颗四果小点（线稿未做 / 实色已做且满不透明度）。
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
    @ViewState private var flipDirection: Int = 1
    @ViewState private var waveRevealed: Bool = true
    @ViewState private var activeFruitFilter: FruitKind? = nil
    @ViewState private var isTodayBtnHovered: Bool = false
    @ViewState private var hoveredDayYMD: String? = nil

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
        flipDirection = delta
        HapticsEngine.tick()
        if reduceMotion {
            waveRevealed = true
            onShiftMonth(delta)
            return
        }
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

    private func handleCellTap(_ ymd: String) {
        if let (ty, tm, _) = TimeZoneHelper.parseYMD(ymd), (ty != year || tm != month) {
            let delta = (ty * 12 + tm) - (year * 12 + month)
            flipDirection = delta >= 0 ? 1 : -1
            HapticsEngine.snap()
            if reduceMotion {
                waveRevealed = true
                onSelectDay(ymd)
                return
            }
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                waveRevealed = false
                onSelectDay(ymd)
            }
            DispatchQueue.main.async {
                waveRevealed = true
            }
        } else {
            HapticsEngine.tick()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                onSelectDay(ymd)
            }
        }
    }

    private var monthHeaderBar: some View {
        HStack(spacing: 4.5) {
            Button {
                performMonthShift(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
            }
            .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 21))
            .help("上一月")

            Text(String(format: "%04d 年 %d 月", year, month))
                .font(.system(size: 12.5, weight: .bold, design: .serif))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .contentTransition(reduceMotion ? .identity : .numericText())

            Button {
                performMonthShift(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
            }
            .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 21))
            .help("下一月")

            Button {
                HapticsEngine.snap()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.80)) {
                    onJumpToday()
                }
            } label: {
                Text("今天")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(isTodayBtnHovered ? palette.onBrand : palette.brand)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(
                        isTodayBtnHovered ? palette.brand : palette.brandSoft,
                        in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                            .strokeBorder(palette.brand.opacity(0.45), lineWidth: 0.85)
                    )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .onHover { isTodayBtnHovered = $0 }
            .help("回到今天")

            if !isEmbeddedInScheduleStage, let toTimeline = onSwitchToTimeline {
                Button {
                    HapticsEngine.tick()
                    toTimeline()
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "sun.horizon")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("时间轴")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6)
                    .frame(height: 20)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: 0.85)
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())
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
                .help("切换到今日时间轴（拖拽任务悬停此处可自动切换）")
            }

            Spacer(minLength: 4)

            Text("浅色未完 · 实心已完成")
                .font(.system(size: 9.2, weight: .medium))
                .foregroundStyle(palette.inkFaint)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)

            if !isEmbeddedInScheduleStage {
                Button {
                    HapticsEngine.tick()
                    onCollapse()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "rectangle.compress.vertical")
                            .font(.system(size: 9, weight: .semibold))
                        Text("收起")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 5.5)
                    .frame(height: 20)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: 0.85)
                    )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .fixedSize(horizontal: true, vertical: false)
                .help("收起月历为单行周视图")
            }
        }
    }

    /// 四果真果名过滤小条（严守 `AGENTS.md`：日历里四果叫果名，标签位果子一律实色 `.flat`）
    private var fruitLegendFilterRow: some View {
        HStack(spacing: 3.5) {
            let allActive = (activeFruitFilter == nil)
            Button {
                HapticsEngine.tick()
                activeFruitFilter = nil
            } label: {
                Text("全部")
                    .font(.system(size: 9.2, weight: allActive ? .bold : .medium))
                    .foregroundStyle(allActive ? palette.ink : palette.inkFaint)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(allActive ? palette.cardRaised : Color.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(allActive ? palette.lineStrong : Color.clear, lineWidth: 0.85)
                    )
            }
            .buttonStyle(.plain)

            ForEach(FruitKind.allCases) { fk in
                let active = (activeFruitFilter == fk)
                Button {
                    HapticsEngine.tick()
                    activeFruitFilter = active ? nil : fk
                } label: {
                    HStack(spacing: 2.5) {
                        FruitEmblemCanvas(kind: fk, size: 10.5, mode: .flat, solo: true, tiny: true, palette: palette)
                        Text(fk.roleTag)
                            .font(.system(size: 9.2, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? palette.ink : palette.inkSoft)
                    }
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(active ? palette.fruitTone(fk) : Color.clear, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(active ? palette.fruitCat(fk) : Color.clear, lineWidth: 0.85)
                    )
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 0)
        }
    }

    private var weekdayHeaderRow: some View {
        HStack(spacing: 3) {
            ForEach(Array(weekHeaders.enumerated()), id: \.offset) { idx, w in
                Text(w)
                    .font(.system(size: 10, weight: .medium, design: .serif))
                    .foregroundStyle(idx >= 5 ? palette.brand.opacity(0.88) : palette.inkFaint)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 0.5)
    }

    private var monthGridBody: some View {
        LazyVGrid(columns: columns, spacing: 2) {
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
                    isCellHovered: hoveredDayYMD == ymd,
                    isDropHovered: dragSession?.hoveredDayYMD == ymd,
                    showBirthdayHighlight: showBirthdayHighlight,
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
        VStack(spacing: 3.5) {
            monthHeaderBar
            fruitLegendFilterRow
            weekdayHeaderRow
            monthGridBody
        }
        .padding(7)
        .background(palette.card.opacity(0.86), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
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
    let isCellHovered: Bool
    let isDropHovered: Bool
    let showBirthdayHighlight: Bool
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

    var body: some View {
        let sub = SolarAlmanac.calendarSubLabel(for: ymd)
        let isBirthday = showBirthdayHighlight && BirthdayEditionProfile.embeddedGift.isBirthday(ymd: ymd)
        let holidayBadge = CnHolidayCalendar.badge(for: ymd)
        let rawDots = summary?.dots ?? []
        let filteredDots: [LocalTaskRepository.CalendarCellDot] = {
            guard let fk = activeFruitFilter else { return rawDots }
            return rawDots.filter { $0.listKind.fruit == fk }
        }()
        let dots = Array(filteredDots.prefix(5)) // 一格最多画 5 颗果子（严守 `AGENTS.md`）
        let doneCount = summary?.doneCount ?? 0

        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 1.8) {
                // 第一行：公历日期（中等以上字重确保 11pt 高可读）+ 右侧完成数 `✓N` 或法定休/班标
                HStack(spacing: 1) {
                    Text("\(parsed.day)")
                        .font(.system(size: 11, weight: isToday || isSelected ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(isToday ? palette.brand : palette.ink)
                    Spacer(minLength: 0)
                    if doneCount > 0 {
                        Text("✓\(doneCount)")
                            .font(.system(size: 9.0, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                    } else if let hb = holidayBadge {
                        Text(hb.rawValue)
                            .font(.system(size: 8.8, weight: .bold))
                            .foregroundStyle(hb == .rest ? palette.brand : palette.inkSoft)
                    }
                }

                // 第二行：生辰吉日 / 节气 / 节日 / 农历日 + 外部 ICS 订阅日历微横标
                HStack(spacing: 2) {
                    Text(isBirthday ? "✦生日" : sub.text)
                        .font(.system(size: 8.8, weight: (isBirthday || sub.isSolarTermOrFestival) ? .bold : .medium, design: isBirthday ? .serif : .default))
                        .foregroundStyle(isBirthday ? palette.goldInk : (sub.isSolarTermOrFestival ? palette.brand : palette.inkFaint))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if let firstIcs = icsEvents.first {
                        Capsule()
                            .fill(Color(hex: firstIcs.color))
                            .frame(width: 6, height: 2.5)
                    }
                }

                // 第三行：最多 5 颗四果小点（线稿未做 / 实色已做且 100% 满不透明度）
                let dotSize: CGFloat = dots.count >= 5 ? 7.8 : (dots.count == 4 ? 8.6 : 9.2)
                let dotSpacing: CGFloat = dots.count >= 5 ? 0.9 : 1.2
                HStack(spacing: dotSpacing) {
                    if dots.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        ForEach(dots) { dot in
                            CalendarFruitDotView(
                                listKind: dot.listKind,
                                colorHex: dot.colorHex,
                                isDone: dot.isDone,
                                size: dotSize,
                                palette: palette
                            )
                        }
                    }
                }
                .frame(height: 8.5)
            }
            .padding(.horizontal, 3)
            .padding(.vertical, 1.5)
            .frame(maxWidth: .infinity, minHeight: 29, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(
                        isSelected
                            ? palette.brandSoft
                            : (isBirthday
                                ? palette.goldSoft.opacity(0.68)
                                : (isToday
                                    ? palette.brandSoft.opacity(0.42)
                                    : palette.cardRaised.opacity(isCurrentMonth ? (isCellHovered ? 0.92 : 0.56) : (isCellHovered ? 0.45 : 0.20))))
                    )
            )
            .overlay(
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isSelected
                                ? palette.brand
                                : (isBirthday
                                    ? palette.goldAccent.opacity(0.75)
                                    : (isToday
                                        ? palette.brand.opacity(0.48)
                                        : (isCellHovered ? palette.lineStrong : palette.line.opacity(isCurrentMonth ? 0.62 : 0.25)))),
                            lineWidth: (isSelected || isBirthday) ? 1.15 : 0.85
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
