import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI

/// AppKit 原生 `NSVisualEffectView` 毛玻璃桥接：提供纯净现代桌面磨砂透射。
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

/// 现代极简纯粹磨砂卡片基底（`Atlas` 浅色 / `Lumina` 深色）：
/// - 去除宣纸短纤、汝窑开片、竹帘纹、洒金曲尺、窗棂竹影与飘雪粒子，零持续 GPU 开销；
/// - 仅保留原生毛玻璃 + 纯净低彩度表面 + `1pt` 极细边框。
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
        switch themeStyle {
        case .morningGlass:
            return max(0.76, paperOpacity - 0.08)
        case .emberNight, .indigoStarlight:
            return max(0.90, paperOpacity)
        case .solarPaper, .bambooGrove, .festiveGilded:
            return max(0.88, paperOpacity)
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
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                palette.isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.075),
                lineWidth: 1
            )
            .allowsHitTesting(false)
        )
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        Color.white.opacity(palette.isDark ? 0.07 : 0.72),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
            .padding(0.5)
            .allowsHitTesting(false)
        )
    }
}

/// 现代极简空表面占位层（兼容二级弹窗调用，不再叠加任何古风纹理或曲尺框线）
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
        EmptyView()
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
