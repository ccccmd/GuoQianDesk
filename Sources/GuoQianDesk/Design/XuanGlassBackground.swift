import AppKit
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
        view.state = .active
        view.material = material
        view.blendingMode = blendingMode
        view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        nsView.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    }
}

/// 宣纸琉璃卡片基底 + 独立局部状态光标追光 `1pt` 琉璃折射切边 + 炉火夜读暖琥珀微晕。
/// 追光状态严格封装在 `SpecularRimOverlay` 子视图内部，绝不触发上层业务视图树重绘；移出卡片或开启系统「减弱动态效果」时保持 `0%` 空闲开销。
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
        if themeStyle == .morningGlass {
            return max(0.54, paperOpacity - 0.18)
        }
        return paperOpacity
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            // 1. 底层系统级桌面壁纸散景毛玻璃
            NativeVisualEffectBlur(
                material: palette.isDark ? .hudWindow : .popover,
                blendingMode: .behindWindow,
                isDark: palette.isDark
            )

            // 2. 宣纸 / 胡桃木夜读温润底色叠层
            palette.bg.opacity(effectivePaperAlpha)

            // 3. 岁时天光 / 炉火夜读边缘氛围微晕
            if themeStyle == .emberNight {
                LinearGradient(
                    colors: [
                        Color(hex: "#EF7A63").opacity(0.11),
                        Color(hex: "#F6C85A").opacity(0.04),
                        .clear
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else if themeStyle == .solarPaper {
                LinearGradient(
                    colors: [
                        Color(hex: "#FFF9EC").opacity(0.55),
                        .clear,
                        Color(hex: "#EFE1CB").opacity(0.18)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.35),
                        Color(hex: "#F0F4D3").opacity(0.10),
                        Color.white.opacity(0.12)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            // 4. 「晴窗竹影」实时斜阳窗棂、微风摇曳竹叶虚影与节气微粒大气层
            WindowSunlightAtmosphereLayer(
                palette: palette,
                themeStyle: themeStyle,
                intensity: visualIntensity,
                particleKind: particleKind,
                timeZone: timeZone,
                isSurfaceVisible: isSurfaceVisible
            )

            // 5. 宣纸细纤维微肌理（静态光栅化缓存）
            XuanPaperFiberOverlay(isDark: palette.isDark)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .overlay(
            SpecularRimOverlay(
                palette: palette,
                cornerRadius: cornerRadius,
                trackHover: trackHoverRim,
                enableSubsurfaceSheen: visualIntensity == .full
            )
        )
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
                shape.strokeBorder(palette.line.opacity(palette.isDark ? 0.85 : 0.92), lineWidth: 1)

                if trackHover, !reduceMotion, let pt = hoverLocation {
                    let cx = max(1, geo.size.width)
                    let cy = max(1, geo.size.height)
                    let unit = UnitPoint(
                        x: min(1, max(0, pt.x / cx)),
                        y: min(1, max(0, pt.y / cy))
                    )

                    // 亚表面漫反射追光金晕（Subsurface Paper Sheen）
                    if enableSubsurfaceSheen {
                        shape.fill(
                            RadialGradient(
                                colors: [
                                    palette.isDark
                                        ? Color(hex: "#F6C85A").opacity(0.085)
                                        : Color(hex: "#FFE7A3").opacity(0.13),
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
                                palette.isDark ? Color(hex: "#F6C85A").opacity(0.84) : Color.white.opacity(0.96),
                                palette.brand.opacity(palette.isDark ? 0.45 : 0.32),
                                .clear
                            ],
                            center: unit,
                            startRadius: 4,
                            endRadius: 175
                        ),
                        lineWidth: 1.35
                    )
                } else {
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(palette.isDark ? 0.14 : 0.65),
                                .clear,
                                palette.line.opacity(0.3)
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

/// 确定性极轻宣纸纤维肌理画布（静态光栅化缓存，零持续重绘开销）
private struct XuanPaperFiberOverlay: View {
    let isDark: Bool

    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cols = Int(size.width / 22) + 1
            let rows = Int(size.height / 22) + 1
            let dotColor = isDark ? Color.white.opacity(0.025) : Color(hex: "#625B50").opacity(0.032)
            for r in 0..<rows {
                for c in 0..<cols {
                    let hash = (r * 73856093) ^ (c * 19349663)
                    let ox = CGFloat(abs(hash % 17))
                    let oy = CGFloat(abs((hash / 17) % 17))
                    let px = CGFloat(c * 22) + ox
                    let py = CGFloat(r * 22) + oy
                    let rect = CGRect(x: px, y: py, width: 1.2, height: 1.2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(dotColor))
                }
            }
        }
        .drawingGroup()
    }
}
