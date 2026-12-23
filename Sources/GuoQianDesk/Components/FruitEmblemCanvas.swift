import GuoQianDeskCore
import SwiftUI

public enum FruitVisualMode: Equatable, Sendable {
    case line // 还没做：淡果色填充 + 文字安全果色描边（绝不用纯空心无色圈）
    case flat // 已做完或作分类标签展示：饱和果色填充 + 糖衣高光/缝线/割纹/果叶
}

/// 手绘四果矢量徽记（1:1 复刻 `web/src/components/Fruit.tsx` 的 `48 × 48` 几何比例与 `AGENTS.md` 状态规矩）。
/// - 糖葫芦在 `size <= 34` 或 `solo == true` 时自动画单颗带签尖山楂 `TinyBerry`；
/// - 20pt 以下小果子（`tiny == true`）自动收敛轮廓粗细并在暗色下改用深果色描边；
/// - 界面全站不使用水果 Emoji。
public struct FruitEmblemCanvas: View {
    public let kind: FruitKind
    public var size: CGFloat = 24
    public var mode: FruitVisualMode = .flat
    public var solo: Bool = false
    public var tiny: Bool = false
    public let palette: OrchardPalette

    public init(
        kind: FruitKind,
        size: CGFloat = 24,
        mode: FruitVisualMode = .flat,
        solo: Bool = false,
        tiny: Bool = false,
        palette: OrchardPalette
    ) {
        self.kind = kind
        self.size = size
        self.mode = mode
        self.solo = solo
        self.tiny = tiny
        self.palette = palette
    }

    private var useSoloBerry: Bool {
        kind == .tanghulu && (tiny || solo || size <= 34)
    }

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, canvasSize: CGSize) in
            let scale = min(canvasSize.width, canvasSize.height) / 48.0
            ctx.scaleBy(x: scale, y: scale)

            let ff = palette.fruitFill(kind)
            let ffd = palette.fruitDeep(kind)
            let fc = palette.fruitCat(kind)

            let fillStyle: Color = {
                switch mode {
                case .flat:
                    return ff
                case .line:
                    // 100% 不透明预混色填充：严守 `AGENTS.md`「果子不透明地盖在签上」，且在六套主题色底上均保持鲜亮可辨
                    return palette.fruitLineFill(kind)
                }
            }()

            let strokeColor: Color = {
                switch mode {
                case .flat:
                    if tiny && palette.isDark {
                        return ffd // 暗色小果子不用近黑粗边，避免做完反而比线稿暗
                    }
                    return palette.fruitLine
                case .line:
                    return fc
                }
            }()

            let mainStrokeWidth: CGFloat = {
                if tiny {
                    return mode == .flat ? 2.5 : 2.3
                }
                if mode == .line {
                    return palette.isDark ? 2.25 : 2.0
                }
                return 1.65
            }()

            switch kind {
            case .tanghulu:
                if useSoloBerry {
                    drawTinyBerry(ctx: &ctx, fill: fillStyle, stroke: strokeColor, lineWidth: mainStrokeWidth, detail: ffd)
                } else {
                    drawTripleTanghulu(ctx: &ctx, fill: fillStyle, stroke: strokeColor, lineWidth: mainStrokeWidth, detail: ffd)
                }
            case .tennis:
                drawTennis(ctx: &ctx, fill: fillStyle, stroke: strokeColor, lineWidth: mainStrokeWidth, cat: fc)
            case .bread:
                drawBread(ctx: &ctx, fill: fillStyle, stroke: strokeColor, lineWidth: mainStrokeWidth, detail: ffd, cat: fc)
            case .lemon:
                drawLemon(ctx: &ctx, fill: fillStyle, stroke: strokeColor, lineWidth: mainStrokeWidth, detail: ffd, cat: fc)
            }
        }
        .frame(width: size, height: size)
    }

    private func drawTinyBerry(
        ctx: inout GraphicsContext,
        fill: Color,
        stroke: Color,
        lineWidth: CGFloat,
        detail: Color
    ) {
        // 顶上一小截竹签尖
        var stick = Path()
        stick.move(to: CGPoint(x: 24, y: 2))
        stick.addLine(to: CGPoint(x: 24, y: 13))
        ctx.stroke(stick, with: .color(mode == .line ? stroke : palette.stickCore), style: StrokeStyle(lineWidth: 2.7, lineCap: .round))

        let circle = Path(ellipseIn: CGRect(x: 4, y: 7, width: 40, height: 40))
        ctx.fill(circle, with: .color(fill))
        ctx.stroke(circle, with: .color(stroke), style: StrokeStyle(lineWidth: lineWidth))

        if mode == .flat && !tiny {
            var gloss = Path()
            gloss.addArc(
                center: CGPoint(x: 24, y: 27),
                radius: 14.5,
                startAngle: .degrees(194),
                endAngle: .degrees(246),
                clockwise: false
            )
            ctx.stroke(gloss, with: .color(palette.fruitGloss.opacity(0.88)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))

            ctx.fill(Path(ellipseIn: CGRect(x: 17.7, y: 35.3, width: 2.6, height: 2.6)), with: .color(detail.opacity(0.55)))
            ctx.fill(Path(ellipseIn: CGRect(x: 26.6, y: 37.8, width: 2.0, height: 2.0)), with: .color(detail.opacity(0.55)))
        }
    }

    private func drawTripleTanghulu(
        ctx: inout GraphicsContext,
        fill: Color,
        stroke: Color,
        lineWidth: CGFloat,
        detail: Color
    ) {
        var stick = Path()
        stick.move(to: CGPoint(x: 24, y: 2.5))
        stick.addLine(to: CGPoint(x: 24, y: 46))
        ctx.stroke(stick, with: .color(palette.stickCore), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))

        let berries: [(cy: CGFloat, r: CGFloat)] = [(11.6, 8.4), (24.0, 8.1), (36.2, 7.8)]
        for (cy, r) in berries {
            let orb = Path(ellipseIn: CGRect(x: 24 - r, y: cy - r, width: r * 2, height: r * 2))
            ctx.fill(orb, with: .color(fill))
            ctx.stroke(orb, with: .color(stroke), style: StrokeStyle(lineWidth: lineWidth))

            if mode == .flat {
                var gloss = Path()
                gloss.addArc(
                    center: CGPoint(x: 24, y: cy),
                    radius: r * 0.68,
                    startAngle: .degrees(195),
                    endAngle: .degrees(252),
                    clockwise: false
                )
                ctx.stroke(gloss, with: .color(palette.fruitGloss.opacity(0.85)), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                ctx.fill(
                    Path(ellipseIn: CGRect(x: 24 + r * 0.25, y: cy + r * 0.2, width: 1.7, height: 1.7)),
                    with: .color(detail.opacity(0.5))
                )
            }
        }
    }

    private func drawTennis(
        ctx: inout GraphicsContext,
        fill: Color,
        stroke: Color,
        lineWidth: CGFloat,
        cat: Color
    ) {
        let ball = Path(ellipseIn: CGRect(x: 4, y: 4, width: 40, height: 40))
        ctx.fill(ball, with: .color(fill))
        ctx.stroke(ball, with: .color(stroke), style: StrokeStyle(lineWidth: lineWidth))

        var seamL = Path()
        seamL.move(to: CGPoint(x: 7.4, y: 12))
        seamL.addCurve(
            to: CGPoint(x: 7.4, y: 36),
            control1: CGPoint(x: 19.4, y: 19.2),
            control2: CGPoint(x: 19.4, y: 28.8)
        )
        var seamR = Path()
        seamR.move(to: CGPoint(x: 40.6, y: 12))
        seamR.addCurve(
            to: CGPoint(x: 40.6, y: 36),
            control1: CGPoint(x: 28.6, y: 19.2),
            control2: CGPoint(x: 28.6, y: 28.8)
        )
        let seamColor = mode == .flat ? palette.fruitSeam : cat.opacity(0.75)
        let seamW: CGFloat = tiny ? 2.0 : 2.5
        ctx.stroke(seamL, with: .color(seamColor), style: StrokeStyle(lineWidth: seamW, lineCap: .round))
        ctx.stroke(seamR, with: .color(seamColor), style: StrokeStyle(lineWidth: seamW, lineCap: .round))

        if mode == .flat && !tiny {
            var glossCtx = ctx
            glossCtx.translateBy(x: 16.6, y: 15.0)
            glossCtx.rotate(by: .degrees(-34))
            glossCtx.fill(
                Path(ellipseIn: CGRect(x: -6.2, y: -3.5, width: 12.4, height: 7.0)),
                with: .color(palette.fruitGloss.opacity(0.28))
            )
        }
    }

    private func drawBread(
        ctx: inout GraphicsContext,
        fill: Color,
        stroke: Color,
        lineWidth: CGFloat,
        detail: Color,
        cat: Color
    ) {
        var bCtx = ctx
        bCtx.translateBy(x: -3.6, y: -3.6)
        bCtx.scaleBy(x: 1.15, y: 1.15)

        var loaf = Path()
        loaf.move(to: CGPoint(x: 6.5, y: 33.4))
        loaf.addCurve(
            to: CGPoint(x: 24.0, y: 11.4),
            control1: CGPoint(x: 6.5, y: 19.6),
            control2: CGPoint(x: 15.0, y: 11.4)
        )
        loaf.addCurve(
            to: CGPoint(x: 41.5, y: 33.4),
            control1: CGPoint(x: 33.0, y: 11.4),
            control2: CGPoint(x: 41.5, y: 19.6)
        )
        loaf.addQuadCurve(to: CGPoint(x: 37.4, y: 37.0), control: CGPoint(x: 41.5, y: 37.0))
        loaf.addLine(to: CGPoint(x: 10.6, y: 37.0))
        loaf.addQuadCurve(to: CGPoint(x: 6.5, y: 33.4), control: CGPoint(x: 6.5, y: 37.0))
        loaf.closeSubpath()

        bCtx.fill(loaf, with: .color(fill))
        bCtx.stroke(loaf, with: .color(stroke), style: StrokeStyle(lineWidth: lineWidth / 1.15, lineJoin: .round))

        // 割纹是面包识别特征，线稿态也保留（遵循 `AGENTS.md`）
        var slash1 = Path()
        slash1.move(to: CGPoint(x: 13.6, y: 25.4))
        slash1.addCurve(
            to: CGPoint(x: 29.6, y: 16.2),
            control1: CGPoint(x: 17.4, y: 18.8),
            control2: CGPoint(x: 23.6, y: 15.6)
        )
        var slash2 = Path()
        slash2.move(to: CGPoint(x: 20.6, y: 31.0))
        slash2.addCurve(
            to: CGPoint(x: 34.4, y: 25.8),
            control1: CGPoint(x: 24.2, y: 26.8),
            control2: CGPoint(x: 29.4, y: 24.8)
        )
        let crustColor = mode == .flat ? palette.fruitCrust : cat.opacity(0.85)
        bCtx.stroke(slash1, with: .color(crustColor), style: StrokeStyle(lineWidth: tiny ? 2.1 : 2.7, lineCap: .round))
        if !tiny {
            bCtx.stroke(slash2, with: .color(crustColor.opacity(0.82)), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
        }

        if mode == .flat && !tiny {
            var baseLine = Path()
            baseLine.move(to: CGPoint(x: 10, y: 35.5))
            baseLine.addLine(to: CGPoint(x: 38, y: 35.5))
            bCtx.stroke(baseLine, with: .color(detail.opacity(0.45)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
        }
    }

    private func drawLemon(
        ctx: inout GraphicsContext,
        fill: Color,
        stroke: Color,
        lineWidth: CGFloat,
        detail: Color,
        cat: Color
    ) {
        var lCtx = ctx
        lCtx.translateBy(x: 24, y: 24)
        lCtx.rotate(by: .degrees(-28))
        lCtx.translateBy(x: -24, y: -24)

        var body = Path()
        body.move(to: CGPoint(x: 5.4, y: 25.0))
        body.addQuadCurve(to: CGPoint(x: 8.0, y: 22.7), control: CGPoint(x: 5.4, y: 22.9))
        body.addCurve(
            to: CGPoint(x: 24.0, y: 12.9),
            control1: CGPoint(x: 9.6, y: 17.1),
            control2: CGPoint(x: 16.2, y: 12.9)
        )
        body.addCurve(
            to: CGPoint(x: 40.0, y: 22.7),
            control1: CGPoint(x: 31.8, y: 12.9),
            control2: CGPoint(x: 38.4, y: 17.1)
        )
        body.addQuadCurve(to: CGPoint(x: 42.6, y: 25.0), control: CGPoint(x: 42.6, y: 22.9))
        body.addQuadCurve(to: CGPoint(x: 40.0, y: 27.3), control: CGPoint(x: 42.6, y: 27.1))
        body.addCurve(
            to: CGPoint(x: 24.0, y: 37.1),
            control1: CGPoint(x: 38.4, y: 32.9),
            control2: CGPoint(x: 31.8, y: 37.1)
        )
        body.addCurve(
            to: CGPoint(x: 8.0, y: 27.3),
            control1: CGPoint(x: 16.2, y: 37.1),
            control2: CGPoint(x: 9.6, y: 32.9)
        )
        body.addQuadCurve(to: CGPoint(x: 5.4, y: 25.0), control: CGPoint(x: 5.4, y: 27.1))
        body.closeSubpath()

        lCtx.fill(body, with: .color(fill))
        lCtx.stroke(body, with: .color(stroke), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))

        if !tiny {
            var leaf = Path()
            leaf.move(to: CGPoint(x: 41.2, y: 23.2))
            leaf.addQuadCurve(to: CGPoint(x: 49.4, y: 18.6), control: CGPoint(x: 44.8, y: 17.6))
            leaf.addQuadCurve(to: CGPoint(x: 41.8, y: 24.4), control: CGPoint(x: 47.6, y: 24.2))
            leaf.closeSubpath()
            lCtx.fill(leaf, with: .color(mode == .flat ? palette.fruitLeaf : palette.fruitLeaf.opacity(0.45)))
            lCtx.stroke(leaf, with: .color(mode == .flat ? stroke : cat), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
        }

        if mode == .flat && !tiny {
            var gloss = Path()
            gloss.move(to: CGPoint(x: 12.6, y: 20.4))
            gloss.addCurve(
                to: CGPoint(x: 23.4, y: 14.6),
                control1: CGPoint(x: 15.2, y: 16.4),
                control2: CGPoint(x: 19.6, y: 14.6)
            )
            lCtx.stroke(gloss, with: .color(palette.fruitGloss.opacity(0.85)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round))

            let pores: [(CGFloat, CGFloat)] = [
                (17, 21.6), (22.2, 19.6), (28.2, 20.6), (33, 23.2),
                (14.6, 26.4), (20.4, 29.6), (27.2, 31.0), (32.2, 28.4)
            ]
            for (px, py) in pores {
                lCtx.fill(
                    Path(ellipseIn: CGRect(x: px - 0.85, y: py - 0.85, width: 1.7, height: 1.7)),
                    with: .color(detail.opacity(0.5))
                )
            }
        }
    }
}

/// 无果清单（收集箱 / 自建颜色清单）的勾选钮与手盖微倾墨印（严格遵守 `AGENTS.md`：完成后盖墨印而非朱砂红圆盘）。
public struct PlainRingOrStampView: View {
    public var size: CGFloat = 22
    public var isDone: Bool = false
    public var isSquare: Bool = false
    public var customColorHex: String?
    public let palette: OrchardPalette

    public init(
        size: CGFloat = 22,
        isDone: Bool = false,
        isSquare: Bool = false,
        customColorHex: String? = nil,
        palette: OrchardPalette
    ) {
        self.size = size
        self.isDone = isDone
        self.isSquare = isSquare
        self.customColorHex = customColorHex
        self.palette = palette
    }

    private var accentColor: Color {
        if let hex = customColorHex, !hex.isEmpty {
            return Color(hex: hex)
        }
        return palette.inkSoft
    }

    public var body: some View {
        if isDone {
            // 微倾墨印方章
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(palette.ink.opacity(palette.isDark ? 0.88 : 0.90))
                Path { p in
                    p.move(to: CGPoint(x: size * 0.28, y: size * 0.52))
                    p.addLine(to: CGPoint(x: size * 0.44, y: size * 0.68))
                    p.addLine(to: CGPoint(x: size * 0.72, y: size * 0.36))
                }
                .stroke(palette.card, style: StrokeStyle(lineWidth: max(1.8, size * 0.11), lineCap: .round, lineJoin: .round))
            }
            .frame(width: size * 0.86, height: size * 0.86)
            .rotationEffect(.degrees(-3.5))
            .frame(width: size, height: size)
        } else if isSquare {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(palette.card)
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(accentColor.opacity(0.20))
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .strokeBorder(accentColor, lineWidth: 1.65)
            }
            .frame(width: size * 0.84, height: size * 0.84)
            .frame(width: size, height: size)
        } else {
            ZStack {
                Circle().fill(palette.card)
                Circle().fill(accentColor.opacity(0.18))
                Circle().strokeBorder(accentColor, lineWidth: 1.75)
            }
            .frame(width: size * 0.86, height: size * 0.86)
            .frame(width: size, height: size)
        }
    }
}

/// 日历格子内的小果子点（四果清单用小果子线稿/实色，无果清单未做为空心小方块、做完填清单色——严守 `AGENTS.md`）。
public struct CalendarFruitDotView: View {
    public let listKind: ListKind
    public let colorHex: String
    public let isDone: Bool
    public var size: CGFloat = 12
    public let palette: OrchardPalette

    public var body: some View {
        if let fruit = listKind.fruit {
            FruitEmblemCanvas(
                kind: fruit,
                size: size,
                mode: isDone ? .flat : .line,
                solo: true,
                tiny: true,
                palette: palette
            )
        } else {
            let c = Color(hex: colorHex)
            let side = size >= 11 ? max(10.0, size * 0.84) : max(7.6, size * 0.86)
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(isDone ? c : c.opacity(0.22))
                .overlay(
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .strokeBorder(c, lineWidth: isDone ? 0 : 1.3)
                )
                .frame(width: side, height: side)
        }
    }
}
