import GuoQianDeskCore
import SwiftUI

/// 小红书 `@Z设计师` 灵感组件 05：昼 · 宣纸 / 夜 · 炉火 / 窗 · 琉璃「元素辉光粒子主题胶囊」。
/// 激活「炉火夜读」时燃起暖琥珀微火苗粒子并在胶囊底缘投射辉光倒影（开启系统「减弱动态效果」时自动停用无限粒子动画）。
public struct ElementalThemeSwitcher: View {
    public let current: WorkspaceCoordinator.ThemeStyle
    public let palette: OrchardPalette
    public let onSelect: (WorkspaceCoordinator.ThemeStyle) -> Void
    public var onSelectWithOrigin: ((WorkspaceCoordinator.ThemeStyle, Double) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        current: WorkspaceCoordinator.ThemeStyle,
        palette: OrchardPalette,
        onSelect: @escaping (WorkspaceCoordinator.ThemeStyle) -> Void,
        onSelectWithOrigin: ((WorkspaceCoordinator.ThemeStyle, Double) -> Void)? = nil
    ) {
        self.current = current
        self.palette = palette
        self.onSelect = onSelect
        self.onSelectWithOrigin = onSelectWithOrigin
    }

    public var body: some View {
        let allStyles = WorkspaceCoordinator.ThemeStyle.allCases
        HStack(spacing: 6) {
            ForEach(Array(allStyles.enumerated()), id: \.element.rawValue) { index, style in
                let active = (current == style)
                let approxOriginX = 0.18 + Double(index) * 0.22
                Button {
                    HapticsEngine.snap()
                    if let withOrigin = onSelectWithOrigin {
                        withOrigin(style, approxOriginX)
                    } else {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.80)) {
                            onSelect(style)
                        }
                    }
                } label: {
                    ZStack {
                        Capsule()
                            .fill(pillBackground(for: style, active: active))
                        if active && style == .emberNight {
                            EmberSparkOverlay()
                                .clipShape(Capsule())
                        }
                        HStack(spacing: 4) {
                            Image(systemName: iconName(for: style))
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(iconColor(for: style, active: active))
                            Text(style.title)
                                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                                .foregroundStyle(textColor(for: style, active: active))
                        }
                        .padding(.horizontal, 8)
                    }
                    .frame(height: 25)
                    .overlay(
                        Capsule()
                            .strokeBorder(borderColor(for: style, active: active), lineWidth: 1)
                    )
                    .shadow(
                        color: active ? glowColor(for: style) : .clear,
                        radius: 6,
                        y: 2
                    )
                }
                .buttonStyle(.plain)
                .magneticPull(strength: 0.18, maxOffset: 2.2)
                .accessibilityLabel("主题：\(style.title)")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func iconName(for style: WorkspaceCoordinator.ThemeStyle) -> String {
        switch style {
        case .solarPaper: return "sun.max.fill"
        case .emberNight: return "flame.fill"
        case .morningGlass: return "sparkles.rectangle.stack.fill"
        }
    }

    private func pillBackground(for style: WorkspaceCoordinator.ThemeStyle, active: Bool) -> Color {
        guard active else { return palette.trayBg }
        switch style {
        case .solarPaper: return Color(hex: "#FBF1D8")
        case .emberNight: return Color(hex: "#331D17")
        case .morningGlass: return Color(hex: "#E9F3EE")
        }
    }

    private func iconColor(for style: WorkspaceCoordinator.ThemeStyle, active: Bool) -> Color {
        guard active else { return palette.inkFaint }
        switch style {
        case .solarPaper: return Color(hex: "#C9851E")
        case .emberNight: return Color(hex: "#FF7D54")
        case .morningGlass: return Color(hex: "#3E7B67")
        }
    }

    private func textColor(for style: WorkspaceCoordinator.ThemeStyle, active: Bool) -> Color {
        guard active else { return palette.inkSoft }
        switch style {
        case .solarPaper: return Color(hex: "#3E2D14")
        case .emberNight: return Color(hex: "#FFE9DC")
        case .morningGlass: return Color(hex: "#1E3B31")
        }
    }

    private func borderColor(for style: WorkspaceCoordinator.ThemeStyle, active: Bool) -> Color {
        guard active else { return palette.line }
        switch style {
        case .solarPaper: return Color(hex: "#DFB86C")
        case .emberNight: return Color(hex: "#EF7A63")
        case .morningGlass: return Color(hex: "#84B9A6")
        }
    }

    private func glowColor(for style: WorkspaceCoordinator.ThemeStyle) -> Color {
        switch style {
        case .solarPaper: return Color(hex: "#F2C14E").opacity(0.32)
        case .emberNight: return Color(hex: "#EF7A63").opacity(0.45)
        case .morningGlass: return Color(hex: "#84B9A6").opacity(0.32)
        }
    }
}

private struct EmberSparkOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var rise: Bool = false

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [Color(hex: "#FF7D54").opacity(0.35), .clear],
                center: .bottom,
                startRadius: 2,
                endRadius: 34
            )
            if !reduceMotion {
                ForEach(0..<4, id: \.self) { idx in
                    Circle()
                        .fill(idx.isMultiple(of: 2) ? Color(hex: "#FFB75E") : Color(hex: "#FF6B4A"))
                        .frame(width: 2.4, height: 2.4)
                        .offset(
                            x: CGFloat(idx - 2) * 9 + 4,
                            y: rise ? -9 : 8
                        )
                        .opacity(rise ? 0.15 : 0.85)
                        .animation(
                            .easeOut(duration: 1.3 + Double(idx) * 0.18).repeatForever(autoreverses: false),
                            value: rise
                        )
                }
            }
        }
        .onAppear {
            if !reduceMotion {
                rise = true
            }
        }
        .allowsHitTesting(false)
    }
}

/// 小红书灵感组件 06：手撕微卷台历日牌 + 二十四节气篆印（切日或点回今天时触发纸页微卷撕落动效）。
public struct TearOffDayBadge: View {
    public let dayYMD: String
    public let isToday: Bool
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let unlockedSealCount: Int
    public let palette: OrchardPalette
    public let onTapToday: () -> Void
    public var onTapSolarTerm: (() -> Void)?
    public var onInteractiveHoverChanged: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var tearing: Bool = false
    @ViewState private var isSealHovered: Bool = false

    public init(
        dayYMD: String,
        isToday: Bool,
        almanac: SolarAlmanac.AlmanacSnapshot?,
        unlockedSealCount: Int = 0,
        palette: OrchardPalette,
        onTapToday: @escaping () -> Void,
        onTapSolarTerm: (() -> Void)? = nil,
        onInteractiveHoverChanged: ((Bool) -> Void)? = nil
    ) {
        self.dayYMD = dayYMD
        self.isToday = isToday
        self.almanac = almanac
        self.unlockedSealCount = unlockedSealCount
        self.palette = palette
        self.onTapToday = onTapToday
        self.onTapSolarTerm = onTapSolarTerm
        self.onInteractiveHoverChanged = onInteractiveHoverChanged
    }

    private var dayNumText: String {
        guard let (_, _, d) = TimeZoneHelper.parseYMD(dayYMD) else { return "17" }
        return String(d)
    }

    private var monthWeekdayText: String {
        guard let (_, m, _) = TimeZoneHelper.parseYMD(dayYMD) else { return "" }
        let cnMonths = ["一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月"]
        let cnWeeks = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        let dow = TimeZoneHelper.weekday0Sun(forYMD: dayYMD)
        return "\(cnMonths[max(0, min(11, m - 1))]) · \(cnWeeks[max(0, min(6, dow))])"
    }

    public var body: some View {
        HStack(spacing: 7) {
            Button {
                HapticsEngine.snap()
                if !reduceMotion {
                    withAnimation(.easeIn(duration: 0.16)) {
                        tearing = true
                    }
                }
                onTapToday()
                if !reduceMotion {
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 170_000_000)
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            tearing = false
                        }
                    }
                }
            } label: {
                VStack(spacing: 0) {
                    ZStack {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 7,
                            bottomLeadingRadius: 0,
                            bottomTrailingRadius: 0,
                            topTrailingRadius: 7
                        )
                        .fill(isToday ? palette.brand : palette.lineStrong)
                        .frame(width: 40, height: 9)

                        HStack(spacing: 14) {
                            Circle().fill(palette.bg).frame(width: 3.0, height: 3.0)
                            Circle().fill(palette.bg).frame(width: 3.0, height: 3.0)
                        }
                    }

                    Text(dayNumText)
                        .font(.system(size: 18.5, weight: .bold, design: .rounded))
                        .foregroundStyle(palette.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .frame(width: 40, height: 26)
                        .background(palette.cardRaised)
                }
                .frame(width: 40, height: 35)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isToday ? palette.brand.opacity(0.65) : palette.lineStrong, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(palette.isDark ? 0.32 : 0.08), radius: 3, y: 1.5)
                .rotation3DEffect(
                    .degrees((tearing && !reduceMotion) ? -38 : 0),
                    axis: (x: 1, y: -0.35, z: 0),
                    anchor: .top,
                    perspective: 0.5
                )
            }
            .buttonStyle(.plain)
            .help(isToday ? "今日台历签" : "点击撕回今天")
            .accessibilityLabel("\(monthWeekdayText) \(dayNumText) 日，\(isToday ? "今天" : "点击返回今天")")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(monthWeekdayText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if isToday, let lunar = almanac?.lunarText {
                        ViewThatFits(in: .horizontal) {
                            Text(lunar)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkFaint)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Color.clear.frame(width: 0, height: 1)
                        }
                    }

                    if !isToday {
                        Button("回今天") {
                            HapticsEngine.tick()
                            onTapToday()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(palette.brandSoft, in: Capsule())
                        .fixedSize()
                    }
                }

                if let alm = almanac {
                    HStack(spacing: 4) {
                        Button {
                            HapticsEngine.tick()
                            onTapSolarTerm?()
                        } label: {
                            HStack(spacing: 3) {
                                Text("\(alm.currentTerm)·\(alm.pentadOrder)")
                                    .font(.system(size: 10, weight: .semibold, design: .serif))
                                if unlockedSealCount > 0 {
                                    Text("印\(unlockedSealCount)")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .opacity(0.92)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .opacity(isSealHovered ? 1.0 : 0.65)
                            }
                            .foregroundStyle(alm.isExactTermDay ? palette.onBrand : palette.brand)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(alm.isExactTermDay ? palette.brand : palette.brandSoft.opacity(isSealHovered ? 1.0 : 0.85))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(palette.brand.opacity(isSealHovered ? 0.65 : 0.34), lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                        .onHover { h in
                            isSealHovered = h
                            onInteractiveHoverChanged?(h)
                        }
                        .help("掀开「四时印谱 · 二十四节气藏印匣」（已解锁 \(unlockedSealCount)/24 枚）")

                        ViewThatFits(in: .horizontal) {
                            Text(alm.phenology)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkFaint)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Color.clear.frame(width: 0, height: 1)
                        }
                    }
                }
            }
        }
    }
}

/// 小红书灵感组件 07：触控板机械棘轮调时旋钮（支持手势圆周拨动与无障碍步进调节）。
public struct HapticTimeDial: View {
    @Binding public var minutesValue: Int
    public let range: ClosedRange<Int>
    public let step: Int
    public let palette: OrchardPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var dragStartValue: Int?

    public init(
        minutesValue: Binding<Int>,
        range: ClosedRange<Int> = 5...90,
        step: Int = 5,
        palette: OrchardPalette
    ) {
        self._minutesValue = minutesValue
        self.range = range
        self.step = step
        self.palette = palette
    }

    private var dialAngle: Double {
        let span = max(1, range.upperBound - range.lowerBound)
        let norm = Double(minutesValue - range.lowerBound) / Double(span)
        return -135.0 + norm * 270.0
    }

    private var dialBackgroundColors: [Color] {
        palette.isDark
            ? [Color(hex: "#353029"), Color(hex: "#1E1A16")]
            : [Color(hex: "#FAF6EE"), Color(hex: "#E5DDD0")]
    }

    private var dialKnobView: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: dialBackgroundColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(palette.lineStrong, lineWidth: 1))

            DialTicksCanvas(tickColor: palette.inkFaint.opacity(0.55))

            Capsule()
                .fill(palette.brand)
                .frame(width: 2.4, height: 7)
                .offset(y: -7)
                .rotationEffect(.degrees(dialAngle))
        }
        .frame(width: 30, height: 30)
        .shadow(color: Color.black.opacity(0.14), radius: 2, y: 1)
        .gesture(dialDragGesture)
        .help("上下/左右拨动棘轮旋钮调节专注分钟数")
    }

    private var dialDragGesture: some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { g in
                if dragStartValue == nil { dragStartValue = minutesValue }
                let deltaSteps = Int((-g.translation.height + g.translation.width) / 10.0)
                let raw = (dragStartValue ?? minutesValue) + deltaSteps * step
                let clamped = min(range.upperBound, max(range.lowerBound, (raw / step) * step))
                if clamped != minutesValue {
                    minutesValue = clamped
                    HapticsEngine.tick()
                }
            }
            .onEnded { _ in
                dragStartValue = nil
            }
    }

    public var body: some View {
        HStack(spacing: 8) {
            dialKnobView

            Text("\(minutesValue)m")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(palette.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(minutesValue)))
                .frame(width: 32, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("番茄专注默认时长")
        .accessibilityValue("\(minutesValue) 分钟")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment:
                minutesValue = min(range.upperBound, minutesValue + step)
            case .decrement:
                minutesValue = max(range.lowerBound, minutesValue - step)
            @unknown default:
                break
            }
        }
    }
}

private struct DialTicksCanvas: View {
    let tickColor: Color

    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cx: CGFloat = size.width * 0.5
            let cy: CGFloat = size.height * 0.5
            let outerR: CGFloat = size.width * 0.5 - 2.5
            let innerR: CGFloat = outerR - 2.5
            for i in 0...12 {
                let rad: Double = (-135.0 + Double(i) * 22.5) * Double.pi / 180.0
                let dx: CGFloat = CGFloat(Foundation.cos(rad))
                let dy: CGFloat = CGFloat(Foundation.sin(rad))
                let p1 = CGPoint(x: cx + dx * innerR, y: cy + dy * innerR)
                let p2 = CGPoint(x: cx + dx * outerR, y: cy + dy * outerR)
                var tick = Path()
                tick.move(to: p1)
                tick.addLine(to: p2)
                ctx.stroke(tick, with: .color(tickColor), lineWidth: 1)
            }
        }
    }
}
