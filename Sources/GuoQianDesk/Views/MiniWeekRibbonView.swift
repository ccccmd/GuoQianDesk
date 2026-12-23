import GuoQianDeskCore
import SwiftUI

/// 紧凑态与展卷今日顶栏 7 日迷你折页周历带（滑动高亮纸签 + 四果微缩点 + 按当前工作区时区求值的底部「今日辰光流逝金线」）。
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
    @ViewState private var liquidScaleX: CGFloat = 1.0
    @ViewState private var liquidScaleY: CGFloat = 1.0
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

    private func triggerLiquidPulse() {
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.09)) {
            liquidScaleX = 1.06
            liquidScaleY = 0.94
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            withAnimation(.spring(response: 0.24, dampingFraction: 0.84)) {
                liquidScaleX = 1.0
                liquidScaleY = 1.0
            }
        }
    }

    public var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 3) {
                ForEach(Array(weekDays.enumerated()), id: \.element) { idx, ymd in
                    let isSelected = (ymd == selectedDayYMD)
                    let isToday = (ymd == todayYMD)
                    let isBirthday = showBirthdayHighlight && BirthdayEditionProfile.embeddedGift.isBirthday(ymd: ymd)
                    let isHovered = (hoveredDayYMD == ymd)
                    let dayNum = TimeZoneHelper.parseYMD(ymd)?.2 ?? 1
                    let summary = summaries[ymd]
                    let badge = CnHolidayCalendar.badge(for: ymd)
                    let isDropHovered = (dragSession?.hoveredDayYMD == ymd)

                    Button {
                        HapticsEngine.tick()
                        triggerLiquidPulse()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.76)) {
                            onSelectDay(ymd)
                        }
                    } label: {
                        VStack(spacing: 2) {
                            HStack(spacing: 1.5) {
                                Text(weekLabels[min(6, idx)])
                                    .font(.system(size: 9.5, weight: isBirthday ? .bold : .medium, design: .serif))
                                    .foregroundStyle(isSelected ? palette.brand : (isBirthday ? palette.goldInk : palette.inkFaint))
                                if isBirthday {
                                    Text("✦")
                                        .font(.system(size: 7.5, weight: .bold))
                                        .foregroundStyle(palette.goldAccent)
                                } else if let b = badge {
                                    Text(b.rawValue)
                                        .font(.system(size: 8, weight: .bold))
                                        .foregroundStyle(b == .rest ? palette.brand : palette.inkSoft)
                                }
                            }

                            Text("\(dayNum)")
                                .font(.system(size: 11.5, weight: isSelected || isToday || isBirthday ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(
                                    isSelected ? palette.brand : (isToday ? palette.brand : (isBirthday ? palette.goldInk : palette.ink))
                                )

                            HStack(spacing: 1.5) {
                                let dots = Array((summary?.dots ?? []).prefix(3))
                                if dots.isEmpty {
                                    if isBirthday {
                                        Text("生日")
                                            .font(.system(size: 7.8, weight: .bold, design: .serif))
                                            .foregroundStyle(palette.goldInk)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    } else {
                                        Color.clear.frame(width: 7, height: 7)
                                    }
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
                                                .strokeBorder(palette.brand.opacity(0.58), lineWidth: 1)
                                        )
                                        .scaleEffect(x: liquidScaleX, y: liquidScaleY)
                                        .matchedGeometryEffect(id: "selectedWeekDay", in: weekPillNS)
                                } else if isBirthday {
                                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                        .fill(palette.goldSoft.opacity(isHovered ? 0.86 : 0.65))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                                .strokeBorder(palette.goldAccent.opacity(0.70), lineWidth: 1)
                                        )
                                } else if isToday {
                                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                        .fill(isHovered ? palette.brandSoft.opacity(0.32) : Color.clear)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(0.38), lineWidth: 1)
                                        )
                                } else if isHovered {
                                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                        .fill(palette.cardRaised.opacity(0.78))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                                .strokeBorder(palette.lineStrong.opacity(0.65), lineWidth: 0.85)
                                        )
                                }

                                if isDropHovered {
                                    MagneticDropTargetHalo(color: palette.brand, cornerRadius: OrchardRadius.s)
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

                // 仅在紧凑态（非展卷今日顶栏）展示右侧「时间轴 / 月历」双操作柱，避免与展卷态一级导航栏重复堆叠
                if !isFoldedMonthBanner {
                    VStack(spacing: 3) {
                        if let toTimeline = onSwitchToTimeline {
                            Button {
                                HapticsEngine.tick()
                                toTimeline()
                            } label: {
                                Image(systemName: "sun.horizon")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(palette.inkSoft)
                            }
                            .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 22))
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
                            .help("切换到今日时间轴（拖拽任务悬停此处可自动切换）")
                        }

                        Button {
                            HapticsEngine.snap()
                            onExpandMonth()
                        } label: {
                            Image(systemName: "calendar")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(palette.inkSoft)
                        }
                        .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 22))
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
                        .help("展开完整月历（⌘E，拖拽任务悬停此处可自动展开）")
                    }
                }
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
                .help("今日时间进度（时区：\(timeZone.identifier)）")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(palette.card.opacity(0.78), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
        .onDisappear {
            dragSession?.unregisterAllDayCells(source: "week")
            dragSession?.unregisterSpringTrigger(id: "week-to-timeline")
            dragSession?.unregisterSpringTrigger(id: "week-expand-month")
        }
    }
}
