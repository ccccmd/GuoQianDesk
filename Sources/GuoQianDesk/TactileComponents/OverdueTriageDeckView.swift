import Foundation
import GuoQianDeskCore
import SwiftUI

/// 3D 景深扑克甩卡「清酸台」（Overdue Triage Deck）：
/// - 铺设六色东方文房专属材质底纹与 `OrchardCloseButton`；
/// - 支持四向手势甩卡（`→ 今天做` / `← 改到明天` / `↑ 直接完成` / `↓ 暂不安排`），跨过阈值瞬间触发磁吸卡位震动与双线金石篆印；
/// - 卡片透出原定日期、优先级印记、标签与子任务竹签进度，底部配备四枚带悬停三态与键帽提示的文房按钮。
public struct OverdueTriageDeckView: View {
    public let queue: [TaskItem]
    public let todayYMD: String
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var isCompactStage: Bool = false
    public let onDecide: (TaskItem, WorkspaceCoordinator.TriageDecision) -> Void
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var deckFocused: Bool
    @ViewState private var dragOffset: CGSize = .zero
    @ViewState private var isFlyingOut: Bool = false
    @ViewState private var crossedThreshold: Bool = false
    @ViewState private var hoveredBtnKey: String? = nil

    public init(
        queue: [TaskItem],
        todayYMD: String,
        timeZone: TimeZone,
        palette: OrchardPalette,
        isCompactStage: Bool = false,
        onDecide: @escaping (TaskItem, WorkspaceCoordinator.TriageDecision) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.queue = queue
        self.todayYMD = todayYMD
        self.timeZone = timeZone
        self.palette = palette
        self.isCompactStage = isCompactStage
        self.onDecide = onDecide
        self.onClose = onClose
    }

    private func overdueDays(for task: TaskItem) -> Int {
        TimeZoneHelper.dueBadgeText(effectiveISO: task.effectiveISO, todayYMD: todayYMD, in: timeZone)?.overdueDays ?? 1
    }

    private func commitWithFling(
        task: TaskItem,
        decision: WorkspaceCoordinator.TriageDecision,
        flyX: CGFloat,
        flyY: CGFloat = -18
    ) {
        guard !isFlyingOut else { return }
        HapticsEngine.stamp()
        crossedThreshold = false
        if reduceMotion {
            dragOffset = .zero
            onDecide(task, decision)
            return
        }
        isFlyingOut = true
        withAnimation(.easeIn(duration: 0.17)) {
            dragOffset = CGSize(width: flyX, height: flyY)
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 175_000_000)
            dragOffset = .zero
            isFlyingOut = false
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                onDecide(task, decision)
            }
        }
    }

    private func activeGestureIntent(for offset: CGSize, canSomeday: Bool) -> (label: String, color: Color, decision: WorkspaceCoordinator.TriageDecision)? {
        if abs(offset.width) >= abs(offset.height) {
            if offset.width > 24 {
                return ("今天做", palette.brand, .doToday)
            } else if offset.width < -24 {
                return ("改到明天", palette.fruitCat(.bread), .deferTomorrow)
            }
        } else {
            if offset.height < -22 {
                return ("直接完成", palette.fruitCat(.tennis), .completeNow)
            } else if offset.height > 22 && canSomeday {
                return ("放进待定", palette.inkSoft, .moveToSomeday)
            }
        }
        return nil
    }

    public var body: some View {
        VStack(spacing: 10) {
            // 顶部标题栏
            HStack {
                HStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .lemon, size: 17, mode: .flat, solo: true, palette: palette)
                    Text("逾期任务快速整理")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                    Text("待处理 \(queue.count)")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.fruitTone(.lemon), in: Capsule())
                        .overlay(Capsule().strokeBorder(palette.fruitCat(.lemon).opacity(0.45), lineWidth: 0.85))
                }
                Spacer()
                OrchardCloseButton(palette: palette, action: onClose)
            }

            if let topTask = queue.first {
                // 3D 扑克景深三层叠卡舞台
                ZStack {
                    ForEach(Array(queue.prefix(3).enumerated().reversed()), id: \.element.id) { idx, item in
                        let isTop = (idx == 0)
                        let depthScale: CGFloat = 1.0 - CGFloat(idx) * 0.055
                        let depthY: CGFloat = CGFloat(idx) * 9.0
                        let activeDX: CGFloat = isTop ? dragOffset.width : 0
                        let activeDY: CGFloat = isTop ? dragOffset.height * 0.55 : 0
                        let rotDeg: Double = isTop ? Double(dragOffset.width / 12.0) : 0

                        triageCardBody(task: item, isTop: isTop, offset: isTop ? dragOffset : .zero)
                            .scaleEffect(depthScale)
                            .offset(x: activeDX, y: depthY + activeDY)
                            .rotationEffect(.degrees(rotDeg), anchor: .bottom)
                            .rotation3DEffect(
                                .degrees(isTop ? Double(-dragOffset.width / 18.0) : Double(idx) * 2.0),
                                axis: (x: isTop ? 0.1 : 1.0, y: isTop ? 1.0 : 0.0, z: 0),
                                perspective: 0.5
                            )
                            .gesture(
                                isTop ? DragGesture(minimumDistance: 4)
                                    .onChanged { g in
                                        guard !isFlyingOut else { return }
                                        dragOffset = g.translation
                                        let over = abs(g.translation.width) > 56 || abs(g.translation.height) > 44
                                        if over != crossedThreshold {
                                            crossedThreshold = over
                                            if over { HapticsEngine.snap() }
                                        }
                                    }
                                    .onEnded { g in
                                        guard !isFlyingOut else { return }
                                        if abs(g.translation.width) >= abs(g.translation.height) {
                                            if g.translation.width > 56 {
                                                commitWithFling(task: item, decision: .doToday, flyX: 300)
                                                return
                                            } else if g.translation.width < -56 {
                                                commitWithFling(task: item, decision: .deferTomorrow, flyX: -300)
                                                return
                                            }
                                        } else {
                                            if g.translation.height < -44 {
                                                commitWithFling(task: item, decision: .completeNow, flyX: 0, flyY: -220)
                                                return
                                            } else if g.translation.height > 44 && item.recur == nil {
                                                commitWithFling(task: item, decision: .moveToSomeday, flyX: 0, flyY: 220)
                                                return
                                            }
                                        }
                                        crossedThreshold = false
                                        withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                            dragOffset = .zero
                                        }
                                    } : nil
                            )
                    }
                }
                .frame(height: isCompactStage ? 108 : 124)
                .padding(.bottom, isCompactStage ? 2 : 4)

                let canMoveSomeday = (topTask.recur == nil)
                Text(canMoveSomeday ? "← 改到明天  ·  ↓ 放进待定  ·  → 今天做  ·  ↑ 直接完成" : "← 改到明天  ·  → 今天做  ·  ↑ 直接完成（循环任务不进待定）")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)

                // 四枚一键分拣文房按钮（与上方方向提示一一对应，循环任务禁用「放进待定」）
                HStack(spacing: 5.5) {
                    triageActionButton(
                        key: "tmr",
                        title: "改到明天",
                        icon: "sunrise",
                        tint: palette.fruitCat(.bread),
                        bg: palette.fruitTone(.bread),
                        stroke: palette.fruitCat(.bread).opacity(0.45)
                    ) {
                        commitWithFling(task: topTask, decision: .deferTomorrow, flyX: -280)
                    }

                    triageActionButton(
                        key: "some",
                        title: "放进待定",
                        icon: "tray.and.arrow.down",
                        tint: palette.inkSoft,
                        bg: palette.card,
                        stroke: palette.lineStrong,
                        isDisabled: !canMoveSomeday
                    ) {
                        guard canMoveSomeday else { return }
                        commitWithFling(task: topTask, decision: .moveToSomeday, flyX: 0, flyY: 220)
                    }

                    triageActionButton(
                        key: "today",
                        title: "今天做",
                        icon: "flame",
                        tint: palette.onBrand,
                        bg: palette.brand,
                        stroke: palette.brandDeep
                    ) {
                        commitWithFling(task: topTask, decision: .doToday, flyX: 280)
                    }

                    triageActionButton(
                        key: "done",
                        title: "直接完成",
                        icon: "checkmark.seal",
                        tint: palette.fruitCat(.tennis),
                        bg: palette.fruitTone(.tennis),
                        stroke: palette.fruitCat(.tennis).opacity(0.48)
                    ) {
                        commitWithFling(task: topTask, decision: .completeNow, flyX: 0, flyY: -220)
                    }
                }
            }
        }
        .padding(isCompactStage ? 10 : 12)
        .background {
            ZStack {
                palette.cardRaised
                OrchardMaterialMotifOverlay(palette: palette)
            }
            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        }
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 1.15)
        )
        .shadow(color: palette.popoverShadowColor, radius: 14, y: 6)
        .focusable()
        .focused($deckFocused)
        .onAppear { deckFocused = true }
        .onKeyPress(.escape) {
            onClose()
            return .handled
        }
        .onKeyPress(.leftArrow) {
            if let top = queue.first {
                commitWithFling(task: top, decision: .deferTomorrow, flyX: -280)
            }
            return .handled
        }
        .onKeyPress(.rightArrow) {
            if let top = queue.first {
                commitWithFling(task: top, decision: .doToday, flyX: 280)
            }
            return .handled
        }
        .onKeyPress(.downArrow) {
            if let top = queue.first, top.recur == nil {
                commitWithFling(task: top, decision: .moveToSomeday, flyX: 0, flyY: 220)
            }
            return .handled
        }
        .onKeyPress(.upArrow) {
            if let top = queue.first {
                commitWithFling(task: top, decision: .completeNow, flyX: 0, flyY: -220)
            }
            return .handled
        }
        .onKeyPress(.return) {
            if let top = queue.first {
                commitWithFling(task: top, decision: .doToday, flyX: 280)
            }
            return .handled
        }
    }

    private func triageCardBody(task: TaskItem, isTop: Bool, offset: CGSize) -> some View {
        let days = overdueDays(for: task)
        let origFruit = task.list?.kind.fruit
        let origMD = TimeZoneHelper.ymd(of: task.effectiveISO, in: timeZone).map { String($0.suffix(5)) }

        return ZStack {
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .fill(palette.card)
                .overlay(
                    LinearGradient(
                        colors: [palette.fruitTone(.lemon).opacity(palette.isDark ? 0.65 : 0.85), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(palette.lineStrong, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if let fk = origFruit {
                        FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, palette: palette)
                    } else {
                        PlainRingOrStampView(size: 14, isDone: false, customColorHex: task.list?.color, palette: palette)
                    }
                    Text(task.list?.shortName ?? "收集箱")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)

                    if task.priority >= 2 {
                        Text("紧急")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 0.5)
                            .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 3))
                    } else if task.priority == 1 {
                        Text("重要")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(palette.priorityImportantInk)
                    }

                    Spacer()

                    if let md = origMD {
                        Text("原定 \(md)")
                            .font(.system(size: 9, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.inkFaint)
                    }
                    LemonAcidityDotsBadge(overdueDays: days, palette: palette)
                    Text("逾期 \(days) 天")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.fruitTone(.lemon), in: Capsule())
                }

                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(2)

                    if task.subtasks.total > 0 {
                        MiniSubtaskSkewerBadge(
                            done: task.subtasks.done,
                            total: task.subtasks.total,
                            fruit: origFruit ?? .tanghulu,
                            maxBerries: 3,
                            palette: palette
                        )
                    }
                }

                if !task.notes.isEmpty {
                    Text(task.notes)
                        .font(.system(size: 10))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                } else if !task.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(task.tags.prefix(3)) { tg in
                            Text("#\(tg.name)")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 1)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 3.5))
                        }
                    }
                }
            }
            .padding(11)

            // 四向甩卡双框金石篆印提示
            if isTop, let intent = activeGestureIntent(for: offset, canSomeday: task.recur == nil) {
                let dist = max(abs(offset.width), abs(offset.height))
                Text(intent.label)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(intent.color)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(palette.cardRaised.opacity(0.96), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(intent.color, lineWidth: 1.8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5)
                            .strokeBorder(intent.color.opacity(0.45), lineWidth: 0.8)
                            .padding(2.2)
                    )
                    .rotationEffect(.degrees(offset.width >= 0 ? -9 : 9))
                    .scaleEffect(crossedThreshold ? 1.06 : 0.96)
                    .opacity(min(1.0, Double(dist - 18) / 36.0))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 104)
        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.08), radius: 5, y: 2)
    }

    private func triageActionButton(
        key: String,
        title: String,
        icon: String,
        tint: Color,
        bg: Color,
        stroke: Color,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let hov = (hoveredBtnKey == key && !isDisabled)
        return Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(isDisabled ? palette.inkFaint : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background((isDisabled ? palette.wellBg : bg).opacity(hov ? 1.0 : 0.90), in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    .strokeBorder(isDisabled ? palette.line : (hov ? tint.opacity(0.75) : stroke), lineWidth: hov ? 1.15 : 0.9)
            )
            .opacity(isDisabled ? 0.52 : 1.0)
        }
        .buttonStyle(OrchardPressScaleStyle())
        .disabled(isDisabled)
        .onHover { h in
            if h { hoveredBtnKey = key } else if hoveredBtnKey == key { hoveredBtnKey = nil }
        }
    }
}
