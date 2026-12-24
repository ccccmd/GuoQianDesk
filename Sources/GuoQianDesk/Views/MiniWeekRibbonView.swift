import GuoQianDeskCore
import SwiftUI

/// 日历与周历共用的四果圆点 / 无果圆角小方印微标（严格遵循 `AGENTS.md`：
/// - 四果清单画圆果点：未做为淡果色线稿 + 果色描边，做完为 100% 饱满实色；
/// - 无果/自建清单画圆角小方块：未做为空心描边，做完填满清单色）。
public struct CalendarMicroMarkerView: View {
    public let dot: LocalTaskRepository.CalendarCellDot
    public var size: CGFloat = 5.2
    public let palette: OrchardPalette

    public init(dot: LocalTaskRepository.CalendarCellDot, size: CGFloat = 5.2, palette: OrchardPalette) {
        self.dot = dot
        self.size = size
        self.palette = palette
    }

    public var body: some View {
        if let fk = dot.listKind.fruit {
            Circle()
                .fill(dot.isDone ? palette.fruitFill(fk) : palette.fruitLineFill(fk))
                .overlay(
                    Circle()
                        .strokeBorder(
                            dot.isDone ? palette.fruitDeep(fk).opacity(0.65) : palette.fruitCat(fk),
                            lineWidth: 0.85
                        )
                )
                .frame(width: size, height: size)
        } else {
            let col = dot.colorHex.isEmpty ? palette.inkSoft : Color(hex: dot.colorHex)
            let side = max(4.4, size * 0.88)
            RoundedRectangle(cornerRadius: 1.4, style: .continuous)
                .fill(dot.isDone ? col : col.opacity(0.16))
                .overlay(
                    RoundedRectangle(cornerRadius: 1.4, style: .continuous)
                        .strokeBorder(col, lineWidth: dot.isDone ? 0 : 0.9)
                )
                .frame(width: side, height: side)
        }
    }
}

/// 100% 居中对称 7 日周历条：
/// - 移除挤占右侧、导致大小屏切换宽度跳变的第 8 列小按钮，7 列星期在紧凑态与展开态下恒定等分全宽，周四与顶栏中央灵动岛严格同轴；
/// - 选中滑块 `selectedWeekDay` 挂载根级动画兜底，任意途径切日（点选、顶栏回今天）均平滑游走；
/// - 底栏纤巧分割线上居中悬浮轻巧可点的月历展开微把手（紧凑态可一键展开月历，亦支持拖拽悬停弹簧触发）。
public struct MiniWeekRibbonView: View {
    public let weekDays: [String]
    public let selectedDayYMD: String
    public let todayYMD: String
    public let timeZone: TimeZone
    public let summaries: [String: LocalTaskRepository.DaySummary]
    public let palette: OrchardPalette
    public var showBirthdayHighlight: Bool = false
    public var isAnimatingMorph: Bool = false
    public var dragSession: StickerDragSession?
    public var isFoldedMonthBanner: Bool = false
    public var onSwitchToTimeline: (() -> Void)?
    public let onSelectDay: (String) -> Void
    public let onExpandMonth: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var weekPillNS
    @ViewState private var hoveredDayYMD: String? = nil
    @ViewState private var isPullHandleHovered: Bool = false
    private let weekLabels = ["一", "二", "三", "四", "五", "六", "日"]

    public init(
        weekDays: [String],
        selectedDayYMD: String,
        todayYMD: String,
        timeZone: TimeZone = .current,
        summaries: [String: LocalTaskRepository.DaySummary],
        palette: OrchardPalette,
        showBirthdayHighlight: Bool = false,
        isAnimatingMorph: Bool = false,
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
        self.isAnimatingMorph = isAnimatingMorph
        self.dragSession = dragSession
        self.isFoldedMonthBanner = isFoldedMonthBanner
        self.onSwitchToTimeline = onSwitchToTimeline
        self.onSelectDay = onSelectDay
        self.onExpandMonth = onExpandMonth
    }

    public var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3.5) {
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
                                            : (isHovered ? palette.inkSoft : palette.inkFaint)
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
                                    if isToday && !isSelected {
                                        Circle()
                                            .fill(palette.brand.opacity(0.65))
                                            .frame(width: 3.8, height: 3.8)
                                    } else {
                                        Color.clear.frame(width: 5, height: 5)
                                    }
                                } else {
                                    ForEach(dots) { dot in
                                        CalendarMicroMarkerView(dot: dot, size: 5.0, palette: palette)
                                    }
                                }
                            }
                            .frame(height: 5.5)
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
                                        .shadow(color: palette.raisedShadowColor, radius: 2, y: 0.8)
                                        .matchedGeometryEffect(id: "selectedWeekDay", in: weekPillNS)
                                } else if isToday {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(palette.wellBg)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(0.30), lineWidth: 0.85)
                                        )
                                } else if isHovered {
                                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                        .fill(palette.cardRaised.opacity(0.85))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                                .strokeBorder(palette.line, lineWidth: 0.8)
                                        )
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
                                        guard !isAnimatingMorph else { return }
                                        dragSession?.registerDayCell(
                                            ymd: ymd,
                                            source: "week",
                                            frame: cellGeo.frame(in: .named("StickerCardSpace"))
                                        )
                                    }
                                    .onChange(of: cellGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                        guard !isAnimatingMorph else { return }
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
            }
            .animation(reduceMotion ? nil : OrchardMotion.snappy, value: selectedDayYMD)

            // 底部分割线 + 紧凑态居中微型月历展开舌签（不占任何列宽，保持 7 日 100% 轴对称）
            ZStack {
                OrchardHairline(palette: palette, opacity: 0.72)

                if !isFoldedMonthBanner {
                    Button {
                        HapticsEngine.snap()
                        onExpandMonth()
                    } label: {
                        HStack(spacing: 2.5) {
                            if isPullHandleHovered {
                                Text("月历")
                                    .font(.system(size: 8.5, weight: .semibold))
                            }
                            Image(systemName: "chevron.compact.down")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(isPullHandleHovered ? palette.brand : palette.inkFaint.opacity(0.82))
                        .padding(.horizontal, isPullHandleHovered ? 7 : 8)
                        .frame(height: 12)
                        .background(
                            isPullHandleHovered ? palette.cardRaised : palette.bg,
                            in: Capsule(style: .circular)
                        )
                        .overlay(
                            Capsule(style: .circular)
                                .strokeBorder(isPullHandleHovered ? palette.brand.opacity(0.38) : palette.line, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                    .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isPullHandleHovered)
                    .onHover { isPullHandleHovered = $0 }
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
                                    guard !isAnimatingMorph else { return }
                                    dragSession?.registerSpringTrigger(id: "week-expand-month", frame: nf, action: onExpandMonth)
                                }
                                .onDisappear {
                                    dragSession?.unregisterSpringTrigger(id: "week-expand-month")
                                }
                        }
                    )
                    .help("展开整月日历视图")
                }
            }
            .frame(height: 12)
        }
        .onDisappear {
            dragSession?.unregisterAllDayCells(source: "week")
            dragSession?.unregisterSpringTrigger(id: "week-to-timeline")
            dragSession?.unregisterSpringTrigger(id: "week-expand-month")
        }
    }
}
