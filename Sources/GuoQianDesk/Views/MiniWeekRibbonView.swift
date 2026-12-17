import GuoQianDeskCore
import SwiftUI

/// 紧凑态 7 日迷你折页周历带（带滑动高亮胶囊 + 四果微缩点 + 按当前工作区时区求值的底部「今日辰光流逝金线」）。
public struct MiniWeekRibbonView: View {
    public let weekDays: [String]
    public let selectedDayYMD: String
    public let todayYMD: String
    public let timeZone: TimeZone
    public let summaries: [String: LocalTaskRepository.DaySummary]
    public let palette: OrchardPalette
    public let onSelectDay: (String) -> Void
    public let onExpandMonth: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var weekPillNS
    private let weekLabels = ["一", "二", "三", "四", "五", "六", "日"]

    public init(
        weekDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        timeZone: TimeZone = .current,
        summaries: [String: LocalTaskRepository.DaySummary],
        palette: OrchardPalette,
        onSelectDay: @escaping (String) -> Void,
        onExpandMonth: @escaping () -> Void
    ) {
        self.weekDays = weekDays
        self.selectedDayYMD = selectedDayYMD
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.summaries = summaries
        self.palette = palette
        self.onSelectDay = onSelectDay
        self.onExpandMonth = onExpandMonth
    }

    public var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                ForEach(Array(weekDays.enumerated()), id: \.element) { idx, ymd in
                    let isSelected = (ymd == selectedDayYMD)
                    let isToday = (ymd == todayYMD)
                    let dayNum = TimeZoneHelper.parseYMD(ymd)?.2 ?? 1
                    let summary = summaries[ymd]
                    let badge = CnHolidayCalendar.badge(for: ymd)

                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.80)) {
                            onSelectDay(ymd)
                        }
                    } label: {
                        VStack(spacing: 2) {
                            HStack(spacing: 1.5) {
                                Text(weekLabels[min(6, idx)])
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(isSelected ? palette.brand : palette.inkFaint)
                                if let b = badge {
                                    Text(b.rawValue)
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(b == .rest ? palette.brand : palette.inkSoft)
                                }
                            }

                            Text("\(dayNum)")
                                .font(.system(size: 12, weight: isSelected || isToday ? .bold : .medium, design: .rounded))
                                .foregroundStyle(isSelected ? palette.brand : (isToday ? palette.brand : palette.ink))

                            // 最多展示 3 颗微缩四果点
                            HStack(spacing: 1.5) {
                                let dots = Array((summary?.dots ?? []).prefix(3))
                                if dots.isEmpty {
                                    Circle()
                                        .fill(Color.clear)
                                        .frame(width: 7, height: 7)
                                } else {
                                    ForEach(dots) { dot in
                                        CalendarFruitDotView(
                                            listKind: dot.listKind,
                                            colorHex: dot.colorHex,
                                            isDone: dot.isDone,
                                            size: 8.5,
                                            palette: palette
                                        )
                                    }
                                }
                            }
                            .frame(height: 9)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            ZStack {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                        .fill(palette.brandSoft)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(0.55), lineWidth: 1)
                                        )
                                        .matchedGeometryEffect(id: "selectedWeekDay", in: weekPillNS)
                                } else if isToday {
                                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                        .strokeBorder(palette.brand.opacity(0.32), lineWidth: 1)
                                }
                            }
                        )
                    }
                    .buttonStyle(.plain)
                }

                // 右缘一键展卷完整月历按钮
                Button {
                    HapticsEngine.snap()
                    onExpandMonth()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 24, height: 42)
                    .background(palette.card.opacity(0.6), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .strokeBorder(palette.line, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("弹簧展卷完整 6×7 节气月历（⌘E）")
            }

            // 底部「今日辰光流逝金线」（严格按工作区/账号时区计算 00:00 -> 24:00 已过比例）
            TimelineView(.everyMinute) { tl in
                GeometryReader { geo in
                    let wp = TimeZoneHelper.wallParts(of: tl.date, in: timeZone)
                    let mins = Double(wp.hour * 60 + wp.minute)
                    let ratio = min(1.0, max(0.03, mins / 1440.0))

                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.line.opacity(0.55))
                            .frame(height: 1.6)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [palette.fruitFill(.lemon), palette.brand],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: geo.size.width * ratio, height: 1.6)
                    }
                }
                .frame(height: 2)
                .help("今日辰光流逝进度（时区：\(timeZone.identifier)）")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(palette.card.opacity(0.76), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }
}
