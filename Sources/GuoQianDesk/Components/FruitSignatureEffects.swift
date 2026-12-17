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
                let start = CGPoint(x: 34, y: min(geo.size.height - 64, geo.size.height * 0.64))
                let end = CGPoint(x: max(120, geo.size.width - 78), y: 58)
                let ctrl = CGPoint(x: (start.x + end.x) * 0.45, y: max(12, min(start.y, end.y) - 62))

                // 二阶贝塞尔抛物弧线采样
                let u = 1 - t
                let px = u * u * start.x + 2 * u * t * ctrl.x + t * t * end.x
                let py = u * u * start.y + 2 * u * t * ctrl.y + t * t * end.y

                Group {
                    if let fk = event.fruit {
                        FruitEmblemCanvas(kind: fk, size: 22, mode: .flat, solo: true, palette: palette)
                    } else {
                        PlainRingOrStampView(size: 20, isDone: true, customColorHex: event.colorHex, palette: palette)
                    }
                }
                .scaleEffect(1.0 + 0.22 * sin(.pi * t))
                .rotationEffect(.degrees(Double(t) * 26))
                .shadow(color: palette.brand.opacity(0.28), radius: 6, y: 3)
                .position(x: px, y: py)
                .opacity(t < 0.98 ? 1 : 0)
                .onAppear {
                    t = 0
                    withAnimation(.timingCurve(0.22, 0.9, 0.32, 1.0, duration: 0.39)) {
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
    public let palette: OrchardPalette

    public init(done: Int, total: Int, fruit: FruitKind = .tanghulu, palette: OrchardPalette) {
        self.done = done
        self.total = total
        self.fruit = fruit
        self.palette = palette
    }

    public var body: some View {
        let count = min(total, 5)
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
                            .fill(isLit ? palette.fruitFill(fruit) : palette.fruitTone(fruit))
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

/// 今日待办全部完成时盖下的朱砂方篆印「今日收签」
public struct TodayClearedSealOverlay: View {
    public let palette: OrchardPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var stamped: Bool = false

    public var body: some View {
        VStack(spacing: 2) {
            Text("今日")
            Text("收签")
        }
        .font(.system(size: 13, weight: .bold, design: .serif))
        .foregroundStyle(palette.brand)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(palette.card.opacity(0.95), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(palette.brand, lineWidth: 2.2)
                .padding(1.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(palette.brand.opacity(0.45), lineWidth: 1)
        )
        .rotationEffect(.degrees(-6))
        .scaleEffect(stamped ? 1.0 : (reduceMotion ? 1.0 : 1.48))
        .opacity(stamped ? 1.0 : 0.0)
        .shadow(color: palette.brand.opacity(0.25), radius: 10, y: 4)
        .onAppear {
            HapticsEngine.stamp()
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.15)) {
                    stamped = true
                }
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.62)) {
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
        let fade = 1.0 - max(0.0, (t - 0.68) / 0.32)
        // 行底 3% 球场虚线
        var courtLine = Path()
        courtLine.move(to: CGPoint(x: 10, y: size.height - 3))
        courtLine.addLine(to: CGPoint(x: size.width - 10, y: size.height - 3))
        ctx.stroke(
            courtLine,
            with: .color(palette.fruitCat(.tennis).opacity(0.22 * fade)),
            style: StrokeStyle(lineWidth: 1, dash: [4, 3])
        )

        func ballPos(at u: Double) -> CGPoint {
            let clamped = min(1.0, max(0.0, u))
            let startX: CGFloat = 19
            let endX: CGFloat = max(80, size.width - 22)
            let x = startX + (endX - startX) * CGFloat(clamped)
            let floorY = size.height - 6
            let y: CGFloat
            if clamped < 0.66 {
                let p = clamped / 0.66
                y = floorY - CGFloat(Foundation.sin(p * .pi)) * (size.height * 0.68)
            } else {
                let p = (clamped - 0.66) / 0.34
                y = floorY - CGFloat(Foundation.sin(p * .pi)) * (size.height * 0.30)
            }
            return CGPoint(x: x, y: y)
        }

        // 4 层荧光彗星残影
        for trail in (1...4).reversed() {
            let lag = t - Double(trail) * 0.032
            guard lag > 0 else { continue }
            let pt = ballPos(at: lag)
            let r = CGFloat(4.6 - Double(trail) * 0.7)
            let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
            ctx.fill(
                Path(ellipseIn: rect),
                with: .color(palette.fruitFill(.tennis).opacity((0.46 - Double(trail) * 0.09) * fade))
            )
        }

        let head = ballPos(at: t)
        let ballR: CGFloat = 4.8
        let ballRect = CGRect(x: head.x - ballR, y: head.y - ballR, width: ballR * 2, height: ballR * 2)
        ctx.fill(Path(ellipseIn: ballRect), with: .color(palette.fruitFill(.tennis).opacity(fade)))
        ctx.stroke(Path(ellipseIn: ballRect), with: .color(palette.fruitCat(.tennis).opacity(fade)), lineWidth: 1.0)

        // 第一次触地球场双圈椭圆波纹
        if t >= 0.63 {
            let bt = min(1.0, (t - 0.63) / 0.37)
            let bx = 19 + (max(80, size.width - 22) - 19) * 0.66
            let by = size.height - 4
            let rw = CGFloat(6 + bt * 22)
            let rh = CGFloat(2.5 + bt * 6.5)
            let ripple = CGRect(x: bx - rw, y: by - rh * 0.5, width: rw * 2, height: rh)
            ctx.stroke(
                Path(ellipseIn: ripple),
                with: .color(palette.fruitFill(.tennis).opacity((1.0 - bt) * 0.75)),
                lineWidth: 1.2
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
            .help("积压酸度 \(level) 级（逾期 \(overdueDays) 天）")
        }
    }
}

/// 子任务竹签串全满时在签尖盖下的迷你朱砂「收」字印
public struct SubtaskSkewerClearedSealBadge: View {
    public let palette: OrchardPalette

    public init(palette: OrchardPalette) {
        self.palette = palette
    }

    public var body: some View {
        Text("收")
            .font(.system(size: 8.5, weight: .bold, design: .serif))
            .foregroundStyle(palette.onBrand)
            .frame(width: 14, height: 14)
            .background(palette.brand, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .rotationEffect(.degrees(-8))
            .shadow(color: palette.brand.opacity(0.32), radius: 3, y: 1)
    }
}
