import Foundation
import GuoQianDeskCore
import SwiftUI

/// 3D 景深扑克甩卡「清酸台」（Overdue Triage Deck）：
/// - 前 3 张非循环逾期柠檬任务以三维透视景深近大远小叠放；
/// - 鼠标按住顶卡向右甩动亮出朱砂大印「今日立办」、向左甩动亮出琥珀大印「顺延明日」飞出画面；
/// - 底部同时配备四枚一键金石动作钮（顺延明日 / 暂缓搁置 / 今日立办 / 当场划毕），全程入撤销栈。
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

    private func commitWithFling(task: TaskItem, decision: WorkspaceCoordinator.TriageDecision, flyX: CGFloat) {
        guard !isFlyingOut else { return }
        HapticsEngine.stamp()
        if reduceMotion {
            dragOffset = .zero
            onDecide(task, decision)
            return
        }
        isFlyingOut = true
        withAnimation(.easeIn(duration: 0.17)) {
            dragOffset = CGSize(width: flyX, height: -18)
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

    public var body: some View {
        VStack(spacing: 10) {
            // 顶部标题栏
            HStack {
                HStack(spacing: 5) {
                    FruitEmblemCanvas(kind: .lemon, size: 17, mode: .flat, solo: true, palette: palette)
                    Text("清酸台 · 积压柠檬分拣")
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    Text("剩 \(queue.count) 颗")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.fruitTone(.lemon), in: Capsule())
                }
                Spacer()
                Button {
                    HapticsEngine.tick()
                    onClose()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(palette.inkFaint)
                        .frame(width: 20, height: 20)
                        .background(palette.trayBg, in: Circle())
                }
                .buttonStyle(.plain)
            }

            if let topTask = queue.first {
                // 3D 扑克景深三层叠卡舞台
                ZStack {
                    ForEach(Array(queue.prefix(3).enumerated().reversed()), id: \.element.id) { idx, item in
                        let isTop = (idx == 0)
                        let depthScale: CGFloat = 1.0 - CGFloat(idx) * 0.055
                        let depthY: CGFloat = CGFloat(idx) * 9.5
                        let activeDX: CGFloat = isTop ? dragOffset.width : 0
                        let activeDY: CGFloat = isTop ? dragOffset.height * 0.35 : 0
                        let rotDeg: Double = isTop ? Double(dragOffset.width / 11.0) : 0

                        triageCardBody(task: item, isTop: isTop, dragX: activeDX)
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
                                    }
                                    .onEnded { g in
                                        guard !isFlyingOut else { return }
                                        if g.translation.width > 56 {
                                            commitWithFling(task: item, decision: .doToday, flyX: 300)
                                        } else if g.translation.width < -56 {
                                            commitWithFling(task: item, decision: .deferTomorrow, flyX: -300)
                                        } else {
                                            withAnimation(.spring(response: 0.26, dampingFraction: 0.82)) {
                                                dragOffset = .zero
                                            }
                                        }
                                    } : nil
                            )
                    }
                }
                .frame(height: isCompactStage ? 102 : 122)
                .padding(.bottom, isCompactStage ? 2 : 4)

                Text("← 左键/左甩顺延明日  ·  右键/右甩今日立办 →  (Esc 收起)")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)

                // 四枚一键分拣动作钮
                HStack(spacing: 6) {
                    triageActionButton(
                        title: "顺延明日",
                        icon: "sunrise",
                        tint: palette.fruitCat(.bread),
                        bg: palette.fruitTone(.bread)
                    ) {
                        commitWithFling(task: topTask, decision: .deferTomorrow, flyX: -280)
                    }

                    triageActionButton(
                        title: "暂缓搁置",
                        icon: "tray.and.arrow.down",
                        tint: palette.inkSoft,
                        bg: palette.trayBg
                    ) {
                        commitWithFling(task: topTask, decision: .moveToSomeday, flyX: -220)
                    }

                    triageActionButton(
                        title: "今日立办",
                        icon: "flame",
                        tint: palette.onBrand,
                        bg: palette.brand
                    ) {
                        commitWithFling(task: topTask, decision: .doToday, flyX: 280)
                    }

                    triageActionButton(
                        title: "当场划毕",
                        icon: "checkmark.seal",
                        tint: palette.fruitCat(.tennis),
                        bg: palette.fruitTone(.tennis)
                    ) {
                        commitWithFling(task: topTask, decision: .completeNow, flyX: 240)
                    }
                }
            }
        }
        .padding(isCompactStage ? 10 : 12)
        .background(palette.cardRaised.opacity(0.97), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 1.2)
        )
        .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.16), radius: 14, y: 6)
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
        .onKeyPress(.return) {
            if let top = queue.first {
                commitWithFling(task: top, decision: .completeNow, flyX: 240)
            }
            return .handled
        }
    }

    private func triageCardBody(task: TaskItem, isTop: Bool, dragX: CGFloat) -> some View {
        let days = overdueDays(for: task)
        let origFruit = task.list?.kind.fruit

        return ZStack {
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .fill(palette.card)
                .overlay(
                    LinearGradient(
                        colors: [palette.fruitFill(.lemon).opacity(0.16), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(palette.lineStrong, lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    if let fk = origFruit {
                        FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, palette: palette)
                    } else {
                        PlainRingOrStampView(size: 14, isDone: false, customColorHex: task.list?.color, palette: palette)
                    }
                    Text(task.list?.shortName ?? "收集箱")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)

                    Spacer()

                    LemonAcidityDotsBadge(overdueDays: days, palette: palette)
                    Text("积压 \(days) 天")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.fruitCat(.lemon))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(palette.fruitTone(.lemon), in: Capsule())
                }

                Text(task.title)
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(2)

                if !task.notes.isEmpty {
                    Text(task.notes)
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }
            }
            .padding(11)

            // 左右甩卡动态盖印提示
            if isTop && abs(dragX) > 22 {
                let isRight = dragX > 0
                Text(isRight ? "今日立办" : "顺延明日")
                    .font(.system(size: 13, weight: .bold, design: .serif))
                    .foregroundStyle(isRight ? palette.brand : palette.fruitCat(.bread))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(palette.card.opacity(0.94), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .strokeBorder(isRight ? palette.brand : palette.fruitCat(.bread), lineWidth: 1.8)
                    )
                    .rotationEffect(.degrees(isRight ? -12 : 12))
                    .opacity(min(1.0, Double(abs(dragX) - 18) / 42.0))
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 102)
        .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.08), radius: 5, y: 2)
    }

    private func triageActionButton(
        title: String,
        icon: String,
        tint: Color,
        bg: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 5.5)
            .background(bg, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
