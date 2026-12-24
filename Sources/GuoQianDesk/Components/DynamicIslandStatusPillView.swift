import Foundation
import GuoQianDeskCore
import SwiftUI

/// 顶栏中央「灵动岛」精密状态胶囊（折叠态）与同源浮瓷/曜石悬浮控制卡（展开态）：
/// - 折叠态（`height: 28pt`）：采用三层微高差铣削内凹槽/浮瓷胶囊（去除半截浑浊水渍涂抹），左侧 15pt 双轨精密进度环（专注态切换为呼吸青玉信标），中部清晰状态文案，右侧四果微缩竹签点阵（专注态为实时 `monospacedDigit` 倒计时）；
/// - 与展开控制卡共享 `Namespace` 同源几何生长动画；
/// - `100%` 达成瞬间在胶囊外缘触发 `0.76s` 轻量青玉微粒扩散光晕。
public struct DynamicIslandStatusPillView: View {
    public let todayTasks: [TaskItem]
    public let overdueCount: Int
    @ObservedObject public var focusSession: FocusSessionStore
    public let isFocusLocked: Bool
    public let activeFocusMinutes: Int
    public let boundTaskTitle: String?
    public let isExpandedPopoverOpen: Bool
    public var islandNamespace: Namespace.ID? = nil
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
        islandNamespace: Namespace.ID? = nil,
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
        self.islandNamespace = islandNamespace
        self.palette = palette
        self.onTogglePopover = onTogglePopover
    }

    private var totalCount: Int { todayTasks.count }
    private var doneCount: Int { todayTasks.filter { $0.status == .done }.count }
    private var isAllCleared: Bool { totalCount > 0 && doneCount == totalCount }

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
            return overdueCount > 0 ? "逾期 \(overdueCount) 项" : "今日空闲"
        }
        if isAllCleared {
            return "全部完成"
        }
        return "今日 \(doneCount)/\(totalCount)"
    }

    /// 抽取至多 4 枚代表今日任务归属的四果微缩槽位（未做为淡线稿色，做完亮实色，无果任务用青玉/墨印点）
    private var miniSkewerPreviewItems: [TaskItem] {
        let pending = todayTasks.filter { $0.status == .pending }
        let done = todayTasks.filter { $0.status == .done }
        return Array((pending + done).prefix(4))
    }

    @ViewBuilder
    private func applySharedShell<V: View>(_ content: V) -> some View {
        if let ns = islandNamespace, !isExpandedPopoverOpen {
            content.matchedGeometryEffect(id: "orchard_dynamic_island_shell", in: ns)
        } else {
            content
        }
    }

    public var body: some View {
        ZStack {
            if let start = burstStartDate, !reduceMotion {
                DynamicIslandCompletionBurstCanvas(startDate: start, primaryColor: palette.statusJade)
                    .frame(width: 214, height: 54)
                    .allowsHitTesting(false)
            }

            Button {
                HapticsEngine.tick()
                onTogglePopover()
            } label: {
                HStack(spacing: 6.5) {
                    leadingProgressBadge

                    Text(centerLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.islandInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 102, alignment: .leading)
                        .contentTransition(reduceMotion ? .identity : .opacity)

                    Spacer(minLength: 2)

                    trailingTelemetryCluster
                }
                .padding(.horizontal, 10)
                .frame(minWidth: 152, maxWidth: 184)
                .frame(height: 28)
                .background {
                    applySharedShell(
                        ZStack {
                            Capsule(style: .circular)
                                .fill(isHovered ? palette.cardRaised : palette.islandCardBg)

                            if isFocusLocked {
                                Capsule(style: .circular)
                                    .fill(palette.statusJade.opacity(palette.isDark ? 0.14 : 0.08))
                            } else if isAllCleared {
                                Capsule(style: .circular)
                                    .fill(palette.statusJade.opacity(palette.isDark ? 0.12 : 0.07))
                            }
                        }
                    )
                }
                .overlay(alignment: .top) {
                    Capsule(style: .circular)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(palette.isDark ? 0.10 : 0.85),
                                    Color.clear
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.85
                        )
                        .padding(0.5)
                }
                .overlay(
                    Capsule(style: .circular)
                        .strokeBorder(
                            isExpandedPopoverOpen || isFocusLocked
                                ? palette.statusJade.opacity(palette.isDark ? 0.55 : 0.45)
                                : (isHovered ? palette.lineStrong : palette.islandRim),
                            lineWidth: 1
                        )
                )
                .shadow(
                    color: palette.raisedShadowColor,
                    radius: isHovered ? 4.5 : 2.5,
                    y: 1
                )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isHovered)
            .onHover { isHovered = $0 }
            .help("点击展开今日四果分类进度与番茄专注控制卡")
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
    private var leadingProgressBadge: some View {
        if isFocusLocked {
            ZStack {
                Circle()
                    .stroke(palette.islandTrack, lineWidth: 1.7)
                Circle()
                    .trim(from: 0, to: CGFloat(activeFillRatio))
                    .stroke(accentInk, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Circle()
                    .fill(accentInk)
                    .frame(width: 5.5, height: 5.5)
            }
            .frame(width: 14.5, height: 14.5)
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
            FruitEmblemCanvas(kind: .lemon, size: 13, mode: .flat, solo: true, tiny: true, palette: palette)
        } else {
            ZStack {
                Circle()
                    .stroke(palette.islandTrack, lineWidth: 1.8)
                if activeFillRatio > 0.005 {
                    Circle()
                        .trim(from: 0, to: CGFloat(activeFillRatio))
                        .stroke(
                            palette.statusJade,
                            style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : OrchardMotion.snappy, value: activeFillRatio)
                } else {
                    Circle()
                        .fill(palette.brand.opacity(0.75))
                        .frame(width: 4.5, height: 4.5)
                }
            }
            .frame(width: 14, height: 14)
        }
    }

    @ViewBuilder
    private var trailingTelemetryCluster: some View {
        if isFocusLocked {
            Text(focusSession.formattedClock)
                .font(.system(size: 10.8, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accentInk)
                .contentTransition(reduceMotion ? .identity : .numericText())
        } else if !miniSkewerPreviewItems.isEmpty {
            HStack(spacing: 3) {
                // 迷你竹签串点阵：直观呼应今日四果完成态，不脏底色
                ZStack {
                    Capsule()
                        .fill(palette.stickCore.opacity(0.55))
                        .frame(width: CGFloat(miniSkewerPreviewItems.count) * 7.5 + 2, height: 1.4)
                    HStack(spacing: 2) {
                        ForEach(miniSkewerPreviewItems) { item in
                            let done = (item.status == .done)
                            if let fk = item.fruitKind {
                                Circle()
                                    .fill(done ? palette.fruitFill(fk) : palette.fruitLineFill(fk))
                                    .overlay(
                                        Circle().strokeBorder(
                                            done ? palette.fruitDeep(fk) : palette.fruitCat(fk),
                                            lineWidth: 0.9
                                        )
                                    )
                                    .frame(width: 5.8, height: 5.8)
                            } else {
                                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                    .fill(done ? palette.ink : palette.card)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .strokeBorder(palette.inkSoft, lineWidth: 0.85)
                                    )
                                    .frame(width: 5.4, height: 5.4)
                            }
                        }
                    }
                }

                Image(systemName: isExpandedPopoverOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(palette.islandMuted.opacity(0.8))
            }
        } else {
            HStack(spacing: 3) {
                Text("专注")
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(palette.islandMuted)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(palette.islandMuted.opacity(0.8))
            }
        }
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
                let pillRx: Double = 76.0
                let pillRy: Double = 14.0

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
    public var islandNamespace: Namespace.ID? = nil
    public let palette: OrchardPalette
    public let onSelectCategory: (FruitKind) -> Void
    public let onStartFocus: (TaskItem?) -> Void
    public let onStopFocus: () -> Void
    public let onChangeFocusMinutes: (Int) -> Void
    public let onCompleteBoundTask: (TaskItem) -> Void
    public var onShrinkToMiniPill: (() -> Void)?
    public var onOpenIncenseCurtain: (() -> Void)? = nil
    public let onOpenDailySummary: () -> Void
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hoveredSegment: FruitKind? = nil
    @ViewState private var hoveredDuration: Int? = nil
    @ViewState private var hoveredAction: String? = nil
    @ViewState private var confirmStopFocus: Bool = false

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
        islandNamespace: Namespace.ID? = nil,
        palette: OrchardPalette,
        onSelectCategory: @escaping (FruitKind) -> Void,
        onStartFocus: @escaping (TaskItem?) -> Void,
        onStopFocus: @escaping () -> Void,
        onChangeFocusMinutes: @escaping (Int) -> Void,
        onCompleteBoundTask: @escaping (TaskItem) -> Void,
        onShrinkToMiniPill: (() -> Void)? = nil,
        onOpenIncenseCurtain: (() -> Void)? = nil,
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
        self.islandNamespace = islandNamespace
        self.palette = palette
        self.onSelectCategory = onSelectCategory
        self.onStartFocus = onStartFocus
        self.onStopFocus = onStopFocus
        self.onChangeFocusMinutes = onChangeFocusMinutes
        self.onCompleteBoundTask = onCompleteBoundTask
        self.onShrinkToMiniPill = onShrinkToMiniPill
        self.onOpenIncenseCurtain = onOpenIncenseCurtain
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

    @ViewBuilder
    private func applyExpandedShell<V: View>(_ content: V) -> some View {
        if let ns = islandNamespace {
            content.matchedGeometryEffect(id: "orchard_dynamic_island_shell", in: ns)
        } else {
            content
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 顶栏状态摘要与沉浸/小窗快捷入口
            HStack(spacing: 6) {
                Circle()
                    .fill(isFocusLocked || (totalCount > 0 && doneCount == totalCount) ? palette.statusJade : palette.brand)
                    .frame(width: 7, height: 7)

                Text(isFocusLocked ? "专注计时中" : (totalCount > 0 && doneCount == totalCount ? "今日待办已全部完成" : "今日分类进度与专注"))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(palette.islandInk)

                Spacer(minLength: 4)

                if isFocusLocked {
                    HStack(spacing: 5) {
                        if let openZen = onOpenIncenseCurtain {
                            Button {
                                HapticsEngine.tick()
                                openZen()
                            } label: {
                                HStack(spacing: 2.5) {
                                    Image(systemName: "flame")
                                        .font(.system(size: 8.5, weight: .semibold))
                                    Text("沉浸幕")
                                        .font(.system(size: 9.5, weight: .semibold))
                                }
                                .foregroundStyle(hoveredAction == "zen" ? palette.brand : palette.islandInk)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    hoveredAction == "zen" ? palette.brandSoft : palette.islandTrack.opacity(0.65),
                                    in: Capsule(style: .circular)
                                )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .onHover { h in hoveredAction = h ? "zen" : (hoveredAction == "zen" ? nil : hoveredAction) }
                            .help("展开全卡沉浸焚香专注幕")
                        }

                        if let shrink = onShrinkToMiniPill {
                            Button {
                                HapticsEngine.snap()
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
                                .background(
                                    hoveredAction == "pip" ? palette.cardRaised : palette.islandTrack.opacity(0.72),
                                    in: Capsule(style: .circular)
                                )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .onHover { h in hoveredAction = h ? "pip" : (hoveredAction == "pip" ? nil : hoveredAction) }
                            .help("缩小为桌面迷你专注计时条")
                        }
                    }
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
                                    .font(.system(size: 10, weight: isHov ? .semibold : .medium))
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
                        .padding(.vertical, 4.5)
                        .background(
                            isHov ? palette.islandWellBg : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                .strokeBorder(isHov ? palette.islandRim : Color.clear, lineWidth: 0.85)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(OrchardPressScaleStyle())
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
                            let hov = (hoveredDuration == mins)
                            Button {
                                HapticsEngine.tick()
                                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                                    onChangeFocusMinutes(mins)
                                }
                            } label: {
                                Text("\(mins)分")
                                    .font(.system(size: 9.5, weight: active ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(active ? palette.onBrand : (hov ? palette.islandInk : palette.islandMuted))
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 2.5)
                                    .background(
                                        active ? palette.brand : (hov ? palette.cardRaised : palette.islandTrack.opacity(0.65)),
                                        in: Capsule(style: .circular)
                                    )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .onHover { h in hoveredDuration = h ? mins : (hoveredDuration == mins ? nil : hoveredDuration) }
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

            // 4. 底部等宽双操作按钮（带悬停反馈与结束专注两步防误触确认）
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
                                Text("完成此项")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(palette.onStatusJade)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                hoveredAction == "complete" ? palette.statusJade.opacity(0.88) : palette.statusJade,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { h in hoveredAction = h ? "complete" : (hoveredAction == "complete" ? nil : hoveredAction) }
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
                                .background(
                                    hoveredAction == "summary" ? palette.brandDeep : palette.brand,
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { h in hoveredAction = h ? "summary" : (hoveredAction == "summary" ? nil : hoveredAction) }
                    }

                    Button {
                        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true {
                            return
                        }
                        if !confirmStopFocus {
                            HapticsEngine.tick()
                            confirmStopFocus = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmStopFocus = false
                            }
                        } else {
                            confirmStopFocus = false
                            HapticsEngine.snap()
                            onStopFocus()
                            onClose()
                        }
                    } label: {
                        Text(confirmStopFocus ? "再点确认结束" : "结束专注")
                            .font(.system(size: 11, weight: confirmStopFocus ? .bold : .medium))
                            .foregroundStyle(confirmStopFocus ? palette.onSeal : palette.islandInk)
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)
                            .background(
                                confirmStopFocus
                                    ? palette.sealVermilion
                                    : (hoveredAction == "stop" ? palette.cardRaised : palette.islandWellBg),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(confirmStopFocus ? Color.clear : palette.islandRim, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in hoveredAction = h ? "stop" : (hoveredAction == "stop" ? nil : hoveredAction) }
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
                        .background(
                            hoveredAction == "start" ? palette.brandDeep : palette.brand,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in hoveredAction = h ? "start" : (hoveredAction == "start" ? nil : hoveredAction) }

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
                            .background(
                                hoveredAction == "summary" ? palette.cardRaised : palette.islandWellBg,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(hoveredAction == "summary" ? palette.lineStrong : palette.islandRim, lineWidth: 1)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in hoveredAction = h ? "summary" : (hoveredAction == "summary" ? nil : hoveredAction) }
                }
            }
        }
        .padding(12)
        .frame(width: 328)
        .background {
            applyExpandedShell(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.islandCardBg)
            )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(palette.islandRim, lineWidth: 1)
        )
        .shadow(
            color: palette.popoverShadowColor,
            radius: 16,
            y: 6
        )
    }
}
