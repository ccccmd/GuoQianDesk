import Foundation
import GuoQianDeskCore
import SwiftUI

/// 「纪念特制版」三幕交互式开屏庆生剧场（纯矢量 60fps Canvas · 零音频 · 零 Emoji）：
/// - 第一幕 `waxEnvelope`：宫墙朱漆洒金封套 + 织金十字礼绶 + 3D 浮雕火漆朱金印（单击或横向划开拆封，迸散 24K 金箔）；
/// - 第二幕 `cakeCandleWish`：四果叠塔暖金生辰糕（面包烘烤双层 + 糖葫芦/鲜柠果冠 + 网球星火）与光标拂风物理摇曳烛火，吹熄后升起 22 节点许愿金烟与 64 粒漫天金箔绯瓣雨；
/// - 第三幕 `blessingScroll`：檀轴泥金手书贺寿卷徐徐展读 + 重锤钤盖「岁岁常欢」朱砂鎏金方印。
public struct BirthdayCeremonyOverlayView: View {
    public enum CeremonyAct: Int, Equatable, Sendable {
        case waxEnvelope = 1
        case cakeCandleWish = 2
        case blessingScroll = 3

        public var chapterBadge: String {
            switch self {
            case .waxEnvelope: return "1/3 · 拆开贺卡"
            case .cakeCandleWish: return "2/3 · 吹烛许愿"
            case .blessingScroll: return "3/3 · 生日祝福"
            }
        }
    }

    public let profile: BirthdayEditionProfile
    public let palette: OrchardPalette
    public var initialAct: CeremonyAct = .waxEnvelope
    public var staticSnapshotMode: Bool = false
    public var onInteractiveHoverChanged: ((Bool) -> Void)? = nil
    public let onOpenBirthdayPoster: () -> Void
    public let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var act: CeremonyAct
    @ViewState private var unsealingProgress: CGFloat = 0
    @ViewState private var unsealBurstStartedAt: Date? = nil

    // 第二幕：吹烛物理状态
    @ViewState private var isCandleLit: Bool = true
    @ViewState private var windTiltDegrees: Double = 0
    @ViewState private var wishCharge: Double = 0
    @ViewState private var lastHoverPt: CGPoint? = nil
    @ViewState private var lastHoverTime: Date? = nil
    @ViewState private var blownOutAt: Date? = nil

    // 第三幕：卷轴展卷与重锤钤印状态
    @ViewState private var scrollUnrolled: Bool = false
    @ViewState private var revealedLines: Int = 0
    @ViewState private var sealStamped: Bool = false
    @ViewState private var sealBurstAt: Date? = nil
    @ViewState private var scrollChoreographyToken = UUID()

    public init(
        profile: BirthdayEditionProfile,
        palette: OrchardPalette,
        initialAct: CeremonyAct = .waxEnvelope,
        staticSnapshotMode: Bool = false,
        onInteractiveHoverChanged: ((Bool) -> Void)? = nil,
        onOpenBirthdayPoster: @escaping () -> Void,
        onFinish: @escaping () -> Void
    ) {
        self.profile = profile
        self.palette = palette
        self.initialAct = initialAct
        self.staticSnapshotMode = staticSnapshotMode
        self.onInteractiveHoverChanged = onInteractiveHoverChanged
        self.onOpenBirthdayPoster = onOpenBirthdayPoster
        self.onFinish = onFinish
        self._act = ViewState(initialValue: initialAct)
        if staticSnapshotMode && initialAct == .blessingScroll {
            self._scrollUnrolled = ViewState(initialValue: true)
            self._revealedLines = ViewState(initialValue: profile.blessingLines.count)
            self._sealStamped = ViewState(initialValue: true)
        }
    }

    /// 象牙宣纸题签与泥金手书卷轴固定使用浅色庆生洒金调色盘绘果，确保用户在暗色主题下重温贺卡时四果描边依旧清雅温润
    private var ivoryScrollPalette: OrchardPalette {
        OrchardPalette.resolve(.festiveGilded)
    }

    public var body: some View {
        ZStack {
            switch act {
            case .waxEnvelope:
                actOneWaxEnvelopeView
                    .transition(.opacity)
            case .cakeCandleWish:
                actTwoCakeCandleView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            case .blessingScroll:
                actThreeBlessingScrollView
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }

            // 顶部幕次印牌与轻巧控制区（可回看烛火或直接收起礼帖）
            VStack {
                HStack(spacing: 6) {
                    Text(act.chapterBadge)
                        .font(.system(size: 9.5, weight: .bold, design: .serif))
                        .foregroundStyle(Color(hex: "#FCE7A8"))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3.5)
                        .background(Color.black.opacity(0.24), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color(hex: "#F3CF7A").opacity(0.38), lineWidth: 0.8))

                    if act == .blessingScroll {
                        Button {
                            HapticsEngine.tick()
                            resetAndReplayCandleStage()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9, weight: .bold))
                                Text("再许个愿")
                                    .font(.system(size: 10, weight: .semibold, design: .serif))
                            }
                            .foregroundStyle(Color(hex: "#FCE5A6"))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.26), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: "#E5B354").opacity(0.55), lineWidth: 0.85))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .onHover { onInteractiveHoverChanged?($0) }
                    }

                    Spacer()

                    Button {
                        HapticsEngine.tick()
                        onFinish()
                    } label: {
                        HStack(spacing: 3) {
                            Text("收起贺卡")
                                .font(.system(size: 9.5, weight: .medium))
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        .foregroundStyle(Color(hex: "#FFF4DC").opacity(0.88))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.24), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color(hex: "#F3CF7A").opacity(0.35), lineWidth: 0.8))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { onInteractiveHoverChanged?($0) }
                    .help("收起生日贺卡（Esc，随时可点顶栏「贺卡」再次打开）")
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                Spacer()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color(hex: "#F7D98A").opacity(0.85),
                            Color(hex: "#C88E2B").opacity(0.55),
                            Color(hex: "#F7D98A").opacity(0.75)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.4
                )
        )
        .onExitCommand {
            onFinish()
        }
        .onAppear {
            if act == .blessingScroll && !staticSnapshotMode {
                startScrollRevealChoreography()
            }
        }
    }

    // MARK: - 第一幕：宫墙朱漆洒金封套与 3D 泥金火漆拆封

    private var actOneWaxEnvelopeView: some View {
        ZStack {
            // 宫墙朱漆深红渐变封套底
            LinearGradient(
                colors: [
                    Color(hex: "#8E1E18"),
                    Color(hex: "#6D1410"),
                    Color(hex: "#4D0D0A")
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 封套洒金宣砂粒与传统双折角泥金框线
            LacquerGoldFleckBackdrop()

            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(Color(hex: "#F3CF7A").opacity(0.45), lineWidth: 1.1)
                .padding(14)

            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(Color(hex: "#F3CF7A").opacity(0.24), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
                .padding(19)

            // 纵向织金绶带（置于底层，拆封时淡出）
            GeometryReader { geo in
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: "#C58C29"), Color(hex: "#F7DC91"), Color(hex: "#B87E1E")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 24, height: geo.size.height)
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color(hex: "#FFF4CC").opacity(0.55), lineWidth: 0.8)
                            .padding(.horizontal, 2.5)
                    )
                    .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                    .opacity(Double(1.0 - unsealingProgress * 0.9))
            }
            .allowsHitTesting(false)

            VStack(spacing: 14) {
                Spacer().frame(height: 34)

                Text("✦  \(profile.coverEyebrow)  ✦")
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .tracking(2.0)
                    .foregroundStyle(Color(hex: "#FCE7A8"))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(Color(hex: "#5D100C").opacity(0.88), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color(hex: "#F3CF7A").opacity(0.45), lineWidth: 0.85))

                // 泥金象牙题签牌
                VStack(spacing: 8) {
                    Text(profile.coverTitle)
                        .font(.system(size: 26, weight: .bold, design: .serif))
                        .foregroundStyle(Color(hex: "#7C1813"))

                    Rectangle()
                        .fill(Color(hex: "#D59C38").opacity(0.55))
                        .frame(width: 136, height: 1)

                    Text(profile.coverSubtitle)
                        .font(.system(size: 11.5, weight: .medium, design: .serif))
                        .foregroundStyle(Color(hex: "#5D3B2E"))

                    HStack(spacing: 10) {
                        ForEach(FruitKind.allCases) { fk in
                            FruitEmblemCanvas(kind: fk, size: 17, mode: .flat, solo: true, palette: ivoryScrollPalette)
                        }
                    }
                    .padding(.top, 3)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "#FFFDF7"), Color(hex: "#FBF0DC")],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(Color(hex: "#D69A2B"), lineWidth: 1.4)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(Color(hex: "#B82921").opacity(0.32), lineWidth: 0.8)
                        .padding(4)
                )
                .shadow(color: Color.black.opacity(0.34), radius: 14, y: 6)
                .scaleEffect(1.0 - unsealingProgress * 0.04)

                Spacer().frame(height: 12)

                // 横向织金绶带与中央 3D 泥金火漆朱印同心交汇（拆封时丝带向左右滑开）
                ZStack {
                    HStack(spacing: 0) {
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#B87E1E"), Color(hex: "#F7DC91"), Color(hex: "#C58C29")],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: 22)
                            .offset(x: -unsealingProgress * 220)

                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#B87E1E"), Color(hex: "#F7DC91"), Color(hex: "#C58C29")],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: 22)
                            .offset(x: unsealingProgress * 220)
                    }
                    .padding(.horizontal, -24)
                    .allowsHitTesting(false)

                    Button {
                        triggerWaxUnseal()
                    } label: {
                        WaxSealMedallionView(
                            sealCharacters: "拆开",
                            unsealingProgress: unsealingProgress,
                            staticMode: staticSnapshotMode
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .keyboardShortcut(.defaultAction)
                    .holoTiltShimmer(maxDegrees: 10, shimmerOpacity: 0.28, cornerRadius: 54)
                }

                Spacer(minLength: 10)

                VStack(spacing: 4) {
                    Text("点一下中间的印章 · 或左右滑动丝带拆开贺卡")
                        .font(.system(size: 11.5, weight: .semibold, design: .serif))
                        .foregroundStyle(Color(hex: "#FCE7A8"))

                    Text("果签 · 专为\(profile.recipientName)准备的生日礼物")
                        .font(.system(size: 10, weight: .medium, design: .serif))
                        .foregroundStyle(Color(hex: "#F7DC94").opacity(0.88))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background(Color(hex: "#520E0A").opacity(0.86), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(Color(hex: "#F3CF7A").opacity(0.32), lineWidth: 0.8)
                )
                .padding(.bottom, 18)
            }
            .padding(.horizontal, 24)

            // 火漆破封瞬间的 24K 金箔粒子爆发
            if let burstTime = unsealBurstStartedAt, !reduceMotion {
                RadialGoldFoilBurstCanvas(startedAt: burstTime, centerNormY: 0.58)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 22)
                .onEnded { val in
                    if hypot(val.translation.width, val.translation.height) >= 24 {
                        triggerWaxUnseal()
                    }
                }
        )
    }

    private func triggerWaxUnseal() {
        guard unsealingProgress == 0 else { return }
        HapticsEngine.stamp()
        unsealBurstStartedAt = Date()
        if reduceMotion {
            act = .cakeCandleWish
            return
        }
        withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.42)) {
            unsealingProgress = 1.0
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 390_000_000)
            withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                act = .cakeCandleWish
            }
        }
    }

    // MARK: - 第二幕：四果叠塔生辰糕 · 光标拂风吹烛许愿

    private var actTwoCakeCandleView: some View {
        ZStack {
            // 烛光暖夜绒幕底色，烘托摇曳烛火与漫天金雨的高动态光比
            LinearGradient(
                colors: [
                    Color(hex: "#281412"),
                    Color(hex: "#3C1C18"),
                    Color(hex: "#211110")
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LacquerGoldFleckBackdrop()
                .opacity(0.65)

            // 吹灭后的漫天 64 粒 24K 泥金箔片与绯宣花瓣雨
            if let outAt = blownOutAt, !isCandleLit {
                CelebrationGoldPetalShowerCanvas(startedAt: outAt, staticMode: staticSnapshotMode)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 9) {
                Spacer().frame(height: 34)

                Text(isCandleLit ? "✦  点亮烛光 · 许下生日心愿  ✦" : "✦  心愿已许 · 岁岁皆如愿  ✦")
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .tracking(1.8)
                    .foregroundStyle(Color(hex: "#F6D483"))

                Text(isCandleLit ? "最爱的\(profile.recipientName)，许个生日心愿吧" : "\(profile.recipientName)，生日快乐！")
                    .font(.system(size: 20, weight: .bold, design: .serif))
                    .foregroundStyle(Color(hex: "#FFF8EB"))
                    .multilineTextAlignment(.center)

                Text(isCandleLit ? "将鼠标轻轻划过火苗吹灭蜡烛，或点击下方按钮许愿" : "心愿已悄悄收好，生日祝福信即将展开…")
                    .font(.system(size: 11, weight: .medium, design: .serif))
                    .foregroundStyle(Color(hex: "#E8C9A9").opacity(0.86))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .padding(.horizontal, 14)

                // 核心 60fps 四果双层生辰果塔 + 物理摇曳烛火 + 22 节点许愿金烟画布（适配 576pt 精巧礼匣比例）
                let cakeCanvasSize = CGSize(width: 336, height: 276)
                FourFruitBirthdayCakeCanvas(
                    isCandleLit: isCandleLit,
                    windTiltDegrees: windTiltDegrees,
                    wishCharge: wishCharge,
                    blownOutAt: blownOutAt,
                    staticSnapshotMode: staticSnapshotMode && !reduceMotion,
                    reduceMotion: reduceMotion
                )
                .frame(width: cakeCanvasSize.width, height: cakeCanvasSize.height)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard isCandleLit && !reduceMotion else { return }
                    switch phase {
                    case .active(let pt):
                        handleCandleBreezeHover(at: pt, canvasSize: cakeCanvasSize)
                    case .ended:
                        lastHoverPt = nil
                        lastHoverTime = nil
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.65)) {
                            windTiltDegrees = 0
                        }
                    }
                }

                Spacer(minLength: 4)

                // 许愿吹烛 / 进入贺卷交互主钮（锁定统一 38pt 高度，吹灭瞬间 0pt 垂直跳动）
                Group {
                    if isCandleLit {
                        Button {
                            extinguishCandleAndMakeWish()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "wind")
                                    .font(.system(size: 12, weight: .bold))
                                Text("吹灭蜡烛 · 许下生日心愿")
                                    .font(.system(size: 12.5, weight: .bold, design: .serif))
                            }
                            .foregroundStyle(Color(hex: "#4D130E"))
                            .padding(.horizontal, 22)
                            .frame(height: 38)
                            .background(
                                ZStack {
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color(hex: "#FFE7A4"), Color(hex: "#E2A83B")],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                    Capsule()
                                        .strokeBorder(Color(hex: "#FFF8DC").opacity(0.88), lineWidth: 1)
                                }
                            )
                            .clipShape(Capsule())
                            .shadow(color: Color(hex: "#F5B945").opacity(0.42), radius: 12, y: 4)
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .keyboardShortcut(.defaultAction)
                        .magneticPull(strength: 0.22, maxOffset: 3.0)
                    } else {
                        Button {
                            transitionToBlessingScroll()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "scroll.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text("展开生日祝福信")
                                    .font(.system(size: 12.5, weight: .bold, design: .serif))
                            }
                            .foregroundStyle(Color(hex: "#FFF6E3"))
                            .padding(.horizontal, 20)
                            .frame(height: 38)
                            .background(Color(hex: "#B8281F"), in: Capsule())
                            .overlay(Capsule().strokeBorder(Color(hex: "#F6D483"), lineWidth: 1.1))
                            .shadow(color: Color.black.opacity(0.35), radius: 10, y: 4)
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .keyboardShortcut(.defaultAction)
                    }
                }

                Spacer().frame(height: 18)
            }
            .padding(.horizontal, 18)
        }
    }

    private func handleCandleBreezeHover(at pt: CGPoint, canvasSize: CGSize) {
        let wickY = FourFruitBirthdayCakeCanvas.wickTopY(for: canvasSize.height)
        let flameOrigin = CGPoint(x: canvasSize.width * 0.5, y: wickY - 14)
        let dist = hypot(pt.x - flameOrigin.x, pt.y - flameOrigin.y)
        let now = Date()

        if let prevPt = lastHoverPt, let prevT = lastHoverTime {
            let dt = max(0.008, now.timeIntervalSince(prevT))
            let vx = Double(pt.x - prevPt.x) / dt
            let vy = Double(pt.y - prevPt.y) / dt
            let speed = hypot(vx, vy)

            // 当光标掠过烛焰上方/周围 96pt 半径内时产生真实气流偏转与许愿蓄能
            if dist < 98 && speed > 110 {
                let targetTilt = max(-34.0, min(34.0, vx / 26.0))
                withAnimation(.interactiveSpring(response: 0.14, dampingFraction: 0.56)) {
                    windTiltDegrees = targetTilt
                }
                let gain = min(0.28, (speed / 2400.0) * Double(max(0.25, 1.0 - dist / 110.0)))
                wishCharge = min(1.0, wishCharge + gain)
                if wishCharge >= 0.99 {
                    extinguishCandleAndMakeWish()
                }
            } else {
                withAnimation(.spring(response: 0.30, dampingFraction: 0.68)) {
                    windTiltDegrees *= 0.72
                }
            }
        }
        lastHoverPt = pt
        lastHoverTime = now
    }

    private func extinguishCandleAndMakeWish() {
        guard isCandleLit else { return }
        HapticsEngine.stamp()
        isCandleLit = false
        wishCharge = 1.0
        let blowToken = Date()
        blownOutAt = blowToken

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: reduceMotion ? 450_000_000 : 1_550_000_000)
            if self.act == .cakeCandleWish && !self.isCandleLit && self.blownOutAt == blowToken {
                self.transitionToBlessingScroll()
            }
        }
    }

    private func transitionToBlessingScroll() {
        guard act != .blessingScroll else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.85)) {
            act = .blessingScroll
        }
        startScrollRevealChoreography()
    }

    private func resetAndReplayCandleStage() {
        isCandleLit = true
        windTiltDegrees = 0
        wishCharge = 0
        blownOutAt = nil
        scrollUnrolled = false
        revealedLines = 0
        sealStamped = false
        scrollChoreographyToken = UUID()
        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.84)) {
            act = .cakeCandleWish
        }
    }

    // MARK: - 第三幕：檀轴手书祝福卷与「岁岁常欢」纪念印章

    private var actThreeBlessingScrollView: some View {
        ZStack {
            // 洒金胭脂红宣庆典底幕
            LinearGradient(
                colors: [
                    Color(hex: "#6B1612"),
                    Color(hex: "#8A1E18"),
                    Color(hex: "#59110E")
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            CelebrationGoldPetalShowerCanvas(
                startedAt: blownOutAt ?? Date().addingTimeInterval(-2.0),
                staticMode: staticSnapshotMode
            )
            .opacity(0.75)
            .allowsHitTesting(false)

            VStack(spacing: 10) {
                Spacer().frame(height: 36)

                Text("✦  岁 岁 常 欢 · 生 日 祝 福  ✦")
                    .font(.system(size: 11, weight: .bold, design: .serif))
                    .tracking(2.0)
                    .foregroundStyle(Color(hex: "#FCE39D"))

                // 檀木上下轴杆装裱泥金手书卷轴
                VStack(spacing: 0) {
                    ScrollWoodRollerBar()

                    VStack(alignment: .leading, spacing: 14) {
                        // 卷首四果献瑞纹章条
                        HStack {
                            HStack(spacing: 7) {
                                ForEach(FruitKind.allCases) { fk in
                                    FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, tiny: true, palette: ivoryScrollPalette)
                                }
                            }
                            Spacer()
                            Text(profile.formattedBirthdayLabel + " · 生日快乐")
                                .font(.system(size: 10.5, weight: .semibold, design: .serif))
                                .foregroundStyle(Color(hex: "#9E5E24"))
                        }

                        // 主标题
                        Text(profile.scrollHeadline)
                            .font(.system(size: 21.5, weight: .bold, design: .serif))
                            .foregroundStyle(Color(hex: "#A8201A"))
                            .fixedSize(horizontal: false, vertical: true)

                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(hex: "#D69A2B"), Color(hex: "#B8281F").opacity(0.45), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 1)

                        // 手书正文逐行墨迹温润显影
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(profile.blessingLines.enumerated()), id: \.offset) { idx, line in
                                let shown = staticSnapshotMode || reduceMotion || idx < revealedLines
                                Text(line)
                                    .font(.system(size: 13.5, weight: .medium, design: .serif))
                                    .foregroundStyle(Color(hex: "#281C17"))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .opacity(shown ? 1.0 : 0.0)
                                    .offset(y: shown ? 0 : 6)
                            }
                        }
                        .padding(.vertical, 4)

                        // 底部落款与纪念方印
                        HStack(alignment: .bottom) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("—— \(profile.senderSignature)")
                                    .font(.system(size: 12, weight: .semibold, design: .serif))
                                    .foregroundStyle(Color(hex: "#4E3A31"))

                                Text("愿四时清甜，岁岁相依")
                                    .font(.system(size: 10, weight: .regular, design: .serif))
                                    .foregroundStyle(Color(hex: "#8A7162"))
                            }

                            Spacer()

                            // 可重复点按把玩的朱砂金边纪念方印
                            Button {
                                HapticsEngine.stamp()
                                sealBurstAt = Date()
                                if !reduceMotion {
                                    sealStamped = false
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.68)) {
                                        sealStamped = true
                                    }
                                }
                            } label: {
                                BirthdaySquareSealView(
                                    sealText: profile.sealText,
                                    stamped: staticSnapshotMode || reduceMotion || sealStamped,
                                    burstStartedAt: sealBurstAt
                                )
                            }
                            .buttonStyle(.plain)
                            .help("点击再次盖下「\(profile.sealText)」纪念印章")
                        }
                        .padding(.top, 6)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        ZStack {
                            LinearGradient(
                                colors: [Color(hex: "#FFFDF8"), Color(hex: "#FBF1DF")],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            LacquerGoldFleckBackdrop()
                                .opacity(0.30)
                        }
                    )
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color(hex: "#D59C38").opacity(0.75), lineWidth: 1.2)
                    )
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color(hex: "#B82921").opacity(0.24), lineWidth: 0.8)
                            .padding(4)
                    )
                    .overlay(
                        PalaceGildedCornerFretOverlay(tint: Color(hex: "#D59C38"), cornerRadius: 0)
                    )
                    .scaleEffect(y: (staticSnapshotMode || reduceMotion || scrollUnrolled) ? 1.0 : 0.12, anchor: .top)
                    .opacity((staticSnapshotMode || reduceMotion || scrollUnrolled) ? 1.0 : 0.0)

                    ScrollWoodRollerBar()
                }
                .shadow(color: Color.black.opacity(0.38), radius: 16, y: 8)
                .padding(.horizontal, 18)

                Spacer(minLength: 6)

                // 底部仪式收官动作带
                VStack(spacing: 8) {
                    Button {
                        HapticsEngine.stamp()
                        onFinish()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 12, weight: .bold))
                            Text("收下祝福 · 开始使用果签")
                                .font(.system(size: 13, weight: .bold, design: .serif))
                        }
                        .foregroundStyle(Color(hex: "#4D130E"))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                        .background(
                            ZStack {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(hex: "#FFE7A4"), Color(hex: "#E2A83B")],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Capsule()
                                    .strokeBorder(Color(hex: "#FFF8DC").opacity(0.88), lineWidth: 1)
                            }
                        )
                        .clipShape(Capsule())
                        .shadow(color: Color(hex: "#F5B945").opacity(0.40), radius: 12, y: 4)
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .keyboardShortcut(.defaultAction)
                    .magneticPull(strength: 0.20, maxOffset: 2.5)

                    Button {
                        HapticsEngine.tick()
                        onFinish()
                        onOpenBirthdayPoster()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.artframe")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("保存生日纪念卡")
                                .font(.system(size: 11, weight: .semibold, design: .serif))
                        }
                        .foregroundStyle(Color(hex: "#FCE3A1"))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.22), in: Capsule())
                        .overlay(Capsule().strokeBorder(Color(hex: "#F3CF7A").opacity(0.42), lineWidth: 0.8))
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }

                Spacer().frame(height: 16)
            }
        }
    }

    private func startScrollRevealChoreography() {
        let token = UUID()
        scrollChoreographyToken = token
        if staticSnapshotMode || reduceMotion {
            scrollUnrolled = true
            revealedLines = profile.blessingLines.count
            sealStamped = true
            return
        }
        scrollUnrolled = false
        revealedLines = 0
        sealStamped = false

        withAnimation(.spring(response: 0.50, dampingFraction: 0.82)) {
            scrollUnrolled = true
        }

        let total = profile.blessingLines.count
        Task { @MainActor in
            for i in 1...max(1, total) {
                try? await Task.sleep(nanoseconds: 210_000_000)
                guard self.scrollChoreographyToken == token && self.act == .blessingScroll else { return }
                withAnimation(.easeOut(duration: 0.32)) {
                    self.revealedLines = i
                }
            }
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard self.scrollChoreographyToken == token && self.act == .blessingScroll else { return }
            HapticsEngine.stamp()
            self.sealBurstAt = Date()
            withAnimation(.spring(response: 0.26, dampingFraction: 0.68)) {
                self.sealStamped = true
            }
        }
    }
}

// MARK: - 子画布组件：四果双层生辰果塔 + 物理摇曳烛火 + 22 节点许愿金缕轻烟

private struct FourFruitBirthdayCakeCanvas: View {
    let isCandleLit: Bool
    let windTiltDegrees: Double
    let wishCharge: Double
    let blownOutAt: Date?
    let staticSnapshotMode: Bool
    let reduceMotion: Bool

    static func wickTopY(for canvasHeight: CGFloat) -> CGFloat {
        let baseStandY = canvasHeight - 28
        let lowerMinY = baseStandY - 68
        let upperMinY = lowerMinY - 54
        let candleMinY = upperMinY - 46 + 2
        return candleMinY - 8
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: staticSnapshotMode || reduceMotion)) { tl in
            let now = tl.date
            let t = staticSnapshotMode ? 1.2 : now.timeIntervalSinceReferenceDate
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let cx = size.width * 0.5
                let baseStandY = size.height - 28
                let wickTop = CGPoint(x: cx, y: Self.wickTopY(for: size.height))

                // 1. 烛光呼吸暖晕（动态限制半径在画布顶缘以内，杜绝 y=0 处产生硬切边）
                if isCandleLit {
                    let haloCenter = CGPoint(x: cx, y: wickTop.y - 12)
                    let maxSafeR = max(36.0, Double(haloCenter.y - 2.0))
                    let pulse = 0.94 + 0.06 * Foundation.sin(t * 4.2)
                    let haloR = CGFloat(min(86.0, maxSafeR) * pulse)
                    let haloRect = CGRect(x: haloCenter.x - haloR, y: haloCenter.y - haloR, width: haloR * 2, height: haloR * 2)
                    ctx.fill(
                        Path(ellipseIn: haloRect),
                        with: .radialGradient(
                            Gradient(colors: [
                                Color(hex: "#FFD269").opacity(0.42),
                                Color(hex: "#FF8C3B").opacity(0.16),
                                .clear
                            ]),
                            center: haloCenter,
                            startRadius: 3,
                            endRadius: haloR
                        )
                    )
                }

                // 2. 描金白瓷高足果盘
                var pedestal = Path()
                pedestal.move(to: CGPoint(x: cx - 34, y: baseStandY + 16))
                pedestal.addQuadCurve(to: CGPoint(x: cx - 13, y: baseStandY - 2), control: CGPoint(x: cx - 17, y: baseStandY + 12))
                pedestal.addLine(to: CGPoint(x: cx + 13, y: baseStandY - 2))
                pedestal.addQuadCurve(to: CGPoint(x: cx + 34, y: baseStandY + 16), control: CGPoint(x: cx + 17, y: baseStandY + 12))
                pedestal.closeSubpath()
                ctx.fill(pedestal, with: .color(Color(hex: "#F6EFE4")))
                ctx.stroke(pedestal, with: .color(Color(hex: "#D69A2B")), lineWidth: 1.2)

                let plateRect = CGRect(x: cx - 112, y: baseStandY - 10, width: 224, height: 13)
                let platePath = Path(roundedRect: plateRect, cornerRadius: 6.5)
                ctx.fill(platePath, with: .color(Color(hex: "#FFFDF8")))
                ctx.stroke(platePath, with: .color(Color(hex: "#DFB25C")), lineWidth: 1.4)

                // 3. 下层暖麦烘焙千层底托（面包果性）
                let lowerRect = CGRect(x: cx - 90, y: baseStandY - 68, width: 180, height: 60)
                drawCakeTier(
                    ctx: &ctx,
                    rect: lowerRect,
                    spongeTop: Color(hex: "#D59F59"),
                    spongeBottom: Color(hex: "#AE7738"),
                    dripCount: 7,
                    ribbonY: lowerRect.maxY - 17
                )

                // 4. 上层暖麦奶霜果糕
                let upperRect = CGRect(x: cx - 64, y: lowerRect.minY - 54, width: 128, height: 56)
                drawCakeTier(
                    ctx: &ctx,
                    rect: upperRect,
                    spongeTop: Color(hex: "#DFAA63"),
                    spongeBottom: Color(hex: "#B98241"),
                    dripCount: 5,
                    ribbonY: upperRect.maxY - 14
                )

                // 5. 四果顶冠装饰：冰糖山楂珠（糖葫芦）与鲜柠半轮切片（柠檬）交错环列
                let lemonOffsets: [CGFloat] = [-36, 36]
                for lx in lemonOffsets {
                    drawLemonHalfSlice(ctx: &ctx, center: CGPoint(x: cx + lx, y: upperRect.minY - 3), radius: 12)
                }
                let hawOffsets: [(dx: CGFloat, dy: CGFloat, r: CGFloat)] = [
                    (-50, 1, 9.0),
                    (-19, -2, 10.0),
                    (19, -2, 10.0),
                    (50, 1, 9.0),
                    (-73, lowerRect.minY - upperRect.minY + 1, 8.5),
                    (73, lowerRect.minY - upperRect.minY + 1, 8.5)
                ]
                for h in hawOffsets {
                    drawGlazedHawBerry(ctx: &ctx, center: CGPoint(x: cx + h.dx, y: upperRect.minY + h.dy), radius: h.r)
                }

                // 6. 网球果性化作两颗环绕果塔轻盈跃动的暖绿金星火球
                for side in [-1.0, 1.0] {
                    let phase = side < 0 ? 0.0 : 2.2
                    let orbitX = cx + CGFloat(side) * (98 + CGFloat(Foundation.sin(t * 2.1 + phase)) * 6)
                    let orbitY = upperRect.midY + 10 + CGFloat(Foundation.cos(t * 2.6 + phase)) * 9
                    drawTennisSparkOrb(ctx: &ctx, center: CGPoint(x: orbitX, y: orbitY), radius: 9.0)
                }

                // 7. 中央泥金螺旋许愿烛
                let candleW: CGFloat = 12
                let candleH: CGFloat = 46
                let candleRect = CGRect(x: cx - candleW * 0.5, y: upperRect.minY - candleH + 2, width: candleW, height: candleH)
                let candleShape = Path(roundedRect: candleRect, cornerRadius: 3.5)
                ctx.fill(
                    candleShape,
                    with: .linearGradient(
                        Gradient(colors: [Color(hex: "#FFFDF7"), Color(hex: "#F5E2BC")]),
                        startPoint: CGPoint(x: candleRect.minX, y: candleRect.midY),
                        endPoint: CGPoint(x: candleRect.maxX, y: candleRect.midY)
                    )
                )
                // 螺旋泥金斜纹
                ctx.drawLayer { stripeLayer in
                    stripeLayer.clip(to: candleShape)
                    for s in 0..<4 {
                        let sy = candleRect.minY + 6 + CGFloat(s) * 11
                        var stripe = Path()
                        stripe.move(to: CGPoint(x: candleRect.minX - 2, y: sy + 5))
                        stripe.addLine(to: CGPoint(x: candleRect.maxX + 2, y: sy - 3))
                        stripeLayer.stroke(stripe, with: .color(Color(hex: "#D69A2B").opacity(0.78)), lineWidth: 2.3)
                    }
                }
                ctx.stroke(candleShape, with: .color(Color(hex: "#C58B24")), lineWidth: 1.1)

                // 烛芯
                let wickBase = CGPoint(x: cx, y: candleRect.minY)
                var wick = Path()
                wick.move(to: wickBase)
                wick.addLine(to: wickTop)
                ctx.stroke(wick, with: .color(Color(hex: "#2D1E18")), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))

                // 8. 烛焰 vs 吹灭后的红烬与 22 节点许愿金缕轻烟
                if isCandleLit {
                    // 拂风蓄愿金环（当用户移动光标吹风时浮现进度）
                    if wishCharge > 0.03 {
                        let ringR: CGFloat = 29
                        let ringCenter = CGPoint(x: cx, y: wickTop.y - 14)
                        var bgRing = Path()
                        bgRing.addArc(center: ringCenter, radius: ringR, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                        ctx.stroke(bgRing, with: .color(Color(hex: "#F3CF7A").opacity(0.20)), lineWidth: 2.0)

                        var progRing = Path()
                        progRing.addArc(
                            center: ringCenter,
                            radius: ringR,
                            startAngle: .degrees(-90),
                            endAngle: .degrees(-90 + 360 * wishCharge),
                            clockwise: false
                        )
                        ctx.stroke(progRing, with: .color(Color(hex: "#FFE496")), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    }

                    let naturalSway = Foundation.sin(t * 3.8) * 3.2 + Foundation.cos(t * 6.1) * 1.4
                    let totalTiltDeg = windTiltDegrees + naturalSway
                    let stretch = 1.0 + 0.07 * Foundation.sin(t * 5.4)
                    drawCandleFlame(
                        ctx: &ctx,
                        wickTop: wickTop,
                        tiltDegrees: totalTiltDeg,
                        heightScale: CGFloat(stretch)
                    )
                } else {
                    // 烛芯微明红烬 + 22 节点袅袅升空的金缕许愿轻烟
                    let elapsedOut = blownOutAt.map { max(0.0, now.timeIntervalSince($0)) } ?? 0.6
                    let emberAlpha = max(0.0, 1.0 - elapsedOut / 2.2)
                    if emberAlpha > 0.02 {
                        let emberRect = CGRect(x: wickTop.x - 2.2, y: wickTop.y - 2.2, width: 4.4, height: 4.4)
                        ctx.fill(Path(ellipseIn: emberRect), with: .color(Color(hex: "#FF6A36").opacity(emberAlpha)))
                    }
                    drawGoldenWishSmokePlume(ctx: &ctx, origin: wickTop, time: t, elapsedOut: elapsedOut)
                }
            }
        }
    }

    private func drawCakeTier(
        ctx: inout GraphicsContext,
        rect: CGRect,
        spongeTop: Color,
        spongeBottom: Color,
        dripCount: Int,
        ribbonY: CGFloat
    ) {
        let bodyShape = Path(roundedRect: rect, cornerRadius: 11)
        ctx.fill(
            bodyShape,
            with: .linearGradient(
                Gradient(colors: [spongeTop, spongeBottom]),
                startPoint: CGPoint(x: rect.midX, y: rect.minY),
                endPoint: CGPoint(x: rect.midX, y: rect.maxY)
            )
        )

        // 中间夹心奶霜细带
        var filling = Path()
        filling.move(to: CGPoint(x: rect.minX + 3, y: rect.midY + 2))
        filling.addLine(to: CGPoint(x: rect.maxX - 3, y: rect.midY + 2))
        ctx.stroke(filling, with: .color(Color(hex: "#FFF6E5").opacity(0.68)), lineWidth: 3.2)

        // 朱砂泥金丝带腰封
        let ribRect = CGRect(x: rect.minX + 1, y: ribbonY, width: rect.width - 2, height: 7)
        ctx.fill(Path(ribRect), with: .color(Color(hex: "#A8241C")))
        var goldTrim = Path()
        goldTrim.move(to: CGPoint(x: ribRect.minX, y: ribRect.minY))
        goldTrim.addLine(to: CGPoint(x: ribRect.maxX, y: ribRect.minY))
        goldTrim.move(to: CGPoint(x: ribRect.minX, y: ribRect.maxY))
        goldTrim.addLine(to: CGPoint(x: ribRect.maxX, y: ribRect.maxY))
        ctx.stroke(goldTrim, with: .color(Color(hex: "#F5CE75")), lineWidth: 0.9)

        // 顶部厚香草奶霜垂滴（Scalloped Cream Frosting）
        var icing = Path()
        let stepW = rect.width / CGFloat(max(2, dripCount))
        icing.move(to: CGPoint(x: rect.minX, y: rect.minY + 10))
        icing.addQuadCurve(
            to: CGPoint(x: rect.minX + 10, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        icing.addLine(to: CGPoint(x: rect.maxX - 10, y: rect.minY))
        icing.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + 10),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        for i in stride(from: dripCount - 1, through: 0, by: -1) {
            let xRight = rect.minX + CGFloat(i + 1) * stepW
            let xLeft = rect.minX + CGFloat(i) * stepW
            let xMid = (xLeft + xRight) * 0.5
            let dripDepth: CGFloat = i.isMultiple(of: 2) ? 21 : 14
            icing.addQuadCurve(
                to: CGPoint(x: xLeft, y: rect.minY + 11),
                control: CGPoint(x: xMid, y: rect.minY + dripDepth)
            )
        }
        icing.closeSubpath()
        ctx.fill(icing, with: .color(Color(hex: "#FFF9EE")))
        ctx.stroke(icing, with: .color(Color(hex: "#E6D2B2")), lineWidth: 1.0)
        ctx.stroke(bodyShape, with: .color(Color(hex: "#6B4722")), lineWidth: 1.4)
    }

    private func drawGlazedHawBerry(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let orb = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.fill(Path(ellipseIn: orb), with: .color(Color(hex: "#D93A2C")))
        ctx.stroke(Path(ellipseIn: orb), with: .color(Color(hex: "#45130E")), lineWidth: 1.3)
        var gloss = Path()
        gloss.addArc(center: center, radius: radius * 0.58, startAngle: .degrees(195), endAngle: .degrees(250), clockwise: false)
        ctx.stroke(gloss, with: .color(Color.white.opacity(0.86)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
    }

    private func drawLemonHalfSlice(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        var wedge = Path()
        wedge.addArc(center: center, radius: radius, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        wedge.closeSubpath()
        ctx.fill(wedge, with: .color(Color(hex: "#F6C85A")))
        ctx.stroke(wedge, with: .color(Color(hex: "#8F6314")), lineWidth: 1.2)

        var inner = Path()
        inner.addArc(center: center, radius: radius * 0.76, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        inner.closeSubpath()
        ctx.fill(inner, with: .color(Color(hex: "#FFE79B")))

        for deg in [225.0, 270.0, 315.0] {
            let rad = deg * (.pi / 180.0)
            var spoke = Path()
            spoke.move(to: center)
            spoke.addLine(to: CGPoint(x: center.x + CGFloat(Foundation.cos(rad)) * radius * 0.76, y: center.y + CGFloat(Foundation.sin(rad)) * radius * 0.76))
            ctx.stroke(spoke, with: .color(Color(hex: "#FFFDF5")), lineWidth: 0.9)
        }
    }

    private func drawTennisSparkOrb(ctx: inout GraphicsContext, center: CGPoint, radius: CGFloat) {
        let glow = CGRect(x: center.x - radius * 1.9, y: center.y - radius * 1.9, width: radius * 3.8, height: radius * 3.8)
        ctx.fill(Path(ellipseIn: glow), with: .color(Color(hex: "#CFDC5A").opacity(0.18)))

        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let circle = Path(ellipseIn: rect)
        ctx.fill(circle, with: .color(Color(hex: "#C8D946")))
        ctx.stroke(circle, with: .color(Color(hex: "#455218")), lineWidth: 1.2)

        ctx.drawLayer { l in
            l.clip(to: circle)
            var seam1 = Path()
            seam1.addArc(center: CGPoint(x: center.x - radius * 0.85, y: center.y), radius: radius * 0.72, startAngle: .degrees(-55), endAngle: .degrees(55), clockwise: false)
            var seam2 = Path()
            seam2.addArc(center: CGPoint(x: center.x + radius * 0.85, y: center.y), radius: radius * 0.72, startAngle: .degrees(125), endAngle: .degrees(235), clockwise: false)
            l.stroke(seam1, with: .color(Color(hex: "#FFFCE6")), lineWidth: 1.1)
            l.stroke(seam2, with: .color(Color(hex: "#FFFCE6")), lineWidth: 1.1)
        }
    }

    private func drawCandleFlame(
        ctx: inout GraphicsContext,
        wickTop: CGPoint,
        tiltDegrees: Double,
        heightScale: CGFloat
    ) {
        let flameH: CGFloat = 32.0 * heightScale
        let flameW: CGFloat = 13.5
        let rad = tiltDegrees * (.pi / 180.0)
        let tip = CGPoint(
            x: wickTop.x + CGFloat(Foundation.sin(rad)) * flameH,
            y: wickTop.y - CGFloat(Foundation.cos(rad)) * flameH
        )
        let perpX = CGFloat(Foundation.cos(rad))
        let perpY = CGFloat(Foundation.sin(rad))
        let belly = CGPoint(
            x: wickTop.x + CGFloat(Foundation.sin(rad)) * (flameH * 0.36),
            y: wickTop.y - CGFloat(Foundation.cos(rad)) * (flameH * 0.36)
        )

        // 外焰（暖琥珀金）
        var outer = Path()
        outer.move(to: wickTop)
        outer.addQuadCurve(to: tip, control: CGPoint(x: belly.x - perpX * flameW, y: belly.y - perpY * flameW))
        outer.addQuadCurve(to: wickTop, control: CGPoint(x: belly.x + perpX * flameW, y: belly.y + perpY * flameW))
        outer.closeSubpath()
        ctx.fill(
            outer,
            with: .linearGradient(
                Gradient(colors: [Color(hex: "#FFE17D"), Color(hex: "#FF8C2B")]),
                startPoint: tip,
                endPoint: wickTop
            )
        )

        // 中焰（亮柠檬金）
        let midTip = CGPoint(
            x: wickTop.x + CGFloat(Foundation.sin(rad)) * (flameH * 0.72),
            y: wickTop.y - CGFloat(Foundation.cos(rad)) * (flameH * 0.72)
        )
        var mid = Path()
        mid.move(to: wickTop)
        mid.addQuadCurve(to: midTip, control: CGPoint(x: belly.x - perpX * (flameW * 0.60), y: belly.y - perpY * (flameW * 0.60)))
        mid.addQuadCurve(to: wickTop, control: CGPoint(x: belly.x + perpX * (flameW * 0.60), y: belly.y + perpY * (flameW * 0.60)))
        mid.closeSubpath()
        ctx.fill(mid, with: .color(Color(hex: "#FFF1A8")))

        // 焰心（琉璃亮白）
        let coreTip = CGPoint(
            x: wickTop.x + CGFloat(Foundation.sin(rad)) * (flameH * 0.38),
            y: wickTop.y - CGFloat(Foundation.cos(rad)) * (flameH * 0.38)
        )
        var core = Path()
        core.move(to: wickTop)
        core.addQuadCurve(to: coreTip, control: CGPoint(x: wickTop.x - perpX * 3.6, y: wickTop.y - 6))
        core.addQuadCurve(to: wickTop, control: CGPoint(x: wickTop.x + perpX * 3.6, y: wickTop.y - 6))
        core.closeSubpath()
        ctx.fill(core, with: .color(Color.white.opacity(0.95)))
    }

    private func drawGoldenWishSmokePlume(
        ctx: inout GraphicsContext,
        origin: CGPoint,
        time: Double,
        elapsedOut: Double
    ) {
        let reach = min(1.0, elapsedOut / 0.85)
        let maxHeight: CGFloat = 94.0 * CGFloat(reach)
        guard maxHeight > 4 else { return }

        var smoke = Path()
        smoke.move(to: origin)
        let nodes = 22
        for i in 1...nodes {
            let frac = CGFloat(i) / CGFloat(nodes)
            let py = origin.y - frac * maxHeight
            let wave = Foundation.sin(Double(frac) * 5.6 - time * 2.8) * Double(6.0 + frac * 14.0)
            let px = origin.x + CGFloat(wave)
            smoke.addLine(to: CGPoint(x: px, y: py))
        }
        ctx.stroke(
            smoke,
            with: .linearGradient(
                Gradient(colors: [
                    Color(hex: "#FCE3A1").opacity(0.62),
                    Color(hex: "#F5C678").opacity(0.32),
                    .clear
                ]),
                startPoint: origin,
                endPoint: CGPoint(x: origin.x, y: origin.y - maxHeight)
            ),
            style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round)
        )
    }
}

// MARK: - 火漆圆章、卷轴檀木轴杆、专属方印与漫天金箔粒子画布

private struct WaxSealMedallionView: View {
    let sealCharacters: String
    let unsealingProgress: CGFloat
    let staticMode: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var breathe: Bool = false

    var body: some View {
        ZStack {
            // 呼吸诱导金环
            if !staticMode && !reduceMotion {
                Circle()
                    .strokeBorder(Color(hex: "#F7DC91").opacity(breathe ? 0.14 : 0.52), lineWidth: 1.5)
                    .frame(width: 108, height: 108)
                    .scaleEffect(breathe ? 1.15 : 0.96)
                    .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: breathe)
            }

            // 12 瓣有机火漆蜡边立体圆盘
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let baseR: CGFloat = 43

                var wax = Path()
                let steps = 72
                for i in 0...steps {
                    let ang = Double(i) / Double(steps) * (.pi * 2.0)
                    let wobble = 2.4 * Foundation.sin(ang * 8.0) + 1.4 * Foundation.cos(ang * 13.0)
                    let r = baseR + CGFloat(wobble)
                    let pt = CGPoint(x: cx + CGFloat(Foundation.cos(ang)) * r, y: cy + CGFloat(Foundation.sin(ang)) * r)
                    if i == 0 { wax.move(to: pt) } else { wax.addLine(to: pt) }
                }
                wax.closeSubpath()

                ctx.fill(
                    wax,
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(hex: "#C82D23"),
                            Color(hex: "#9B1D16"),
                            Color(hex: "#6B110C")
                        ]),
                        center: CGPoint(x: cx - 8, y: cy - 8),
                        startRadius: 4,
                        endRadius: baseR + 6
                    )
                )
                ctx.stroke(wax, with: .color(Color(hex: "#F3CF7A").opacity(0.75)), lineWidth: 1.4)

                let innerRect = CGRect(x: cx - 31, y: cy - 31, width: 62, height: 62)
                ctx.stroke(Path(ellipseIn: innerRect), with: .color(Color(hex: "#F7DC91").opacity(0.88)), lineWidth: 1.6)
                let innerRect2 = CGRect(x: cx - 27, y: cy - 27, width: 54, height: 54)
                ctx.stroke(Path(ellipseIn: innerRect2), with: .color(Color(hex: "#F7DC91").opacity(0.40)), lineWidth: 0.8)
            }
            .frame(width: 96, height: 96)
            .shadow(color: Color.black.opacity(0.45), radius: 10, y: 5)

            VStack(spacing: 1) {
                Text("生日")
                    .font(.system(size: 13.5, weight: .bold, design: .serif))
                Text(sealCharacters)
                    .font(.system(size: 15.5, weight: .bold, design: .serif))
            }
            .foregroundStyle(
                LinearGradient(
                    colors: [Color(hex: "#FFF4C8"), Color(hex: "#E2A83B")],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .scaleEffect(1.0 + unsealingProgress * 0.25)
        .opacity(Double(1.0 - unsealingProgress))
        .onAppear {
            if !staticMode && !reduceMotion { breathe = true }
        }
    }
}

private struct ScrollWoodRollerBar: View {
    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 3)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#F6D889"), Color(hex: "#B87E1E")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 11, height: 12)

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#5E3424"), Color(hex: "#3A1E14"), Color(hex: "#4C291C")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 10)
                .overlay(
                    Rectangle()
                        .strokeBorder(Color(hex: "#D59C38").opacity(0.38), lineWidth: 0.6)
                )

            RoundedRectangle(cornerRadius: 3)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: "#F6D889"), Color(hex: "#B87E1E")],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 11, height: 12)
        }
    }
}

/// 2×2 朱砂金边纪念方印（如 `岁岁 / 常欢`）
public struct BirthdaySquareSealView: View {
    public let sealText: String
    public let stamped: Bool
    public var burstStartedAt: Date? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(sealText: String, stamped: Bool, burstStartedAt: Date? = nil) {
        self.sealText = sealText
        self.stamped = stamped
        self.burstStartedAt = burstStartedAt
    }

    private var gridChars: [String] {
        let chars = Array(sealText).map(String.init)
        if chars.count >= 4 {
            return Array(chars.prefix(4))
        } else if chars.count == 2 {
            return [chars[0], "生", chars[1], "欢"]
        }
        return ["小", "宝", "喜", "乐"]
    }

    public var body: some View {
        let c = gridChars
        VStack(spacing: 1) {
            HStack(spacing: 3) {
                Text(c[0])
                Text(c[1])
            }
            HStack(spacing: 3) {
                Text(c[2])
                Text(c[3])
            }
        }
        .font(.system(size: 14.5, weight: .bold, design: .serif))
        .foregroundStyle(Color(hex: "#FFF7E6"))
        .frame(width: 50, height: 50)
        .background(
            LinearGradient(
                colors: [Color(hex: "#C42B21"), Color(hex: "#9B1C15")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(hex: "#F5CF76"), lineWidth: 1.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color(hex: "#FFF6DE").opacity(0.62), lineWidth: 0.8)
                .padding(2.5)
        )
        .overlay {
            if let burst = burstStartedAt, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                    let elapsed = tl.date.timeIntervalSince(burst)
                    Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                        guard elapsed >= 0 && elapsed <= 0.55 else { return }
                        let p = elapsed / 0.55
                        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        let ringR = CGFloat(24 + p * 30)
                        var ring = Path()
                        ring.addArc(center: center, radius: ringR, startAngle: .degrees(0), endAngle: .degrees(360), clockwise: false)
                        ctx.stroke(ring, with: .color(Color(hex: "#D69A2B").opacity((1.0 - p) * 0.72)), lineWidth: 1.8)
                    }
                }
                .frame(width: 84, height: 84)
                .allowsHitTesting(false)
            }
        }
        .rotationEffect(.degrees(-5.5))
        .scaleEffect(stamped ? 1.0 : (reduceMotion ? 1.0 : 1.62))
        .opacity(stamped ? 1.0 : 0.0)
        .shadow(color: Color(hex: "#9B1C15").opacity(0.32), radius: 6, y: 3)
    }
}

private struct LacquerGoldFleckBackdrop: View {
    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            let cols = Int(size.width / 38) + 1
            let rows = Int(size.height / 38) + 1
            for r in 0..<rows {
                for c in 0..<cols {
                    let h = abs((r * 31337 + c * 17389 + 7919) % 1000)
                    guard h < 450 else { continue }
                    let px = CGFloat(c * 38 + (h * 11) % 32)
                    let py = CGFloat(r * 38 + (h * 23) % 32)
                    let w: CGFloat = h.isMultiple(of: 3) ? 2.8 : 1.8
                    let rect = CGRect(x: px, y: py, width: w, height: w * 0.72)
                    ctx.fill(
                        Path(ellipseIn: rect),
                        with: .color(Color(hex: "#F6D582").opacity(h.isMultiple(of: 4) ? 0.22 : 0.11))
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct RadialGoldFoilBurstCanvas: View {
    let startedAt: Date
    let centerNormY: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
            let elapsed = tl.date.timeIntervalSince(startedAt)
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                guard elapsed >= 0 && elapsed <= 0.65 else { return }
                let p = elapsed / 0.65
                let ease = 1.0 - Foundation.pow(1.0 - p, 3.0)
                let cx = size.width * 0.5
                let cy = size.height * centerNormY

                for i in 0..<36 {
                    let ang = Double(i) / 36.0 * (.pi * 2.0) + Double(i % 3) * 0.12
                    let dist = CGFloat(18.0 + ease * (72.0 + Double(i % 5) * 26.0))
                    let px = cx + CGFloat(Foundation.cos(ang)) * dist
                    let py = cy + CGFloat(Foundation.sin(ang)) * dist + CGFloat(p * p * 22.0)
                    var flake = Path()
                    flake.move(to: CGPoint(x: -3.2, y: -2.0))
                    flake.addLine(to: CGPoint(x: 3.0, y: -2.4))
                    flake.addLine(to: CGPoint(x: 2.6, y: 2.2))
                    flake.addLine(to: CGPoint(x: -2.4, y: 2.0))
                    flake.closeSubpath()
                    var tr = CGAffineTransform(translationX: px, y: py)
                    tr = tr.rotated(by: ang + p * 3.0)
                    let col = i.isMultiple(of: 3) ? Color(hex: "#FFE79D") : Color(hex: "#D99B2B")
                    ctx.fill(flake.applying(tr), with: .color(col.opacity(max(0, 1.0 - p))))
                }
            }
        }
    }
}

private struct CelebrationGoldPetalShowerCanvas: View {
    let startedAt: Date
    let staticMode: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: staticMode || reduceMotion)) { tl in
            let elapsed = staticMode ? 1.8 : max(0.0, tl.date.timeIntervalSince(startedAt))
            Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                guard size.width > 40 && size.height > 40 else { return }
                for i in 0..<56 {
                    let seed = Double(i) * 1.391
                    let speed = 38.0 + Double(i % 5) * 14.0
                    let cycleH = Double(size.height + 60)
                    let rawY = (elapsed * speed + seed * 43.0).truncatingRemainder(dividingBy: cycleH) - 24.0
                    let fracX = (0.04 + 0.92 * ((Double(i) * 0.6180339).truncatingRemainder(dividingBy: 1.0)))
                    let sway = Foundation.sin(elapsed * 1.8 + seed) * 18.0
                    let px = CGFloat(fracX * Double(size.width) + sway)
                    let py = CGFloat(rawY)
                    let tumble = CGFloat(0.28 + 0.72 * abs(Foundation.cos(elapsed * 2.6 + seed)))
                    let rot = elapsed * 1.5 + seed

                    if i % 3 != 0 {
                        var foil = Path()
                        foil.move(to: CGPoint(x: -3.6, y: -2.2 * tumble))
                        foil.addLine(to: CGPoint(x: 3.2, y: -2.8 * tumble))
                        foil.addLine(to: CGPoint(x: 3.8, y: 2.0 * tumble))
                        foil.addLine(to: CGPoint(x: -2.6, y: 2.6 * tumble))
                        foil.closeSubpath()
                        var tr = CGAffineTransform(translationX: px, y: py)
                        tr = tr.rotated(by: rot)
                        let col = i.isMultiple(of: 2)
                            ? Color(hex: "#FFE492").opacity(0.75)
                            : Color(hex: "#DDA032").opacity(0.62)
                        ctx.fill(foil.applying(tr), with: .color(col))
                    } else {
                        var petal = Path()
                        petal.move(to: CGPoint(x: 0, y: 4.4 * tumble))
                        petal.addQuadCurve(to: CGPoint(x: -3.8, y: -2.0 * tumble), control: CGPoint(x: -4.6, y: 1.6 * tumble))
                        petal.addQuadCurve(to: CGPoint(x: 0, y: -1.0 * tumble), control: CGPoint(x: -1.4, y: -3.8 * tumble))
                        petal.addQuadCurve(to: CGPoint(x: 3.8, y: -2.0 * tumble), control: CGPoint(x: 1.4, y: -3.8 * tumble))
                        petal.addQuadCurve(to: CGPoint(x: 0, y: 4.4 * tumble), control: CGPoint(x: 4.6, y: 1.6 * tumble))
                        petal.closeSubpath()
                        var tr = CGAffineTransform(translationX: px, y: py)
                        tr = tr.rotated(by: rot * 0.8)
                        ctx.fill(petal.applying(tr), with: .color(Color(hex: "#F29B96").opacity(0.64)))
                    }
                }
            }
        }
    }
}

// MARK: - 任务完成瞬间的「24K 糖霜金粉礼花」前景粒子层

public struct BirthdayGoldConfettiOverlay: View {
    public let bursts: [WorkspaceCoordinator.InkBloomBurst]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(bursts: [WorkspaceCoordinator.InkBloomBurst]) {
        self.bursts = bursts
    }

    public var body: some View {
        if bursts.isEmpty || reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                let now = tl.date
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    for burst in bursts {
                        let elapsed = now.timeIntervalSince(burst.createdAt)
                        guard elapsed >= 0 && elapsed <= 0.68 else { continue }
                        let p = elapsed / 0.68
                        let ease = 1.0 - Foundation.pow(1.0 - p, 2.6)
                        let cx = CGFloat(burst.normX) * size.width
                        let cy = CGFloat(burst.normY) * size.height
                        let accent = Color(hex: burst.colorHex)

                        for i in 0..<18 {
                            let ang = Double(i) / 18.0 * (.pi * 2.0) + Double(abs(burst.id.hashValue % 17)) * 0.1
                            let radius = CGFloat(8.0 + ease * (34.0 + Double(i % 4) * 12.0))
                            let gravity = CGFloat(p * p * 24.0)
                            let px = cx + CGFloat(Foundation.cos(ang)) * radius
                            let py = cy + CGFloat(Foundation.sin(ang)) * radius - CGFloat(ease * 8.0) + gravity

                            var diamond = Path()
                            diamond.move(to: CGPoint(x: 0, y: -3.0))
                            diamond.addLine(to: CGPoint(x: 2.2, y: 0))
                            diamond.addLine(to: CGPoint(x: 0, y: 3.0))
                            diamond.addLine(to: CGPoint(x: -2.2, y: 0))
                            diamond.closeSubpath()

                            var tr = CGAffineTransform(translationX: px, y: py)
                            tr = tr.rotated(by: ang + p * 2.4)
                            let col: Color = {
                                if i % 3 == 0 { return Color(hex: "#FFE38E") }
                                if i % 3 == 1 { return Color(hex: "#D69A2B") }
                                return accent
                            }()
                            ctx.fill(diamond.applying(tr), with: .color(col.opacity(max(0, 1.0 - p))))
                        }
                    }
                }
            }
            .allowsHitTesting(false)
        }
    }
}
