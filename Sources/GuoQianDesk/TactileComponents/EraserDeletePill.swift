import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 01：「抹去」朱砂软胶橡皮擦掉屑擦除胶囊。
/// - 向右拖动带 3D 倒角高光的软胶橡皮块（或单击/双击橡皮滑块一键自动擦过），橡皮前缘实时擦掉黑色墨字；
/// - 擦除路径动态剥落微小橡皮屑粒子（系统开启「减弱动态效果」时自动省略粒子循环）；
/// - 完整支持键盘与 VoiceOver 读屏无障碍动作触发。
public struct EraserDeletePill: View {
    public var label: String
    public var doneLabel: String
    public var knobLabel: String
    public let palette: OrchardPalette
    public var height: CGFloat = 34
    public var onErased: () -> Void

    public struct CrumbParticle: Identifiable {
        public let id = UUID()
        public var x: CGFloat
        public var y: CGFloat
        public var vx: CGFloat
        public var vy: CGFloat
        public var size: CGFloat
        public var rotation: Double
        public var life: Double
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var dragProgress: CGFloat = 0
    @ViewState private var isCommitted: Bool = false
    @ViewState private var crumbs: [CrumbParticle] = []
    @ViewState private var lastCrumbStepAt: Date? = nil
    @ViewState private var lastTickStep: Int = 0

    public init(
        label: String = "向右滑动或点击 · 收起已完成任务",
        doneLabel: String = "已收起已完成项",
        knobLabel: String = "收起",
        palette: OrchardPalette,
        height: CGFloat = 34,
        onErased: @escaping () -> Void
    ) {
        self.label = label
        self.doneLabel = doneLabel
        self.knobLabel = knobLabel
        self.palette = palette
        self.height = height
        self.onErased = onErased
    }

    private let knobWidth: CGFloat = 46

    public var body: some View {
        GeometryReader { geo in
            let trackWidth = max(120, geo.size.width)
            let travel = max(1, trackWidth - knobWidth - 8)
            let currentX = 4 + dragProgress * travel

            ZStack(alignment: .leading) {
                // 1. 宣纸微凹轨道槽
                Capsule()
                    .fill(palette.recessedTop)
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.lineStrong.opacity(0.8), lineWidth: 1)
                    )

                // 2. 待被擦除的墨字
                if !isCommitted {
                    Text(label)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                        .frame(maxWidth: .infinity)
                        .padding(.leading, knobWidth * 0.65)
                        .padding(.trailing, 10)
                        .mask(
                            HStack(spacing: 0) {
                                Color.clear
                                    .frame(width: min(trackWidth, currentX + knobWidth * 0.72))
                                Color.black
                            }
                        )
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                        Text(doneLabel)
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.brand)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }

                // 3. 散落的软胶橡皮屑微粒子层（单 TimelineView 60fps 真实 dt 推进，根绝并发 Task 竞争）
                if !crumbs.isEmpty && !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                        Canvas { (ctx: inout GraphicsContext, _: CGSize) in
                            let pink = palette.eraserBodyTop
                            let deepPink = palette.eraserBodyBottom
                            for (i, c) in crumbs.enumerated() {
                                var sub = ctx
                                sub.opacity = max(0, c.life)
                                sub.translateBy(x: c.x, y: c.y)
                                sub.rotate(by: .degrees(c.rotation))
                                let rect = CGRect(x: -c.size / 2, y: -c.size * 0.35, width: c.size, height: c.size * 0.7)
                                sub.fill(
                                    Path(roundedRect: rect, cornerRadius: 1.2),
                                    with: .color(i.isMultiple(of: 2) ? pink : deepPink)
                                )
                            }
                        }
                        .onChange(of: tl.date) { _, now in
                            stepCrumbs(now: now)
                        }
                    }
                    .allowsHitTesting(false)
                }

                // 4. 3D 倒角软胶橡皮块（支持拖动与点击一键自动擦过）
                if !isCommitted {
                    EraserBlockKnob(title: knobLabel, width: knobWidth, height: height - 8, palette: palette)
                        .offset(x: currentX, y: 0)
                        .gesture(
                            DragGesture(minimumDistance: 2)
                                .onChanged { value in
                                    let p = min(1, max(0, value.translation.width / travel))
                                    if !reduceMotion && p > dragProgress + 0.025 {
                                        spawnCrumbs(atX: currentX + knobWidth * 0.8, midY: height * 0.56)
                                    }
                                    dragProgress = p
                                    let step = Int(p * 10)
                                    if step != lastTickStep {
                                        lastTickStep = step
                                        HapticsEngine.tick()
                                    }
                                }
                                .onEnded { _ in
                                    if dragProgress >= 0.78 {
                                        commitErase(travel: travel)
                                    } else {
                                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.78)) {
                                            dragProgress = 0
                                        }
                                    }
                                }
                        )
                        .onTapGesture {
                            autoPlayErase(travel: travel)
                        }
                        .help("向右拖动或直接点击滑块即可执行")
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                autoPlayErase(travel: travel)
            }
        }
        .frame(height: height)
    }

    private func spawnCrumbs(atX x: CGFloat, midY: CGFloat) {
        guard !reduceMotion else { return }
        let added = (0..<3).map { _ in
            CrumbParticle(
                x: x + CGFloat.random(in: -5...4),
                y: midY + CGFloat.random(in: -6...6),
                vx: CGFloat.random(in: -14...8),
                vy: CGFloat.random(in: 8...22),
                size: CGFloat.random(in: 2.6...4.6),
                rotation: Double.random(in: -45...45),
                life: 1.0
            )
        }
        crumbs.append(contentsOf: added)
        if crumbs.count > 24 {
            crumbs.removeFirst(crumbs.count - 24)
        }
        if lastCrumbStepAt == nil {
            lastCrumbStepAt = Date()
        }
    }

    private func stepCrumbs(now: Date) {
        let dt = min(0.05, max(0.004, now.timeIntervalSince(lastCrumbStepAt ?? now)))
        lastCrumbStepAt = now
        for idx in crumbs.indices {
            crumbs[idx].x += crumbs[idx].vx * CGFloat(dt) * 1.15
            crumbs[idx].y = min(height - 5, crumbs[idx].y + crumbs[idx].vy * CGFloat(dt) * 1.15)
            crumbs[idx].vy *= CGFloat(Foundation.pow(0.82, dt * 22.0))
            crumbs[idx].life -= dt * 2.8
        }
        crumbs.removeAll { $0.life <= 0 }
        if crumbs.isEmpty {
            lastCrumbStepAt = nil
        }
    }

    private func autoPlayErase(travel: CGFloat) {
        guard !isCommitted else { return }
        if reduceMotion {
            commitErase(travel: travel)
            return
        }
        Task { @MainActor in
            for step in 1...7 {
                dragProgress = CGFloat(step) / 7.0
                spawnCrumbs(atX: 4 + dragProgress * travel + knobWidth * 0.6, midY: height * 0.55)
                if step.isMultiple(of: 2) { HapticsEngine.tick() }
                try? await Task.sleep(nanoseconds: 32_000_000)
            }
            commitErase(travel: travel)
        }
    }

    private func commitErase(travel: CGFloat) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.82)) {
            dragProgress = 1.0
            isCommitted = true
        }
        HapticsEngine.snap()
        spawnCrumbs(atX: 4 + travel, midY: height * 0.55)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: reduceMotion ? 120_000_000 : 320_000_000)
            onErased()
            try? await Task.sleep(nanoseconds: 320_000_000)
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                isCommitted = false
                dragProgress = 0
                crumbs.removeAll()
            }
        }
    }
}

private struct EraserBlockKnob: View {
    let title: String
    let width: CGFloat
    let height: CGFloat
    let palette: OrchardPalette

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(palette.eraserBodyBottom.opacity(0.85))
                .offset(y: 1.8)

            HStack(spacing: 0) {
                UnevenRoundedRectangle(
                    topLeadingRadius: 7,
                    bottomLeadingRadius: 7,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0
                )
                .fill(Color(hex: "#FAF4E8"))
                .frame(width: width * 0.32)

                UnevenRoundedRectangle(
                    topLeadingRadius: 0,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 7,
                    topTrailingRadius: 7
                )
                .fill(
                    LinearGradient(
                        colors: [palette.eraserBodyTop, palette.eraserBodyBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.9)
            )

            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(palette.eraserInk)
                .offset(x: width * 0.14)
        }
        .frame(width: width, height: height)
        .shadow(color: Color.black.opacity(0.18), radius: 3, x: 1, y: 2)
    }
}
