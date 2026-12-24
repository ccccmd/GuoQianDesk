import Foundation
import GuoQianDeskCore
import SwiftUI

/// 顶栏中央「灵动岛」温润流光状态胶囊（折叠态）与同源浮瓷/曜石悬浮控制卡（展开态）：
/// - 折叠态（`height: 27pt`）：与当前主题色调浑然一体的磨砂胶囊基底 + 丝绸水彩流光进度层 + 百分比微环；专注开启时无缝切换为实时倒计时，仅此局部视图订阅 `1Hz` `FocusSessionStore`；
/// - `100%` 达成瞬间：在胶囊四周触发 `0.75s` 轻量青玉微粒扩散光晕；
/// - 点击展开同源悬浮控制卡（`width: 324pt`，浅色为温润浮白瓷卡、暗色为抬升曜石卡）：顶部四段四果本色进度轨（`项目 · 习惯 · 日常 · 逾期`）+ 中部微凹番茄状态槽 + 底部等宽双操作按钮。
public struct DynamicIslandStatusPillView: View {
    public let todayTasks: [TaskItem]
    public let overdueCount: Int
    @ObservedObject public var focusSession: FocusSessionStore
    public let isFocusLocked: Bool
    public let activeFocusMinutes: Int
    public let boundTaskTitle: String?
    public let isExpandedPopoverOpen: Bool
    public let palette: OrchardPalette
    public let onTogglePopover: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    @ViewState private var hasMounted: Bool = false
    @ViewState private var lastSeenFullCompletion: Bool = false
    @ViewState private var burstStartDate: Date? = nil

    public init(
        todayTasks: [TaskItem],
        overdueCount: Int,
        focusSession: FocusSessionStore,
        isFocusLocked: Bool,
        activeFocusMinutes: Int,
        boundTaskTitle: String?,
        isExpandedPopoverOpen: Bool,
        palette: OrchardPalette,
        onTogglePopover: @escaping () -> Void
    ) {
        self.todayTasks = todayTasks
        self.overdueCount = overdueCount
        self.focusSession = focusSession
        self.isFocusLocked = isFocusLocked
        self.activeFocusMinutes = activeFocusMinutes
        self.boundTaskTitle = boundTaskTitle
        self.isExpandedPopoverOpen = isExpandedPopoverOpen
        self.palette = palette
        self.onTogglePopover = onTogglePopover
    }

    private var totalCount: Int {
        todayTasks.count
    }

    private var doneCount: Int {
        todayTasks.filter { $0.status == .done }.count
    }

    private var isAllCleared: Bool {
        totalCount > 0 && doneCount == totalCount
    }

    private var completionRatio: Double {
        guard totalCount > 0 else { return 0 }
        return min(1.0, max(0.0, Double(doneCount) / Double(totalCount)))
    }

    private var focusElapsedRatio: Double {
        let totalSecs = Double(max(60, activeFocusMinutes * 60))
        let elapsed = totalSecs - Double(max(0, focusSession.remainingSeconds))
        return min(1.0, max(0.06, elapsed / totalSecs))
    }

    private var activeFillRatio: Double {
        isFocusLocked ? focusElapsedRatio : completionRatio
    }

    private var accentInk: Color {
        palette.isDark ? palette.islandGlowEnd : palette.islandGlowStart
    }

    private var centerLabel: String {
        if isFocusLocked {
            if let title = boundTaskTitle, !title.isEmpty {
                return title
            }
            return "专注中"
        }
        if totalCount == 0 {
            return overdueCount > 0 ? "逾期 \(overdueCount)" : "今日空闲"
        }
        if isAllCleared {
            return "全部完成"
        }
        return "今日 \(doneCount)/\(totalCount)"
    }

    private var trailingMetricText: String {
        if isFocusLocked {
            return focusSession.formattedClock
        }
        if totalCount == 0 {
            return "专注"
        }
        return "\(Int((completionRatio * 100.0).rounded()))%"
    }

    public var body: some View {
        ZStack {
            if let start = burstStartDate, !reduceMotion {
                DynamicIslandCompletionBurstCanvas(startDate: start, primaryColor: palette.statusJade)
                    .frame(width: 210, height: 54)
                    .allowsHitTesting(false)
            }

            Button {
                HapticsEngine.tick()
                onTogglePopover()
            } label: {
                HStack(spacing: 6) {
                    leadingStatusIcon

                    Text(centerLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.islandInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 108, alignment: .leading)
                        .contentTransition(reduceMotion ? .identity : .opacity)

                    Spacer(minLength: 2)

                    HStack(spacing: 4.5) {
                        Text(trailingMetricText)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                isAllCleared && !isFocusLocked
                                    ? palette.statusJade
                                    : (isFocusLocked ? accentInk : palette.islandMuted)
                            )
                            .contentTransition(reduceMotion ? .identity : .numericText())

                        progressMiniRing(ratio: activeFillRatio)
                    }
                }
                .padding(.horizontal, 9.5)
                .frame(minWidth: 148, maxWidth: 178)
                .frame(height: 27)
                .background {
                    ZStack {
                        Capsule(style: .circular)
                            .fill(palette.islandBg)

                        if isFocusLocked {
                            Capsule(style: .circular)
                                .fill(palette.islandGlowStart.opacity(palette.isDark ? 0.14 : 0.08))
                        }

                        if activeFillRatio > 0.005 {
                            Capsule(style: .circular)
                                .fill(pillAmbientProgressGradient(ratio: activeFillRatio))
                        }
                    }
                    .animation(reduceMotion ? nil : OrchardMotion.snappy, value: activeFillRatio)
                    .animation(reduceMotion ? nil : OrchardMotion.snappy, value: isFocusLocked)
                }
                .overlay(alignment: .top) {
                    Capsule(style: .circular)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(palette.isDark ? 0.09 : 0.62),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.9
                        )
                        .padding(0.5)
                }
                .overlay(
                    Capsule(style: .circular)
                        .strokeBorder(
                            isExpandedPopoverOpen || isFocusLocked
                                ? palette.islandGlowStart.opacity(palette.isDark ? 0.55 : 0.42)
                                : (isHovered ? palette.lineStrong : palette.islandRim),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: palette.isDark ? Color.black.opacity(0.28) : palette.ink.opacity(isHovered ? 0.08 : 0.045),
                    radius: isHovered ? 5 : 3.5,
                    y: 1.5
                )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isHovered)
            .onHover { isHovered = $0 }
            .help("点击展开今日分类进度与番茄专注控制卡")
        }
        .frame(height: 28)
        .onAppear {
            lastSeenFullCompletion = isAllCleared
            hasMounted = true
        }
        .onChange(of: isAllCleared) { _, nowCleared in
            guard hasMounted else {
                lastSeenFullCompletion = nowCleared
                return
            }
            if nowCleared && !lastSeenFullCompletion && !reduceMotion {
                burstStartDate = Date()
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 820_000_000)
                    burstStartDate = nil
                }
            }
            lastSeenFullCompletion = nowCleared
        }
    }

    @ViewBuilder
    private var leadingStatusIcon: some View {
        if isFocusLocked {
            ZStack {
                Circle()
                    .fill(accentInk.opacity(0.20))
                    .frame(width: 15, height: 15)
                Circle()
                    .fill(accentInk)
                    .frame(width: 6.5, height: 6.5)
            }
        } else if isAllCleared {
            ZStack {
                Circle()
                    .fill(palette.statusJade)
                    .frame(width: 15, height: 15)
                Image(systemName: "checkmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.onStatusJade)
            }
        } else if overdueCount > 0 && totalCount == 0 {
            Circle()
                .fill(palette.fruitFill(.lemon))
                .frame(width: 7.5, height: 7.5)
        } else {
            ZStack {
                Circle()
                    .fill(palette.islandTrack.opacity(0.85))
                    .frame(width: 15, height: 15)
                Image(systemName: totalCount == 0 ? "timer" : "arrow.up.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(accentInk)
            }
        }
    }

    /// 恒定 4 个 `Gradient.Stop`，确保 `0% -> 100%` 任意变化均平滑插值无跳变
    private func pillAmbientProgressGradient(ratio: Double) -> LinearGradient {
        let baseStart = palette.isDark ? 0.34 : 0.19
        let baseMid = palette.isDark ? 0.40 : 0.23
        let baseEdge = palette.isDark ? 0.17 : 0.10

        if ratio >= 0.995 || isAllCleared {
            let fullStart = palette.isDark ? 0.40 : 0.22
            let fullEnd = palette.isDark ? 0.48 : 0.28
            return LinearGradient(
                stops: [
                    .init(color: palette.islandGlowStart.opacity(fullStart), location: 0.0),
                    .init(color: palette.islandGlowEnd.opacity((fullStart + fullEnd) * 0.5), location: 0.55),
                    .init(color: palette.islandGlowEnd.opacity(fullEnd), location: 0.98),
                    .init(color: palette.islandGlowEnd.opacity(fullEnd), location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }

        let r = CGFloat(min(max(ratio, 0.04), 0.97))
        let mid = max(0.01, r * 0.80)
        let fadeEnd = min(1.0, r + 0.18)
        return LinearGradient(
            stops: [
                .init(color: palette.islandGlowStart.opacity(baseStart), location: 0.0),
                .init(color: palette.islandGlowEnd.opacity(baseMid), location: mid),
                .init(color: palette.islandGlowEnd.opacity(baseEdge), location: r),
                .init(color: .clear, location: fadeEnd)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func progressMiniRing(ratio: Double) -> some View {
        ZStack {
            Circle()
                .stroke(palette.islandTrack, lineWidth: 1.6)
            Circle()
                .trim(from: 0, to: CGFloat(min(1.0, max(0.0, ratio))))
                .stroke(
                    isAllCleared && !isFocusLocked ? palette.statusJade : accentInk,
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : OrchardMotion.snappy, value: ratio)
        }
        .frame(width: 10.5, height: 10.5)
    }
}

/// `100%` 完成瞬间的青玉微粒扩散层
private struct DynamicIslandCompletionBurstCanvas: View {
    let startDate: Date
    let primaryColor: Color

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 45.0)) { tl in
            let elapsed = tl.date.timeIntervalSince(startDate)
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let duration = 0.76
                guard elapsed >= 0, elapsed <= duration else { return }
                let t = elapsed / duration
                let ease = 1.0 - Foundation.pow(1.0 - t, 3.0)
                let fade = max(0.0, 1.0 - Foundation.pow(t, 1.45))

                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let pillRx: Double = 74.0
                let pillRy: Double = 13.5

                for i in 0..<28 {
                    let angle = (Double(i) / 28.0) * (2.0 * .pi) + Double(i % 3) * 0.11
                    let speed = 11.0 + Double((i * 17) % 15)
                    let sx = cx + CGFloat(Foundation.cos(angle) * pillRx)
                    let sy = cy + CGFloat(Foundation.sin(angle) * pillRy)
                    let px = sx + CGFloat(Foundation.cos(angle) * speed * ease)
                    let py = sy + CGFloat(Foundation.sin(angle) * (speed * 0.68) * ease)
                    let rad = CGFloat((i.isMultiple(of: 3) ? 2.2 : 1.5) * (1.0 - t * 0.45))
                    let color = primaryColor.opacity(fade * (i.isMultiple(of: 2) ? 0.82 : 0.52))
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)),
                        with: .color(color)
                    )
                }
            }
        }
    }
}

/// 点击顶栏灵动岛展开的 **同源浮瓷/曜石四段进度与番茄专注控制卡**：
public struct DynamicIslandPopoverCardView: View {
    public let todayTasks: [TaskItem]
    public let overdueCount: Int
    @ObservedObject public var focusSession: FocusSessionStore
    public let isFocusLocked: Bool
    public let focusDurationMinutes: Int
    public let activeFocusMinutes: Int
    public let boundTaskTitle: String?
    public let boundTaskID: Int?
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public let onSelectCategory: (FruitKind) -> Void
    public let onStartFocus: (TaskItem?) -> Void
    public let onStopFocus: () -> Void
    public let onChangeFocusMinutes: (Int) -> Void
    public let onCompleteBoundTask: (TaskItem) -> Void
    public var onShrinkToMiniPill: (() -> Void)?
    public let onOpenDailySummary: () -> Void
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hoveredSegment: FruitKind? = nil

    public init(
        todayTasks: [TaskItem],
        overdueCount: Int,
        focusSession: FocusSessionStore,
        isFocusLocked: Bool,
        focusDurationMinutes: Int,
        activeFocusMinutes: Int,
        boundTaskTitle: String?,
        boundTaskID: Int?,
        timeZone: TimeZone,
        palette: OrchardPalette,
        onSelectCategory: @escaping (FruitKind) -> Void,
        onStartFocus: @escaping (TaskItem?) -> Void,
        onStopFocus: @escaping () -> Void,
        onChangeFocusMinutes: @escaping (Int) -> Void,
        onCompleteBoundTask: @escaping (TaskItem) -> Void,
        onShrinkToMiniPill: (() -> Void)? = nil,
        onOpenDailySummary: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.todayTasks = todayTasks
        self.overdueCount = overdueCount
        self.focusSession = focusSession
        self.isFocusLocked = isFocusLocked
        self.focusDurationMinutes = focusDurationMinutes
        self.activeFocusMinutes = activeFocusMinutes
        self.boundTaskTitle = boundTaskTitle
        self.boundTaskID = boundTaskID
        self.timeZone = timeZone
        self.palette = palette
        self.onSelectCategory = onSelectCategory
        self.onStartFocus = onStartFocus
        self.onStopFocus = onStopFocus
        self.onChangeFocusMinutes = onChangeFocusMinutes
        self.onCompleteBoundTask = onCompleteBoundTask
        self.onShrinkToMiniPill = onShrinkToMiniPill
        self.onOpenDailySummary = onOpenDailySummary
        self.onClose = onClose
    }

    private var totalCount: Int { todayTasks.count }
    private var doneCount: Int { todayTasks.filter { $0.status == .done }.count }

    private var nextPendingTask: TaskItem? {
        todayTasks.first(where: { $0.status == .pending })
    }

    private var activeBoundTask: TaskItem? {
        guard let bid = boundTaskID else { return nil }
        return todayTasks.first(where: { $0.realTaskID == bid && $0.status == .pending })
    }

    private var focusElapsedRatio: Double {
        let totalSecs = Double(max(60, activeFocusMinutes * 60))
        let elapsed = totalSecs - Double(max(0, focusSession.remainingSeconds))
        return min(1.0, max(0.04, elapsed / totalSecs))
    }

    private var accentInk: Color {
        palette.isDark ? palette.islandGlowEnd : palette.islandGlowStart
    }

    private func categoryStats(for kind: FruitKind) -> (done: Int, total: Int, ratio: Double, isWarning: Bool) {
        if kind == .lemon {
            let lemonToday = todayTasks.filter { $0.fruitKind == .lemon }
            let pendingOverdue = max(overdueCount, lemonToday.filter { $0.status == .pending }.count)
            let doneOverdue = lemonToday.filter { $0.status == .done }.count
            let total = pendingOverdue + doneOverdue
            if pendingOverdue == 0 {
                return (doneOverdue, total, 1.0, false)
            }
            let ratio = total > 0 ? Double(doneOverdue) / Double(total) : 0.0
            return (doneOverdue, total, max(0.22, ratio), true)
        }
        let matching = todayTasks.filter { $0.fruitKind == kind }
        let d = matching.filter { $0.status == .done }.count
        let t = matching.count
        let r = t > 0 ? Double(d) / Double(t) : 0.0
        return (d, t, r, false)
    }

    private func segmentBarColor(for kind: FruitKind, isWarning: Bool) -> Color {
        if kind == .lemon {
            return isWarning ? palette.fruitFill(.lemon) : palette.statusJade
        }
        return palette.fruitFill(kind)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 顶栏状态摘要
            HStack(spacing: 6) {
                Circle()
                    .fill(isFocusLocked || (totalCount > 0 && doneCount == totalCount) ? palette.statusJade : palette.brand)
                    .frame(width: 7, height: 7)

                Text(isFocusLocked ? "专注计时中" : (totalCount > 0 && doneCount == totalCount ? "今日待办已全部完成" : "今日分类进度与专注"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.islandInk)

                Spacer(minLength: 4)

                if isFocusLocked, let shrink = onShrinkToMiniPill {
                    Button {
                        HapticsEngine.snap()
                        onClose()
                        shrink()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "pip.enter")
                                .font(.system(size: 9, weight: .semibold))
                            Text("小窗")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(palette.islandInk)
                        .padding(.horizontal, 7.5)
                        .padding(.vertical, 3)
                        .background(palette.islandTrack.opacity(0.75), in: Capsule())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                } else {
                    Text(totalCount > 0 ? "\(doneCount) / \(totalCount)" : "0 / 0")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.islandMuted)
                }
            }

            // 2. 四段式分类进度轨（项目 · 习惯 · 日常 · 逾期，各自采用对应四果本色）
            HStack(spacing: 7) {
                ForEach(FruitKind.allCases) { fk in
                    let st = categoryStats(for: fk)
                    let isHov = (hoveredSegment == fk)
                    let barCol = segmentBarColor(for: fk, isWarning: st.isWarning)
                    Button {
                        HapticsEngine.tick()
                        onClose()
                        onSelectCategory(fk)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            GeometryReader { geo in
                                let w = max(10, geo.size.width)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(palette.islandTrack)
                                        .frame(height: 3.5)
                                    if st.ratio > 0.01 {
                                        Capsule()
                                            .fill(barCol)
                                            .frame(width: max(5, w * CGFloat(st.ratio)), height: 3.5)
                                            .animation(reduceMotion ? nil : OrchardMotion.snappy, value: st.ratio)
                                    }
                                }
                            }
                            .frame(height: 3.5)

                            HStack(spacing: 3.5) {
                                FruitEmblemCanvas(kind: fk, size: 10, mode: .flat, solo: true, tiny: true, palette: palette)
                                Text(fk.roleTag)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(isHov ? palette.islandInk : palette.islandMuted)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if fk == .lemon {
                                    Text(st.isWarning ? "\(overdueCount)" : "✓")
                                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(st.isWarning ? palette.fruitCat(.lemon) : palette.statusJade)
                                } else if st.total > 0 && st.done == st.total {
                                    Text("✓")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(palette.statusJade)
                                } else {
                                    Text("\(st.done)/\(st.total)")
                                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.islandMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 4)
                        .background(
                            isHov ? palette.islandTrack.opacity(0.55) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isHov)
                    .onHover { h in
                        if h { hoveredSegment = fk } else if hoveredSegment == fk { hoveredSegment = nil }
                    }
                }
            }

            // 3. 中部微凹番茄状态槽
            VStack(alignment: .leading, spacing: 7) {
                if isFocusLocked {
                    HStack(spacing: 6) {
                        Text(boundTaskTitle?.isEmpty == false ? boundTaskTitle! : "专注计时")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.islandInk)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(focusSession.formattedClock)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(accentInk)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }

                    GeometryReader { geo in
                        let w = max(12, geo.size.width)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(palette.islandTrack)
                                .frame(height: 3.5)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [palette.islandGlowStart, palette.islandGlowEnd],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, w * CGFloat(focusElapsedRatio)), height: 3.5)
                                .animation(reduceMotion ? nil : OrchardMotion.snappy, value: focusElapsedRatio)
                        }
                    }
                    .frame(height: 3.5)

                    HStack {
                        let minsLeft = max(1, (focusSession.remainingSeconds + 59) / 60)
                        Text("剩余约 \(minsLeft) 分钟")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.islandMuted)
                        Spacer()
                        Text("\(Int((focusElapsedRatio * 100.0).rounded()))%")
                            .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(palette.islandMuted)
                    }
                } else {
                    HStack(spacing: 5) {
                        Text("›")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.brand)

                        if let next = nextPendingTask {
                            if let hm = TimeZoneHelper.hm(of: next.effectiveISO, in: timeZone) {
                                Text(hm)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.brand)
                            }
                            Text(next.title)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.islandInk)
                                .lineLimit(1)
                        } else if totalCount > 0 {
                            Text("今日 \(totalCount) 项待办已全部清空")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.islandInk)
                                .lineLimit(1)
                        } else {
                            Text("暂无今日待办，底部可一键添加")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.islandMuted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }

                    HStack(spacing: 5) {
                        Text("番茄时长")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(palette.islandMuted)
                        Spacer()
                        ForEach([15, 25, 45], id: \.self) { mins in
                            let active = (focusDurationMinutes == mins)
                            Button {
                                HapticsEngine.tick()
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    onChangeFocusMinutes(mins)
                                }
                            } label: {
                                Text("\(mins)分")
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(active ? palette.onBrand : palette.islandMuted)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        active ? palette.brand : palette.islandTrack.opacity(0.75),
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8.5)
            .background(
                palette.islandWellBg,
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(palette.islandRim.opacity(0.75), lineWidth: 1)
            )

            // 4. 底部等宽双操作按钮
            HStack(spacing: 8) {
                if isFocusLocked {
                    if let bound = activeBoundTask {
                        Button {
                            HapticsEngine.stamp()
                            onCompleteBoundTask(bound)
                            onClose()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                Text("完成任务")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(palette.onStatusJade)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(palette.statusJade, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                    } else {
                        Button {
                            HapticsEngine.tick()
                            onClose()
                            onOpenDailySummary()
                        } label: {
                            Text("今日小结")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(palette.onBrand)
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(palette.brand, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                    }

                    Button {
                        HapticsEngine.snap()
                        onStopFocus()
                        onClose()
                    } label: {
                        Text("结束专注")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.islandInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(palette.islandWellBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.islandRim, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                } else {
                    Button {
                        HapticsEngine.snap()
                        onStartFocus(nextPendingTask)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("开始 \(focusDurationMinutes)分 专注")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(palette.onBrand)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(palette.brand, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(OrchardPressScaleStyle())

                    Button {
                        HapticsEngine.tick()
                        onClose()
                        onOpenDailySummary()
                    } label: {
                        Text("今日小结")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(palette.islandInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(palette.islandWellBg, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(palette.islandRim, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }
            }
        }
        .padding(12)
        .frame(width: 324)
        .background(
            palette.islandCardBg,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.islandRim, lineWidth: 1)
        )
        .shadow(
            color: palette.isDark ? Color.black.opacity(0.45) : palette.ink.opacity(0.11),
            radius: 15,
            y: 6
        )
        .shadow(
            color: palette.ink.opacity(palette.isDark ? 0.16 : 0.04),
            radius: 3,
            y: 1
        )
    }
}
