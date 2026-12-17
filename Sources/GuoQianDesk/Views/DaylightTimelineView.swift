import Foundation
import GuoQianDeskCore
import SwiftUI

/// 跨区物理钟摆拖拽会话管理器：
/// 统一协调任务行拖起、瞬时水平速度钟摆倾角 $\theta = \text{clamp}(-14^\circ, 14^\circ, -0.35 v_x)$、日历格与十二时辰轴 `15m` 磁吸落点检测。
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

    private var dayCellFrames: [String: CGRect] = [:]
    private var timelineFrame: CGRect?
    private var timelineDayYMD: String = ""
    private var lastSamplePoint: CGPoint?
    private var lastSampleTime: TimeInterval = 0

    public init() {}

    public var isDragging: Bool {
        draggingTask != nil
    }

    public func registerDayCell(ymd: String, frame: CGRect) {
        guard frame.width > 4 && frame.height > 4 else { return }
        dayCellFrames[ymd] = frame
    }

    public func unregisterDayCell(ymd: String) {
        dayCellFrames.removeValue(forKey: ymd)
    }

    public func registerTimeline(dayYMD: String, frame: CGRect) {
        guard frame.width > 20 && frame.height > 10 else { return }
        timelineDayYMD = dayYMD
        timelineFrame = frame
    }

    public func unregisterTimeline() {
        timelineFrame = nil
    }

    public func beginOrUpdateDrag(task: TaskItem, locationInCard: CGPoint) {
        let now = Date().timeIntervalSinceReferenceDate
        if draggingTask?.id != task.id {
            draggingTask = task
            lastSamplePoint = locationInCard
            lastSampleTime = now
            pendulumAngleDegrees = 0
        } else if let prevPt = lastSamplePoint {
            let dt = max(0.008, now - lastSampleTime)
            let vx = Double(locationInCard.x - prevPt.x) / dt
            // 将水平瞬时速度映射为 -14° ~ +14° 物理钟摆滞后摆角，并做一阶低通平滑
            let targetAngle = min(14.0, max(-14.0, -vx * 0.022))
            pendulumAngleDegrees = pendulumAngleDegrees * 0.62 + targetAngle * 0.38
            lastSamplePoint = locationInCard
            lastSampleTime = now
        }
        pointerInCard = locationInCard

        // 1. 优先命中十二时辰刻度光轴（08:00–22:00，15m 磁吸）
        if let tf = timelineFrame, tf.insetBy(dx: -4, dy: -6).contains(locationInCard) {
            let slot = Self.computeClockSlot(atX: locationInCard.x, in: tf, dayYMD: timelineDayYMD)
            if hoveredClockSlot != slot {
                hoveredClockSlot = slot
                HapticsEngine.tick()
            }
            hoveredDayYMD = nil
            return
        } else if hoveredClockSlot != nil {
            hoveredClockSlot = nil
        }

        // 2. 命中周历 / 月历日期格
        var matchedYMD: String?
        for (ymd, rect) in dayCellFrames {
            if rect.contains(locationInCard) {
                matchedYMD = ymd
                break
            }
        }
        if hoveredDayYMD != matchedYMD {
            hoveredDayYMD = matchedYMD
            if matchedYMD != nil {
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
            withAnimation(.spring(response: 0.26, dampingFraction: 0.72)) {
                draggingTask = nil
                pendulumAngleDegrees = 0
                hoveredDayYMD = nil
                hoveredClockSlot = nil
            }
            lastSamplePoint = nil
        }

        guard let task = draggingTask else { return }
        let normX = Double(pointerInCard.x / max(1, cardSize.width))
        let normY = Double(pointerInCard.y / max(1, cardSize.height))
        let colorHex = task.fruitKind?.defaultColorHex ?? task.list?.color ?? "#C23A2E"

        if let slot = hoveredClockSlot {
            if coordinator.scheduleTaskAtClock(task, dayYMD: slot.dayYMD, hour: slot.hour, quarterMinute: slot.quarterMinute) {
                HapticsEngine.stamp()
                coordinator.triggerInkBloom(normX: normX, normY: normY, colorHex: colorHex)
            }
        } else if let targetDay = hoveredDayYMD {
            if coordinator.scheduleTaskOnDate(task, targetYMD: targetDay) {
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

                if let slot = dragSession.hoveredClockSlot {
                    Text("落入辰光 \(slot.formattedClock)（15m 磁吸）")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else if let day = dragSession.hoveredDayYMD {
                    Text("改期至 \(day)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                } else {
                    Text("拖入上方日历格或辰光轴即可排期")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: 210, alignment: .leading)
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

/// 磁吸旋转虚线果色落点光环（用于日历格被拖拽悬停时）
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

// MARK: - `08:00 – 22:00` 十二时辰刻度光轴（Daylight Timeline）

/// 可与周历/月历一键切换的 `08:00–22:00` 十二时辰刻度光轴：
/// - 实时走动「朱砂日晷光针」；
/// - 当日带具体钟点的果签以线稿（未做）/ 实色（已做）果珠散落在对应时刻上（严守 `AGENTS.md`）；
/// - 支持将任意非循环待办直接拖入刻度轴，按 `15m` 磁吸落定钟点！
public struct DaylightTimelineView: View {
    public let dayYMD: String
    public let isToday: Bool
    public let tasks: [TaskItem]
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    @ObservedObject public var dragSession: StickerDragSession
    public let onSwitchToCalendar: () -> Void
    public let onSelectTask: (TaskItem) -> Void

    @ViewState private var hoveredTaskTitle: String? = nil

    private let startHour = 8
    private let endHour = 22
    private let tickHours: [(hour: Int, branch: String)] = [
        (8, "辰"), (10, "巳"), (12, "午"), (14, "未"), (16, "申"), (18, "酉"), (20, "戌"), (22, "亥")
    ]

    public init(
        dayYMD: String,
        isToday: Bool,
        tasks: [TaskItem],
        timeZone: TimeZone,
        palette: OrchardPalette,
        dragSession: StickerDragSession,
        onSwitchToCalendar: @escaping () -> Void,
        onSelectTask: @escaping (TaskItem) -> Void
    ) {
        self.dayYMD = dayYMD
        self.isToday = isToday
        self.tasks = tasks
        self.timeZone = timeZone
        self.palette = palette
        self.dragSession = dragSession
        self.onSwitchToCalendar = onSwitchToCalendar
        self.onSelectTask = onSelectTask
    }

    private struct PlottedBead: Identifiable {
        let id: Int
        let task: TaskItem
        let fraction: CGFloat
        let timeLabel: String
        let lane: Int
    }

    private var plottedBeads: [PlottedBead] {
        var raw: [(task: TaskItem, mins: Int, label: String)] = []
        for task in tasks {
            guard let iso = task.effectiveISO,
                  let dt = TimeZoneHelper.parseISO(iso, defaultTimeZone: timeZone) else { continue }
            let wp = TimeZoneHelper.wallParts(of: dt, in: timeZone)
            // 00:00 视作未定钟点的全天项，不挤在起点
            if wp.hour == 0 && wp.minute == 0 { continue }
            let totalM = wp.hour * 60 + wp.minute
            raw.append((task, totalM, String(format: "%02d:%02d", wp.hour, wp.minute)))
        }
        raw.sort { $0.mins < $1.mins }

        let span = CGFloat((endHour - startHour) * 60)
        var lastFracByLane: [CGFloat] = [-1, -1]
        var out: [PlottedBead] = []
        for item in raw {
            let clamped = min(endHour * 60, max(startHour * 60, item.mins))
            let frac = CGFloat(clamped - startHour * 60) / span
            var chosenLane = 0
            if frac - lastFracByLane[0] < 0.075 && frac - lastFracByLane[1] >= 0.075 {
                chosenLane = 1
            }
            lastFracByLane[chosenLane] = frac
            out.append(PlottedBead(
                id: item.task.id,
                task: item.task,
                fraction: frac,
                timeLabel: item.label,
                lane: chosenLane
            ))
        }
        return out
    }

    public var body: some View {
        VStack(spacing: 4) {
            // 顶栏：时辰说明 + 悬停预览 / 拖拽磁吸时刻 + 切回日历按钮
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "sun.horizon")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.brand)
                    Text("十二时辰光轴")
                        .font(.system(size: 10.5, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.ink)
                }

                if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                    Text("磁吸落点 \(slot.formattedClock)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.onBrand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.brand, in: Capsule())
                } else if let hoverText = hoveredTaskTitle {
                    Text(hoverText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(1)
                } else {
                    Text("拖入果签按 15m 排钟点")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }

                Spacer(minLength: 2)

                Button {
                    HapticsEngine.tick()
                    onSwitchToCalendar()
                } label: {
                    HStack(spacing: 2.5) {
                        Image(systemName: "calendar")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text("周历")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(palette.trayBg, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.line, lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .help("切回折页日历视图")
            }

            // 刻度光轴主体
            TimelineView(.everyMinute) { tl in
                GeometryReader { geo in
                    let usableW = max(1, geo.size.width - 20)
                    let leftPad: CGFloat = 10
                    let wp = TimeZoneHelper.wallParts(of: tl.date, in: timeZone)
                    let nowMins = wp.hour * 60 + wp.minute
                    let nowFrac = CGFloat(min(endHour * 60, max(startHour * 60, nowMins)) - startHour * 60)
                        / CGFloat((endHour - startHour) * 60)

                    ZStack(alignment: .topLeading) {
                        // 1. 昼夜冷暖渐变底轨
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        palette.fruitFill(.lemon).opacity(0.22),
                                        palette.brand.opacity(0.20),
                                        palette.inkFaint.opacity(0.22)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: usableW, height: 3)
                            .offset(x: leftPad, y: 17)

                        // 2. 时辰刻度与汉字支辰
                        ForEach(tickHours, id: \.hour) { item in
                            let f = CGFloat(item.hour - startHour) / CGFloat(endHour - startHour)
                            let tx = leftPad + usableW * f
                            VStack(spacing: 1) {
                                Rectangle()
                                    .fill(palette.lineStrong)
                                    .frame(width: 1, height: 6)
                                Text(String(format: "%02d", item.hour))
                                    .font(.system(size: 8.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                                Text(item.branch)
                                    .font(.system(size: 8, weight: .regular, design: .serif))
                                    .foregroundStyle(palette.inkFaint.opacity(0.8))
                            }
                            .position(x: tx, y: 27)
                        }

                        // 3. 当前时刻朱砂日晷光针
                        if isToday && nowMins >= startHour * 60 && nowMins <= endHour * 60 {
                            let nx = leftPad + usableW * nowFrac
                            ZStack {
                                Circle()
                                    .fill(palette.brand.opacity(0.22))
                                    .frame(width: 11, height: 11)
                                    .offset(y: -7)
                                Rectangle()
                                    .fill(palette.brand)
                                    .frame(width: 1.5, height: 22)
                                Circle()
                                    .fill(palette.brand)
                                    .frame(width: 5, height: 5)
                                    .offset(y: -7)
                            }
                            .position(x: nx, y: 16)
                        }

                        // 4. 拖拽悬停 15m 磁吸落点光柱
                        if let slot = dragSession.hoveredClockSlot, slot.dayYMD == dayYMD {
                            let slotMins = slot.hour * 60 + slot.quarterMinute
                            let sf = CGFloat(slotMins - startHour * 60) / CGFloat((endHour - startHour) * 60)
                            let sx = leftPad + usableW * sf
                            ZStack {
                                Circle()
                                    .strokeBorder(palette.brand, style: StrokeStyle(lineWidth: 1.4, dash: [3, 2]))
                                    .frame(width: 18, height: 18)
                                Circle()
                                    .fill(palette.brand.opacity(0.18))
                                    .frame(width: 18, height: 18)
                            }
                            .position(x: sx, y: 14)
                        }

                        // 5. 当日带钟点果签珠
                        ForEach(plottedBeads) { bead in
                            let bx = leftPad + usableW * bead.fraction
                            let by: CGFloat = bead.lane == 0 ? 11 : 20
                            let isDone = (bead.task.status == .done)

                            Button {
                                HapticsEngine.tick()
                                onSelectTask(bead.task)
                            } label: {
                                if let fk = bead.task.fruitKind {
                                    FruitEmblemCanvas(
                                        kind: fk,
                                        size: 13.5,
                                        mode: isDone ? .flat : .line,
                                        solo: true,
                                        tiny: true,
                                        palette: palette
                                    )
                                } else {
                                    PlainRingOrStampView(
                                        size: 12,
                                        isDone: isDone,
                                        customColorHex: bead.task.list?.color,
                                        palette: palette
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                            .position(x: bx, y: by)
                            .onHover { h in
                                hoveredTaskTitle = h ? "\(bead.timeLabel) · \(bead.task.title)" : nil
                            }
                            .help("\(bead.timeLabel) · \(bead.task.title)")
                        }
                    }
                    .background(
                        GeometryReader { innerGeo in
                            Color.clear
                                .onAppear {
                                    dragSession.registerTimeline(
                                        dayYMD: dayYMD,
                                        frame: innerGeo.frame(in: .named("StickerCardSpace"))
                                    )
                                }
                                .onChange(of: innerGeo.frame(in: .named("StickerCardSpace"))) { _, next in
                                    dragSession.registerTimeline(dayYMD: dayYMD, frame: next)
                                }
                                .onChange(of: dayYMD) { _, nextDay in
                                    dragSession.registerTimeline(
                                        dayYMD: nextDay,
                                        frame: innerGeo.frame(in: .named("StickerCardSpace"))
                                    )
                                }
                        }
                    )
                }
                .frame(height: 40)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .fill(palette.card.opacity(0.80))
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
}
