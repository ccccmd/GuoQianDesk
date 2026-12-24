import Foundation
import GuoQianDeskCore
import SwiftUI

/// `Atlas / Lumina` 现代极简顶栏中央「灵动岛」流光状态胶囊（折叠态）与黑曜石悬浮控制卡（展开态）：
/// - 折叠态（`height: 27pt`）：深曜石胶囊基底 + 左起翠绿流光平滑进度层 + 百分比圆环；专注开启时无缝切换为实时倒计时，仅此局部视图订阅 `1Hz` `FocusSessionStore`；
/// - `100%` 达成瞬间：在胶囊四周触发 `0.75s` 轻量薄荷星尘微粒扩散光晕；
/// - 点击展开黑曜石悬浮面板（`width: 324pt`）：顶部四段水平分类进度轨（`项目 · 习惯 · 日常 · 逾期`）+ 中部深色状态槽 + 底部等宽双操作按钮。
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
            // 100% 完成瞬间的薄荷微粒扩散光晕（0.75s，遵循 Reduce Motion）
            if let start = burstStartDate, !reduceMotion {
                DynamicIslandCompletionBurstCanvas(startDate: start)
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

                    Spacer(minLength: 2)

                    HStack(spacing: 4.5) {
                        Text(trailingMetricText)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                isAllCleared && !isFocusLocked
                                    ? palette.islandGlowEnd
                                    : palette.islandInk.opacity(0.92)
                            )
                            .contentTransition(reduceMotion ? .identity : .numericText())

                        progressMiniRing(ratio: activeFillRatio)
                    }
                }
                .padding(.horizontal, 9)
                .frame(minWidth: 146, maxWidth: 176)
                .frame(height: 27)
                .background {
                    ZStack {
                        Capsule()
                            .fill(palette.islandBg)

                        if activeFillRatio > 0.005 {
                            Capsule()
                                .fill(pillAmbientProgressGradient(ratio: activeFillRatio))
                                .animation(
                                    reduceMotion ? nil : .timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.28),
                                    value: activeFillRatio
                                )
                        }
                    }
                }
                .overlay(
                    Capsule()
                        .strokeBorder(
                            isExpandedPopoverOpen
                                ? palette.islandGlowEnd.opacity(0.65)
                                : (isHovered ? Color.white.opacity(0.22) : palette.islandRim),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: Color.black.opacity(palette.isDark ? 0.34 : 0.14),
                    radius: isHovered ? 6 : 4,
                    y: 2
                )
            }
            .buttonStyle(OrchardPressScaleStyle())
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
                    .fill(palette.islandGlowEnd.opacity(0.22))
                    .frame(width: 15, height: 15)
                Circle()
                    .fill(palette.islandGlowEnd)
                    .frame(width: 6.5, height: 6.5)
            }
        } else if isAllCleared {
            ZStack {
                Circle()
                    .fill(palette.islandGlowEnd)
                    .frame(width: 15, height: 15)
                Image(systemName: "checkmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color(hex: "#052014"))
            }
        } else if overdueCount > 0 && totalCount == 0 {
            Circle()
                .fill(Color(hex: "#FACC15"))
                .frame(width: 7, height: 7)
        } else {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.12))
                    .frame(width: 15, height: 15)
                Image(systemName: totalCount == 0 ? "timer" : "arrow.up.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(palette.islandGlowEnd)
            }
        }
    }

    private func pillAmbientProgressGradient(ratio: Double) -> LinearGradient {
        if ratio >= 0.995 || isAllCleared {
            return LinearGradient(
                colors: [
                    palette.islandGlowStart.opacity(0.48),
                    palette.islandGlowEnd.opacity(0.58)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
        let r = CGFloat(min(max(ratio, 0.04), 0.98))
        let mid = max(0.01, r * 0.80)
        let fadeEnd = min(1.0, r + 0.18)
        return LinearGradient(
            stops: [
                .init(color: palette.islandGlowStart.opacity(0.38), location: 0.0),
                .init(color: palette.islandGlowEnd.opacity(0.44), location: mid),
                .init(color: palette.islandGlowEnd.opacity(0.20), location: r),
                .init(color: .clear, location: fadeEnd)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    private func progressMiniRing(ratio: Double) -> some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 1.6)
            Circle()
                .trim(from: 0, to: CGFloat(min(1.0, max(0.0, ratio))))
                .stroke(
                    palette.islandGlowEnd,
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 10.5, height: 10.5)
    }
}

/// `100%` 完成瞬间的薄荷微粒扩散层（复刻 `Atlas` 胶囊满格星尘光效）
private struct DynamicIslandCompletionBurstCanvas: View {
    let startDate: Date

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

                for i in 0..<32 {
                    let angle = (Double(i) / 32.0) * (2.0 * .pi) + Double(i % 3) * 0.11
                    let speed = 12.0 + Double((i * 17) % 16)
                    let sx = cx + CGFloat(Foundation.cos(angle) * pillRx)
                    let sy = cy + CGFloat(Foundation.sin(angle) * pillRy)
                    let px = sx + CGFloat(Foundation.cos(angle) * speed * ease)
                    let py = sy + CGFloat(Foundation.sin(angle) * (speed * 0.68) * ease)
                    let rad = CGFloat((i.isMultiple(of: 3) ? 2.3 : 1.6) * (1.0 - t * 0.45))
                    let color = i.isMultiple(of: 2)
                        ? Color(hex: "#34D399").opacity(fade * 0.88)
                        : Color(hex: "#A7F3D0").opacity(fade * 0.78)
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)),
                        with: .color(color)
                    )
                }
            }
        }
    }
}

/// 点击顶栏灵动岛展开的 **黑曜石悬浮控制卡**（复刻参考视频 `Build / Sign / Notarize / Upload` 四段轨 + 深色状态槽 + 等宽双按钮）：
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
            return (doneOverdue, total, max(0.18, ratio), true)
        }
        let matching = todayTasks.filter { $0.fruitKind == kind }
        let d = matching.filter { $0.status == .done }.count
        let t = matching.count
        let r = t > 0 ? Double(d) / Double(t) : 0.0
        return (d, t, r, false)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 顶栏状态摘要
            HStack(spacing: 6) {
                Circle()
                    .fill(isFocusLocked || (totalCount > 0 && doneCount == totalCount) ? palette.islandGlowEnd : Color.white.opacity(0.45))
                    .frame(width: 7, height: 7)

                Text(isFocusLocked ? "专注计时中" : (totalCount > 0 && doneCount == totalCount ? "今日待办已全部完成" : "今日完成进度"))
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
                        .foregroundStyle(palette.islandInk.opacity(0.88))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                } else {
                    Text(totalCount > 0 ? "\(doneCount) / \(totalCount)" : "0 / 0")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.islandMuted)
                }
            }

            // 2. 四段式分类进度轨（项目 · 习惯 · 日常 · 逾期）
            HStack(spacing: 7) {
                ForEach(FruitKind.allCases) { fk in
                    let st = categoryStats(for: fk)
                    let isHov = (hoveredSegment == fk)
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
                                        .fill(Color.white.opacity(0.12))
                                        .frame(height: 3)
                                    if st.ratio > 0.01 {
                                        Capsule()
                                            .fill(st.isWarning ? Color(hex: "#FACC15") : palette.islandGlowEnd)
                                            .frame(width: max(5, w * CGFloat(st.ratio)), height: 3)
                                    }
                                }
                            }
                            .frame(height: 3)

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
                                        .foregroundStyle(st.isWarning ? Color(hex: "#FACC15") : palette.islandGlowEnd)
                                } else if st.total > 0 && st.done == st.total {
                                    Text("✓")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(palette.islandGlowEnd)
                                } else {
                                    Text("\(st.done)/\(st.total)")
                                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(palette.islandMuted.opacity(0.85))
                                }
                            }
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 4)
                        .background(
                            isHov ? Color.white.opacity(0.06) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { h in
                        if h { hoveredSegment = fk } else if hoveredSegment == fk { hoveredSegment = nil }
                    }
                }
            }

            // 3. 中部黑曜石状态暗槽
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
                            .foregroundStyle(palette.islandGlowEnd)
                            .contentTransition(reduceMotion ? .identity : .numericText())
                    }

                    GeometryReader { geo in
                        let w = max(12, geo.size.width)
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.white.opacity(0.10))
                                .frame(height: 3)
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [palette.islandGlowStart, palette.islandGlowEnd],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(6, w * CGFloat(focusElapsedRatio)), height: 3)
                        }
                    }
                    .frame(height: 3)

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
                            .foregroundStyle(palette.islandGlowEnd)

                        if let next = nextPendingTask {
                            if let hm = TimeZoneHelper.hm(of: next.effectiveISO, in: timeZone) {
                                Text(hm)
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(palette.islandGlowEnd)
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
                            Text("暂无今日待办，底部回车即可快速添加")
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
                                onChangeFocusMinutes(mins)
                            } label: {
                                Text("\(mins)分")
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(active ? Color(hex: "#081C13") : palette.islandMuted)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        active ? palette.islandGlowEnd : Color.white.opacity(0.08),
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
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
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
                            .foregroundStyle(Color(hex: "#061E14"))
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(palette.islandGlowEnd, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                                .foregroundStyle(Color(hex: "#111312"))
                                .frame(maxWidth: .infinity)
                                .frame(height: 30)
                                .background(palette.islandInk, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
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
                        .foregroundStyle(Color(hex: "#111312"))
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(palette.islandInk, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                            .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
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
        .shadow(color: Color.black.opacity(0.32), radius: 14, y: 6)
    }
}
