import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI

/// AppKit 原生 `NSVisualEffectView` 毛玻璃桥接：提供真实桌面壁纸散景透射。
public struct NativeVisualEffectBlur: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var isDark: Bool

    public init(
        material: NSVisualEffectView.Material = .hudWindow,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        isDark: Bool
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.isDark = isDark
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.state = .followsWindowActiveState
        view.material = material
        view.blendingMode = blendingMode
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .followsWindowActiveState
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

/// 六色东方文房器物卡片基底 + 静态光栅化专属材质肌理（桑皮宣纤 / 汝窑冰裂开片 / 竹帘抄纸纹 / 宫廷洒金曲尺阑格 / 徽漆木纹 / 敦煌洒银星砂）
/// + 局部状态光标追光 `1pt` 折射切边（`0%` 空闲 GPU 开销）。
public struct XuanGlassCardSurface: View {
    public let palette: OrchardPalette
    public let themeStyle: WorkspaceCoordinator.ThemeStyle
    public let paperOpacity: Double
    public let cornerRadius: CGFloat
    public var trackHoverRim: Bool
    public var visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity
    public var particleKind: SeasonalSealEngine.AtmosphericParticleKind
    public var timeZone: TimeZone
    public var isSurfaceVisible: Bool

    public init(
        palette: OrchardPalette,
        themeStyle: WorkspaceCoordinator.ThemeStyle,
        paperOpacity: Double,
        cornerRadius: CGFloat = OrchardRadius.l,
        trackHoverRim: Bool = true,
        visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity = .full,
        particleKind: SeasonalSealEngine.AtmosphericParticleKind = .winterSnow,
        timeZone: TimeZone = .current,
        isSurfaceVisible: Bool = true
    ) {
        self.palette = palette
        self.themeStyle = themeStyle
        self.paperOpacity = paperOpacity
        self.cornerRadius = cornerRadius
        self.trackHoverRim = trackHoverRim
        self.visualIntensity = visualIntensity
        self.particleKind = particleKind
        self.timeZone = timeZone
        self.isSurfaceVisible = isSurfaceVisible
    }

    private var effectivePaperAlpha: Double {
        switch themeStyle {
        case .morningGlass:
            return max(0.68, paperOpacity - 0.12)
        case .festiveGilded:
            return max(0.88, paperOpacity)
        case .emberNight, .indigoStarlight:
            return max(0.86, paperOpacity)
        case .solarPaper, .bambooGrove:
            return paperOpacity
        }
    }

    private var blurMaterial: NSVisualEffectView.Material {
        switch themeStyle {
        case .emberNight, .indigoStarlight, .morningGlass:
            return .hudWindow
        case .festiveGilded:
            return .popover
        case .solarPaper, .bambooGrove:
            return .underWindowBackground
        }
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            palette.bg.opacity(0.42)

            NativeVisualEffectBlur(
                material: blurMaterial,
                blendingMode: .behindWindow,
                isDark: palette.isDark
            )

            palette.bg.opacity(effectivePaperAlpha)

            themeAmbientGradient

            WindowSunlightAtmosphereLayer(
                palette: palette,
                themeStyle: themeStyle,
                intensity: visualIntensity,
                particleKind: particleKind,
                timeZone: timeZone,
                isSurfaceVisible: isSurfaceVisible
            )

            themeStaticMaterialMotif
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .overlay(
            themeInnerFrameOverlay
                .allowsHitTesting(false)
        )
        .overlay(
            SpecularRimOverlay(
                palette: palette,
                cornerRadius: cornerRadius,
                trackHover: trackHoverRim,
                enableSubsurfaceSheen: visualIntensity == .full
            )
        )
    }

    @ViewBuilder
    private var themeAmbientGradient: some View {
        switch themeStyle {
        case .solarPaper:
            LinearGradient(
                colors: [
                    Color(hex: "#FFF9EC").opacity(0.48),
                    .clear,
                    Color(hex: "#E6D9BE").opacity(0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .morningGlass:
            LinearGradient(
                colors: [
                    Color(hex: "#E8FAFD").opacity(0.36),
                    .clear,
                    Color(hex: "#8EBEC9").opacity(0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .bambooGrove:
            LinearGradient(
                colors: [
                    Color(hex: "#F2FAE4").opacity(0.44),
                    .clear,
                    Color(hex: "#B5CE96").opacity(0.24)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .festiveGilded:
            LinearGradient(
                colors: [
                    Color(hex: "#F9C6CC").opacity(0.32),
                    Color(hex: "#FFE6B8").opacity(0.20),
                    Color(hex: "#FDEEEF").opacity(0.26)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .emberNight:
            LinearGradient(
                colors: [
                    Color(hex: "#F07A62").opacity(0.14),
                    Color(hex: "#F6C85A").opacity(0.05),
                    .clear
                ],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
        case .indigoStarlight:
            LinearGradient(
                colors: [
                    Color(hex: "#4A74C9").opacity(0.19),
                    Color(hex: "#16264A").opacity(0.10),
                    Color(hex: "#E8CA7E").opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var themeStaticMaterialMotif: some View {
        switch themeStyle {
        case .solarPaper:
            MulberryFiberOverlay(tint: palette.inkFaint)
        case .morningGlass:
            RuKilnIceCrackleOverlay()
        case .bambooGrove:
            BambooLaidScreenOverlay()
        case .festiveGilded:
            ZStack {
                MulberryFiberOverlay(tint: palette.inkFaint)
                GoldLeafFleckOverlay()
            }
        case .emberNight:
            BrushedWalnutLacquerOverlay()
        case .indigoStarlight:
            SilverStarlightFleckOverlay()
        }
    }

    @ViewBuilder
    private var themeInnerFrameOverlay: some View {
        if cornerRadius >= 12 {
            switch themeStyle {
            case .festiveGilded:
                PalaceGildedCornerFretOverlay(cornerRadius: max(4, cornerRadius - 3))
                    .padding(2.5)
            case .morningGlass:
                RoundedRectangle(cornerRadius: max(4, cornerRadius - 2.5), style: .continuous)
                    .strokeBorder(Color.white.opacity(0.52), lineWidth: 0.85)
                    .padding(2)
            case .indigoStarlight:
                RoundedRectangle(cornerRadius: max(4, cornerRadius - 3), style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color(hex: "#8FB3F5").opacity(0.30),
                                Color(hex: "#E8CA7E").opacity(0.16),
                                Color(hex: "#4C6796").opacity(0.24)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
                    .padding(2.5)
            default:
                EmptyView()
            }
        }
    }
}

/// 独立持有 `hoverLocation` 的 `1pt` 边框折射层（鼠标移动仅重绘此单层描边，业务列表 0 次重算）
private struct SpecularRimOverlay: View {
    let palette: OrchardPalette
    let cornerRadius: CGFloat
    let trackHover: Bool
    var enableSubsurfaceSheen: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hoverLocation: CGPoint? = nil

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        GeometryReader { geo in
            ZStack {
                Color.clear
                shape.strokeBorder(palette.line.opacity(palette.isDark ? 0.88 : 0.94), lineWidth: 1)

                if trackHover, !reduceMotion, let pt = hoverLocation {
                    let cx = max(1, geo.size.width)
                    let cy = max(1, geo.size.height)
                    let unit = UnitPoint(
                        x: min(1, max(0, pt.x / cx)),
                        y: min(1, max(0, pt.y / cy))
                    )

                    if enableSubsurfaceSheen {
                        shape.fill(
                            RadialGradient(
                                colors: [
                                    palette.rimSheen.opacity(palette.isDark ? 0.095 : 0.14),
                                    palette.brand.opacity(palette.isDark ? 0.035 : 0.025),
                                    .clear
                                ],
                                center: unit,
                                startRadius: 4,
                                endRadius: 165
                            )
                        )
                        .allowsHitTesting(false)
                    }

                    shape.strokeBorder(
                        RadialGradient(
                            colors: [
                                palette.rimStroke.opacity(palette.isDark ? 0.86 : 0.96),
                                palette.brand.opacity(palette.isDark ? 0.45 : 0.36),
                                .clear
                            ],
                            center: unit,
                            startRadius: 4,
                            endRadius: 175
                        ),
                        lineWidth: palette.isFestiveGilded ? 1.45 : 1.35
                    )
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(palette.isDark ? 0.14 : 0.62),
                                .clear,
                                palette.line.opacity(0.32)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
                }
            }
            .onContinuousHover { phase in
                guard trackHover && !reduceMotion else {
                    if hoverLocation != nil { hoverLocation = nil }
                    return
                }
                switch phase {
                case .active(let pt):
                    hoverLocation = pt
                case .ended:
                    hoverLocation = nil
                }
            }
        }
    }
}

/// 1. 宣纸昼光专属：泾县净皮桑皮短纤与细微矿砂肌理（静态光栅化）
public struct MulberryFiberOverlay: View {
    public var tint: Color = Color(hex: "#5F584D")

    public init(tint: Color = Color(hex: "#5F584D")) {
        self.tint = tint
    }

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cols = Int(size.width / 26) + 1
            let rows = Int(size.height / 26) + 1
            for r in 0..<rows {
                for c in 0..<cols {
                    let hash = abs((r * 73856093) ^ (c * 19349663))
                    let ox = CGFloat(hash % 21)
                    let oy = CGFloat((hash / 21) % 21)
                    let px = CGFloat(c * 26) + ox
                    let py = CGFloat(r * 26) + oy

                    if hash % 3 == 0 {
                        let ang = Double(hash % 180) * (.pi / 180.0)
                        let len = CGFloat(2.5 + Double(hash % 4))
                        let dx = CGFloat(Foundation.cos(ang)) * len
                        let dy = CGFloat(Foundation.sin(ang)) * len
                        var fiber = Path()
                        fiber.move(to: CGPoint(x: px - dx * 0.5, y: py - dy * 0.5))
                        fiber.addQuadCurve(
                            to: CGPoint(x: px + dx * 0.5, y: py + dy * 0.5),
                            control: CGPoint(x: px - dy * 0.25, y: py + dx * 0.25)
                        )
                        ctx.stroke(fiber, with: .color(tint.opacity(0.045)), lineWidth: 0.65)
                    } else {
                        let rect = CGRect(x: px, y: py, width: 1.15, height: 1.15)
                        ctx.fill(Path(ellipseIn: rect), with: .color(tint.opacity(0.032)))
                    }
                }
            }
        }
        .drawingGroup()
    }
}

/// 2. 天青琉璃专属：宋汝窑「蝉翼冰裂开片」静态釉面网纹
public struct RuKilnIceCrackleOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cell: CGFloat = 54
            let cols = max(2, Int(size.width / cell) + 2)
            let rows = max(2, Int(size.height / cell) + 2)

            func point(_ r: Int, _ c: Int) -> CGPoint {
                let h = abs((r * 65537 + c * 31337 + 1717) % 1000)
                let jx = (CGFloat(h % 31) - 15.0) * 0.95
                let jy = (CGFloat((h / 31) % 31) - 15.0) * 0.95
                return CGPoint(x: CGFloat(c) * cell + jx, y: CGFloat(r) * cell + jy)
            }

            var darkCrackle = Path()
            var lightBevel = Path()
            for r in 0..<(rows - 1) {
                for c in 0..<(cols - 1) {
                    let p0 = point(r, c)
                    let pRight = point(r, c + 1)
                    let pDown = point(r + 1, c)
                    let h = abs((r * 97 + c * 53) % 10)
                    if h < 7 {
                        darkCrackle.move(to: p0)
                        darkCrackle.addLine(to: pRight)
                        lightBevel.move(to: CGPoint(x: p0.x, y: p0.y + 0.65))
                        lightBevel.addLine(to: CGPoint(x: pRight.x, y: pRight.y + 0.65))
                    }
                    if h != 3 && h != 8 {
                        darkCrackle.move(to: p0)
                        darkCrackle.addLine(to: pDown)
                        lightBevel.move(to: CGPoint(x: p0.x + 0.65, y: p0.y))
                        lightBevel.addLine(to: CGPoint(x: pDown.x + 0.65, y: pDown.y))
                    }
                }
            }
            ctx.stroke(lightBevel, with: .color(Color.white.opacity(0.24)), lineWidth: 0.55)
            ctx.stroke(darkCrackle, with: .color(Color(hex: "#528896").opacity(0.095)), lineWidth: 0.55)
        }
        .drawingGroup()
    }
}

/// 3. 竹露茗笺专属：传统手工竹帘抄纸横纹
public struct BambooLaidScreenOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            var laid = Path()
            var y: CGFloat = 3
            while y < size.height {
                laid.move(to: CGPoint(x: 0, y: y))
                laid.addLine(to: CGPoint(x: size.width, y: y))
                y += 5
            }
            ctx.stroke(laid, with: .color(Color(hex: "#455E30").opacity(0.045)), lineWidth: 0.55)

            var chain = Path()
            var x: CGFloat = 26
            while x < size.width {
                chain.move(to: CGPoint(x: x, y: 0))
                chain.addLine(to: CGPoint(x: x, y: size.height))
                x += 44
            }
            ctx.stroke(chain, with: .color(Color(hex: "#455E30").opacity(0.032)), lineWidth: 0.65)
        }
        .drawingGroup()
    }
}

/// 4. 庆生洒金专属：24K 泥金砂箔 + 宫廷泥金双线曲尺阑格
public struct GoldLeafFleckOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cols = Int(size.width / 44) + 1
            let rows = Int(size.height / 44) + 1
            for r in 0..<rows {
                for c in 0..<cols {
                    let hash = abs((r * 49297 + c * 9301 + 233280) % 1000)
                    guard hash < 460 else { continue }
                    let ox = CGFloat((hash * 13) % 36) + 4
                    let oy = CGFloat((hash * 29) % 36) + 4
                    let px = CGFloat(c * 44) + ox
                    let py = CGFloat(r * 44) + oy
                    let w: CGFloat = hash.isMultiple(of: 3) ? 3.3 : 2.1
                    let h: CGFloat = hash.isMultiple(of: 2) ? 2.2 : 1.5
                    let ang = Double(hash % 180) * (.pi / 180.0)

                    var flake = Path()
                    flake.move(to: CGPoint(x: -w * 0.5, y: -h * 0.35))
                    flake.addLine(to: CGPoint(x: w * 0.48, y: -h * 0.5))
                    flake.addLine(to: CGPoint(x: w * 0.52, y: h * 0.42))
                    flake.addLine(to: CGPoint(x: -w * 0.42, y: h * 0.5))
                    flake.closeSubpath()

                    var tr = CGAffineTransform(translationX: px, y: py)
                    tr = tr.rotated(by: ang)
                    let color = hash.isMultiple(of: 4)
                        ? Color(hex: "#C98B1E").opacity(0.28)
                        : Color(hex: "#E8BA54").opacity(0.22)
                    ctx.fill(flake.applying(tr), with: .color(color))
                }
            }
        }
        .drawingGroup()
    }
}

public struct PalaceGildedCornerFretOverlay: View {
    public var tint: Color
    public let cornerRadius: CGFloat

    public init(tint: Color = Color(hex: "#C98E27"), cornerRadius: CGFloat) {
        self.tint = tint
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            tint.opacity(0.48),
                            Color(hex: "#A31D22").opacity(0.22),
                            tint.opacity(0.38)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )

            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let inset: CGFloat = 5.5
                let arm: CGFloat = 10.0
                var frets = Path()
                for (sx, sy) in [(CGFloat(1), CGFloat(1)), (-1, 1), (1, -1), (-1, -1)] {
                    let cx = sx > 0 ? inset : (size.width - inset)
                    let cy = sy > 0 ? inset : (size.height - inset)
                    frets.move(to: CGPoint(x: cx, y: cy + sy * arm))
                    frets.addLine(to: CGPoint(x: cx, y: cy))
                    frets.addLine(to: CGPoint(x: cx + sx * arm, y: cy))
                }
                ctx.stroke(frets, with: .color(tint.opacity(0.58)), lineWidth: 1.0)
            }
        }
    }
}

/// 5. 炉火夜读专属：徽州松烟胡桃木横刷大漆细纹
public struct BrushedWalnutLacquerOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            var grain = Path()
            var y: CGFloat = 4
            var row = 0
            while y < size.height {
                if row % 2 == 0 {
                    grain.move(to: CGPoint(x: 0, y: y))
                    grain.addLine(to: CGPoint(x: size.width, y: y))
                }
                y += 6
                row += 1
            }
            ctx.stroke(grain, with: .color(Color(hex: "#FFEAD2").opacity(0.022)), lineWidth: 0.55)
        }
        .drawingGroup()
    }
}

/// 6. 靛夜星笺专属：敦煌青金石洒银星砂与微十字星芒
public struct SilverStarlightFleckOverlay: View {
    public init() {}

    public var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cols = Int(size.width / 48) + 1
            let rows = Int(size.height / 48) + 1
            for r in 0..<rows {
                for c in 0..<cols {
                    let hash = abs((r * 39916 + c * 17389 + 9187) % 1000)
                    guard hash < 380 else { continue }
                    let px = CGFloat(c * 48) + CGFloat((hash * 17) % 40) + 4
                    let py = CGFloat(r * 48) + CGFloat((hash * 31) % 40) + 4

                    if hash % 11 == 0 {
                        let arm: CGFloat = 2.6
                        var star = Path()
                        star.move(to: CGPoint(x: px - arm, y: py))
                        star.addLine(to: CGPoint(x: px + arm, y: py))
                        star.move(to: CGPoint(x: px, y: py - arm))
                        star.addLine(to: CGPoint(x: px, y: py + arm))
                        ctx.stroke(star, with: .color(Color(hex: "#DCE8FF").opacity(0.28)), lineWidth: 0.75)
                    } else {
                        let rad: CGFloat = hash.isMultiple(of: 3) ? 1.5 : 1.0
                        let col = hash.isMultiple(of: 4)
                            ? Color(hex: "#F2DC9F").opacity(0.18)
                            : Color(hex: "#BFD6FF").opacity(0.22)
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)),
                            with: .color(col)
                        )
                    }
                }
            }
        }
        .drawingGroup()
    }
}

/// 7. 六色东方文房全主题静态肌理与光晕公用层（供全站 Sheet、Popover、寻签令与卡片统一复用，零持续 GPU 开销）
public struct OrchardMaterialMotifOverlay: View {
    public let palette: OrchardPalette
    public var showCornerFrame: Bool = false
    public var cornerRadius: CGFloat = OrchardRadius.m

    public init(
        palette: OrchardPalette,
        showCornerFrame: Bool = false,
        cornerRadius: CGFloat = OrchardRadius.m
    ) {
        self.palette = palette
        self.showCornerFrame = showCornerFrame
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        ZStack {
            ambientWash
            motifTexture
            if showCornerFrame {
                frameDecoration
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var ambientWash: some View {
        switch palette.style {
        case .solarPaper:
            LinearGradient(
                colors: [Color(hex: "#FFF9EC").opacity(0.42), .clear, Color(hex: "#E6D9BE").opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .morningGlass:
            LinearGradient(
                colors: [Color(hex: "#E8FAFD").opacity(0.34), .clear, Color(hex: "#8EBEC9").opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .bambooGrove:
            LinearGradient(
                colors: [Color(hex: "#F2FAE4").opacity(0.40), .clear, Color(hex: "#B5CE96").opacity(0.20)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .festiveGilded:
            LinearGradient(
                colors: [Color(hex: "#F9C6CC").opacity(0.28), Color(hex: "#FFE6B8").opacity(0.18), Color(hex: "#FDEEEF").opacity(0.24)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .emberNight:
            LinearGradient(
                colors: [Color(hex: "#F07A62").opacity(0.11), Color(hex: "#F6C85A").opacity(0.04), .clear],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
        case .indigoStarlight:
            LinearGradient(
                colors: [Color(hex: "#4A74C9").opacity(0.16), Color(hex: "#16264A").opacity(0.08), Color(hex: "#E8CA7E").opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var motifTexture: some View {
        switch palette.style {
        case .solarPaper:
            MulberryFiberOverlay(tint: palette.inkFaint)
        case .morningGlass:
            RuKilnIceCrackleOverlay()
        case .bambooGrove:
            BambooLaidScreenOverlay()
        case .festiveGilded:
            ZStack {
                MulberryFiberOverlay(tint: palette.inkFaint)
                GoldLeafFleckOverlay()
            }
        case .emberNight:
            BrushedWalnutLacquerOverlay()
        case .indigoStarlight:
            SilverStarlightFleckOverlay()
        }
    }

    @ViewBuilder
    private var frameDecoration: some View {
        switch palette.style {
        case .festiveGilded:
            PalaceGildedCornerFretOverlay(cornerRadius: max(4, cornerRadius - 2.5))
                .padding(3)
        case .morningGlass:
            RoundedRectangle(cornerRadius: max(4, cornerRadius - 2.5), style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), lineWidth: 0.85)
                .padding(2.5)
        case .indigoStarlight:
            RoundedRectangle(cornerRadius: max(4, cornerRadius - 2.5), style: .continuous)
                .strokeBorder(Color(hex: "#8FB3F5").opacity(0.24), lineWidth: 0.85)
                .padding(2.5)
        default:
            EmptyView()
        }
    }
}
