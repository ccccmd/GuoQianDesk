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
    public let palette: OrchardPalette
    public let onSelectDay: (String) -> Void
    public let onShiftMonth: (Int) -> Void
    public let onJumpToday: () -> Void
    public let onCollapse: () -> Void

    @ViewState private var flipDirection: Int = 1

    private let weekHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 7)

    public init(
        year: Int,
        month: Int,
        gridDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        summaries: [String: LocalTaskRepository.DaySummary],
        palette: OrchardPalette,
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
        self.palette = palette
        self.onSelectDay = onSelectDay
        self.onShiftMonth = onShiftMonth
        self.onJumpToday = onJumpToday
        self.onCollapse = onCollapse
    }

    public var body: some View {
        VStack(spacing: 5) {
            // 1. 月历导航条 + 四果图例
            HStack(spacing: 6) {
                Button {
                    flipDirection = -1
                    HapticsEngine.tick()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        onShiftMonth(-1)
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)

                Text(String(format: "%04d 年 %d 月", year, month))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.ink)
                    .contentTransition(.numericText())

                Button {
                    flipDirection = 1
                    HapticsEngine.tick()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        onShiftMonth(1)
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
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

                Spacer()

                Text("淡果未做 · 亮果已成")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)

                Button {
                    HapticsEngine.tick()
                    onCollapse()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("折回紧凑周历贴纸（⌘E）")
            }

            // 2. 星期表头行（独立高度，不参与等分）
            HStack(spacing: 3) {
                ForEach(Array(weekHeaders.enumerated()), id: \.offset) { idx, w in
                    Text(w)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(idx >= 5 ? palette.brand.opacity(0.85) : palette.inkFaint)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 1)

            // 3. 6 × 7 月历网格（带拟物台历翻页 ID 过渡）
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(gridDays, id: \.self) { ymd in
                    MonthDayCellView(
                        ymd: ymd,
                        viewingYear: year,
                        viewingMonth: month,
                        isSelected: ymd == selectedDayYMD,
                        isToday: ymd == todayYMD,
                        summary: summaries[ymd],
                        palette: palette
                    ) {
                        HapticsEngine.tick()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            onSelectDay(ymd)
                        }
                    }
                }
            }
            .id("\(year)-\(month)")
            .transition(
                .asymmetric(
                    insertion: .opacity.combined(with: .offset(y: CGFloat(flipDirection) * 10)),
                    removal: .opacity.combined(with: .offset(y: CGFloat(-flipDirection) * 10))
                )
            )
        }
        .padding(8)
        .background(palette.card.opacity(0.84), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }
}

private struct MonthDayCellView: View {
    let ymd: String
    let viewingYear: Int
    let viewingMonth: Int
    let isSelected: Bool
    let isToday: Bool
    let summary: LocalTaskRepository.DaySummary?
    let palette: OrchardPalette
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
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                    } else if let hb = holidayBadge {
                        Text(hb.rawValue)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(hb == .rest ? palette.brand : palette.inkSoft)
                    }
                }

                // 第二行：节气 / 节日 / 农历日
                Text(sub.text)
                    .font(.system(size: 8.5, weight: sub.isSolarTermOrFestival ? .semibold : .medium))
                    .foregroundStyle(sub.isSolarTermOrFestival ? palette.brand : palette.inkFaint)
                    .lineLimit(1)

                // 第三行：最多 5 颗四果小点（满不透明度）
                HStack(spacing: 1.2) {
                    if dots.isEmpty {
                        Spacer(minLength: 0)
                    } else {
                        ForEach(dots) { dot in
                            CalendarFruitDotView(
                                listKind: dot.listKind,
                                colorHex: dot.colorHex,
                                isDone: dot.isDone,
                                size: 8.2,
                                palette: palette
                            )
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
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        isSelected ? palette.brand : (isToday ? palette.brand.opacity(0.45) : palette.line.opacity(isCurrentMonth ? 0.6 : 0.25)),
                        lineWidth: isSelected ? 1.2 : 0.8
                    )
            )
            .opacity(isCurrentMonth ? 1.0 : 0.44)
        }
        .buttonStyle(.plain)
    }
}
