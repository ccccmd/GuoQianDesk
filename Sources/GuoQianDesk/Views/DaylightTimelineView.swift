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

    public func registerTimeline(dayYMD: String, frame: CGRect) {
        guard frame.width > 20 && frame.height > 10 else { return }
        timelineDayYMD = dayYMD
        timelineViewportFrame = frame
        timelineCanvasFrame = frame
        timelineIsVertical = false
    }

    public func registerVerticalTimeline(dayYMD: String, viewportFrame: CGRect, canvasFrame: CGRect) {
        guard viewportFrame.width > 20 && viewportFrame.height > 20 && canvasFrame.height > 40 else { return }
        timelineDayYMD = dayYMD
        timelineViewportFrame = viewportFrame
        timelineCanvasFrame = canvasFrame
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

        // 0. 跨折叠面板悬停自动翻开（Spring-Loaded Tab：拖拽任务在 [辰光]/[月历]/[四象限] 标签上悬停 380ms 自动展开目标视图）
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

        // 0b. 优先命中四大磨砂果袋（「拖入果袋即赋性」：转串拆果 / 一键定循环发球 / 入早午晚炉 / 切 5m 破冰）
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

        // 1. 优先命中十二时辰刻度光轴（08:00–22:00，15m 磁吸）
        if let vp = timelineViewportFrame,
           let cf = timelineCanvasFrame,
           vp.insetBy(dx: -4, dy: -4).contains(locationInCard) {
            let slot: TimelineClockSlot
            if timelineIsVertical {
                slot = Self.computeVerticalClockSlot(atY: locationInCard.y, in: cf, dayYMD: timelineDayYMD)
            } else {
                slot = Self.computeClockSlot(atX: locationInCard.x, in: cf, dayYMD: timelineDayYMD)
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
        let totalSpanMinutes = Double((endHour - startHour) * 60)
        let rawMinutesFromStart = Int((ratio * totalSpanMinutes).rounded())
        let snappedOffset = ((rawMinutesFromStart + 7) / 15) * 15
        let totalMinutes = min(endHour * 60, max(startHour * 60, startHour * 60 + snappedOffset))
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
                        case .tanghulu: return "入糖葫芦篮 · 展开竹签串入子果"
                        case .tennis: return "入网球场 · 一键设定循环发球节奏"
                        case .bread: return "入面包炉 · 归为早/午/晚日常口粮"
                        case .lemon: return "入鲜榨台 · 切一刀拆出 5m 破冰首步"
                        }
                    }()
                    Text(hint)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.fruitCat(fk))
                } else if let slot = dragSession.hoveredClockSlot {
                    Text("落入辰光 \(slot.formattedClock)（15m 磁吸）")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else if let day = dragSession.hoveredDayYMD {
                    Text("改期至 \(day)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else if let q = dragSession.hoveredQuadrant {
                    Text("移入四象限 · \(q.title)（\(q.subtitle)）")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.brand)
                } else {
                    Text("拖入果袋赋性，或拖至日历/时辰/四象限调排")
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

// MARK: - `08:00 – 22:00` 十二时辰真实时长块 + 外部 `.ics` 日历同屏双车道光轴

/// 十二时辰真实起止时长块 + 外部 `.ics` 日历订阅同屏视图（严守 `AGENTS.md`）：
/// - 全天 ICS 日程置顶于「全天日程带」；
/// - 带钟点任务（`duration_min ?? 30`）与非全天外部 ICS 日程统一经 `IcsAndTimelineLayoutEngine.layoutColumnBlocks`（最多 2 车道，首尾恰好相接不算冲突）排布；
/// - 发生时段重叠时右上角标出朱砂 `撞期` 微标，超过 2 车道的折叠簇提供 `+N` 一键摊开；
/// - 待办块底缘支持拖拽按 `15m` 步进实时拉伸预计耗时，当前时刻朱砂线严格画在事件块底层。
public struct DaylightTimelineView: View {
    public let dayYMD: String
    public let isToday: Bool
    public let isExpanded: Bool
    public let tasks: [TaskItem]
    public let icsEvents: [SubscribedCalendarEvent]
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    @ObservedObject public var dragSession: StickerDragSession
    public var onOpenSmartPlan: (() -> Void)?
    public var onResizeTaskDuration: ((TaskItem, Int) -> Void)?
    public let onSwitchToCalendar: () -> Void
    public let onSelectTask: (TaskItem) -> Void

    @ViewState private var hoveredSummary: String? = nil
    @ViewState private var expandAllLanes: Bool = false
    @ViewState private var previewDurationByTaskID: [Int: Int] = [:]
    @ViewState private var latestViewportFrame: CGRect = .zero
    @ViewState private var latestCanvasFrame: CGRect = .zero

    private let startHour = 8
    private let endHour = 22
    private let hourHeight: CGFloat = 42
    private let gutterWidth: CGFloat = 40

    private let branchByHour: [Int: String] = [
        8: "辰", 10: "巳", 12: "午", 14: "未", 16: "申", 18: "酉", 20: "戌", 22: "亥"
    ]

    public init(
        dayYMD: String,
        isToday: Bool,
        isExpanded: Bool = false,
        tasks: [TaskItem],
        icsEvents: [SubscribedCalendarEvent] = [],
        timeZone: TimeZone,
        palette: OrchardPalette,
        dragSession: StickerDragSession,
        onOpenSmartPlan: (() -> Void)? = nil,
        onResizeTaskDuration: ((TaskItem, Int) -> Void)? = nil,
        onSwitchToCalendar: @escaping () -> Void,
        onSelectTask: @escaping (TaskItem) -> Void
    ) {
        self.dayYMD = dayYMD
        self.isToday = isToday
        self.isExpanded = isExpanded
        self.tasks = tasks
        self.icsEvents = icsEvents
        self.timeZone = timeZone
        self.palette = palette
        self.dragSession = dragSession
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

    private var rawTimedEntries: [RawTimeEntry] {
        var list: [RawTimeEntry] = []
        let minWin = Double(startHour * 60)
        let maxWin = Double(endHour * 60)

        for task in tasks {
            guard let iso = task.effectiveISO,
                  let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else { continue }
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            // 00:00 视作未定钟点的全天待办，不塞进时间轴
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

    private func preferredAnchorHour(entries: [RawTimeEntry]) -> Int {
        if let firstMin = entries.map(\.startMin).min() {
            return max(startHour, min(endHour - 3, Int(firstMin / 60.0)))
        }
        if isToday {
            let wp = TimeZoneHelper.wallParts(of: Date(), in: timeZone)
            return max(startHour, min(endHour - 3, wp.hour - 1))
        }
        return 9
    }

    public var body: some View {
        let entries = rawTimedEntries
        let inputBlocks = entries.map {
            IcsAndTimelineLayoutEngine.TimelineInputBlock(startMinute: $0.startMin, endMinute: $0.endMin)
        }
        let layout = IcsAndTimelineLayoutEngine.layoutColumnBlocks(
            inputBlocks,
            maxLanes: expandAllLanes ? 4 : 2
        )
        // 仅在未完成待办与外部有效 ICS 日程之间判定真实撞期（已完成任务不触发虚假红色「撞期」警报）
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

        VStack(alignment: .leading, spacing: 5) {
            // 1. 顶栏：十二时辰标题 + 撞期提示/悬停时刻 + [✦ 智能排程] + [日历]
            HStack(spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: "sun.horizon")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                    Text("十二时辰光轴")
                        .font(.system(size: 10.5, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                }

                if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                    Text("磁吸 \(slot.formattedClock)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.onBrand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.brand, in: Capsule())
                } else if conflictCount > 0 {
                    Text("撞期 \(conflictCount) 项")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 1.5)
                        .background(palette.brandSoft, in: Capsule())
                } else if let hover = hoveredSummary {
                    Text(hover)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                } else {
                    Text("真实时长块 · 底缘可拖调耗时")
                        .font(.system(size: 9, weight: .medium))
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
                            Image(systemName: "sun.horizon")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(palette.brand)
                            Text("朝排")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(palette.inkSoft)
                        }
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(palette.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                    .help("朝理辰光：避开外部会议，智能将待办排入今日空闲时间盒")
                }

                Button {
                    HapticsEngine.tick()
                    onSwitchToCalendar()
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(isExpanded ? "月历" : "周历")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(palette.trayBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                }
                .buttonStyle(.plain)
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
                .help("切回折页日历视图（拖着任务悬停此处可自动翻回日历改期）")
            }

            // 2. 全天外部 ICS 日程带（存在全天订阅事件时置顶展示）
            if !allDayIcsEvents.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        Text("全天")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(palette.inkFaint)
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 1.5)
                            .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 3.5))

                        ForEach(allDayIcsEvents) { ev in
                            let c = Color(hex: ev.color)
                            HStack(spacing: 3.5) {
                                Circle()
                                    .fill(c)
                                    .frame(width: 5.5, height: 5.5)
                                Text("[\(ev.source_name)] \(ev.summary)")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(c.opacity(palette.isDark ? 0.22 : 0.12), in: Capsule())
                            .overlay(Capsule().strokeBorder(c.opacity(0.45), lineWidth: 0.8))
                        }
                    }
                }
            }

            // 3. 纵向 08:00–22:00 真实比例双车道时间盒舞台
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    TimelineView(.everyMinute) { tl in
                        GeometryReader { canvasGeo in
                            let laneTotalW = max(60, canvasGeo.size.width - gutterWidth - 6)
                            let wp = TimeZoneHelper.wallParts(of: tl.date, in: timeZone)
                            let nowMins = Double(wp.hour * 60 + wp.minute)

                            ZStack(alignment: .topLeading) {
                                // A. 整点水平标尺线与支辰锚点（供 ScrollViewReader 自动定位）
                                ForEach(startHour...endHour, id: \.self) { hr in
                                    let yOffset = CGFloat(hr - startHour) * hourHeight
                                    HStack(spacing: 4) {
                                        HStack(spacing: 2) {
                                            Text(String(format: "%02d", hr))
                                                .font(.system(size: 9, weight: .medium, design: .monospaced))
                                                .foregroundStyle(palette.inkFaint)
                                            if let br = branchByHour[hr] {
                                                Text(br)
                                                    .font(.system(size: 8.5, weight: .regular, design: .serif))
                                                    .foregroundStyle(palette.inkFaint.opacity(0.8))
                                            }
                                        }
                                        .frame(width: gutterWidth - 4, alignment: .trailing)

                                        Rectangle()
                                            .fill(palette.line.opacity(0.68))
                                            .frame(height: 0.8)
                                    }
                                    .frame(width: canvasGeo.size.width, alignment: .leading)
                                    .offset(y: max(0, min(totalCanvasHeight - 12, yOffset - 5)))
                                    .id("tl-hour-\(hr)")
                                }

                                // B. 当前时刻朱砂日晷线（严守 `AGENTS.md`：画在事件块底层！）
                                if isToday && nowMins >= Double(startHour * 60) && nowMins <= Double(endHour * 60) {
                                    let ny = CGFloat(nowMins - Double(startHour * 60)) / 60.0 * hourHeight
                                    HStack(spacing: 0) {
                                        Spacer().frame(width: gutterWidth - 3)
                                        Circle()
                                            .fill(palette.brand)
                                            .frame(width: 6, height: 6)
                                        Rectangle()
                                            .fill(palette.brand.opacity(0.82))
                                            .frame(height: 1.2)
                                    }
                                    .frame(width: canvasGeo.size.width)
                                    .offset(y: ny - 3)
                                }

                                // C. 拖拽悬停 15m 磁吸落点预览带
                                if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                                    let slotMins = Double(slot.hour * 60 + slot.quarterMinute)
                                    let sy = CGFloat(slotMins - Double(startHour * 60)) / 60.0 * hourHeight
                                    let previewDur = CGFloat(dragSession.draggingTask?.duration_min ?? 30)
                                    let sh = max(18, previewDur / 60.0 * hourHeight - 2)
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(palette.brand.opacity(0.14))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(palette.brand, style: StrokeStyle(lineWidth: 1.3, dash: [4, 2]))
                                        )
                                        .frame(width: laneTotalW, height: sh)
                                        .offset(x: gutterWidth + 2, y: sy)
                                }

                                // D. 双车道真实时长块（待办果签块 + 外部 ICS 日历块）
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
                                        let blockH = max(21, rawH - 2) // 首尾相接留 2pt 呼吸缝（严守 `AGENTS.md`）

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
                                            Text("点此摊开")
                                                .font(.system(size: 8.5, weight: .medium))
                                        }
                                        .foregroundStyle(palette.brand)
                                        .frame(width: blockW, height: 21)
                                        .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                .strokeBorder(palette.brand.opacity(0.65), lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: blockX, y: blockY)
                                }
                            }
                            .background(
                                GeometryReader { innerGeo in
                                    Color.clear
                                        .onAppear {
                                            latestCanvasFrame = innerGeo.frame(in: .named("StickerCardSpace"))
                                            syncTimelineRegistration()
                                        }
                                        .onChange(of: innerGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                            latestCanvasFrame = next
                                            syncTimelineRegistration()
                                        }
                                }
                            )
                        }
                        .frame(height: totalCanvasHeight + 10)
                    }
                }
                .frame(height: isExpanded ? 176 : 92)
                .background(
                    GeometryReader { vpGeo in
                        Color.clear
                            .onAppear {
                                latestViewportFrame = vpGeo.frame(in: .named("StickerCardSpace"))
                                syncTimelineRegistration()
                            }
                            .onChange(of: vpGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                latestViewportFrame = next
                                syncTimelineRegistration()
                            }
                            .onChange(of: dayYMD) { _, _ in
                                expandAllLanes = false
                                syncTimelineRegistration()
                            }
                    }
                )
                .onAppear {
                    let targetHr = preferredAnchorHour(entries: entries)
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
                    .fill(palette.card.opacity(0.84))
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

    private func syncTimelineRegistration() {
        guard latestViewportFrame.width > 20 && latestCanvasFrame.height > 40 else { return }
        dragSession.registerVerticalTimeline(
            dayYMD: dayYMD,
            viewportFrame: latestViewportFrame,
            canvasFrame: latestCanvasFrame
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
                                Text("撞期")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(palette.onBrand)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(palette.brand, in: RoundedRectangle(cornerRadius: 3))
                            }
                        }

                        if height >= 32 {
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
                            .fill(isDone ? palette.trayBg.opacity(0.85) : tone.opacity(palette.isDark ? 0.88 : 0.92))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(
                                hasActiveConflict && !isDone ? palette.brand : accent.opacity(isDone ? 0.32 : 0.62),
                                lineWidth: hasActiveConflict && !isDone ? 1.2 : 0.9
                            )
                    )
                }
                .buttonStyle(.plain)
                .onHover { h in
                    hoveredSummary = h ? "\(entry.timeLabel) · \(task.title)" : nil
                }
                .help("\(entry.timeLabel) · \(task.title)")

                // 底缘 15m 步进时长拉伸手把
                if canResize {
                    Capsule()
                        .fill(accent.opacity(0.45))
                        .frame(width: min(26, width * 0.35), height: 2.5)
                        .padding(.bottom, 2)
                        .frame(width: width, height: 8)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { val in
                                    let baseDur = task.duration_min ?? 30
                                    let deltaMins = Int((val.translation.height / hourHeight * 60.0).rounded())
                                    let snapped = max(15, min(360, ((baseDur + deltaMins + 7) / 15) * 15))
                                    if previewDurationByTaskID[task.id] != snapped {
                                        previewDurationByTaskID[task.id] = snapped
                                        hoveredSummary = "调整耗时：\(snapped) 分钟 · \(task.title)"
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
                        .help("上下拖拽底缘，按 15 分钟步进调整预计耗时")
                }
            }
            .frame(width: width, height: height)

        case .ics(let ev):
            let c = Color(hex: ev.color)
            HStack(spacing: 0) {
                Rectangle()
                    .fill(c)
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 3.5) {
                        Text("[\(ev.source_name)] \(ev.summary)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(height >= 46 ? 2 : 1) // 1 小时以上订阅事件标题可两行（严守 `AGENTS.md`）

                        Spacer(minLength: 2)

                        if hasActiveConflict {
                            Text("撞期")
                                .font(.system(size: 8, weight: .bold))
                                .foregroundStyle(palette.brand)
                                .padding(.horizontal, 3.5)
                                .padding(.vertical, 0.5)
                                .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 3))
                        }
                    }

                    if height >= 32 {
                        Text(entry.timeLabel)
                            .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.inkSoft)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 3)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .background(c.opacity(palette.isDark ? 0.22 : 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(c.opacity(0.50), lineWidth: 0.9)
            )
            .onHover { h in
                hoveredSummary = h ? "[\(ev.source_name)] \(entry.timeLabel) · \(ev.summary)" : nil
            }
            .help("外部日历 [\(ev.source_name)] \(entry.timeLabel) · \(ev.summary)")
        }
    }
}
