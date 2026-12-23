import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI

// MARK: - 1. 六色东方文房弹窗与珍宝匣模态工坊统一装帧（消除 macOS 冷灰 Popover 尖角、灰毛玻璃底与原生系统边框）

private struct OrchardPopoverLifecycleModifier: ViewModifier {
    let palette: OrchardPalette

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    palette.bg
                    OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: false)
                }
            )
            .presentationBackground(palette.bg)
            .environment(\.colorScheme, palette.isDark ? .dark : .light)
            .onAppear {
                NotificationCenter.default.post(name: .gqBeginInteractiveElevation, object: nil)
            }
            .onDisappear {
                NotificationCenter.default.post(name: .gqEndInteractiveElevation, object: nil)
            }
    }
}

extension View {
    /// 一行挂载到任意 `.popover` 内容根视图上：自动匹配当前六色文房器物肌理、染色三角尖角并抬升壁纸贴纸输入法层级。
    public func orchardPopoverChrome(palette: OrchardPalette) -> some View {
        modifier(OrchardPopoverLifecycleModifier(palette: palette))
    }

    /// 一行挂载到任意自定义模态 Sheet 根视图上：铺设六色器物肌理、染色窗口底衬并同步深浅色外观。
    public func orchardSheetChrome(palette: OrchardPalette) -> some View {
        self
            .background(
                ZStack {
                    palette.bg
                    OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: true, cornerRadius: OrchardRadius.m)
                }
            )
            .presentationBackground(palette.bg)
            .environment(\.colorScheme, palette.isDark ? .dark : .light)
    }
}

/// 馆藏珍宝匣模态工坊统一装帧骨架（统一 `388pt` 黄金宽度、六色器物肌理、宋韵衬线眉栏、徽章与 `OrchardCloseButton`）
public struct OrchardSheetScaffold<Leading: View, HeaderTrailing: View, Content: View>: View {
    public let title: String
    public var subtitle: String?
    public var badgeText: String?
    public var isGoldBadge: Bool
    public var width: CGFloat
    public var height: CGFloat?
    public let palette: OrchardPalette
    public let onClose: () -> Void
    @ViewBuilder public let leadingIcon: () -> Leading
    @ViewBuilder public let headerTrailing: () -> HeaderTrailing
    @ViewBuilder public let content: () -> Content

    public init(
        title: String,
        subtitle: String? = nil,
        badgeText: String? = nil,
        isGoldBadge: Bool = false,
        width: CGFloat = 388,
        height: CGFloat? = nil,
        palette: OrchardPalette,
        onClose: @escaping () -> Void,
        @ViewBuilder leadingIcon: @escaping () -> Leading,
        @ViewBuilder headerTrailing: @escaping () -> HeaderTrailing = { EmptyView() },
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badgeText = badgeText
        self.isGoldBadge = isGoldBadge
        self.width = width
        self.height = height
        self.palette = palette
        self.onClose = onClose
        self.leadingIcon = leadingIcon
        self.headerTrailing = headerTrailing
        self.content = content
    }

    public var body: some View {
        ZStack {
            palette.bg
            OrchardMaterialMotifOverlay(palette: palette, showCornerFrame: true, cornerRadius: OrchardRadius.m)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    leadingIcon()

                    Text(title)
                        .font(.system(size: 13.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)

                    if let badge = badgeText, !badge.isEmpty {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(isGoldBadge ? palette.goldInk : palette.brand)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(isGoldBadge ? palette.goldSoft : palette.brandSoft, in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(
                                        isGoldBadge ? palette.goldAccent.opacity(0.65) : palette.brand.opacity(0.32),
                                        lineWidth: 0.9
                                    )
                            )
                            .clipShape(Capsule())
                    }

                    Spacer(minLength: 4)
                    headerTrailing()
                    OrchardCloseButton(palette: palette, action: onClose)
                }

                if let sub = subtitle, !sub.isEmpty {
                    Text(sub)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }

                OrchardHairline(palette: palette)

                content()
            }
            .padding(14)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipped()
        .overlay(
            Rectangle()
                .strokeBorder(palette.lineStrong.opacity(0.55), lineWidth: 1)
                .allowsHitTesting(false)
        )
        .presentationBackground(palette.bg)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)
    }
}

/// 1pt 纯色细分割线（替代带系统双色半透明边的原生 `Divider()`）
public struct OrchardHairline: View {
    public let palette: OrchardPalette
    public var opacity: Double = 0.88

    public init(palette: OrchardPalette, opacity: Double = 0.88) {
        self.palette = palette
        self.opacity = opacity
    }

    public var body: some View {
        Rectangle()
            .fill(palette.line.opacity(opacity))
            .frame(height: 1)
            .frame(maxWidth: .infinity)
    }
}

/// 触感文房关闭按钮（替代 iOS 灰圆叉 `xmark.circle.fill`）
public struct OrchardCloseButton: View {
    public let palette: OrchardPalette
    public let action: () -> Void

    @ViewState private var isHovered: Bool = false

    public init(palette: OrchardPalette, action: @escaping () -> Void) {
        self.palette = palette
        self.action = action
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isHovered ? palette.ink : palette.inkSoft)
                .frame(width: 22, height: 22)
                .background(
                    isHovered ? palette.cardRaised : palette.trayBg,
                    in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                        .strokeBorder(isHovered ? palette.lineStrong : palette.line, lineWidth: 0.9)
                )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
        .help("关闭 (Esc)")
        .accessibilityLabel("关闭")
    }
}

/// 朱砂笔锋旋转加载环（替代系统灰齿轮 `ProgressView()`）
public struct OrchardSpinner: View {
    public var color: Color
    public var size: CGFloat = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var spinning: Bool = false

    public init(color: Color, size: CGFloat = 12) {
        self.color = color
        self.size = size
    }

    public var body: some View {
        Circle()
            .trim(from: 0.14, to: 0.84)
            .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            .frame(width: size, height: size)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 0.82).repeatForever(autoreverses: false)) {
                    spinning = true
                }
            }
    }
}

// MARK: - 2. 顶栏与工具栏方形器物图标按钮样式（完备 Hover / Active 三态）

public struct StationeryIconButtonStyle: ButtonStyle {
    public let palette: OrchardPalette
    public var isHighlighted: Bool = false
    public var size: CGFloat = 24

    @ViewState private var isHovered: Bool = false

    public init(palette: OrchardPalette, isHighlighted: Bool = false, size: CGFloat = 24) {
        self.palette = palette
        self.isHighlighted = isHighlighted
        self.size = size
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(width: size, height: size)
            .background(
                isHighlighted
                    ? palette.brandSoft
                    : (isHovered ? palette.cardRaised : palette.card.opacity(0.86)),
                in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    .strokeBorder(
                        isHighlighted
                            ? palette.brand.opacity(0.58)
                            : (isHovered ? palette.lineStrong : palette.line),
                        lineWidth: isHighlighted ? 1.0 : 0.9
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.93 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .onHover { isHovered = $0 }
    }
}

// MARK: - 3. 宣纸通用按钮（替代 `.buttonStyle(.bordered)` 与 `.borderedProminent`）

public struct OrchardButton: View {
    public enum Variant: Equatable, Sendable {
        case primaryVermilion // 朱砂主印胶囊
        case secondaryPaper   // 宣纸细线次级钮
        case subtleTint       // 淡朱砂功能钮
        case goldKeepsake     // 泥金礼匣纪念钮
    }

    public let title: String
    public var systemImage: String?
    public var variant: Variant
    public var compact: Bool
    public var isLoading: Bool
    public var isDisabled: Bool
    public let palette: OrchardPalette
    public let action: () -> Void

    @ViewState private var isHovered: Bool = false

    public init(
        _ title: String,
        systemImage: String? = nil,
        variant: Variant = .secondaryPaper,
        compact: Bool = false,
        isLoading: Bool = false,
        isDisabled: Bool = false,
        palette: OrchardPalette,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.compact = compact
        self.isLoading = isLoading
        self.isDisabled = isDisabled
        self.palette = palette
        self.action = action
    }

    private var fgColor: Color {
        switch variant {
        case .primaryVermilion:
            return palette.onBrand
        case .secondaryPaper:
            return isHovered ? palette.ink : palette.inkSoft
        case .subtleTint:
            return palette.brand
        case .goldKeepsake:
            return palette.goldInk
        }
    }

    private var bgFill: Color {
        switch variant {
        case .primaryVermilion:
            return isDisabled ? palette.inkFaint.opacity(0.45) : (isHovered ? palette.brandDeep : palette.brand)
        case .secondaryPaper:
            return isHovered ? palette.cardRaised : palette.card
        case .subtleTint:
            return isHovered ? palette.brandSoft : palette.brandSoft.opacity(0.68)
        case .goldKeepsake:
            return palette.goldSoft
        }
    }

    private var strokeColor: Color {
        switch variant {
        case .primaryVermilion:
            return Color.clear
        case .secondaryPaper:
            return isHovered ? palette.lineStrong : palette.line
        case .subtleTint:
            return palette.brand.opacity(isHovered ? 0.55 : 0.30)
        case .goldKeepsake:
            return palette.goldAccent.opacity(isHovered ? 0.85 : 0.58)
        }
    }

    public var body: some View {
        Button {
            guard !isDisabled && !isLoading else { return }
            HapticsEngine.tick()
            action()
        } label: {
            HStack(spacing: 4) {
                if isLoading {
                    OrchardSpinner(color: fgColor, size: compact ? 10 : 11)
                } else if let icon = systemImage {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: compact ? 10 : 11, weight: variant == .primaryVermilion ? .bold : .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(fgColor)
            .padding(.horizontal, compact ? 8.5 : 11.5)
            .padding(.vertical, compact ? 4 : 5.5)
            .background(bgFill, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(strokeColor, lineWidth: 1)
            )
            .clipShape(Capsule())
            .opacity(isDisabled ? 0.52 : 1.0)
        }
        .buttonStyle(OrchardPressScaleStyle())
        .disabled(isDisabled || isLoading)
        .onHover { isHovered = $0 }
    }
}

public struct OrchardPressScaleStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.easeOut(duration: 0.11), value: configuration.isPressed)
    }
}

// MARK: - 4. 漆匣瓷珠拨钮 `OrchardToggle` 与朱砂细框勾签 `OrchardCheckbox`

/// 替代原生蓝色 `Toggle` 开关（`32 × 18 pt` 宣纸/大漆滑槽 + 温润瓷珠）
public struct OrchardToggle: View {
    @Binding public var isOn: Bool
    public let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false

    public init(isOn: Binding<Bool>, palette: OrchardPalette) {
        self._isOn = isOn
        self.palette = palette
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            withAnimation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? palette.brand : palette.recessedTop)
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                isOn ? palette.brandDeep.opacity(0.45) : (isHovered ? palette.lineStrong : palette.line),
                                lineWidth: 1
                            )
                    )

                Circle()
                    .fill(palette.isDark ? palette.ink : Color.white)
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6)
                    )
                    .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 0.8)
                    .padding(2)
            }
            .frame(width: 32, height: 18)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isOn ? "已开启" : "已关闭")
    }
}

/// 替代原生蓝色 `.toggleStyle(.checkbox)`（严守 `AGENTS.md`：多选框选中是朱砂描边 + 朱砂勾、不填实心红底！）
public struct OrchardCheckbox: View {
    @Binding public var isOn: Bool
    public var label: String?
    public var fontSize: CGFloat = 10.5
    public let palette: OrchardPalette

    @ViewState private var isHovered: Bool = false

    public init(
        _ label: String? = nil,
        isOn: Binding<Bool>,
        fontSize: CGFloat = 10.5,
        palette: OrchardPalette
    ) {
        self.label = label
        self._isOn = isOn
        self.fontSize = fontSize
        self.palette = palette
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            isOn.toggle()
        } label: {
            HStack(spacing: 5.5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .fill(isOn ? palette.brandSoft.opacity(0.32) : palette.cardRaised)
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(
                            isOn ? palette.brand : (isHovered ? palette.brand.opacity(0.58) : palette.lineStrong),
                            lineWidth: isOn ? 1.4 : 1.05
                        )
                    if isOn {
                        // 毛笔顿笔朱砂勾（不依赖系统字体字重，14pt 下锋芒清晰）
                        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                            var tick = Path()
                            tick.move(to: CGPoint(x: size.width * 0.22, y: size.height * 0.52))
                            tick.addLine(to: CGPoint(x: size.width * 0.43, y: size.height * 0.74))
                            tick.addLine(to: CGPoint(x: size.width * 0.79, y: size.height * 0.28))
                            ctx.stroke(
                                tick,
                                with: .color(palette.brand),
                                style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
                            )
                        }
                    }
                }
                .frame(width: 14, height: 14)

                if let text = label, !text.isEmpty {
                    Text(text)
                        .font(.system(size: fontSize, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? palette.ink : palette.inkSoft)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - 5. 宣纸浮签分段器 `OrchardSegmentedControl` 与竹槽瓷珠滑轨 `OrchardSlider`

/// 替代原生 `.pickerStyle(.segmented)`：内凹宣纸底槽 + 弹簧滑动浮起纸签（支持未选中项悬停微亮，暗色下选中项更亮，严守 `AGENTS.md`）
public struct OrchardSegmentedControl<Value: Hashable>: View {
    public struct Option: Identifiable {
        public let id: Value
        public let title: String
        public let icon: String?
        public let isGildedAccent: Bool

        public init(value: Value, title: String, icon: String? = nil, isGildedAccent: Bool = false) {
            self.id = value
            self.title = title
            self.icon = icon
            self.isGildedAccent = isGildedAccent
        }
    }

    @Binding public var selection: Value
    public let options: [Option]
    public var height: CGFloat = 27
    public let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumbSpace
    @ViewState private var hoveredID: Value? = nil

    public init(
        selection: Binding<Value>,
        options: [Option],
        height: CGFloat = 27,
        palette: OrchardPalette
    ) {
        self._selection = selection
        self.options = options
        self.height = height
        self.palette = palette
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { opt in
                let active = (selection == opt.id)
                let hovered = (hoveredID == opt.id)
                Button {
                    guard selection != opt.id else { return }
                    HapticsEngine.tick()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.82)) {
                        selection = opt.id
                    }
                } label: {
                    HStack(spacing: 3.5) {
                        if let ic = opt.icon {
                            Image(systemName: ic)
                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                        }
                        Text(opt.title)
                            .font(.system(size: 10.5, weight: active ? .bold : .medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundStyle(
                        active
                            ? (opt.isGildedAccent ? palette.goldInk : palette.ink)
                            : (opt.isGildedAccent ? palette.goldInk : (hovered ? palette.ink : palette.inkSoft))
                    )
                    .frame(maxWidth: .infinity)
                    .frame(height: max(18, height - 4))
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                .fill(opt.isGildedAccent ? palette.goldSoft : palette.cardRaised)
                                .overlay(
                                    RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                        .strokeBorder(
                                            opt.isGildedAccent ? palette.goldAccent.opacity(0.75) : palette.lineStrong,
                                            lineWidth: 0.95
                                        )
                                )
                                .shadow(color: Color.black.opacity(palette.isDark ? 0.26 : 0.06), radius: 2, y: 1)
                                .matchedGeometryEffect(id: "orchard_seg_thumb", in: thumbSpace)
                        } else if hovered {
                            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                .fill(palette.card.opacity(0.55))
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isHov in
                    if isHov {
                        hoveredID = opt.id
                    } else if hoveredID == opt.id {
                        hoveredID = nil
                    }
                }
            }
        }
        .padding(2)
        .frame(height: height)
        .background(
            palette.trayBg,
            in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }
}

/// 替代原生蓝色 `Slider`：竹节刻度凹槽 + 朱砂墨迹进度 + 瓷白朱砂环滑珠
public struct OrchardSlider: View {
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let palette: OrchardPalette

    @ViewState private var isHoveringOrDragging: Bool = false
    @ViewState private var lastTickBucket: Int = -1

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        palette: OrchardPalette
    ) {
        self._value = value
        self.range = range
        self.palette = palette
    }

    private var progress: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1.0, max(0.0, (value - range.lowerBound) / span))
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(16, geo.size.width)
            let thumbR: CGFloat = 7.5
            let usableW = max(1, w - thumbR * 2)
            let thumbX = thumbR + CGFloat(progress) * usableW

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.recessedTop)
                    .frame(height: 5)
                    .overlay(
                        Capsule().strokeBorder(palette.lineStrong.opacity(0.65), lineWidth: 0.8)
                    )

                // 竹节四分微刻点
                ForEach(1..<4, id: \.self) { step in
                    Circle()
                        .fill(palette.lineStrong.opacity(0.65))
                        .frame(width: 2, height: 2)
                        .position(x: thumbR + usableW * CGFloat(step) / 4.0, y: geo.size.height * 0.5)
                }

                Capsule()
                    .fill(palette.brand)
                    .frame(width: max(6, thumbX), height: 5)

                Circle()
                    .fill(palette.cardRaised)
                    .frame(width: thumbR * 2, height: thumbR * 2)
                    .overlay(
                        Circle().strokeBorder(palette.brand, lineWidth: 2.1)
                    )
                    .shadow(color: Color.black.opacity(0.16), radius: 2, y: 1)
                    .scaleEffect(isHoveringOrDragging ? 1.12 : 1.0)
                    .position(x: thumbX, y: geo.size.height * 0.5)
            }
            .contentShape(Rectangle())
            .onHover { isHoveringOrDragging = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        isHoveringOrDragging = true
                        let norm = min(1.0, max(0.0, Double((g.location.x - thumbR) / usableW)))
                        let next = range.lowerBound + norm * (range.upperBound - range.lowerBound)
                        value = next
                        let bucket = Int((norm * 20.0).rounded())
                        if bucket != lastTickBucket {
                            lastTickBucket = bucket
                            HapticsEngine.tick()
                        }
                    }
                    .onEnded { _ in
                        isHoveringOrDragging = false
                    }
            )
        }
        .frame(height: 20)
        .accessibilityElement()
        .accessibilityValue("\(Int((progress * 100).rounded()))%")
        .accessibilityAdjustableAction { dir in
            let step = (range.upperBound - range.lowerBound) * 0.05
            switch dir {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }
}

// MARK: - 6. 宣纸墨框输入原语（替代全部 `.roundedBorder` 与裸 `TextEditor`，占位符满对比度 `>= 4.98:1`）

public struct OrchardTextField: View {
    public let placeholder: String
    @Binding public var text: String
    public var icon: String?
    public var monospaced: Bool
    public var compact: Bool
    public var fontSize: CGFloat?
    public var fontWeight: Font.Weight
    public let palette: OrchardPalette
    public var onSubmit: (() -> Void)?

    @FocusState private var isFocused: Bool
    @ViewState private var clearHovered: Bool = false

    public init(
        _ placeholder: String,
        text: Binding<String>,
        icon: String? = nil,
        monospaced: Bool = false,
        compact: Bool = false,
        fontSize: CGFloat? = nil,
        fontWeight: Font.Weight = .regular,
        palette: OrchardPalette,
        onSubmit: (() -> Void)? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.icon = icon
        self.monospaced = monospaced
        self.compact = compact
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.palette = palette
        self.onSubmit = onSubmit
    }

    public var body: some View {
        let resolvedSize = fontSize ?? (compact ? 10.5 : 11.5)
        HStack(spacing: 5) {
            if let ic = icon {
                Image(systemName: ic)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                    .foregroundStyle(isFocused ? palette.brand : palette.inkFaint)
            }

            TextField(
                "",
                text: $text,
                prompt: Text(placeholder).foregroundColor(palette.inkFaint)
            )
            .textFieldStyle(.plain)
            .font(.system(size: resolvedSize, weight: fontWeight, design: monospaced ? .monospaced : .default))
            .foregroundStyle(palette.ink)
            .focused($isFocused)
            .onSubmit {
                onSubmit?()
            }

            if !text.isEmpty && isFocused {
                Button {
                    HapticsEngine.tick()
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(clearHovered ? palette.ink : palette.inkSoft)
                        .frame(width: 15, height: 15)
                        .background(
                            clearHovered ? palette.trayBg.opacity(1.6) : palette.trayBg,
                            in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .onHover { clearHovered = $0 }
                .help("清空输入")
            }
        }
        .padding(.horizontal, compact ? 7 : 8.5)
        .padding(.vertical, compact ? 4 : 5.5)
        .background(
            palette.cardRaised,
            in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                .strokeBorder(
                    isFocused ? palette.brand.opacity(0.85) : palette.lineStrong.opacity(0.78),
                    lineWidth: isFocused ? 1.2 : 0.95
                )
        )
    }
}

/// 宣纸多行备注输入槽（带聚焦朱砂细边，替代多行 `.roundedBorder` `TextField`）
public struct OrchardTextArea: View {
    public let placeholder: String
    @Binding public var text: String
    public var lineLimitRange: ClosedRange<Int>
    public let palette: OrchardPalette

    @FocusState private var isFocused: Bool

    public init(
        _ placeholder: String,
        text: Binding<String>,
        lineLimit: ClosedRange<Int> = 2...4,
        palette: OrchardPalette
    ) {
        self.placeholder = placeholder
        self._text = text
        self.lineLimitRange = lineLimit
        self.palette = palette
    }

    public var body: some View {
        TextField(
            "",
            text: $text,
            prompt: Text(placeholder).foregroundColor(palette.inkFaint),
            axis: .vertical
        )
        .textFieldStyle(.plain)
        .lineLimit(lineLimitRange)
        .font(.system(size: 11))
        .foregroundStyle(palette.ink)
        .focused($isFocused)
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6)
        .background(
            palette.cardRaised,
            in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                .strokeBorder(
                    isFocused ? palette.brand.opacity(0.85) : palette.lineStrong.opacity(0.78),
                    lineWidth: isFocused ? 1.2 : 0.95
                )
        )
    }
}

/// 宣纸手札多行墨框 `OrchardManuscriptEditor`（替代裸 `TextEditor`，内置获焦朱砂框、满对比度占位语与隐藏厚灰滚动条）
public struct OrchardManuscriptEditor: View {
    public let placeholder: String
    @Binding public var text: String
    public var height: CGFloat
    public var serif: Bool
    public let palette: OrchardPalette

    @FocusState private var isFocused: Bool

    public init(
        placeholder: String,
        text: Binding<String>,
        height: CGFloat = 84,
        serif: Bool = false,
        palette: OrchardPalette
    ) {
        self.placeholder = placeholder
        self._text = text
        self.height = height
        self.serif = serif
        self.palette = palette
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(size: serif ? 11.5 : 12, design: serif ? .serif : .default))
                .foregroundStyle(palette.ink)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($isFocused)
                .padding(7)

            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: serif ? 11.2 : 11.5, design: serif ? .serif : .default))
                    .foregroundStyle(palette.inkFaint)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 13)
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
        .background(
            palette.cardRaised,
            in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(
                    isFocused ? palette.brand.opacity(0.85) : palette.lineStrong.opacity(0.82),
                    lineWidth: isFocused ? 1.2 : 0.95
                )
        )
    }
}

/// 宣纸密钥/密码输入槽（内置明文/密文切换眼标）
public struct OrchardSecureField: View {
    public let placeholder: String
    @Binding public var text: String
    public var compact: Bool
    public let palette: OrchardPalette
    public var onSubmit: (() -> Void)?

    @FocusState private var isFocused: Bool
    @ViewState private var isRevealed: Bool = false
    @ViewState private var eyeHovered: Bool = false

    public init(
        _ placeholder: String,
        text: Binding<String>,
        compact: Bool = false,
        palette: OrchardPalette,
        onSubmit: (() -> Void)? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.compact = compact
        self.palette = palette
        self.onSubmit = onSubmit
    }

    public var body: some View {
        HStack(spacing: 5) {
            Group {
                if isRevealed {
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(placeholder).foregroundColor(palette.inkFaint)
                    )
                } else {
                    SecureField(
                        "",
                        text: $text,
                        prompt: Text(placeholder).foregroundColor(palette.inkFaint)
                    )
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: compact ? 10.5 : 11, design: .monospaced))
            .foregroundStyle(palette.ink)
            .focused($isFocused)
            .onSubmit {
                onSubmit?()
            }

            Button {
                HapticsEngine.tick()
                isRevealed.toggle()
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(eyeHovered ? palette.ink : palette.inkFaint)
            }
            .buttonStyle(.plain)
            .onHover { eyeHovered = $0 }
            .help(isRevealed ? "隐藏内容" : "显示内容")
        }
        .padding(.horizontal, compact ? 7 : 8.5)
        .padding(.vertical, compact ? 4 : 5.5)
        .background(
            palette.cardRaised,
            in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                .strokeBorder(
                    isFocused ? palette.brand.opacity(0.85) : palette.lineStrong.opacity(0.78),
                    lineWidth: isFocused ? 1.2 : 0.95
                )
        )
    }
}

// MARK: - 7. 宣纸下拉胶囊 `OrchardDropdownPill`、宋韵节气月历 `OrchardDatePill` 与十二时辰日晷 `OrchardTimePill`

public struct OrchardDropdownPill<Value: Hashable>: View {
    public struct Item: Identifiable {
        public let id: Value
        public let label: String
        public init(value: Value, label: String) {
            self.id = value
            self.label = label
        }
    }

    @Binding public var selection: Value
    public let items: [Item]
    public var icon: String?
    public var highlightWhenNonDefault: Value?
    public var accentFruit: FruitKind?
    public let palette: OrchardPalette

    @ViewState private var isOpen: Bool = false
    @ViewState private var isHovered: Bool = false
    @ViewState private var hoveredItemID: Value? = nil

    public init(
        selection: Binding<Value>,
        items: [Item],
        icon: String? = "repeat",
        highlightWhenNonDefault: Value? = nil,
        accentFruit: FruitKind? = .tennis,
        palette: OrchardPalette
    ) {
        self._selection = selection
        self.items = items
        self.icon = icon
        self.highlightWhenNonDefault = highlightWhenNonDefault
        self.accentFruit = accentFruit
        self.palette = palette
    }

    private var activeLabel: String {
        items.first(where: { $0.id == selection })?.label ?? ""
    }

    private var isAccented: Bool {
        if let def = highlightWhenNonDefault {
            return selection != def
        }
        return false
    }

    private var accentFg: Color {
        if let fk = accentFruit { return palette.fruitCat(fk) }
        return palette.brand
    }

    private var accentBg: Color {
        if let fk = accentFruit { return palette.fruitTone(fk) }
        return palette.brandSoft
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                if let ic = icon {
                    Image(systemName: ic)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(activeLabel)
                    .font(.system(size: 10.5, weight: isAccented ? .bold : .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .opacity(0.75)
            }
            .foregroundStyle(isAccented ? accentFg : palette.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                isAccented ? accentBg : (isHovered ? palette.cardRaised : palette.card),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(
                        isAccented ? accentFg.opacity(0.65) : (isHovered ? palette.lineStrong : palette.line),
                        lineWidth: 1
                    )
            )
            .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2.5) {
                ForEach(items) { item in
                    let sel = (item.id == selection)
                    let rowHov = (hoveredItemID == item.id)
                    Button {
                        HapticsEngine.tick()
                        selection = item.id
                        isOpen = false
                    } label: {
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(sel ? palette.brand : Color.clear)
                                .frame(width: 4.5, height: 4.5)
                            Text(item.label)
                                .font(.system(size: 11, weight: sel ? .bold : .medium))
                                .foregroundStyle(sel ? palette.brand : palette.ink)
                            Spacer(minLength: 8)
                            if sel {
                                Text("✓")
                                    .font(.system(size: 10, weight: .bold, design: .serif))
                                    .foregroundStyle(palette.brand)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            sel ? palette.brandSoft : (rowHov ? palette.cardRaised : Color.clear),
                            in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                .strokeBorder(rowHov && !sel ? palette.line : Color.clear, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { h in
                        if h { hoveredItemID = item.id } else if hoveredItemID == item.id { hoveredItemID = nil }
                    }
                }
            }
            .padding(7)
            .frame(minWidth: 132)
            .orchardPopoverChrome(palette: palette)
        }
    }
}

/// 100% 纯自绘宋韵农历节气迷你月历选择器（彻底取代原生 Aqua `DatePicker(.graphical)`，严格遵循账号 `timeZone` 且保留原有时分）
public struct OrchardDatePill: View {
    @Binding public var selection: Date
    public let timeZone: TimeZone
    public let todayYMD: String
    public var isDueAccent: Bool = false
    public let palette: OrchardPalette

    @ViewState private var isOpen: Bool = false
    @ViewState private var isHovered: Bool = false

    public init(
        selection: Binding<Date>,
        timeZone: TimeZone,
        todayYMD: String,
        isDueAccent: Bool = false,
        palette: OrchardPalette
    ) {
        self._selection = selection
        self.timeZone = timeZone
        self.todayYMD = todayYMD
        self.isDueAccent = isDueAccent
        self.palette = palette
    }

    private var formattedYMD: String {
        TimeZoneHelper.wallParts(of: selection, in: timeZone).ymd
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            isOpen.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isDueAccent ? "flag.fill" : "calendar")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isDueAccent ? palette.fruitCat(.lemon) : palette.brand)
                Text(formattedYMD)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                isDueAccent ? palette.fruitTone(.lemon).opacity(0.68) : (isHovered ? palette.cardRaised : palette.card),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(
                        isDueAccent ? palette.fruitCat(.lemon).opacity(0.62) : (isHovered ? palette.lineStrong : palette.line),
                        lineWidth: 1
                    )
            )
            .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            OrchardAlmanacDatePopover(
                selection: $selection,
                timeZone: timeZone,
                todayYMD: todayYMD.isEmpty ? TimeZoneHelper.todayKey(in: timeZone) : todayYMD,
                isDueAccent: isDueAccent,
                palette: palette,
                onPicked: { isOpen = false }
            )
            .orchardPopoverChrome(palette: palette)
        }
    }
}

struct OrchardAlmanacDatePopover: View {
    @Binding var selection: Date
    let timeZone: TimeZone
    let todayYMD: String
    let isDueAccent: Bool
    let palette: OrchardPalette
    let onPicked: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var viewingYear: Int
    @ViewState private var viewingMonth: Int
    @ViewState private var hoveredYMD: String? = nil
    @ViewState private var hoveredQuickKey: String? = nil

    private let weekHeaders = ["一", "二", "三", "四", "五", "六", "日"]
    private let cols = Array(repeating: GridItem(.flexible(), spacing: 2.5), count: 7)

    init(
        selection: Binding<Date>,
        timeZone: TimeZone,
        todayYMD: String,
        isDueAccent: Bool,
        palette: OrchardPalette,
        onPicked: @escaping () -> Void
    ) {
        self._selection = selection
        self.timeZone = timeZone
        self.todayYMD = todayYMD
        self.isDueAccent = isDueAccent
        self.palette = palette
        self.onPicked = onPicked
        let wp = TimeZoneHelper.wallParts(of: selection.wrappedValue, in: timeZone)
        self._viewingYear = ViewState(initialValue: wp.year)
        self._viewingMonth = ViewState(initialValue: wp.month)
    }

    private var selectedYMD: String {
        TimeZoneHelper.wallParts(of: selection, in: timeZone).ymd
    }

    private var gridDays: [String] {
        let firstDays = TimeZoneHelper.daysFromCivil(year: viewingYear, month: viewingMonth, day: 1)
        let dow0Sun = TimeZoneHelper.weekday0Sun(forDays: firstDays)
        let leadingOffset = (dow0Sun + 6) % 7
        return (0..<42).map { idx in
            TimeZoneHelper.ymdFromDays(firstDays - leadingOffset + idx)
        }
    }

    private var nextMondayOffset: Int {
        let dow0Sun = TimeZoneHelper.weekday0Sun(forYMD: todayYMD)
        let iso1Mon = (dow0Sun == 0) ? 7 : dow0Sun
        return (8 - iso1Mon) == 0 ? 7 : (8 - iso1Mon)
    }

    var body: some View {
        let almanac = SolarAlmanac.compute(for: selectedYMD)
        let accentCol = isDueAccent ? palette.fruitCat(.lemon) : palette.brand
        let accentSoft = isDueAccent ? palette.fruitTone(.lemon) : palette.brandSoft

        VStack(alignment: .leading, spacing: 8) {
            // 1. 快选纸签条（今天 · 明天 · 下周一 · +7天）
            HStack(spacing: 4) {
                quickSlip("今天", key: "d0", targetYMD: todayYMD, accent: accentCol)
                quickSlip("明天", key: "d1", targetYMD: TimeZoneHelper.shiftYMD(todayYMD, days: 1), accent: accentCol)
                quickSlip("下周一", key: "mon", targetYMD: TimeZoneHelper.shiftYMD(todayYMD, days: nextMondayOffset), accent: accentCol)
                quickSlip("+7天", key: "d7", targetYMD: TimeZoneHelper.shiftYMD(todayYMD, days: 7), accent: accentCol)
            }

            OrchardHairline(palette: palette, opacity: 0.72)

            // 2. 宋韵年月台头与农历节气小注
            HStack(spacing: 5) {
                Button {
                    shiftMonth(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 22))

                VStack(alignment: .leading, spacing: 0.5) {
                    Text(String(format: "%04d年%d月", viewingYear, viewingMonth))
                        .font(.system(size: 12, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    if let alm = almanac {
                        Text("\(alm.lunarText) · \(alm.currentTerm)")
                            .font(.system(size: 8.8, weight: .medium, design: .serif))
                            .foregroundStyle(palette.inkFaint)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                let todayParsed = TimeZoneHelper.parseYMD(todayYMD)
                if todayParsed?.0 != viewingYear || todayParsed?.1 != viewingMonth {
                    OrchardButton("回到本月", variant: .subtleTint, compact: true, palette: palette) {
                        if let tp = todayParsed {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
                                viewingYear = tp.0
                                viewingMonth = tp.1
                            }
                        }
                    }
                }

                Button {
                    shiftMonth(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, size: 22))
            }

            // 3. 星期栏
            HStack(spacing: 2.5) {
                ForEach(Array(weekHeaders.enumerated()), id: \.offset) { idx, w in
                    Text(w)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(idx >= 5 ? palette.brand.opacity(0.85) : palette.inkFaint)
                        .frame(maxWidth: .infinity)
                }
            }

            // 4. 6 × 7 宋韵宣纸节气日格
            LazyVGrid(columns: cols, spacing: 2.5) {
                ForEach(gridDays, id: \.self) { ymd in
                    let parsed = TimeZoneHelper.parseYMD(ymd) ?? (viewingYear, viewingMonth, 1)
                    let inMonth = (parsed.0 == viewingYear && parsed.1 == viewingMonth)
                    let isSel = (ymd == selectedYMD)
                    let isTod = (ymd == todayYMD)
                    let isHov = (hoveredYMD == ymd)
                    let sub = SolarAlmanac.calendarSubLabel(for: ymd)
                    let holiday = CnHolidayCalendar.badge(for: ymd)

                    Button {
                        pickYMD(ymd)
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            VStack(spacing: 0.5) {
                                Text("\(parsed.2)")
                                    .font(.system(size: 10.5, weight: (isSel || isTod) ? .bold : .medium, design: .monospaced))
                                    .foregroundStyle(
                                        isSel ? accentCol : (isTod ? palette.brand : palette.ink)
                                    )
                                Text(sub.text)
                                    .font(.system(size: 7.8, weight: sub.isSolarTermOrFestival ? .bold : .medium))
                                    .foregroundStyle(
                                        sub.isSolarTermOrFestival ? palette.brand : palette.inkFaint
                                    )
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 30)

                            if let hb = holiday {
                                Text(hb.rawValue)
                                    .font(.system(size: 6.8, weight: .bold))
                                    .foregroundStyle(hb == .rest ? palette.statusJade : palette.brand)
                                    .padding(.top, 1.5)
                                    .padding(.trailing, 2)
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(
                                    isSel
                                        ? accentSoft
                                        : (isHov
                                            ? palette.cardRaised
                                            : (isTod ? palette.brandSoft.opacity(0.36) : palette.card.opacity(inMonth ? 0.65 : 0.22)))
                                )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(
                                    isSel
                                        ? accentCol
                                        : (isHov ? palette.lineStrong : (isTod ? palette.brand.opacity(0.45) : palette.line.opacity(inMonth ? 0.52 : 0.20))),
                                    lineWidth: isSel ? 1.3 : 0.8
                                )
                        )
                        .opacity(inMonth ? 1.0 : 0.44)
                    }
                    .buttonStyle(.plain)
                    .onHover { h in
                        if h { hoveredYMD = ymd } else if hoveredYMD == ymd { hoveredYMD = nil }
                    }
                }
            }
        }
        .padding(10)
        .frame(width: 256)
    }

    private func quickSlip(_ title: String, key: String, targetYMD: String, accent: Color) -> some View {
        let active = (selectedYMD == targetYMD)
        let hovered = (hoveredQuickKey == key)
        return Button {
            pickYMD(targetYMD)
        } label: {
            Text(title)
                .font(.system(size: 10, weight: active ? .bold : .semibold))
                .foregroundStyle(active ? palette.onBrand : (hovered ? palette.ink : palette.inkSoft))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(
                    active ? accent : (hovered ? palette.cardRaised : palette.card),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .stroke(active ? Color.clear : (hovered ? palette.lineStrong : palette.line), lineWidth: 0.9)
                )
                .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { h in
            if h { hoveredQuickKey = key } else if hoveredQuickKey == key { hoveredQuickKey = nil }
        }
    }

    private func shiftMonth(_ delta: Int) {
        HapticsEngine.tick()
        var nextM = viewingMonth + delta
        var nextY = viewingYear
        while nextM < 1 { nextM += 12; nextY -= 1 }
        while nextM > 12 { nextM -= 12; nextY += 1 }
        withAnimation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84)) {
            viewingYear = nextY
            viewingMonth = nextM
        }
    }

    private func pickYMD(_ ymd: String) {
        HapticsEngine.snap()
        guard let (y, m, d) = TimeZoneHelper.parseYMD(ymd) else { return }
        // 严格保留原先的时分墙钟分量，绝不静默覆盖成 12:00！
        let existing = TimeZoneHelper.wallParts(of: selection, in: timeZone)
        selection = TimeZoneHelper.instant(
            year: y,
            month: m,
            day: d,
            hour: existing.hour,
            minute: existing.minute,
            in: timeZone
        )
        onPicked()
    }
}

/// 宋韵十二时辰日晷刻盘与键入双模时刻选择器 `OrchardTimePill`（支持手拨 24h 日晷指针按 5 分钟磁吸、直接键入 `HH:mm`、`±5m/±15m` 微调与八大常用钟点）
public struct OrchardTimePill: View {
    @Binding public var selection: Date
    public let timeZone: TimeZone
    public let palette: OrchardPalette

    @ViewState private var isOpen: Bool = false
    @ViewState private var isHovered: Bool = false

    public init(selection: Binding<Date>, timeZone: TimeZone, palette: OrchardPalette) {
        self._selection = selection
        self.timeZone = timeZone
        self.palette = palette
    }

    private var hmString: String {
        let wp = TimeZoneHelper.wallParts(of: selection, in: timeZone)
        return String(format: "%02d:%02d", wp.hour, wp.minute)
    }

    public var body: some View {
        Button {
            HapticsEngine.tick()
            isOpen.toggle()
        } label: {
            HStack(spacing: 3.5) {
                Image(systemName: "clock")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.brand)
                Text(hmString)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.ink)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isHovered ? palette.cardRaised : palette.card, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(isHovered ? palette.lineStrong : palette.line, lineWidth: 1)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            OrchardShichenTimePopover(
                selection: $selection,
                timeZone: timeZone,
                palette: palette,
                onDone: { isOpen = false }
            )
            .orchardPopoverChrome(palette: palette)
        }
    }
}

struct OrchardShichenTimePopover: View {
    @Binding var selection: Date
    let timeZone: TimeZone
    let palette: OrchardPalette
    let onDone: () -> Void

    @ViewState private var manualHM: String = ""
    @ViewState private var hoveredPresetIdx: Int? = nil
    @ViewState private var hoveredNudge: Int? = nil
    @ViewState private var lastSnappedTotal: Int = -1

    private let presets: [(Int, Int)] = [
        (8, 30), (9, 0), (10, 0), (12, 0),
        (14, 0), (16, 0), (19, 30), (21, 30)
    ]

    private var currentHM: (hour: Int, minute: Int) {
        let wp = TimeZoneHelper.wallParts(of: selection, in: timeZone)
        return (wp.hour, wp.minute)
    }

    private var hmString: String {
        let hm = currentHM
        return String(format: "%02d:%02d", hm.hour, hm.minute)
    }

    private static func dayPeriodLabel(hour: Int) -> String {
        switch hour {
        case 0..<6: return "凌晨 · 24小时制"
        case 6..<12: return "上午 · 24小时制"
        case 12..<14: return "中午 · 24小时制"
        case 14..<18: return "下午 · 24小时制"
        default: return "晚上 · 24小时制"
        }
    }

    var body: some View {
        let hm = currentHM
        let totalMins = hm.hour * 60 + hm.minute

        VStack(alignment: .leading, spacing: 8) {
            // 1. 顶部时间显示 + 直接输入 `HH:mm` 槽
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(hmString)
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.brand)
                    Text(Self.dayPeriodLabel(hour: hm.hour))
                        .font(.system(size: 9.2, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                }

                Spacer(minLength: 4)

                OrchardTextField(
                    hmString,
                    text: $manualHM,
                    icon: "keyboard",
                    monospaced: true,
                    compact: true,
                    palette: palette
                ) {
                    commitManualInput()
                }
                .frame(width: 84)
                .help("直接输入时间（如 07:45 或 1420）后按回车")
            }

            // 2. 24 小时磁吸指针表盘 + 四档微调
            HStack(spacing: 8) {
                sundialWheel(totalMinutes: totalMins)
                    .frame(width: 112, height: 112)

                VStack(spacing: 5) {
                    Text("微调时间")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(palette.inkFaint)
                    HStack(spacing: 4) {
                        nudgePill("-15分", delta: -15)
                        nudgePill("+15分", delta: 15)
                    }
                    HStack(spacing: 4) {
                        nudgePill("-5分", delta: -5)
                        nudgePill("+5分", delta: 5)
                    }
                    OrchardButton("确定", variant: .primaryVermilion, compact: true, palette: palette) {
                        if !manualHM.trimmingCharacters(in: .whitespaces).isEmpty {
                            commitManualInput()
                        }
                        onDone()
                    }
                }
                .frame(maxWidth: .infinity)
            }

            OrchardHairline(palette: palette, opacity: 0.72)

            // 3. 八大常用钟点快选签
            let cols = Array(repeating: GridItem(.flexible(), spacing: 4.5), count: 4)
            LazyVGrid(columns: cols, spacing: 4.5) {
                ForEach(Array(presets.enumerated()), id: \.offset) { idx, pair in
                    let label = String(format: "%02d:%02d", pair.0, pair.1)
                    let active = (hmString == label)
                    let hov = (hoveredPresetIdx == idx)
                    Button {
                        setHM(hour: pair.0, minute: pair.1)
                        onDone()
                    } label: {
                        Text(label)
                            .font(.system(size: 10, weight: active ? .bold : .medium, design: .monospaced))
                            .foregroundStyle(active ? palette.onBrand : palette.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                active ? palette.brand : (hov ? palette.cardRaised : palette.card),
                                in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                                    .strokeBorder(active ? Color.clear : (hov ? palette.lineStrong : palette.line), lineWidth: 0.85)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in
                        if h { hoveredPresetIdx = idx } else if hoveredPresetIdx == idx { hoveredPresetIdx = nil }
                    }
                }
            }
        }
        .padding(10)
        .frame(width: 244)
    }

    private func sundialWheel(totalMinutes: Int) -> some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let center = CGPoint(x: side * 0.5, y: side * 0.5)
            let outerR = side * 0.46
            let angle = (Double(totalMinutes) / 1440.0) * (2.0 * .pi) - (.pi * 0.5)

            ZStack {
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    let c = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    let r = min(size.width, size.height) * 0.46
                    let dialRect = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: dialRect), with: .color(palette.cardRaised))
                    ctx.stroke(Path(ellipseIn: dialRect), with: .color(palette.lineStrong), lineWidth: 1.0)

                    let innerRect = dialRect.insetBy(dx: 13, dy: 13)
                    ctx.stroke(Path(ellipseIn: innerRect), with: .color(palette.line.opacity(0.6)), lineWidth: 0.7)

                    // 24 小时晷刻（0/6/12/18 加粗朱砂/金刻）
                    for hr in 0..<24 {
                        let a = (Double(hr) / 24.0) * (2.0 * .pi) - (.pi * 0.5)
                        let isCardinal = (hr % 6 == 0)
                        let len: CGFloat = isCardinal ? 6.5 : (hr % 2 == 0 ? 4.2 : 2.5)
                        let p1 = CGPoint(x: c.x + CGFloat(Foundation.cos(a)) * (r - 2), y: c.y + CGFloat(Foundation.sin(a)) * (r - 2))
                        let p2 = CGPoint(x: c.x + CGFloat(Foundation.cos(a)) * (r - 2 - len), y: c.y + CGFloat(Foundation.sin(a)) * (r - 2 - len))
                        var tick = Path()
                        tick.move(to: p1)
                        tick.addLine(to: p2)
                        ctx.stroke(
                            tick,
                            with: .color(isCardinal ? palette.goldAccent : palette.inkFaint.opacity(0.65)),
                            lineWidth: isCardinal ? 1.3 : 0.8
                        )
                    }

                    // 朱砂晷针
                    let needleR = r - 9
                    let tip = CGPoint(
                        x: c.x + CGFloat(Foundation.cos(angle)) * needleR,
                        y: c.y + CGFloat(Foundation.sin(angle)) * needleR
                    )
                    var needle = Path()
                    needle.move(to: c)
                    needle.addLine(to: tip)
                    ctx.stroke(needle, with: .color(palette.brand), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))

                    ctx.fill(
                        Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)),
                        with: .color(palette.brand)
                    )
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)),
                        with: .color(palette.goldAccent)
                    )
                }

                // 四正方位数字（00 / 06 / 12 / 18）
                Text("00").font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.inkFaint).offset(y: -outerR + 14)
                Text("12").font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.inkFaint).offset(y: outerR - 14)
                Text("06").font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.inkFaint).offset(x: outerR - 15)
                Text("18").font(.system(size: 7.5, weight: .bold, design: .monospaced)).foregroundStyle(palette.inkFaint).offset(x: -outerR + 15)
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        let dx = Double(g.location.x - center.x)
                        let dy = Double(g.location.y - center.y)
                        var theta = Foundation.atan2(dy, dx) + (.pi * 0.5)
                        if theta < 0 { theta += 2.0 * .pi }
                        let rawMins = Int(((theta / (2.0 * .pi)) * 1440.0).rounded()) % 1440
                        let snapped = ((rawMins + 2) / 5 * 5) % 1440
                        if snapped != lastSnappedTotal {
                            lastSnappedTotal = snapped
                            setHM(hour: snapped / 60, minute: snapped % 60)
                        }
                    }
            )
        }
        .help("拖动表盘指针选择时间（每次 5 分钟）")
    }

    private func nudgePill(_ label: String, delta: Int) -> some View {
        let hov = (hoveredNudge == delta)
        return Button {
            shiftMinutes(delta)
        } label: {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(hov ? palette.ink : palette.inkSoft)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3.5)
                .background(hov ? palette.cardRaised : palette.card, in: Capsule())
                .overlay(Capsule().stroke(hov ? palette.lineStrong : palette.line, lineWidth: 0.85))
                .clipShape(Capsule())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { h in
            if h { hoveredNudge = delta } else if hoveredNudge == delta { hoveredNudge = nil }
        }
    }

    private func commitManualInput() {
        let raw = manualHM.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
        guard !raw.isEmpty else { return }
        var parsedH: Int?
        var parsedM: Int?
        if raw.contains(":") {
            let parts = raw.split(separator: ":")
            if parts.count >= 2 {
                parsedH = Int(parts[0])
                parsedM = Int(parts[1])
            }
        } else if raw.count == 4, let num = Int(raw) {
            parsedH = num / 100
            parsedM = num % 100
        } else if raw.count == 3, let num = Int(raw) {
            parsedH = num / 100
            parsedM = num % 100
        } else if let hOnly = Int(raw) {
            parsedH = hOnly
            parsedM = 0
        }
        if let h = parsedH, let m = parsedM, (0...23).contains(h), (0...59).contains(m) {
            setHM(hour: h, minute: m)
            manualHM = ""
        }
    }

    private func setHM(hour: Int, minute: Int) {
        HapticsEngine.tick()
        let wp = TimeZoneHelper.wallParts(of: selection, in: timeZone)
        selection = TimeZoneHelper.instant(year: wp.year, month: wp.month, day: wp.day, hour: hour, minute: minute, in: timeZone)
    }

    private func shiftMinutes(_ delta: Int) {
        let hm = currentHM
        let total = (hm.hour * 60 + hm.minute + delta + 1440) % 1440
        setHM(hour: total / 60, minute: total % 60)
    }
}

// MARK: - 8. 实体宣纸键帽徽标 `OrchardKeycapBadge`

public struct OrchardKeycapBadge: View {
    public let keys: [String]
    public let palette: OrchardPalette

    public init(_ keys: [String], palette: OrchardPalette) {
        self.keys = keys
        self.palette = palette
    }

    public var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                Text(k)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        palette.cardRaised,
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(palette.lineStrong, lineWidth: 0.9)
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.28 : 0.06), radius: 0, x: 0, y: 1)
            }
        }
    }
}

// MARK: - 9. 零系统 `NSMenu` 右键透传拦截桥接与定制文房动作匣（彻底取代全站 7 处原生冷灰 `.contextMenu`）

/// 仅拦截鼠标右键 / Control+左键，其余所有左键点击、悬停、滚轮与拖拽 100% 零干扰透传给下层 SwiftUI 视图树。
private final class RightClickPassthroughNSView: NSView {
    var onSecondaryClick: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard bounds.contains(point), let ev = NSApp.currentEvent else {
            return nil
        }
        switch ev.type {
        case .rightMouseDown, .rightMouseUp:
            return self
        case .leftMouseDown where ev.modifierFlags.contains(.control),
             .leftMouseUp where ev.modifierFlags.contains(.control):
            return self
        default:
            return nil
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onSecondaryClick?()
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onSecondaryClick?()
        } else {
            super.mouseDown(with: event)
        }
    }
}

private struct RightClickInterceptorRepresentable: NSViewRepresentable {
    let onSecondaryClick: () -> Void

    func makeNSView(context: Context) -> RightClickPassthroughNSView {
        let v = RightClickPassthroughNSView()
        v.onSecondaryClick = onSecondaryClick
        return v
    }

    func updateNSView(_ nsView: RightClickPassthroughNSView, context: Context) {
        nsView.onSecondaryClick = onSecondaryClick
    }
}

private struct OrchardContextPopoverModifier<MenuContent: View>: ViewModifier {
    let palette: OrchardPalette
    let arrowEdge: Edge
    @ViewBuilder let menuContent: (@escaping () -> Void) -> MenuContent

    @ViewState private var isPresented: Bool = false

    func body(content: Content) -> some View {
        content
            .overlay(
                RightClickInterceptorRepresentable {
                    HapticsEngine.tick()
                    isPresented = true
                }
            )
            .popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
                menuContent {
                    isPresented = false
                }
                .orchardPopoverChrome(palette: palette)
            }
    }
}

extension View {
    /// 替代原生冷灰 `.contextMenu`：右键或 Control+左键时展开六色东方文房定制菜单弹层。
    public func orchardContextPopover<MenuContent: View>(
        palette: OrchardPalette,
        arrowEdge: Edge = .bottom,
        @ViewBuilder content: @escaping (@escaping () -> Void) -> MenuContent
    ) -> some View {
        modifier(OrchardContextPopoverModifier(palette: palette, arrowEdge: arrowEdge, menuContent: content))
    }
}

/// 定制文房菜单项行（带悬停宣纸提亮、按压缩放，以及遵循 `AGENTS.md` `ignoreKeyRepeat` 的两步朱砂删除确认）
public struct OrchardMenuRow: View {
    public let title: String
    public var confirmTitle: String?
    public var systemImage: String?
    public var trailingBadge: String?
    public var accentTint: Color?
    public var isDestructiveTwoStep: Bool
    public let palette: OrchardPalette
    public let action: () -> Void

    @ViewState private var isHovered: Bool = false
    @ViewState private var isConfirmingDestructive: Bool = false

    public init(
        _ title: String,
        confirmTitle: String? = nil,
        systemImage: String? = nil,
        trailingBadge: String? = nil,
        accentTint: Color? = nil,
        isDestructive: Bool = false,
        requiresTwoStepConfirm: Bool = false,
        isDestructiveTwoStep: Bool = false,
        palette: OrchardPalette,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.confirmTitle = confirmTitle
        self.systemImage = systemImage
        self.trailingBadge = trailingBadge
        self.accentTint = accentTint
        self.isDestructiveTwoStep = isDestructiveTwoStep || requiresTwoStepConfirm || (isDestructive && confirmTitle != nil)
        self.palette = palette
        self.action = action
    }

    public var body: some View {
        Button {
            if isDestructiveTwoStep {
                if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true {
                    return
                }
                if !isConfirmingDestructive {
                    HapticsEngine.tick()
                    isConfirmingDestructive = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        isConfirmingDestructive = false
                    }
                    return
                }
                isConfirmingDestructive = false
                HapticsEngine.snap()
                action()
            } else {
                HapticsEngine.tick()
                action()
            }
        } label: {
            let fg: Color = isConfirmingDestructive
                ? palette.onBrand
                : (accentTint ?? (isHovered ? palette.ink : palette.inkSoft))
            HStack(spacing: 6.5) {
                if let icon = systemImage {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isConfirmingDestructive ? palette.onBrand : (accentTint ?? palette.brand))
                        .frame(width: 15)
                }
                Text(isConfirmingDestructive ? (confirmTitle ?? "再点确认 · \(title)") : title)
                    .font(.system(size: 11, weight: isConfirmingDestructive ? .bold : .medium))
                    .foregroundStyle(fg)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if let badge = trailingBadge, !isConfirmingDestructive {
                    Text(badge)
                        .font(.system(size: 9, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.inkFaint)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                isConfirmingDestructive
                    ? palette.brand
                    : (isHovered ? palette.cardRaised : Color.clear),
                in: RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.xs, style: .continuous)
                    .strokeBorder(
                        isConfirmingDestructive ? Color.clear : (isHovered ? palette.line : Color.clear),
                        lineWidth: 0.85
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isHovered = $0 }
    }
}
