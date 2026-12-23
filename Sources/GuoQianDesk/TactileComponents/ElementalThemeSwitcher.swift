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

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 3)

    public var body: some View {
        let allStyles = WorkspaceCoordinator.ThemeStyle.allCases
        LazyVGrid(columns: columns, spacing: 5) {
            ForEach(Array(allStyles.enumerated()), id: \.element.rawValue) { index, style in
                let active = (current == style)
                let targetPalette = OrchardPalette.resolve(style)
                let col = index % 3
                let approxOriginX = 0.20 + Double(col) * 0.30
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
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .fill(active ? targetPalette.card : palette.trayBg)
                        if active && style == .emberNight {
                            EmberSparkOverlay()
                                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                        } else if active && style == .festiveGilded {
                            GildedFoilSparkOverlay()
                                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                        }
                        HStack(spacing: 4) {
                            // 真实双半圆纸色/印泥色微样标（一眼看清各主题真实底色与强调色）
                            ZStack {
                                Circle()
                                    .fill(targetPalette.bg)
                                Circle()
                                    .trim(from: 0.5, to: 1.0)
                                    .fill(targetPalette.brand)
                                    .rotationEffect(.degrees(-45))
                                Circle()
                                    .strokeBorder(targetPalette.lineStrong, lineWidth: 0.8)
                            }
                            .frame(width: 11, height: 11)

                            Text(style.title)
                                .font(.system(size: 10, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? targetPalette.ink : palette.inkSoft)
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                        }
                        .padding(.horizontal, 6)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 27)
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .strokeBorder(
                                active ? targetPalette.brand.opacity(0.85) : palette.line,
                                lineWidth: active ? 1.2 : 0.9
                            )
                    )
                    .shadow(
                        color: active ? targetPalette.brand.opacity(0.22) : .clear,
                        radius: 5,
                        y: 1.5
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("主题：\(style.title)（\(style.materialSubtitle)）")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }
}

private struct GildedFoilSparkOverlay: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var twinkle: Bool = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(hex: "#FFE29A").opacity(0.38),
                    Color.clear,
                    Color(hex: "#F5B8A8").opacity(0.26)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if !reduceMotion {
                ForEach(0..<4, id: \.self) { idx in
                    Circle()
                        .fill(Color(hex: "#D89A26"))
                        .frame(width: 2.2, height: 2.2)
                        .offset(x: CGFloat(idx - 2) * 11 + 5, y: idx.isMultiple(of: 2) ? -5 : 5)
                        .opacity(twinkle ? 0.85 : 0.22)
                        .animation(
                            .easeInOut(duration: 1.1 + Double(idx) * 0.2).repeatForever(autoreverses: true),
                            value: twinkle
                        )
                }
            }
        }
        .onAppear {
            if !reduceMotion { twinkle = true }
        }
        .allowsHitTesting(false)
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
    public let isBirthdaySpecialDay: Bool
    public let recipientName: String
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let unlockedSealCount: Int
    public var commemorativeText: String?
    public let palette: OrchardPalette
    public let onTapToday: () -> Void
    public var onTapSolarTerm: (() -> Void)?
    public var onReplayBirthdayGift: (() -> Void)?
    public var onOpenCommemorative: (() -> Void)?
    public var onInteractiveHoverChanged: ((Bool) -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var tearing: Bool = false
    @ViewState private var isSealHovered: Bool = false
    @ViewState private var isGiftHovered: Bool = false

    public init(
        dayYMD: String,
        isToday: Bool,
        isBirthdaySpecialDay: Bool = false,
        recipientName: String = "挚友",
        almanac: SolarAlmanac.AlmanacSnapshot?,
        unlockedSealCount: Int = 0,
        commemorativeText: String? = nil,
        palette: OrchardPalette,
        onTapToday: @escaping () -> Void,
        onTapSolarTerm: (() -> Void)? = nil,
        onReplayBirthdayGift: (() -> Void)? = nil,
        onOpenCommemorative: (() -> Void)? = nil,
        onInteractiveHoverChanged: ((Bool) -> Void)? = nil
    ) {
        self.dayYMD = dayYMD
        self.isToday = isToday
        self.isBirthdaySpecialDay = isBirthdaySpecialDay
        self.recipientName = recipientName
        self.almanac = almanac
        self.unlockedSealCount = unlockedSealCount
        self.commemorativeText = commemorativeText
        self.palette = palette
        self.onTapToday = onTapToday
        self.onTapSolarTerm = onTapSolarTerm
        self.onReplayBirthdayGift = onReplayBirthdayGift
        self.onOpenCommemorative = onOpenCommemorative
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
                        .fill(
                            (isBirthdaySpecialDay || palette.isFestiveGilded)
                                ? AnyShapeStyle(
                                    LinearGradient(
                                        colors: [palette.sealVermilion, palette.goldAccent],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                : AnyShapeStyle(isToday ? palette.brand : palette.lineStrong)
                        )
                        .frame(width: 40, height: 9)

                        HStack(spacing: 14) {
                            Circle()
                                .fill((isBirthdaySpecialDay || palette.isFestiveGilded) ? palette.onSeal : palette.bg)
                                .frame(width: 3.0, height: 3.0)
                            Circle()
                                .fill((isBirthdaySpecialDay || palette.isFestiveGilded) ? palette.onSeal : palette.bg)
                                .frame(width: 3.0, height: 3.0)
                        }
                    }

                    Text(dayNumText)
                        .font(.system(size: 18, weight: .bold, design: .serif))
                        .foregroundStyle(isBirthdaySpecialDay ? palette.brand : palette.ink)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .frame(width: 40, height: 26)
                        .background(palette.cardRaised)
                }
                .frame(width: 40, height: 35)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            (isBirthdaySpecialDay || palette.isFestiveGilded)
                                ? palette.goldAccent.opacity(0.85)
                                : (isToday ? palette.brand.opacity(0.65) : palette.lineStrong),
                            lineWidth: (isBirthdaySpecialDay || palette.isFestiveGilded) ? 1.15 : 1
                        )
                )
                .overlay(alignment: .bottomTrailing) {
                    if !isToday {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 7.2, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1.2)
                            .background(palette.brand, in: RoundedRectangle(cornerRadius: 3))
                            .padding(2)
                    }
                }
                .shadow(color: Color.black.opacity(palette.isDark ? 0.32 : 0.08), radius: 3, y: 1.5)
                .rotation3DEffect(
                    .degrees((tearing && !reduceMotion) ? -38 : 0),
                    axis: (x: 1, y: -0.35, z: 0),
                    anchor: .top,
                    perspective: 0.5
                )
            }
            .buttonStyle(.plain)
            .help(isToday ? "今天" : "点击回到今天")
            .accessibilityLabel("\(monthWeekdayText) \(dayNumText) 日，\(isToday ? "今天" : "点击返回今天")")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(monthWeekdayText)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    if let comm = commemorativeText, !comm.isEmpty {
                        ViewThatFits(in: .horizontal) {
                            if isToday, let lunar = almanac?.lunarText {
                                HStack(spacing: 4) {
                                    Text(lunar)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(palette.inkFaint)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                    commemorativeHeaderBadge(label: comm)
                                }
                            }
                            commemorativeHeaderBadge(label: comm)
                            if let replayGift = onReplayBirthdayGift {
                                birthdayReplayPill(compactIconOnly: true, action: replayGift)
                            }
                        }
                    } else if let replayGift = onReplayBirthdayGift {
                        ViewThatFits(in: .horizontal) {
                            if isToday, let lunar = almanac?.lunarText {
                                HStack(spacing: 4) {
                                    Text(lunar)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(palette.inkFaint)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                    birthdayReplayPill(compactIconOnly: false, action: replayGift)
                                }
                            }
                            birthdayReplayPill(compactIconOnly: false, action: replayGift)
                            birthdayReplayPill(compactIconOnly: true, action: replayGift)
                        }
                    } else if let lunar = almanac?.lunarText {
                        ViewThatFits(in: .horizontal) {
                            Text(lunar)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkFaint)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Color.clear.frame(width: 0, height: 1)
                        }
                    }
                }

                if let alm = almanac {
                    HStack(spacing: 4) {
                        Button {
                            HapticsEngine.tick()
                            onTapSolarTerm?()
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: "seal.fill")
                                    .font(.system(size: 8.5, weight: .semibold))

                                Text(alm.currentTerm)
                                    .font(.system(size: 10, weight: .semibold))

                                Text("· 节气章 \(unlockedSealCount)/24")
                                    .font(.system(size: 9.2, weight: .medium))
                                    .opacity(0.90)

                                Image(systemName: "chevron.right")
                                    .font(.system(size: 7, weight: .bold))
                                    .opacity(isSealHovered ? 1.0 : 0.65)
                            }
                            .foregroundStyle(alm.isExactTermDay ? palette.onBrand : palette.brand)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(alm.isExactTermDay ? palette.brand : (isSealHovered ? palette.cardRaised : palette.brandSoft.opacity(0.85)))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .strokeBorder(palette.brand.opacity(isSealHovered ? 0.72 : 0.36), lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .fixedSize(horizontal: true, vertical: false)
                        .onHover { h in
                            isSealHovered = h
                            onInteractiveHoverChanged?(h)
                        }
                        .help("查看二十四节气徽章（已解锁 \(unlockedSealCount)/24 枚）")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func commemorativeHeaderBadge(label: String) -> some View {
        Button {
            HapticsEngine.stamp()
            if let openComm = onOpenCommemorative {
                openComm()
            } else {
                onReplayBirthdayGift?()
            }
        } label: {
            HStack(spacing: 2.5) {
                Image(systemName: onReplayBirthdayGift != nil ? "gift.fill" : "sparkles")
                    .font(.system(size: 8, weight: .bold))
                Text(label)
                    .font(.system(size: 9.5, weight: .bold, design: .serif))
                    .lineLimit(1)
            }
            .foregroundStyle(palette.goldInk)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                palette.goldSoft.opacity(isGiftHovered ? 1.0 : 0.90),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(palette.goldAccent.opacity(isGiftHovered ? 0.95 : 0.72), lineWidth: 0.85)
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { h in
            isGiftHovered = h
            onInteractiveHoverChanged?(h)
        }
        .help(onReplayBirthdayGift != nil ? "点击重温生日贺卡或查看纪念日倒数" : "点击管理倒数日与纪念日")
    }

    @ViewBuilder
    private func birthdayReplayPill(compactIconOnly: Bool, action: @escaping () -> Void) -> some View {
        Button {
            HapticsEngine.stamp()
            action()
        } label: {
            HStack(spacing: 2) {
                Image(systemName: "gift.fill")
                    .font(.system(size: 8, weight: .bold))
                if !compactIconOnly {
                    Text(isBirthdaySpecialDay ? "生日" : "贺卡")
                        .font(.system(size: 9.5, weight: .bold, design: .serif))
                }
            }
            .foregroundStyle(palette.goldInk)
            .padding(.horizontal, compactIconOnly ? 4.5 : 5.5)
            .padding(.vertical, 1.5)
            .background(
                palette.goldSoft.opacity(isGiftHovered ? 1.0 : 0.90),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(palette.goldAccent.opacity(isGiftHovered ? 0.95 : 0.72), lineWidth: 0.85)
            )
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { h in
            isGiftHovered = h
            onInteractiveHoverChanged?(h)
        }
        .help("打开送给\(recipientName)的生日贺卡与许愿蜡烛")
    }

    @ViewBuilder
    private func jumpTodayCapsule(title: String) -> some View {
        Button(title) {
            HapticsEngine.tick()
            onTapToday()
        }
        .buttonStyle(.plain)
        .font(.system(size: 9.5, weight: .semibold))
        .foregroundStyle(palette.brand)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(palette.brandSoft, in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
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
        [palette.cardRaised, palette.recessedBottom]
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
        .help("拖动旋钮调节默认专注时长（分钟）")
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
