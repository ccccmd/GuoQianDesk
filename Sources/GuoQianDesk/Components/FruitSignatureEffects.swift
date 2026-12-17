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
