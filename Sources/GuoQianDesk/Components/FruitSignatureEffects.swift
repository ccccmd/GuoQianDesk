import GuoQianDeskCore
import SwiftUI

/// 四果招牌物理交互小件集（1:1 对齐 `FruitBits.tsx`、`AGENTS.md` 与四果招牌交互规范，纯矢量零 Emoji）：
/// 1. `FlyingFruitArcOverlay`：任务完成瞬间果子沿抛物线飞入顶部竹签签尾（支持系统「减弱动态效果」自动降级）；
/// 2. `BreadToastRackBadge`：面包日常任务连击吐司片架（满 7 片散开扇形）；
/// 3. `TennisRallyBadge`：网球循环任务「连打 N 回合」小球（≥10 带残影）；
/// 4. `MiniSubtaskSkewerBadge`：子任务迷你竹签串进度（竹签只穿果子那一段，分数接在签尖后，绝不给果子或分数垫面板色胶囊底，严守 `AGENTS.md`）；
/// 5. `TodayClearedSealOverlay`：今日待办全部清零时落下的朱砂方篆印「今日收签」。
public struct FlyingFruitArcOverlay: View {
    public let event: WorkspaceCoordinator.FlyingFruitEvent
    public let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var t: CGFloat = 0

    public var body: some View {
        if !reduceMotion {
            GeometryReader { geo in
                let start = CGPoint(
                    x: geo.size.width * CGFloat(event.startNormX),
                    y: geo.size.height * CGFloat(event.startNormY)
                )
                let end = CGPoint(
                    x: geo.size.width * CGFloat(event.endNormX),
                    y: geo.size.height * CGFloat(event.endNormY)
                )
                let ctrl = CGPoint(
                    x: start.x + (end.x - start.x) * 0.46,
                    y: max(10, min(start.y, end.y) - 48)
                )

                // 二阶贝塞尔抛物弧线采样（真实勾选钮中心 -> 竹签下一空槽中心）
                let u = 1 - t
                let px = u * u * start.x + 2 * u * t * ctrl.x + t * t * end.x
                let py = u * u * start.y + 2 * u * t * ctrl.y + t * t * end.y

                Group {
                    if let fk = event.fruit {
                        FruitEmblemCanvas(kind: fk, size: 20, mode: .flat, solo: true, palette: palette)
                    } else {
                        PlainRingOrStampView(size: 18, isDone: true, customColorHex: event.colorHex, palette: palette)
                    }
                }
                .scaleEffect(1.0 + 0.16 * sin(.pi * t))
                .rotationEffect(.degrees(Double(t) * 18))
                .shadow(color: Color.black.opacity(palette.isDark ? 0.35 : 0.16), radius: 5, y: 2)
                .position(x: px, y: py)
                .opacity(t < 0.98 ? 1 : 0)
                .onAppear {
                    t = 0
                    withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.34)) {
                        t = 1
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

public struct MiniSubtaskSkewerBadge: View {
    public let done: Int
    public let total: Int
    public var fruit: FruitKind = .tanghulu
    public var maxBerries: Int = 5
    public let palette: OrchardPalette

    public init(done: Int, total: Int, fruit: FruitKind = .tanghulu, maxBerries: Int = 5, palette: OrchardPalette) {
        self.done = done
        self.total = total
        self.fruit = fruit
        self.maxBerries = maxBerries
        self.palette = palette
    }

    public var body: some View {
        let count = min(total, max(1, maxBerries))
        // 严守 `AGENTS.md`：迷你签的竹签只穿果子那一段，分数接在签尖后面，果子不透明盖在签上，不套粉色/面板色外底胶囊！
        HStack(spacing: 3.5) {
            ZStack {
                Capsule()
                    .fill(palette.stickCore)
                    .frame(width: CGFloat(count) * 9.5 + 4, height: 1.8)
                HStack(spacing: 2) {
                    ForEach(0..<count, id: \.self) { idx in
                        let isLit = idx < done
                        Circle()
                            .fill(isLit ? palette.fruitFill(fruit) : palette.fruitLineFill(fruit))
                            .overlay(
                                Circle().strokeBorder(
                                    isLit ? (palette.isDark ? palette.fruitDeep(fruit) : palette.fruitLine) : palette.fruitCat(fruit),
                                    lineWidth: 1.2
                                )
                            )
                            .frame(width: 7.5, height: 7.5)
                    }
                }
            }
            Text("\(done)/\(total)")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.inkSoft)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 2)
    }
}

public struct BreadToastRackBadge: View {
    public let streak: Int
    public let palette: OrchardPalette

    public var body: some View {
        let shown = min(max(1, streak), 7)
        let baked = streak >= 7
        HStack(spacing: 1.5) {
            ForEach(0..<shown, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(palette.fruitFill(.bread))
                    .overlay(
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .strokeBorder(palette.fruitDeep(.bread), lineWidth: 0.8)
                    )
                    .frame(width: 5.5, height: 8.5)
                    .rotationEffect(.degrees(baked ? Double(idx - 3) * 2.4 : 0))
            }
            if streak > 7 {
                Text("+\(streak - 7)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.fruitCat(.bread))
            }
        }
        .help("连续完成 \(streak) 天")
    }
}

public struct TennisRallyBadge: View {
    public let streak: Int
    public let palette: OrchardPalette

    public var body: some View {
        HStack(spacing: 3) {
            ZStack {
                if streak >= 10 {
                    Circle()
                        .fill(palette.fruitFill(.tennis).opacity(0.28))
                        .frame(width: 9, height: 9)
                        .offset(x: -4)
                }
                FruitEmblemCanvas(kind: .tennis, size: 11, mode: .flat, tiny: true, palette: palette)
            }
            Text("×\(streak)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(palette.fruitCat(.tennis))
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(palette.fruitTone(.tennis).opacity(0.65), in: Capsule())
        .help("连续完成 \(streak) 次")
    }
}

/// 今日待办全部完成时盖下的朱砂泥金双框方篆印「岁岁常欢」（生辰特制版）
public struct TodayClearedSealOverlay: View {
    public var isFestiveBirthday: Bool = true
    public let palette: OrchardPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var stamped: Bool = false

    public init(isFestiveBirthday: Bool = true, palette: OrchardPalette) {
        self.isFestiveBirthday = isFestiveBirthday
        self.palette = palette
    }

    public var body: some View {
        VStack(spacing: 2) {
            Text(isFestiveBirthday ? "岁岁" : "全部")
            Text(isFestiveBirthday ? "常欢" : "完成")
        }
        .font(.system(size: 14, weight: .bold, design: .serif))
        .foregroundStyle(Color(hex: "#FFF8EA"))
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            LinearGradient(
                colors: [Color(hex: "#C42B21"), Color(hex: "#981B14")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color(hex: "#F5CF76"), lineWidth: 2.0)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color(hex: "#FFF4D9").opacity(0.65), lineWidth: 0.9)
                .padding(2.5)
        )
        .rotationEffect(.degrees(-6))
        .scaleEffect(stamped ? 1.0 : (reduceMotion ? 1.0 : 1.52))
        .opacity(stamped ? 1.0 : 0.0)
        .shadow(color: palette.brand.opacity(0.32), radius: 12, y: 5)
        .onAppear {
            HapticsEngine.stamp()
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.15)) {
                    stamped = true
                }
            } else {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.76)) {
                    stamped = true
                }
            }
        }
    }
}

// MARK: - 「毛笔飞白划销」与四果专属物理粒子爆发（v2.1.0 视觉冲击力核心）

/// 第一拍（`0 – 200ms`）：起笔顿锋、收笔分叉飞白的锥度浓墨毛笔划销笔迹
public struct CalligraphicBrushSlashOverlay: View {
    public let startedAt: Date?
    public let inkColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(startedAt: Date?, inkColor: Color) {
        self.startedAt = startedAt
        self.inkColor = inkColor
    }

    public var body: some View {
        if let start = startedAt, !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                let elapsed = tl.date.timeIntervalSince(start)
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    guard elapsed >= 0 && elapsed <= 0.48 else { return }
                    let sweep = min(1.0, max(0.0, elapsed / 0.17))
                    let fade = elapsed > 0.30 ? max(0.0, 1.0 - (elapsed - 0.30) / 0.18) : 1.0
                    let x0: CGFloat = 0
                    let x1: CGFloat = max(12, size.width * CGFloat(sweep))
                    let midY = size.height * 0.52

                    // 起笔顿锋墨肚 -> 收笔锥度浓墨主干
                    var stroke = Path()
                    stroke.move(to: CGPoint(x: x0, y: midY + 0.6))
                    stroke.addQuadCurve(
                        to: CGPoint(x: x1, y: midY - 0.8),
                        control: CGPoint(x: (x0 + x1) * 0.46, y: midY - 1.8)
                    )
                    ctx.stroke(
                        stroke,
                        with: .color(inkColor.opacity(0.86 * fade)),
                        style: StrokeStyle(lineWidth: 2.35, lineCap: .round)
                    )

                    // 起笔顿笔浓墨点
                    let nibRect = CGRect(x: x0 - 1.2, y: midY - 1.8, width: 4.2, height: 3.4)
                    ctx.fill(Path(ellipseIn: nibRect), with: .color(inkColor.opacity(0.88 * fade)))

                    // 收笔三缕干笔飞白丝
                    if sweep > 0.45 {
                        for b in 0..<3 {
                            let offset = CGFloat(b - 1) * 1.45
                            let tailStart = max(x0, x1 - 24 * CGFloat(sweep))
                            var bristle = Path()
                            bristle.move(to: CGPoint(x: tailStart, y: midY - 0.5 + offset * 0.5))
                            bristle.addLine(to: CGPoint(x: x1 + CGFloat(3 - b) * 2.2, y: midY - 1.0 + offset))
                            ctx.stroke(
                                bristle,
                                with: .color(inkColor.opacity((0.55 - Double(b) * 0.12) * fade)),
                                style: StrokeStyle(lineWidth: 0.75, lineCap: .round)
                            )
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// 第二拍（`0 – 620ms`）：四果专属高燃物理粒子名场面
/// - 糖葫芦：8 枚红白半透明冰糖菱形碎晶旋转抛射；
/// - 网球：行底 3% 球场中线 + 4 层荧光黄绿彗星残影高弧抽射 + 落点双椭圆冲击波连跳；
/// - 面包：刚出炉焦糖暖金内发光环 + 双股上升 S 形麦香暖金蒸汽；
/// - 柠檬：5 滴鲜榨金汁飞溅坠落，在行卡底沿摔成左右弹开的水珠；
/// - 无果素圈：四道浓墨方印震波细线（绝不用朱砂圆，严守 `AGENTS.md`）。
public struct FourFruitCompletionBurstOverlay: View {
    public let startedAt: Date?
    public let fruit: FruitKind?
    public let isOverdueLemon: Bool
    public let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        startedAt: Date?,
        fruit: FruitKind?,
        isOverdueLemon: Bool,
        palette: OrchardPalette
    ) {
        self.startedAt = startedAt
        self.fruit = fruit
        self.isOverdueLemon = isOverdueLemon
        self.palette = palette
    }

    public var body: some View {
        if let start = startedAt, !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                let elapsed = tl.date.timeIntervalSince(start)
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    guard elapsed >= 0 && elapsed <= 0.64 else { return }
                    let t = min(1.0, max(0.0, elapsed / 0.60))
                    let effectiveFruit: FruitKind? = isOverdueLemon ? .lemon : fruit

                    switch effectiveFruit {
                    case .tanghulu:
                        drawTanghuluSugarCrystals(ctx: &ctx, size: size, t: t)
                    case .tennis:
                        drawTennisCometRally(ctx: &ctx, size: size, t: t)
                    case .bread:
                        drawBreadGoldenSteam(ctx: &ctx, size: size, t: t)
                    case .lemon:
                        drawLemonJuiceSplash(ctx: &ctx, size: size, t: t)
                    case .none:
                        drawInkStampShockLines(ctx: &ctx, size: size, t: t)
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func drawTanghuluSugarCrystals(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let origin = CGPoint(x: 19, y: size.height * 0.5)
        let fade = 1.0 - Foundation.pow(t, 1.5)
        for i in 0..<8 {
            let angle = -1.25 + Double(i) * 0.36
            let speed = 34.0 + Double(i % 3) * 16.0
            let dx = CGFloat(Foundation.cos(angle) * speed * t)
            let dy = CGFloat(Foundation.sin(angle) * speed * t + 48.0 * t * t)
            let cx = origin.x + dx
            let cy = origin.y + dy
            let rot = angle + t * (i.isMultiple(of: 2) ? 4.2 : -3.8)
            let r: CGFloat = (i.isMultiple(of: 2) ? 3.8 : 2.8) * CGFloat(1.0 - t * 0.35)

            var diamond = Path()
            for k in 0..<4 {
                let a = rot + Double(k) * (.pi * 0.5)
                let rad = k.isMultiple(of: 2) ? r * 1.35 : r * 0.78
                let pt = CGPoint(x: cx + CGFloat(Foundation.cos(a)) * rad, y: cy + CGFloat(Foundation.sin(a)) * rad)
                if k == 0 { diamond.move(to: pt) } else { diamond.addLine(to: pt) }
            }
            diamond.closeSubpath()

            let shardColor = i.isMultiple(of: 2)
                ? palette.fruitFill(.tanghulu).opacity(0.82 * fade)
                : Color(hex: "#FFF8EE").opacity(0.92 * fade)
            ctx.fill(diamond, with: .color(shardColor))
            ctx.stroke(diamond, with: .color(palette.fruitCat(.tanghulu).opacity(0.55 * fade)), lineWidth: 0.6)
        }
    }

    private func drawTennisCometRally(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let fade = 1.0 - max(0.0, (t - 0.66) / 0.34)
        // 收敛在勾选钮右侧 48pt 局部半径内完成双弹跳，不横穿整行文字以免与毛笔飞白抢戏
        func ballPos(at u: Double) -> CGPoint {
            let clamped = min(1.0, max(0.0, u))
            let startX: CGFloat = 19
            let endX: CGFloat = min(68, max(44, size.width * 0.24))
            let x = startX + (endX - startX) * CGFloat(clamped)
            let floorY = size.height - 5
            let y: CGFloat
            if clamped < 0.66 {
                let p = clamped / 0.66
                y = floorY - CGFloat(Foundation.sin(p * .pi)) * (size.height * 0.56)
            } else {
                let p = (clamped - 0.66) / 0.34
                y = floorY - CGFloat(Foundation.sin(p * .pi)) * (size.height * 0.24)
            }
            return CGPoint(x: x, y: y)
        }

        for trail in (1...3).reversed() {
            let lag = t - Double(trail) * 0.032
            guard lag > 0 else { continue }
            let pt = ballPos(at: lag)
            let r = CGFloat(3.8 - Double(trail) * 0.6)
            let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            ctx.fill(
                Path(ellipseIn: rect),
                with: .color(palette.fruitFill(.tennis).opacity((0.42 - Double(trail) * 0.10) * fade))
            )
        }

        let head = ballPos(at: t)
        let ballR: CGFloat = 4.0
        let ballRect = CGRect(x: head.x - ballR, y: head.y - ballR, width: ballR * 2, height: ballR * 2)
        ctx.fill(Path(ellipseIn: ballRect), with: .color(palette.fruitFill(.tennis).opacity(fade)))
        ctx.stroke(Path(ellipseIn: ballRect), with: .color(palette.fruitCat(.tennis).opacity(fade)), lineWidth: 0.9)

        if t >= 0.63 {
            let bt = min(1.0, (t - 0.63) / 0.37)
            let bx = 19 + (min(68, max(44, size.width * 0.24)) - 19) * 0.66
            let by = size.height - 4
            let rw = CGFloat(4 + bt * 12)
            let rh = CGFloat(2.0 + bt * 4.5)
            let ripple = CGRect(x: bx - rw, y: by - rh * 0.5, width: rw * 2, height: rh)
            ctx.stroke(
                Path(ellipseIn: ripple),
                with: .color(palette.fruitFill(.tennis).opacity((1.0 - bt) * 0.72)),
                lineWidth: 1.0
            )
        }
    }

    private func drawBreadGoldenSteam(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let glowAlpha = Foundation.sin(min(1.0, t) * .pi) * 0.42
        let insetRect = CGRect(origin: .zero, size: size).insetBy(dx: 1.2, dy: 1.2)
        ctx.stroke(
            Path(roundedRect: insetRect, cornerRadius: OrchardRadius.s),
            with: .color(Color(hex: "#E5A54B").opacity(glowAlpha)),
            lineWidth: 1.8
        )

        let steamFade = 1.0 - Foundation.pow(t, 1.4)
        for s in 0..<2 {
            let baseX: CGFloat = 22 + CGFloat(s) * 14
            let rise = CGFloat(t * 22.0)
            let baseY: CGFloat = size.height * 0.55 - rise
            var wisp = Path()
            wisp.move(to: CGPoint(x: baseX, y: baseY + 8))
            wisp.addCurve(
                to: CGPoint(x: baseX + (s == 0 ? -2 : 3), y: baseY - 10),
                control1: CGPoint(x: baseX - 6, y: baseY + 2),
                control2: CGPoint(x: baseX + 6, y: baseY - 4)
            )
            ctx.stroke(
                wisp,
                with: .color(Color(hex: "#E3A857").opacity(0.62 * steamFade)),
                style: StrokeStyle(lineWidth: 1.8, lineCap: .round)
            )
        }
    }

    private func drawLemonJuiceSplash(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let origin = CGPoint(x: 19, y: size.height * 0.52)
        let floorY = size.height - 2.5
        let juiceColor = palette.fruitFill(.lemon)
        let rimColor = palette.fruitCat(.lemon)

        for i in 0..<5 {
            let vx = Double(i - 2) * 13.0 + (i.isMultiple(of: 2) ? 3.0 : -2.5)
            let impactT = 0.52 + Double(i % 2) * 0.08
            if t <= impactT {
                let u = t / impactT
                let px = origin.x + CGFloat(vx * u)
                let py = origin.y + (floorY - origin.y) * CGFloat(u * u)
                var drop = Path()
                drop.move(to: CGPoint(x: px, y: py - 3.6))
                drop.addQuadCurve(to: CGPoint(x: px, y: py + 2.6), control: CGPoint(x: px + 3.0, y: py + 0.8))
                drop.addQuadCurve(to: CGPoint(x: px, y: py - 3.6), control: CGPoint(x: px - 3.0, y: py + 0.8))
                ctx.fill(drop, with: .color(juiceColor.opacity(0.92)))
                ctx.stroke(drop, with: .color(rimColor.opacity(0.55)), lineWidth: 0.6)
            } else {
                // 触底摔成向左右弹开的两颗小水珠
                let bt = min(1.0, (t - impactT) / max(0.01, 1.0 - impactT))
                let hitX = origin.x + CGFloat(vx)
                let fade = 1.0 - bt
                for dir in [-1.0, 1.0] {
                    let sx = hitX + CGFloat(dir * 9.0 * bt)
                    let sy = floorY - CGFloat(Foundation.sin(bt * .pi) * 6.5)
                    let r: CGFloat = 1.8 * CGFloat(1.0 - bt * 0.4)
                    let bead = CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: bead), with: .color(juiceColor.opacity(0.88 * fade)))
                }
            }
        }
    }

    private func drawInkStampShockLines(ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let origin = CGPoint(x: 19, y: size.height * 0.5)
        let fade = 1.0 - t
        for k in 0..<4 {
            let ang = (.pi * 0.25) + Double(k) * (.pi * 0.5)
            let r0 = CGFloat(8.0 + t * 8.0)
            let r1 = CGFloat(12.0 + t * 14.0)
            var ray = Path()
            ray.move(to: CGPoint(x: origin.x + CGFloat(Foundation.cos(ang)) * r0, y: origin.y + CGFloat(Foundation.sin(ang)) * r0))
            ray.addLine(to: CGPoint(x: origin.x + CGFloat(Foundation.cos(ang)) * r1, y: origin.y + CGFloat(Foundation.sin(ang)) * r1))
            ctx.stroke(ray, with: .color(palette.ink.opacity(0.55 * fade)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        }
    }
}

/// 柠檬递进酸度三点标（3天=1滴，7天=2滴，14天+=3滴）
public struct LemonAcidityDotsBadge: View {
    public let overdueDays: Int
    public let palette: OrchardPalette

    public init(overdueDays: Int, palette: OrchardPalette) {
        self.overdueDays = overdueDays
        self.palette = palette
    }

    private var level: Int {
        if overdueDays >= 14 { return 3 }
        if overdueDays >= 7 { return 2 }
        if overdueDays >= 3 { return 1 }
        return 0
    }

    public var body: some View {
        if level > 0 {
            HStack(spacing: 2) {
                ForEach(0..<level, id: \.self) { _ in
                    Circle()
                        .fill(palette.fruitFill(.lemon))
                        .overlay(Circle().strokeBorder(palette.fruitCat(.lemon), lineWidth: 0.7))
                        .frame(width: 4.8, height: 4.8)
                }
            }
            .help("已逾期 \(overdueDays) 天，建议优先处理")
        }
    }
}

/// 子任务竹签串全满时在签尖盖下的迷你朱砂「完」字印
public struct SubtaskSkewerClearedSealBadge: View {
    public let palette: OrchardPalette

    public init(palette: OrchardPalette) {
        self.palette = palette
    }

    public var body: some View {
        Text("完")
            .font(.system(size: 8.5, weight: .bold, design: .serif))
            .foregroundStyle(palette.onBrand)
            .frame(width: 14, height: 14)
            .background(palette.brand, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .rotationEffect(.degrees(-8))
            .shadow(color: palette.brand.opacity(0.32), radius: 3, y: 1)
    }
}

// MARK: - v2.3.0 「四果百戏」延续链 `◎●○` 徽标、竖竹签脊线、球场极淡底纹与拔签盖「收」印仪式

/// 严守 `AGENTS.md` 延续链徽标规矩：
/// - 挂在标题后面（`◎●○ 2/3`）：走到第几颗就亮几颗，当前这一颗外加朱砂细圈；
/// - 竹签只穿果子那一段，分数接在签尖后面，不垫面板色胶囊底；
/// - 点击弹出整串延续链浮层，支持直达任一环或在链尾一键续接。
public struct ChainSkewerBadgeView: View {
    public let chain: ChainInfo
    public let currentTask: TaskItem
    public let fruit: FruitKind
    public let palette: OrchardPalette
    public var chainMembersProvider: (() -> [TaskItem])?
    public var onSelectMember: ((TaskItem) -> Void)?
    public var onAppendToTail: ((String) -> Void)?
    public var onUnlink: (() -> Void)?

    @ViewState private var showChainPopover: Bool = false
    @ViewState private var nextTailTitle: String = ""
    @ViewState private var confirmUnlink: Bool = false
    @ViewState private var hoveredMemberID: Int? = nil

    public init(
        chain: ChainInfo,
        currentTask: TaskItem,
        fruit: FruitKind = .tanghulu,
        palette: OrchardPalette,
        chainMembersProvider: (() -> [TaskItem])? = nil,
        onSelectMember: ((TaskItem) -> Void)? = nil,
        onAppendToTail: ((String) -> Void)? = nil,
        onUnlink: (() -> Void)? = nil
    ) {
        self.chain = chain
        self.currentTask = currentTask
        self.fruit = fruit
        self.palette = palette
        self.chainMembersProvider = chainMembersProvider
        self.onSelectMember = onSelectMember
        self.onAppendToTail = onAppendToTail
        self.onUnlink = onUnlink
    }

    public var body: some View {
        let count = min(max(2, chain.total), 5)
        let activeIdx = min(count - 1, max(0, chain.pos - 1))

        Button {
            HapticsEngine.tick()
            showChainPopover.toggle()
        } label: {
            HStack(spacing: 3.5) {
                ZStack {
                    Capsule()
                        .fill(palette.stickCore)
                        .frame(width: CGFloat(count) * 10.5 + 4, height: 1.8)
                    HStack(spacing: 2.5) {
                        ForEach(0..<count, id: \.self) { idx in
                            let reached = idx <= activeIdx
                            let isCurrent = idx == activeIdx
                            ZStack {
                                if isCurrent {
                                    Circle()
                                        .strokeBorder(palette.brand, lineWidth: 1.15)
                                        .frame(width: 10.2, height: 10.2)
                                }
                                Circle()
                                    .fill(reached ? palette.fruitFill(fruit) : palette.fruitLineFill(fruit))
                                    .overlay(
                                        Circle().strokeBorder(
                                            reached
                                                ? (palette.isDark ? palette.fruitDeep(fruit) : palette.fruitLine)
                                                : palette.fruitCat(fruit),
                                            lineWidth: 1.1
                                        )
                                    )
                                    .frame(width: 7.2, height: 7.2)
                            }
                        }
                    }
                }
                Text("\(chain.pos)/\(chain.total)")
                    .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.inkSoft)
            }
            .padding(.horizontal, 2)
        }
        .buttonStyle(.plain)
        .help("顺序任务 第 \(chain.pos)/\(chain.total) 步（点击查看全部或添加下一步）")
        .popover(isPresented: $showChainPopover, arrowEdge: .bottom) {
            chainPopoverBody
        }
    }

    private var chainPopoverBody: some View {
        let members = chainMembersProvider?() ?? [currentTask]
        let tailTask = members.last ?? currentTask
        let isAtTail = (tailTask.realTaskID == currentTask.realTaskID)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("顺序任务 · 共 \(members.count) 步")
                    .font(.system(size: 11.5, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)
                Spacer()
                if let unlink = onUnlink {
                    OrchardButton(
                        confirmUnlink ? "确认取消" : "取消关联",
                        variant: confirmUnlink ? .primaryVermilion : .secondaryPaper,
                        compact: true,
                        palette: palette
                    ) {
                        if !confirmUnlink {
                            confirmUnlink = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmUnlink = false
                            }
                        } else {
                            confirmUnlink = false
                            showChainPopover = false
                            unlink()
                        }
                    }
                }
                OrchardCloseButton(palette: palette) {
                    showChainPopover = false
                }
            }

            OrchardHairline(palette: palette, opacity: 0.75)

            // 左侧一根竖竹签穿起整串，不另画多余轴点（严守 `AGENTS.md`）
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.stickCore)
                    .frame(width: 2.2)
                    .padding(.leading, 8.5)
                    .padding(.vertical, 5)

                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(members.enumerated()), id: \.element.id) { idx, member in
                        let isCur = (member.realTaskID == currentTask.realTaskID)
                        let rowHov = (hoveredMemberID == member.id)
                        Button {
                            showChainPopover = false
                            onSelectMember?(member)
                        } label: {
                            HStack(spacing: 7) {
                                ZStack {
                                    if isCur {
                                        Circle()
                                            .strokeBorder(palette.brand, lineWidth: 1.3)
                                            .frame(width: 19, height: 19)
                                    }
                                    if let fk = member.fruitKind {
                                        FruitEmblemCanvas(
                                            kind: fk,
                                            size: 15,
                                            mode: member.status == .done ? .flat : .line,
                                            solo: true,
                                            tiny: true,
                                            palette: palette
                                        )
                                    } else {
                                        PlainRingOrStampView(
                                            size: 14,
                                            isDone: member.status == .done,
                                            customColorHex: member.list?.color,
                                            palette: palette
                                        )
                                    }
                                }
                                .frame(width: 19, height: 19)

                                Text("\(idx + 1).")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(isCur ? palette.brand : palette.inkFaint)

                                Text(member.title)
                                    .font(.system(size: 11.5, weight: isCur ? .semibold : .regular))
                                    .foregroundStyle(member.status == .done ? palette.inkFaint : palette.ink)
                                    .strikethrough(member.status == .done, color: palette.inkFaint)
                                    .lineLimit(1)

                                Spacer(minLength: 4)
                                if isCur {
                                    Text("当前")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(palette.brand)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1)
                                        .background(palette.brandSoft, in: Capsule())
                                }
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                            .background(
                                rowHov ? palette.cardRaised : Color.clear,
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { h in
                            if h { hoveredMemberID = member.id } else if hoveredMemberID == member.id { hoveredMemberID = nil }
                        }
                    }
                }
            }

            if let appendAction = onAppendToTail {
                OrchardHairline(palette: palette)
                HStack(spacing: 5) {
                    OrchardTextField(
                        isAtTail ? "输入下一步任务…" : "追加在「\(tailTask.title)」之后…",
                        text: $nextTailTitle,
                        compact: true,
                        palette: palette
                    ) {
                        let t = nextTailTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        nextTailTitle = ""
                        appendAction(t)
                    }

                    OrchardButton(
                        isAtTail ? "添加下一步" : "加到最后一步",
                        variant: .primaryVermilion,
                        compact: true,
                        palette: palette
                    ) {
                        let t = nextTailTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        nextTailTitle = ""
                        appendAction(t)
                    }
                    .help("新任务将排在最后一步「\(tailTask.title)」之后")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .frame(width: 264, alignment: .leading)
        .clipped()
        .orchardPopoverChrome(palette: palette)
    }
}

/// 卡片左缘外侧纤细竖竹签脊线（有签头签尾，不挂多余节点，严守 `AGENTS.md`）
public struct VerticalBambooSpineAccessory: View {
    public let palette: OrchardPalette

    public init(palette: OrchardPalette) {
        self.palette = palette
    }

    public var body: some View {
        GeometryReader { _ in
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let x: CGFloat = 2.5
                let topY: CGFloat = 4
                let botY: CGFloat = max(topY + 8, size.height - 5)

                var shaft = Path()
                shaft.move(to: CGPoint(x: x, y: topY))
                shaft.addLine(to: CGPoint(x: x, y: botY - 3))
                ctx.stroke(shaft, with: .color(palette.stickCore), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                var hi = Path()
                hi.move(to: CGPoint(x: x - 0.5, y: topY + 1))
                hi.addLine(to: CGPoint(x: x - 0.5, y: botY - 4))
                ctx.stroke(hi, with: .color(palette.stickLight), style: StrokeStyle(lineWidth: 0.75, lineCap: .round))

                var tip = Path()
                tip.move(to: CGPoint(x: x - 1.2, y: botY - 3.5))
                tip.addLine(to: CGPoint(x: x, y: botY + 1))
                tip.addLine(to: CGPoint(x: x + 1.2, y: botY - 3.5))
                tip.closeSubpath()
                ctx.fill(tip, with: .color(palette.stickDeep))
            }
        }
        .frame(width: 5)
        .allowsHitTesting(false)
    }
}

/// 网球循环卡面极淡球场中网虚线与边弧底纹（`3.5%` 低对比度，不抢墨字）
public struct TennisCourtNetBackdrop: View {
    public let palette: OrchardPalette

    public init(palette: OrchardPalette) {
        self.palette = palette
    }

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let lineColor = palette.fruitCat(.tennis).opacity(palette.isDark ? 0.08 : 0.055)
            let midX = size.width * 0.54
            var net = Path()
            net.move(to: CGPoint(x: midX, y: 3))
            net.addLine(to: CGPoint(x: midX, y: size.height - 3))
            ctx.stroke(net, with: .color(lineColor), style: StrokeStyle(lineWidth: 1.0, dash: [2.5, 2.5]))

            var baseline = Path()
            baseline.move(to: CGPoint(x: 32, y: size.height - 3.5))
            baseline.addLine(to: CGPoint(x: size.width - 12, y: size.height - 3.5))
            ctx.stroke(baseline, with: .color(lineColor.opacity(0.75)), lineWidth: 0.8)
        }
        .allowsHitTesting(false)
    }
}

/// 糖葫芦满串「拔签盖『收』印」1.4s 轻量仪式弹层（单击任意处立即跳过）
public struct TanghuluSealCeremonyOverlay: View {
    public let projectTitle: String
    public let palette: OrchardPalette
    public let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var lifted: Bool = false
    @ViewState private var stamped: Bool = false

    public init(projectTitle: String, palette: OrchardPalette, onDismiss: @escaping () -> Void) {
        self.projectTitle = projectTitle
        self.palette = palette
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack {
            Color.black.opacity(palette.isDark ? 0.34 : 0.14)
                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                .onTapGesture { onDismiss() }

            VStack(spacing: 8) {
                ZStack {
                    ZStack {
                        Capsule()
                            .fill(palette.stickCore)
                            .frame(width: 3.2, height: 74)
                        VStack(spacing: 3) {
                            ForEach(0..<3, id: \.self) { _ in
                                FruitEmblemCanvas(kind: .tanghulu, size: 19, mode: .flat, solo: true, palette: palette)
                            }
                        }
                    }
                    .offset(y: lifted ? -6 : 6)

                    Text("完")
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .foregroundStyle(palette.brand)
                        .frame(width: 34, height: 34)
                        .background(palette.card.opacity(0.97), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(palette.brand, lineWidth: 2.0)
                                .padding(1.2)
                        )
                        .rotationEffect(.degrees(-8))
                        .offset(x: 24, y: 12)
                        .scaleEffect(stamped ? 1.0 : (reduceMotion ? 1.0 : 1.55))
                        .opacity(stamped ? 1.0 : 0.0)
                }
                .frame(height: 80)

                Text("项目全部完成 · 已归档记录")
                    .font(.system(size: 11.5, weight: .bold, design: .serif))
                    .foregroundStyle(palette.brand)

                Text("「\(projectTitle)」")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(width: 228)
            .clipped()
            .background(palette.cardRaised.opacity(0.98), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .strokeBorder(palette.brand.opacity(0.55), lineWidth: 1.2)
            )
            .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.20), radius: 14, y: 6)
            .onTapGesture { onDismiss() }
        }
        .onAppear {
            HapticsEngine.stamp()
            if reduceMotion {
                lifted = true
                stamped = true
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.76)) {
                    lifted = true
                }
                withAnimation(.spring(response: 0.26, dampingFraction: 0.72).delay(0.14)) {
                    stamped = true
                }
            }
        }
    }
}
