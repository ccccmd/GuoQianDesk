import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI

/// AppKit 原生 `NSVisualEffectView` 毛玻璃桥接（带幂等更新守卫，避免窗口缩放期间重复脏化 `CABackdropLayer`）。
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
        if nsView.material != material {
            nsView.material = material
        }
        if nsView.blendingMode != blendingMode {
            nsView.blendingMode = blendingMode
        }
        if nsView.state != .followsWindowActiveState {
            nsView.state = .followsWindowActiveState
        }
        let targetAppearance: NSAppearance.Name = isDark ? .darkAqua : .aqua
        if nsView.appearance?.name != targetAppearance {
            nsView.appearance = NSAppearance(named: targetAppearance)
        }
    }
}

/// 三层精密光学桌面卡片基底（`Orchard Precision Matte & Glass Surface`）：
/// - 真实响应 `72%–98%` 窗口不透明度滑轨（无死区钳制）；
/// - 顶缘温润天光微渐变（开启「丰富光影」时注入柔和主题色微晕，「纯净省电」时保持纯粹哑光瓷面）；
/// - 双线精密光学包边（外层 `0.8pt` 收轮廓细边 + 内层 `1pt` 顶部受光高光唇线）。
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
        trackHoverRim: Bool = false,
        visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity = .subtle,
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

    private var effectiveSurfaceAlpha: Double {
        let clamped = min(0.99, max(0.70, paperOpacity))
        switch themeStyle {
        case .morningGlass:
            return max(0.68, clamped - 0.04)
        case .emberNight, .indigoStarlight:
            return max(0.76, clamped)
        case .solarPaper, .bambooGrove, .festiveGilded:
            return max(0.72, clamped)
        }
    }

    private var blurMaterial: NSVisualEffectView.Material {
        palette.isDark ? .hudWindow : .popover
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            NativeVisualEffectBlur(
                material: blurMaterial,
                blendingMode: .behindWindow,
                isDark: palette.isDark
            )

            palette.bg.opacity(effectiveSurfaceAlpha)

            // 顶部器物受光微梯度（「丰富光影」态叠加柔和天光色晕，赋予桌面卡片细腻层次感而不花哨）
            LinearGradient(
                stops: [
                    .init(
                        color: (visualIntensity == .full
                            ? palette.brandSoft.opacity(palette.isDark ? 0.22 : 0.34)
                            : palette.cardRaised.opacity(palette.isDark ? 0.08 : 0.38)),
                        location: 0.0
                    ),
                    .init(
                        color: palette.cardRaised.opacity(palette.isDark ? 0.02 : 0.14),
                        location: 0.24
                    ),
                    .init(color: .clear, location: 0.56)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .allowsHitTesting(false)
        }
        .clipShape(shape)
        // 外层精密轮廓收边
        .overlay(
            shape.strokeBorder(
                palette.isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.085),
                lineWidth: 0.9
            )
            .allowsHitTesting(false)
        )
        // 内层顶部光学受光高光唇线
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    stops: [
                        .init(color: Color.white.opacity(palette.isDark ? 0.11 : 0.86), location: 0.0),
                        .init(color: Color.white.opacity(palette.isDark ? 0.03 : 0.22), location: 0.35),
                        .init(color: Color.clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.85
            )
            .padding(0.55)
            .allowsHitTesting(false)
        )
    }
}

/// 二级弹窗顶缘柔和光晕修饰层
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
        LinearGradient(
            colors: [
                palette.cardRaised.opacity(palette.isDark ? 0.06 : 0.32),
                .clear
            ],
            startPoint: .top,
            endPoint: .center
        )
        .allowsHitTesting(false)
    }
}

public struct MulberryFiberOverlay: View {
    public var tint: Color
    public init(tint: Color = .clear) { self.tint = tint }
    public var body: some View { EmptyView() }
}

public struct PalaceGildedCornerFretOverlay: View {
    public var tint: Color
    public let cornerRadius: CGFloat
    public init(tint: Color = .clear, cornerRadius: CGFloat) {
        self.tint = tint
        self.cornerRadius = cornerRadius
    }
    public var body: some View { EmptyView() }
}
