import GuoQianDeskCore
import SwiftUI

/// 无外框现代极简 7 日周历条（无包裹卡片框、无橙金流逝底线、高对比选中日胶囊 + 微缩分类色点）。
public struct MiniWeekRibbonView: View {
    public let weekDays: [String]
    public let selectedDayYMD: String
    public let todayYMD: String
    public let timeZone: TimeZone
    public let summaries: [String: LocalTaskRepository.DaySummary]
    public let palette: OrchardPalette
    public var showBirthdayHighlight: Bool = false
    public var dragSession: StickerDragSession?
    public var isFoldedMonthBanner: Bool = false
    public var onSwitchToTimeline: (() -> Void)?
    public let onSelectDay: (String) -> Void
    public let onExpandMonth: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var weekPillNS
    @ViewState private var hoveredDayYMD: String? = nil
    private let weekLabels = ["一", "二", "三", "四", "五", "六", "日"]

    public init(
        weekDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        timeZone: TimeZone = .current,
        summaries: [String: LocalTaskRepository.DaySummary],
        palette: OrchardPalette,
        showBirthdayHighlight: Bool = false,
        dragSession: StickerDragSession? = nil,
        isFoldedMonthBanner: Bool = false,
        onSwitchToTimeline: (() -> Void)? = nil,
        onSelectDay: @escaping (String) -> Void,
        onExpandMonth: @escaping () -> Void
    ) {
        self.weekDays = weekDays
        self.selectedDayYMD = selectedDayYMD
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.summaries = summaries
        self.palette = palette
        self.showBirthdayHighlight = showBirthdayHighlight
        self.dragSession = dragSession
        self.isFoldedMonthBanner = isFoldedMonthBanner
        self.onSwitchToTimeline = onSwitchToTimeline
        self.onSelectDay = onSelectDay
        self.onExpandMonth = onExpandMonth
    }

    private func microDotColor(for dot: LocalTaskRepository.CalendarCellDot) -> Color {
        if let fk = dot.listKind.fruit {
            return palette.fruitFill(fk)
        }
        if !dot.colorHex.isEmpty {
            return Color(hex: dot.colorHex)
        }
        return palette.inkSoft
    }

    public var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 3) {
                ForEach(Array(weekDays.enumerated()), id: \.element) { idx, ymd in
                    let isSelected = (ymd == selectedDayYMD)
                    let isToday = (ymd == todayYMD)
                    let isHovered = (hoveredDayYMD == ymd)
                    let dayNum = TimeZoneHelper.parseYMD(ymd)?.2 ?? 1
                    let summary = summaries[ymd]
                    let badge = CnHolidayCalendar.badge(for: ymd)
                    let isDropHovered = (dragSession?.hoveredDayYMD == ymd)

                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            onSelectDay(ymd)
                        }
                    } label: {
                        VStack(spacing: 2.5) {
                            HStack(spacing: 1.5) {
                                Text(weekLabels[min(6, idx)])
                                    .font(.system(size: 9.5, weight: isSelected ? .semibold : .medium))
                                    .foregroundStyle(
                                        isSelected
                                            ? (palette.isDark ? palette.brandDeep : palette.brand)
                                            : palette.inkFaint
                                    )
                                if let b = badge {
                                    Text(b.rawValue)
                                        .font(.system(size: 7.5, weight: .semibold))
                                        .foregroundStyle(
                                            isSelected
                                                ? (palette.isDark ? palette.brandDeep : palette.brand)
                                                : (b == .rest ? palette.statusJade : palette.inkFaint)
                                        )
                                }
                            }

                            Text("\(dayNum)")
                                .font(.system(size: 12, weight: (isSelected || isToday) ? .bold : .medium, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(
                                    isSelected
                                        ? (palette.isDark ? palette.ink : palette.brandDeep)
                                        : (isToday ? palette.brand : palette.ink)
                                )

                            HStack(spacing: 2.5) {
                                let dots = Array((summary?.dots ?? []).prefix(3))
                                if dots.isEmpty {
                                    Color.clear.frame(width: 4.5, height: 4.5)
                                } else {
                                    ForEach(dots) { dot in
                                        Circle()
                                            .fill(microDotColor(for: dot).opacity(dot.isDone ? 1.0 : 0.46))
                                            .frame(width: 4.5, height: 4.5)
                                    }
                                }
                            }
                            .frame(height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4.5)
                        .background(
                            ZStack {
                                if isSelected {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(palette.brandSoft)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(palette.isDark ? 0.52 : 0.36), lineWidth: 1)
                                        )
                                        .matchedGeometryEffect(id: "selectedWeekDay", in: weekPillNS)
                                } else if isToday {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(palette.trayBg)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: 0.85)
                                        )
                                } else if isHovered {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(palette.trayBg.opacity(0.75))
                                }

                                if isDropHovered {
                                    MagneticDropTargetHalo(color: palette.statusJade, cornerRadius: 8.5)
                                }
                            }
                        )
                        .background(
                            GeometryReader { cellGeo in
                                Color.clear
                                    .onAppear {
                                        dragSession?.registerDayCell(
                                            ymd: ymd,
                                            source: "week",
                                            frame: cellGeo.frame(in: .named("StickerCardSpace"))
                                        )
                                    }
                                    .onChange(of: cellGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                        dragSession?.registerDayCell(ymd: ymd, source: "week", frame: next)
                                    }
                                    .onChange(of: ymd) { oldVal, newVal in
                                        dragSession?.unregisterDayCell(ymd: oldVal, source: "week")
                                        dragSession?.registerDayCell(
                                            ymd: newVal,
                                            source: "week",
                                            frame: cellGeo.frame(in: .named("StickerCardSpace"))
                                        )
                                    }
                                    .onDisappear {
                                        dragSession?.unregisterDayCell(ymd: ymd, source: "week")
                                    }
                            }
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { h in
                        if h {
                            hoveredDayYMD = ymd
                        } else if hoveredDayYMD == ymd {
                            hoveredDayYMD = nil
                        }
                    }
                }

                if !isFoldedMonthBanner {
                    VStack(spacing: 2) {
                        if let toTimeline = onSwitchToTimeline {
                            Button {
                                HapticsEngine.tick()
                                toTimeline()
                            } label: {
                                Image(systemName: "clock")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(palette.inkFaint)
                                    .frame(width: 20, height: 20)
                                    .background(palette.trayBg.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .background(
                                GeometryReader { btnGeo in
                                    Color.clear
                                        .onAppear {
                                            dragSession?.registerSpringTrigger(
                                                id: "week-to-timeline",
                                                frame: btnGeo.frame(in: .named("StickerCardSpace")),
                                                action: toTimeline
                                            )
                                        }
                                        .onChange(of: btnGeo.frame(in: .named("StickerCardSpace"))) { _, nf in
                                            dragSession?.registerSpringTrigger(id: "week-to-timeline", frame: nf, action: toTimeline)
                                        }
                                        .onDisappear {
                                            dragSession?.unregisterSpringTrigger(id: "week-to-timeline")
                                        }
                                }
                            )
                            .help("切换到今日时间轴")
                        }

                        Button {
                            HapticsEngine.snap()
                            onExpandMonth()
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.inkFaint)
                                .frame(width: 20, height: 20)
                                .background(palette.trayBg.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .background(
                            GeometryReader { btnGeo in
                                Color.clear
                                    .onAppear {
                                        dragSession?.registerSpringTrigger(
                                            id: "week-expand-month",
                                            frame: btnGeo.frame(in: .named("StickerCardSpace")),
                                            action: onExpandMonth
                                        )
                                    }
                                    .onChange(of: btnGeo.frame(in: .named("StickerCardSpace"))) { _, nf in
                                        dragSession?.registerSpringTrigger(id: "week-expand-month", frame: nf, action: onExpandMonth)
                                    }
                                    .onDisappear {
                                        dragSession?.unregisterSpringTrigger(id: "week-expand-month")
                                    }
                            }
                        )
                        .help("展开完整月历")
                    }
                }
            }

            OrchardHairline(palette: palette, opacity: 0.72)
        }
        .onDisappear {
            dragSession?.unregisterAllDayCells(source: "week")
            dragSession?.unregisterSpringTrigger(id: "week-to-timeline")
            dragSession?.unregisterSpringTrigger(id: "week-expand-month")
        }
    }
}
