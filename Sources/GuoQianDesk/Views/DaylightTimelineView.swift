import Foundation
import GuoQianDeskCore
import SwiftUI

/// 跨区物理钟摆拖拽会话管理器：
/// 统一协调任务行拖起、瞬时水平速度钟摆倾角、日历格、科学四象限宫格与十二时辰轴 `15m` 磁吸落点检测。
/// 严守 `AGENTS.md`：已完成的任务块不可拖（`status == .done` 直接忽略）。
@MainActor
public final class StickerDragSession: ObservableObject {
    public struct TimelineClockSlot: Equatable, Sendable {
        public let dayYMD: String
        public let hour: Int
        public let quarterMinute: Int

        public var formattedClock: String {
            String(format: "%02d:%02d", hour, quarterMinute)
        }
    }

    @Published public var draggingTask: TaskItem?
    @Published public var pointerInCard: CGPoint = .zero
    @Published public var pendulumAngleDegrees: Double = 0
    @Published public var hoveredDayYMD: String?
    @Published public var hoveredClockSlot: TimelineClockSlot?
    @Published public var hoveredQuadrant: EisenhowerQuadrant?
    @Published public var hoveredBasketFruit: FruitKind?

    private var dayCellFrames: [String: (source: String, frame: CGRect)] = [:]
    private var quadrantFrames: [EisenhowerQuadrant: CGRect] = [:]
    private var basketPocketFrames: [FruitKind: CGRect] = [:]
    private var springTriggers: [String: (frame: CGRect, action: () -> Void)] = [:]
    private var activeSpringTriggerID: String?
    private var activeSpringEnteredAt: TimeInterval = 0
    private var firedSpringTriggerID: String?
    private var timelineViewportFrame: CGRect?
    private var timelineCanvasFrame: CGRect?
    private var timelineIsVertical: Bool = true
    private var timelineDayYMD: String = ""
    private var timelineStartHour: Int = 8
    private var timelineEndHour: Int = 22
    private var lastSamplePoint: CGPoint?
    private var lastSampleTime: TimeInterval = 0

    public init() {}

    public var isDragging: Bool {
        draggingTask != nil
    }

    public func registerDayCell(ymd: String, source: String = "cal", frame: CGRect) {
        guard frame.width > 4 && frame.height > 4 else { return }
        dayCellFrames[ymd] = (source, frame)
    }

    public func unregisterDayCell(ymd: String, source: String? = nil) {
        if let src = source {
            if dayCellFrames[ymd]?.source == src {
                dayCellFrames.removeValue(forKey: ymd)
            }
        } else {
            dayCellFrames.removeValue(forKey: ymd)
        }
    }

    public func unregisterAllDayCells(source: String) {
        dayCellFrames = dayCellFrames.filter { $0.value.source != source }
    }

    public func registerQuadrant(_ quadrant: EisenhowerQuadrant, frame: CGRect) {
        guard frame.width > 20 && frame.height > 20 else { return }
        quadrantFrames[quadrant] = frame
    }

    public func unregisterQuadrant(_ quadrant: EisenhowerQuadrant) {
        quadrantFrames.removeValue(forKey: quadrant)
    }

    public func registerBasketPocket(_ fruit: FruitKind, frame: CGRect) {
        guard frame.width > 16 && frame.height > 12 else { return }
        basketPocketFrames[fruit] = frame
    }

    public func unregisterBasketPocket(_ fruit: FruitKind) {
        basketPocketFrames.removeValue(forKey: fruit)
    }

    public func registerSpringTrigger(id: String, frame: CGRect, action: @escaping () -> Void) {
        guard frame.width > 8 && frame.height > 8 else { return }
        springTriggers[id] = (frame, action)
    }

    public func unregisterSpringTrigger(id: String) {
        springTriggers.removeValue(forKey: id)
    }

    public func registerTimeline(dayYMD: String, frame: CGRect, startHour: Int = 8, endHour: Int = 22) {
        guard frame.width > 20 && frame.height > 10 else { return }
        timelineDayYMD = dayYMD
        timelineViewportFrame = frame
        timelineCanvasFrame = frame
        timelineStartHour = startHour
        timelineEndHour = endHour
        timelineIsVertical = false
    }

    public func registerVerticalTimeline(
        dayYMD: String,
        viewportFrame: CGRect,
        canvasFrame: CGRect,
        startHour: Int = 8,
        endHour: Int = 22
    ) {
        guard viewportFrame.width > 20 && viewportFrame.height > 20 && canvasFrame.height > 40 else { return }
        timelineDayYMD = dayYMD
        timelineViewportFrame = viewportFrame
        timelineCanvasFrame = canvasFrame
        timelineStartHour = startHour
        timelineEndHour = endHour
        timelineIsVertical = true
    }

    public func unregisterTimeline() {
        timelineViewportFrame = nil
        timelineCanvasFrame = nil
    }

    public func beginOrUpdateDrag(task: TaskItem, locationInCard: CGPoint) {
        // 严守 `AGENTS.md`：已完成的任务不可拖，避免误挪循环锚点或已完成快照
        guard task.status != .done && !task.isSyntheticCompletionRow else { return }

        let now = Date().timeIntervalSinceReferenceDate
        if draggingTask?.id != task.id {
            draggingTask = task
            lastSamplePoint = locationInCard
            lastSampleTime = now
            pendulumAngleDegrees = 0
        } else if let prevPt = lastSamplePoint {
            let dt = max(0.008, now - lastSampleTime)
            let vx = Double(locationInCard.x - prevPt.x) / dt
            let targetAngle = min(14.0, max(-14.0, -vx * 0.022))
            pendulumAngleDegrees = pendulumAngleDegrees * 0.62 + targetAngle * 0.38
            lastSamplePoint = locationInCard
            lastSampleTime = now
        }
        pointerInCard = locationInCard

        // 0. 跨折叠面板悬停自动翻开（Spring-Loaded Tab）
        var hitTriggerID: String?
        for (tid, entry) in springTriggers where entry.frame.insetBy(dx: -3, dy: -3).contains(locationInCard) {
            hitTriggerID = tid
            break
        }
        if let tid = hitTriggerID {
            if activeSpringTriggerID != tid {
                activeSpringTriggerID = tid
                activeSpringEnteredAt = now
            } else if firedSpringTriggerID != tid && (now - activeSpringEnteredAt) >= 0.38 {
                firedSpringTriggerID = tid
                HapticsEngine.snap()
                springTriggers[tid]?.action()
            }
        } else {
            activeSpringTriggerID = nil
            firedSpringTriggerID = nil
        }

        // 0b. 优先命中四大磨砂果袋
        if task.recur == nil && task.status == .pending {
            var matchedFruit: FruitKind?
            for (fk, rect) in basketPocketFrames {
                if rect.insetBy(dx: -2, dy: -3).contains(locationInCard) {
                    matchedFruit = fk
                    break
                }
            }
            if let fk = matchedFruit {
                if hoveredBasketFruit != fk {
                    hoveredBasketFruit = fk
                    HapticsEngine.tick()
                }
                hoveredClockSlot = nil
                hoveredDayYMD = nil
                hoveredQuadrant = nil
                return
            } else if hoveredBasketFruit != nil {
                hoveredBasketFruit = nil
            }
        } else if hoveredBasketFruit != nil {
            hoveredBasketFruit = nil
        }

        // 1. 优先命中十二时辰刻度光轴（15m 磁吸，动态适配扩展后的早晚时段范围）
        if let vp = timelineViewportFrame,
           let cf = timelineCanvasFrame,
           vp.insetBy(dx: -4, dy: -4).contains(locationInCard) {
            let slot: TimelineClockSlot
            if timelineIsVertical {
                slot = Self.computeVerticalClockSlot(
                    atY: locationInCard.y,
                    in: cf,
                    dayYMD: timelineDayYMD,
                    startHour: timelineStartHour,
                    endHour: timelineEndHour
                )
            } else {
                slot = Self.computeClockSlot(
                    atX: locationInCard.x,
                    in: cf,
                    dayYMD: timelineDayYMD,
                    startHour: timelineStartHour,
                    endHour: timelineEndHour
                )
            }
            if hoveredClockSlot != slot {
                hoveredClockSlot = slot
                HapticsEngine.tick()
            }
            hoveredDayYMD = nil
            hoveredQuadrant = nil
            return
        } else if hoveredClockSlot != nil {
            hoveredClockSlot = nil
        }

        // 2. 命中周历 / 月历日期格
        var matchedYMD: String?
        for (ymd, entry) in dayCellFrames {
            if entry.frame.contains(locationInCard) {
                matchedYMD = ymd
                break
            }
        }
        if let ymd = matchedYMD {
            if hoveredDayYMD != ymd {
                hoveredDayYMD = ymd
                HapticsEngine.tick()
            }
            hoveredQuadrant = nil
            return
        } else if hoveredDayYMD != nil {
            hoveredDayYMD = nil
        }

        // 3. 命中科学四象限宫格
        var matchedQuadrant: EisenhowerQuadrant?
        for (q, rect) in quadrantFrames {
            if rect.contains(locationInCard) {
                matchedQuadrant = q
                break
            }
        }
        if hoveredQuadrant != matchedQuadrant {
            hoveredQuadrant = matchedQuadrant
            if matchedQuadrant != nil {
                HapticsEngine.tick()
            }
        }
    }

    public static func computeClockSlot(
        atX x: CGFloat,
        in frame: CGRect,
        dayYMD: String,
        startHour: Int = 8,
        endHour: Int = 22
    ) -> TimelineClockSlot {
        let usableLeft = frame.minX + 10
        let usableWidth = max(1, frame.width - 20)
        let ratio = min(1.0, max(0.0, Double((x - usableLeft) / usableWidth)))
        return slotFromRatio(ratio, dayYMD: dayYMD, startHour: startHour, endHour: endHour)
    }

    public static func computeVerticalClockSlot(
        atY y: CGFloat,
        in canvasFrame: CGRect,
        dayYMD: String,
        startHour: Int = 8,
        endHour: Int = 22
    ) -> TimelineClockSlot {
        let usableHeight = max(1, canvasFrame.height)
        let ratio = min(1.0, max(0.0, Double((y - canvasFrame.minY) / usableHeight)))
        return slotFromRatio(ratio, dayYMD: dayYMD, startHour: startHour, endHour: endHour)
    }

    private static func slotFromRatio(
        _ ratio: Double,
        dayYMD: String,
        startHour: Int,
        endHour: Int
    ) -> TimelineClockSlot {
        let totalSpanMinutes = Double(max(1, endHour - startHour) * 60)
        let rawMinutesFromStart = Int((ratio * totalSpanMinutes).rounded())
        let snappedOffset = ((rawMinutesFromStart + 7) / 15) * 15
        let maxMinuteCap = min(23 * 60 + 45, endHour * 60)
        let totalMinutes = min(maxMinuteCap, max(startHour * 60, startHour * 60 + snappedOffset))
        let h = min(23, totalMinutes / 60)
        let q = (totalMinutes % 60 / 15) * 15
        return TimelineClockSlot(dayYMD: dayYMD, hour: h, quarterMinute: q)
    }

    public func endDrag(
        coordinator: WorkspaceCoordinator,
        cardSize: CGSize
    ) {
        defer {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.82)) {
                draggingTask = nil
                pendulumAngleDegrees = 0
                hoveredDayYMD = nil
                hoveredClockSlot = nil
                hoveredQuadrant = nil
                hoveredBasketFruit = nil
            }
            activeSpringTriggerID = nil
            firedSpringTriggerID = nil
            lastSamplePoint = nil
        }

        guard let task = draggingTask else { return }
        let normX = Double(pointerInCard.x / max(1, cardSize.width))
        let normY = Double(pointerInCard.y / max(1, cardSize.height))
        let colorHex = task.fruitKind?.defaultColorHex ?? task.list?.color ?? "#C23A2E"

        if let targetFruit = hoveredBasketFruit {
            if coordinator.endowTaskIntoFruitPocket(task, targetFruit: targetFruit) {
                HapticsEngine.stamp()
                coordinator.triggerInkBloom(normX: normX, normY: normY, colorHex: targetFruit.defaultColorHex)
            }
        } else if let slot = hoveredClockSlot {
            if coordinator.scheduleTaskAtClock(task, dayYMD: slot.dayYMD, hour: slot.hour, quarterMinute: slot.quarterMinute) {
                HapticsEngine.stamp()
                coordinator.triggerInkBloom(normX: normX, normY: normY, colorHex: colorHex)
            }
        } else if let targetDay = hoveredDayYMD {
            if coordinator.scheduleTaskOnDate(task, targetYMD: targetDay) {
                HapticsEngine.stamp()
                coordinator.triggerInkBloom(normX: normX, normY: normY, colorHex: colorHex)
            }
        } else if let targetQ = hoveredQuadrant {
            if coordinator.moveTaskToQuadrant(task, quadrant: targetQ) {
                HapticsEngine.stamp()
                coordinator.triggerInkBloom(normX: normX, normY: normY, colorHex: colorHex)
            }
        }
    }
}

/// 拖拽进行时悬浮于指针处的 3D 物理钟摆果签幽灵卡
public struct PendulumDraggingTaskOverlay: View {
    @ObservedObject public var dragSession: StickerDragSession
    public let palette: OrchardPalette

    public init(dragSession: StickerDragSession, palette: OrchardPalette) {
        self.dragSession = dragSession
        self.palette = palette
    }

    public var body: some View {
        if let task = dragSession.draggingTask {
            let accent = task.fruitKind.map { palette.fruitCat($0) } ?? palette.brand
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let fk = task.fruitKind {
                        FruitEmblemCanvas(kind: fk, size: 16, mode: .flat, solo: true, palette: palette)
                    } else {
                        PlainRingOrStampView(size: 15, isDone: false, customColorHex: task.list?.color, palette: palette)
                    }
                    Text(task.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                }

                if let fk = dragSession.hoveredBasketFruit {
                    let hint: String = {
                        switch fk {
                        case .tanghulu: return "移入「项目」· 支持拆分子任务"
                        case .tennis: return "移入「习惯」· 设置重复周期"
                        case .bread: return "移入「日常」· 归入今日日常"
                        case .lemon: return "拆出 5 分钟第一步 · 轻松开始"
                        }
                    }()
                    Text(hint)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.fruitCat(fk))
                } else if let slot = dragSession.hoveredClockSlot {
                    Text("安排在 \(slot.formattedClock)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else if let day = dragSession.hoveredDayYMD {
                    Text("改到 \(day)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else if let q = dragSession.hoveredQuadrant {
                    Text("移到四象限 · \(q.title)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.brand)
                } else {
                    Text("拖到上方切换分类，或拖到日历 / 时间轴修改时间")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: 220, alignment: .leading)
            .background(palette.cardRaised.opacity(0.96), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(accent, lineWidth: 1.3)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.18), radius: 10, y: 5)
            .rotationEffect(.degrees(dragSession.pendulumAngleDegrees), anchor: .top)
            .position(x: dragSession.pointerInCard.x, y: max(24, dragSession.pointerInCard.y - 14))
            .allowsHitTesting(false)
        }
    }
}

/// 磁吸旋转虚线果色落点光环（用于日历格、时辰轴与四象限宫格悬停高亮）
public struct MagneticDropTargetHalo: View {
    public let color: Color
    public let cornerRadius: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var phase: CGFloat = 0

    public init(color: Color, cornerRadius: CGFloat = 6) {
        self.color = color
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                color,
                style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 3], dashPhase: phase)
            )
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(color.opacity(0.12))
            )
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                    phase = -14
                }
            }
            .allowsHitTesting(false)
    }
}

// MARK: - 十二时辰 48pt/小时真实时长块 + 全天托盘 + 外部 `.ics` 日历同屏双车道光轴

/// 十二时辰真实起止时长块 + 全天待办/日程托盘 + 外部 `.ics` 日历同屏视图（严守 `AGENTS.md`）：
/// - 每小时 `48pt`（30 分钟块高 `22pt` + `2pt` 缝）；存在早于 `08:00` 或晚于 `22:00` 的事项时自动扩展可见时域，绝不静默吞没早晚任务；
/// - 未定具体时刻（`00:00`）的待办与已完成项统一进入顶部「全天」行（未完项可直接从全天行拖入下方时间轴定时刻！）；
/// - 订阅日历色标采用圆角小方印（不与圆形果子混淆）；已完成块锁定不可拖，未完成块支持拖移改时刻与底缘 `15m` 拉伸耗时。
public struct DaylightTimelineView: View {
    public let dayYMD: String
    public let isToday: Bool
    public let isExpanded: Bool
    public var fillsAvailableHeight: Bool
    public var isEmbeddedInScheduleStage: Bool = false
    public let calendarReturnLabel: String
    public let tasks: [TaskItem]
    public let icsEvents: [SubscribedCalendarEvent]
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    @ObservedObject public var dragSession: StickerDragSession
    public var onEndDragSession: (() -> Void)?
    public var onOpenSmartPlan: (() -> Void)?
    public var onResizeTaskDuration: ((TaskItem, Int) -> Void)?
    public let onSwitchToCalendar: () -> Void
    public let onSelectTask: (TaskItem) -> Void

    @ViewState private var hoveredSummary: String? = nil
    @ViewState private var expandAllLanes: Bool = false
    @ViewState private var previewDurationByTaskID: [Int: Int] = [:]
    @ViewState private var latestViewportFrame: CGRect = .zero
    @ViewState private var latestCanvasFrame: CGRect = .zero
    @ViewState private var isPlanHovered: Bool = false
    @ViewState private var isCalReturnHovered: Bool = false

    private let baseStartHour = 8
    private let baseEndHour = 22
    private let hourHeight: CGFloat = 48
    private let gutterWidth: CGFloat = 36

    public init(
        dayYMD: String,
        isToday: Bool,
        isExpanded: Bool = false,
        fillsAvailableHeight: Bool = false,
        isEmbeddedInScheduleStage: Bool = false,
        calendarReturnLabel: String? = nil,
        tasks: [TaskItem],
        icsEvents: [SubscribedCalendarEvent] = [],
        timeZone: TimeZone,
        palette: OrchardPalette,
        dragSession: StickerDragSession,
        onEndDragSession: (() -> Void)? = nil,
        onOpenSmartPlan: (() -> Void)? = nil,
        onResizeTaskDuration: ((TaskItem, Int) -> Void)? = nil,
        onSwitchToCalendar: @escaping () -> Void,
        onSelectTask: @escaping (TaskItem) -> Void
    ) {
        self.dayYMD = dayYMD
        self.isToday = isToday
        self.isExpanded = isExpanded
        self.fillsAvailableHeight = fillsAvailableHeight
        self.isEmbeddedInScheduleStage = isEmbeddedInScheduleStage
        self.calendarReturnLabel = calendarReturnLabel ?? (isExpanded ? "月历" : "周历")
        self.tasks = tasks
        self.icsEvents = icsEvents
        self.timeZone = timeZone
        self.palette = palette
        self.dragSession = dragSession
        self.onEndDragSession = onEndDragSession
        self.onOpenSmartPlan = onOpenSmartPlan
        self.onResizeTaskDuration = onResizeTaskDuration
        self.onSwitchToCalendar = onSwitchToCalendar
        self.onSelectTask = onSelectTask
    }

    private enum TimeBlockPayload {
        case task(TaskItem)
        case ics(SubscribedCalendarEvent)
    }

    private struct RawTimeEntry: Identifiable {
        let id: String
        let startMin: Double
        let endMin: Double
        let timeLabel: String
        let payload: TimeBlockPayload
    }

    private var allDayIcsEvents: [SubscribedCalendarEvent] {
        icsEvents.filter(\.all_day)
    }

    /// 未定具体时刻（无 `effectiveISO` 或 `00:00`）的待办与已完成任务统一归入顶部「全天」行（严守 `AGENTS.md`）
    private var untimedAllDayTasks: [TaskItem] {
        tasks.filter { task in
            guard let iso = task.effectiveISO,
                  let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else {
                return true
            }
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            return wp.hour == 0 && wp.minute == 0
        }
    }

    private var effectiveHourBounds: (start: Int, end: Int) {
        var minH = baseStartHour
        var maxH = baseEndHour

        for task in tasks {
            guard let iso = task.effectiveISO,
                  let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else { continue }
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            if wp.hour == 0 && wp.minute == 0 { continue }
            let dur = previewDurationByTaskID[task.id] ?? task.duration_min ?? 30
            let endTotal = wp.hour * 60 + wp.minute + max(15, dur)
            minH = min(minH, wp.hour)
            maxH = max(maxH, min(24, (endTotal + 59) / 60))
        }

        for ev in icsEvents where !ev.all_day {
            guard let sDt = TimeZoneHelper.parseISO(ev.start_iso, defaultTimeZone: timeZone),
                  let eDt = TimeZoneHelper.parseISO(ev.end_iso, defaultTimeZone: timeZone) else { continue }
            let sWP = TimeZoneHelper.wallParts(of: sDt, in: timeZone)
            let eWP = TimeZoneHelper.wallParts(of: eDt, in: timeZone)
            if sWP.ymd >= dayYMD {
                minH = min(minH, sWP.hour)
            }
            if eWP.ymd <= dayYMD {
                let endTotal = eWP.hour * 60 + eWP.minute
                maxH = max(maxH, min(24, (endTotal + 59) / 60))
            }
        }
        return (max(0, minH), min(24, max(minH + 4, maxH)))
    }

    private func buildRawTimedEntries(startHour: Int, endHour: Int) -> [RawTimeEntry] {
        var list: [RawTimeEntry] = []
        let minWin = Double(startHour * 60)
        let maxWin = Double(endHour * 60)

        for task in tasks {
            guard let iso = task.effectiveISO,
                  let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else { continue }
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            if wp.hour == 0 && wp.minute == 0 { continue }
            let startM = Double(wp.hour * 60 + wp.minute)
            let dur = Double(previewDurationByTaskID[task.id] ?? task.duration_min ?? 30)
            let endM = startM + max(15, dur)
            if endM <= minWin || startM >= maxWin { continue }
            let endTotal = Int(endM.rounded())
            let label = String(
                format: "%02d:%02d–%02d:%02d",
                wp.hour, wp.minute,
                min(23, endTotal / 60), endTotal % 60
            )
            list.append(RawTimeEntry(
                id: "task:\(task.id)",
                startMin: max(minWin, startM),
                endMin: min(maxWin, max(startM + 15, endM)),
                timeLabel: label,
                payload: .task(task)
            ))
        }

        for ev in icsEvents where !ev.all_day {
            guard let sDt = TimeZoneHelper.parseISO(ev.start_iso, defaultTimeZone: timeZone),
                  let eDt = TimeZoneHelper.parseISO(ev.end_iso, defaultTimeZone: timeZone) else { continue }
            let sWP = TimeZoneHelper.wallParts(of: sDt, in: timeZone)
            let eWP = TimeZoneHelper.wallParts(of: eDt, in: timeZone)
            let startM: Double = sWP.ymd < dayYMD ? minWin : Double(sWP.hour * 60 + sWP.minute)
            let endM: Double = eWP.ymd > dayYMD ? maxWin : Double(max(Int(startM) + 15, eWP.hour * 60 + eWP.minute))
            if endM <= minWin || startM >= maxWin { continue }
            let sTotal = Int(startM.rounded())
            let eTotal = Int(endM.rounded())
            let label = String(
                format: "%02d:%02d–%02d:%02d",
                sTotal / 60, sTotal % 60,
                min(23, eTotal / 60), eTotal % 60
            )
            list.append(RawTimeEntry(
                id: "ics:\(ev.id)",
                startMin: max(minWin, startM),
                endMin: min(maxWin, max(startM + 15, endM)),
                timeLabel: label,
                payload: .ics(ev)
            ))
        }

        return list
    }

    private func preferredAnchorHour(entries: [RawTimeEntry], startHour: Int, endHour: Int) -> Int {
        if let firstMin = entries.map(\.startMin).min() {
            return max(startHour, min(endHour - 3, Int(firstMin / 60.0)))
        }
        if isToday {
            let wp = TimeZoneHelper.wallParts(of: Date(), in: timeZone)
            return max(startHour, min(endHour - 3, wp.hour - 1))
        }
        return max(startHour, min(endHour - 3, 9))
    }

    public var body: some View {
        let bounds = effectiveHourBounds
        let startHour = bounds.start
        let endHour = bounds.end
        let entries = buildRawTimedEntries(startHour: startHour, endHour: endHour)
        let inputBlocks = entries.map {
            IcsAndTimelineLayoutEngine.TimelineInputBlock(startMinute: $0.startMin, endMinute: $0.endMin)
        }
        let layout = IcsAndTimelineLayoutEngine.layoutColumnBlocks(
            inputBlocks,
            maxLanes: expandAllLanes ? 4 : 2
        )
        let activeEntries = entries.filter { entry in
            if case .task(let t) = entry.payload, t.status == .done { return false }
            return true
        }
        let activeLayout = IcsAndTimelineLayoutEngine.layoutColumnBlocks(
            activeEntries.map { IcsAndTimelineLayoutEngine.TimelineInputBlock(startMinute: $0.startMin, endMinute: $0.endMin) },
            maxLanes: expandAllLanes ? 4 : 2
        )
        let activeConflictIDs: Set<String> = Set(
            activeEntries.enumerated().compactMap { idx, entry in
                (idx < activeLayout.placements.count && activeLayout.placements[idx].hasConflict) ? entry.id : nil
            }
        )
        let conflictCount = activeConflictIDs.count
        let totalCanvasHeight = CGFloat(endHour - startHour) * hourHeight
        let allDayTasks = untimedAllDayTasks

        VStack(alignment: .leading, spacing: 5) {
            // 1. 顶栏
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: "sun.horizon")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                    Text(isToday ? "今日时间轴" : "日程时间轴")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                    Text("排至 \(slot.formattedClock)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.onBrand)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.brand, in: Capsule())
                } else if conflictCount > 0 {
                    Text("时间冲突 \(conflictCount) 项")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.brand)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(palette.brandSoft, in: Capsule())
                } else if let hover = hoveredSummary {
                    Text(hover)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                } else {
                    Text("已排时间 \(entries.count) 项")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                if let openPlan = onOpenSmartPlan {
                    Button {
                        HapticsEngine.snap()
                        openPlan()
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(palette.brand)
                            Text("自动排时间")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(isPlanHovered ? palette.ink : palette.inkSoft)
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(isPlanHovered ? palette.cardRaised : palette.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(isPlanHovered ? palette.lineStrong : palette.line, lineWidth: 0.9))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isPlanHovered = $0 }
                    .help("自动避开已有日程，将待办安排进空闲时段")
                }

                if !isEmbeddedInScheduleStage {
                    Button {
                        HapticsEngine.tick()
                        onSwitchToCalendar()
                    } label: {
                        HStack(spacing: 2.5) {
                            Image(systemName: "calendar")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(calendarReturnLabel)
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(isCalReturnHovered ? palette.ink : palette.inkSoft)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(isCalReturnHovered ? palette.cardRaised : palette.trayBg, in: Capsule())
                        .overlay(Capsule().strokeBorder(isCalReturnHovered ? palette.lineStrong : palette.line, lineWidth: 0.9))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isCalReturnHovered = $0 }
                    .background(
                        GeometryReader { btnGeo in
                            Color.clear
                                .onAppear {
                                    dragSession.registerSpringTrigger(
                                        id: "timeline-to-calendar",
                                        frame: btnGeo.frame(in: .named("StickerCardSpace")),
                                        action: onSwitchToCalendar
                                    )
                                }
                                .onChange(of: btnGeo.frame(in: .named("StickerCardSpace"))) { _, nf in
                                    dragSession.registerSpringTrigger(id: "timeline-to-calendar", frame: nf, action: onSwitchToCalendar)
                                }
                                .onDisappear {
                                    dragSession.unregisterSpringTrigger(id: "timeline-to-calendar")
                                }
                        }
                    )
                    .help("切回日历视图（拖拽任务悬停此处可自动切换）")
                }
            }

            // 2. 全天托盘（同时承载全天 ICS 日程与无具体时刻 `00:00` 待办/已完成项，严守 `AGENTS.md`）
            if !allDayIcsEvents.isEmpty || !allDayTasks.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Text("全天")
                            .font(.system(size: 8.8, weight: .bold))
                            .foregroundStyle(palette.inkSoft)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: 0.8)
                            )

                        ForEach(allDayIcsEvents) { ev in
                            let c = Color(hex: ev.color)
                            HStack(spacing: 4) {
                                // 圆角小方印区分订阅日历归属（绝不用圆点以免和四果混淆）
                                RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                                    .fill(c)
                                    .frame(width: 6.5, height: 6.5)
                                Text("[\(ev.source_name)] \(ev.summary)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(c.opacity(palette.isDark ? 0.22 : 0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder(c.opacity(0.45), lineWidth: 0.85))
                        }

                        ForEach(allDayTasks) { item in
                            let isDone = (item.status == .done)
                            let canDrag = (!isDone && !item.isSyntheticCompletionRow && item.recur == nil && !item.virtualOccurrence)
                            Button {
                                HapticsEngine.tick()
                                onSelectTask(item)
                            } label: {
                                HStack(spacing: 4) {
                                    if let fk = item.fruitKind {
                                        FruitEmblemCanvas(
                                            kind: fk,
                                            size: 11.5,
                                            mode: isDone ? .flat : .line,
                                            solo: true,
                                            tiny: true,
                                            palette: palette
                                        )
                                    } else {
                                        PlainRingOrStampView(
                                            size: 10.5,
                                            isDone: isDone,
                                            customColorHex: item.list?.color,
                                            palette: palette
                                        )
                                    }
                                    Text(item.title)
                                        .font(.system(size: 9.5, weight: isDone ? .regular : .medium))
                                        .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                                        .strikethrough(isDone, color: palette.inkFaint)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2.5)
                                .background(
                                    isDone
                                        ? palette.trayBg.opacity(0.85)
                                        : (item.fruitKind.map { palette.fruitTone($0) } ?? palette.cardRaised),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        isDone
                                            ? palette.line
                                            : (item.fruitKind.map { palette.fruitCat($0).opacity(0.55) } ?? palette.lineStrong),
                                        lineWidth: 0.85
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(
                                canDrag
                                    ? DragGesture(minimumDistance: 4, coordinateSpace: .named("StickerCardSpace"))
                                        .onChanged { g in
                                            dragSession.beginOrUpdateDrag(task: item, locationInCard: g.location)
                                        }
                                        .onEnded { _ in
                                            onEndDragSession?()
                                        }
                                    : nil
                            )
                            .help(canDrag ? "全天待办：点击定位，或向下拖入时间轴排定具体时刻" : item.title)
                        }
                    }
                    .padding(.vertical, 0.5)
                }
            }

            // 3. 纵向 48pt/小时真实比例双车道时间盒舞台（零原生灰色滚动条）
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    TimelineView(.everyMinute) { tl in
                        GeometryReader { canvasGeo in
                            let laneTotalW = max(60, canvasGeo.size.width - gutterWidth - 6)
                            let wp = TimeZoneHelper.wallParts(of: tl.date, in: timeZone)
                            let nowMins = Double(wp.hour * 60 + wp.minute)

                            ZStack(alignment: .topLeading) {
                                // A. 整点水平标尺线与半点微虚刻线（靠近当前时刻红线 ±13 分钟内自动隐去整点字防止叠字）
                                ForEach(startHour...endHour, id: \.self) { hr in
                                    let yOffset = CGFloat(hr - startHour) * hourHeight
                                    let collidesWithNow = isToday && abs(Double(hr * 60) - nowMins) < 13.0
                                    HStack(spacing: 4) {
                                        Text(String(format: "%02d:00", hr))
                                            .font(.system(size: 8.8, weight: .medium, design: .monospaced))
                                            .foregroundStyle(palette.inkFaint)
                                            .opacity(collidesWithNow ? 0.0 : 1.0)
                                            .frame(width: gutterWidth - 4, alignment: .trailing)

                                        Rectangle()
                                            .fill(palette.line.opacity(0.72))
                                            .frame(height: 0.8)
                                    }
                                    .frame(width: canvasGeo.size.width, alignment: .leading)
                                    .offset(y: max(0, min(totalCanvasHeight - 12, yOffset - 5)))
                                    .id("tl-hour-\(hr)")

                                    if hr < endHour {
                                        Rectangle()
                                            .fill(palette.line.opacity(0.28))
                                            .frame(width: laneTotalW, height: 0.6)
                                            .offset(x: gutterWidth + 2, y: yOffset + hourHeight * 0.5)
                                    }
                                }

                                // B. 当前时刻朱砂实时钟点微签与标尺线（严守 `AGENTS.md`：画在事件块底层！）
                                if isToday && nowMins >= Double(startHour * 60) && nowMins <= Double(endHour * 60) {
                                    let ny = CGFloat(nowMins - Double(startHour * 60)) / 60.0 * hourHeight
                                    HStack(spacing: 2) {
                                        Text(String(format: "%02d:%02d", wp.hour, wp.minute))
                                            .font(.system(size: 8.2, weight: .bold, design: .monospaced))
                                            .monospacedDigit()
                                            .foregroundStyle(palette.onBrand)
                                            .padding(.horizontal, 3.5)
                                            .padding(.vertical, 1)
                                            .background(palette.brand, in: Capsule(style: .circular))
                                            .frame(width: gutterWidth - 3, alignment: .trailing)
                                        Circle()
                                            .fill(palette.brand)
                                            .frame(width: 5, height: 5)
                                        Rectangle()
                                            .fill(palette.brand.opacity(0.82))
                                            .frame(height: 1.15)
                                    }
                                    .frame(width: canvasGeo.size.width)
                                    .offset(y: ny - 6)
                                }

                                // C. 拖拽悬停 15m 磁吸落点预览带
                                if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                                    let slotMins = Double(slot.hour * 60 + slot.quarterMinute)
                                    let sy = CGFloat(slotMins - Double(startHour * 60)) / 60.0 * hourHeight
                                    let previewDur = CGFloat(dragSession.draggingTask?.duration_min ?? 30)
                                    let sh = max(20, previewDur / 60.0 * hourHeight - 2)
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(palette.brand.opacity(0.14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(palette.brand, style: StrokeStyle(lineWidth: 1.3, dash: [4, 2]))
                                        )
                                        .frame(width: laneTotalW, height: sh)
                                        .offset(x: gutterWidth + 2, y: sy)
                                }

                                // D. 双车道真实时长块（30 分钟标准块高 22pt + 2pt 呼吸缝，严守 `AGENTS.md`）
                                ForEach(Array(entries.enumerated()), id: \.element.id) { idx, entry in
                                    let placement = idx < layout.placements.count
                                        ? layout.placements[idx]
                                        : IcsAndTimelineLayoutEngine.TimelineBlockPlacement(lane: 0, totalLanes: 1, folded: false, hasConflict: false)

                                    if !placement.folded {
                                        let gap: CGFloat = 4
                                        let cols = CGFloat(max(1, placement.totalLanes))
                                        let blockW = max(48, (laneTotalW - gap * (cols - 1)) / cols)
                                        let blockX = gutterWidth + 2 + CGFloat(placement.lane) * (blockW + gap)
                                        let blockY = CGFloat(entry.startMin - Double(startHour * 60)) / 60.0 * hourHeight
                                        let rawH = CGFloat(entry.endMin - entry.startMin) / 60.0 * hourHeight
                                        let blockH = max(22, rawH - 2)

                                        timeBlockView(
                                            entry: entry,
                                            hasActiveConflict: activeConflictIDs.contains(entry.id),
                                            width: blockW,
                                            height: blockH
                                        )
                                        .offset(x: blockX, y: blockY)
                                    }
                                }

                                // E. 超出 2 车道的折叠簇 `+N` 胶囊（点击整列摊开，严守 `AGENTS.md`）
                                ForEach(layout.moreClusters) { cluster in
                                    let cols = CGFloat(max(1, cluster.totalLanes))
                                    let gap: CGFloat = 4
                                    let blockW = max(48, (laneTotalW - gap * (cols - 1)) / cols)
                                    let blockX = gutterWidth + 2 + CGFloat(cluster.lane) * (blockW + gap)
                                    let blockY = CGFloat(cluster.startMinute - Double(startHour * 60)) / 60.0 * hourHeight

                                    Button {
                                        HapticsEngine.tick()
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                                            expandAllLanes = true
                                        }
                                    } label: {
                                        HStack(spacing: 3) {
                                            Text("+\(cluster.count) 项重叠")
                                                .font(.system(size: 9.5, weight: .bold))
                                            Text("点击展开")
                                                .font(.system(size: 8.5, weight: .medium))
                                        }
                                        .foregroundStyle(palette.brand)
                                        .frame(width: blockW, height: 22)
                                        .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(0.65), lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(OrchardPressScaleStyle())
                                    .offset(x: blockX, y: blockY)
                                }
                            }
                            .background(
                                GeometryReader { innerGeo in
                                    Color.clear
                                        .onAppear {
                                            latestCanvasFrame = innerGeo.frame(in: .named("StickerCardSpace"))
                                            syncTimelineRegistration(startHour: startHour, endHour: endHour)
                                        }
                                        .onChange(of: innerGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                            latestCanvasFrame = next
                                            syncTimelineRegistration(startHour: startHour, endHour: endHour)
                                        }
                                }
                            )
                        }
                        .frame(height: totalCanvasHeight + 12)
                    }
                }
                .frame(
                    minHeight: isExpanded ? 156 : 96,
                    maxHeight: fillsAvailableHeight ? .infinity : (isExpanded ? 156 : 96)
                )
                .background(
                    GeometryReader { vpGeo in
                        Color.clear
                            .onAppear {
                                latestViewportFrame = vpGeo.frame(in: .named("StickerCardSpace"))
                                syncTimelineRegistration(startHour: startHour, endHour: endHour)
                            }
                            .onChange(of: vpGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                latestViewportFrame = next
                                syncTimelineRegistration(startHour: startHour, endHour: endHour)
                            }
                            .onChange(of: dayYMD) { _, _ in
                                expandAllLanes = false
                                syncTimelineRegistration(startHour: startHour, endHour: endHour)
                            }
                    }
                )
                .onAppear {
                    let targetHr = preferredAnchorHour(entries: entries, startHour: startHour, endHour: endHour)
                    DispatchQueue.main.async {
                        proxy.scrollTo("tl-hour-\(targetHr)", anchor: .top)
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .fill(palette.card.opacity(0.86))
                if dragSession.hoveredClockSlot != nil {
                    MagneticDropTargetHalo(color: palette.brand, cornerRadius: OrchardRadius.m)
                }
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(dragSession.hoveredClockSlot != nil ? palette.brand : palette.line, lineWidth: 1)
        )
        .onDisappear {
            dragSession.unregisterTimeline()
        }
    }

    private func syncTimelineRegistration(startHour: Int, endHour: Int) {
        guard latestViewportFrame.width > 20 && latestCanvasFrame.height > 40 else { return }
        dragSession.registerVerticalTimeline(
            dayYMD: dayYMD,
            viewportFrame: latestViewportFrame,
            canvasFrame: latestCanvasFrame,
            startHour: startHour,
            endHour: endHour
        )
    }

    @ViewBuilder
    private func timeBlockView(
        entry: RawTimeEntry,
        hasActiveConflict: Bool,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        switch entry.payload {
        case .task(let task):
            let isDone = (task.status == .done)
            let accent = task.fruitKind.map { palette.fruitCat($0) } ?? palette.brand
            let tone = task.fruitKind.map { palette.fruitTone($0) } ?? palette.cardRaised
            let canResize = (!isDone && !task.isSyntheticCompletionRow && onResizeTaskDuration != nil)
            let canMoveClock = (!isDone && !task.isSyntheticCompletionRow && task.recur == nil && !task.virtualOccurrence)

            ZStack(alignment: .bottom) {
                Button {
                    HapticsEngine.tick()
                    onSelectTask(task)
                } label: {
                    VStack(alignment: .leading, spacing: 1.5) {
                        HStack(spacing: 4) {
                            if let fk = task.fruitKind {
                                FruitEmblemCanvas(
                                    kind: fk,
                                    size: 12.5,
                                    mode: isDone ? .flat : .line,
                                    solo: true,
                                    tiny: true,
                                    palette: palette
                                )
                            } else {
                                PlainRingOrStampView(
                                    size: 11.5,
                                    isDone: isDone,
                                    customColorHex: task.list?.color,
                                    palette: palette
                                )
                            }

                            Text(task.title)
                                .font(.system(size: 10, weight: isDone ? .regular : .semibold))
                                .foregroundStyle(isDone ? palette.inkFaint : palette.ink)
                                .strikethrough(isDone, color: palette.inkFaint)
                                .lineLimit(height >= 44 ? 2 : 1)

                            Spacer(minLength: 2)

                            if hasActiveConflict && !isDone {
                                Text("冲突")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(palette.onBrand)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(palette.brand, in: RoundedRectangle(cornerRadius: 3))
                            }
                        }

                        if height >= 34 {
                            Text(entry.timeLabel)
                                .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.inkFaint)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 5.5)
                    .padding(.top, 3)
                    .padding(.bottom, canResize ? 5 : 2)
                    .frame(width: width, height: height, alignment: .topLeading)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isDone ? palette.trayBg.opacity(0.86) : tone.opacity(palette.isDark ? 0.88 : 0.94))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(
                                hasActiveConflict && !isDone ? palette.brand : accent.opacity(isDone ? 0.35 : 0.65),
                                lineWidth: hasActiveConflict && !isDone ? 1.2 : 0.9
                            )
                    )
                }
                .buttonStyle(.plain)
                .simultaneousGesture(
                    canMoveClock
                        ? DragGesture(minimumDistance: 5, coordinateSpace: .named("StickerCardSpace"))
                            .onChanged { g in
                                dragSession.beginOrUpdateDrag(task: task, locationInCard: g.location)
                            }
                            .onEnded { _ in
                                onEndDragSession?()
                            }
                        : nil
                )
                .onHover { h in
                    hoveredSummary = h ? "\(entry.timeLabel) · \(task.title)" : nil
                }
                .help("\(entry.timeLabel) · \(task.title)")

                // 底缘 15m 步进时长拉伸手把（悬停或拉伸中柔和显露，不挤占 22pt 紧凑块标题高度）
                if canResize {
                    let isActiveResize = (previewDurationByTaskID[task.id] != nil) || (hoveredSummary?.contains(task.title) == true)
                    Capsule()
                        .fill(accent.opacity(isActiveResize ? 0.62 : 0.0))
                        .frame(width: min(24, width * 0.34), height: 2.2)
                        .padding(.bottom, 1.5)
                        .frame(width: width, height: 7)
                        .contentShape(Rectangle())
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { val in
                                    let baseDur = task.duration_min ?? 30
                                    let deltaMins = Int((val.translation.height / hourHeight * 60.0).rounded())
                                    let snapped = max(15, min(360, ((baseDur + deltaMins + 7) / 15) * 15))
                                    if previewDurationByTaskID[task.id] != snapped {
                                        previewDurationByTaskID[task.id] = snapped
                                        hoveredSummary = "预计时长：\(snapped) 分钟 · \(task.title)"
                                        HapticsEngine.tick()
                                    }
                                }
                                .onEnded { _ in
                                    if let nextDur = previewDurationByTaskID.removeValue(forKey: task.id) {
                                        onResizeTaskDuration?(task, nextDur)
                                    }
                                    hoveredSummary = nil
                                }
                        )
                        .help("上下拖动底部边缘，调整预计时长（每次 15 分钟）")
                }
            }
            .frame(width: width, height: height)

        case .ics(let ev):
            let c = Color(hex: ev.color)
            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 2.0, style: .continuous)
                        .fill(c)
                        .frame(width: 6.5, height: 6.5)

                    Text("[\(ev.source_name)] \(ev.summary)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(height >= 46 ? 2 : 1) // 1 小时以上订阅事件标题可两行（严守 `AGENTS.md`）

                    Spacer(minLength: 2)

                    if hasActiveConflict {
                        Text("重叠")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 0.5)
                            .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 3))
                    }
                }

                if height >= 34 {
                    Text(entry.timeLabel)
                        .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5.5)
            .padding(.vertical, 3)
            .frame(width: width, height: height, alignment: .topLeading)
            .background(c.opacity(palette.isDark ? 0.20 : 0.11))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(c.opacity(0.45), lineWidth: 0.9)
            )
            .onHover { h in
                hoveredSummary = h ? "[\(ev.source_name)] \(entry.timeLabel) · \(ev.summary)" : nil
            }
            .help("外部日历 [\(ev.source_name)] \(entry.timeLabel) · \(ev.summary)")
        }
    }
}
