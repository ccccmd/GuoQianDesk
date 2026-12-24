import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. 「鎏金扫光」二十四节气阴阳藏印匣（统一 `388pt` `OrchardSheetScaffold` + 满对比度无障碍篆印）

public struct SeasonalSealCabinetView: View {
    public let seals: [SeasonalSealEngine.StampedTermInfo]
    public let currentTermName: String?
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var selectedSealName: String?
    @ViewState private var stampBurstAt: Date?
    @ViewState private var stampBurstSealName: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 6)

    public init(
        seals: [SeasonalSealEngine.StampedTermInfo],
        currentTermName: String?,
        palette: OrchardPalette,
        onClose: @escaping () -> Void
    ) {
        self.seals = seals
        self.currentTermName = currentTermName
        self.palette = palette
        self._selectedSealName = ViewState(initialValue: currentTermName ?? seals.first(where: \.unlocked)?.name ?? "大雪")
        self.onClose = onClose
    }

    private var activeSeal: SeasonalSealEngine.StampedTermInfo? {
        seals.first(where: { $0.name == selectedSealName }) ?? seals.first
    }

    public var body: some View {
        let unlockedTotal = seals.filter(\.unlocked).count

        OrchardSheetScaffold(
            title: "节气徽章",
            subtitle: "在每个节气期间完成任意待办，即可点亮对应的节气徽章",
            badgeText: "已点亮 \(unlockedTotal)/24",
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "seal.fill")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.brand)
            }
        ) {
            // 4 × 6 二十四节气金石方印阵列
            LazyVGrid(columns: columns, spacing: 7) {
                ForEach(seals) { seal in
                    SealStoneTileView(
                        seal: seal,
                        isCurrentTerm: seal.name == currentTermName,
                        isSelected: seal.name == selectedSealName,
                        burstStartedAt: stampBurstSealName == seal.name ? stampBurstAt : nil,
                        palette: palette
                    ) {
                        HapticsEngine.stamp()
                        selectedSealName = seal.name
                        if !reduceMotion {
                            stampBurstSealName = seal.name
                            stampBurstAt = Date()
                        }
                    }
                }
            }
            .padding(9)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 1)
            )

            // 底部金石题跋详情卡
            if let info = activeSeal {
                HStack(spacing: 10) {
                    ZStack {
                        if info.unlocked {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(info.isIntaglio ? palette.sealVermilion : palette.cardRaised)
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.sealVermilion, lineWidth: info.isIntaglio ? 0 : 2.0)
                                .padding(info.isIntaglio ? 0 : 1.5)
                            Text(info.name)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(info.isIntaglio ? palette.onSeal : palette.brand)
                        } else {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(palette.trayBg)
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1.1, dash: [3, 2]))
                            Text(info.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(palette.inkFaint)
                        }
                    }
                    .frame(width: 46, height: 46)
                    .holoTiltShimmer(
                        maxDegrees: 9,
                        shimmerOpacity: info.unlocked ? 0.30 : 0.08,
                        cornerRadius: 6,
                        shimmerTint: palette.rimSheen
                    )

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text("\(info.season)季 · \(info.name)（\(info.rangeLabel)）")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(palette.ink)
                            if info.name == currentTermName {
                                Text("当前节气")
                                    .font(.system(size: 8.8, weight: .bold))
                                    .foregroundStyle(palette.goldInk)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(palette.goldSoft, in: Capsule())
                            }
                            Text(info.unlocked ? "已点亮" : "未点亮")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(info.unlocked ? palette.brand : palette.inkFaint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(info.unlocked ? palette.brandSoft : palette.wellBg, in: Capsule())
                        }

                        Text("「\(info.motto)」")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkSoft)

                        if info.unlocked {
                            let sampleText: String = {
                                guard let raw = info.sampleTitle, !raw.isEmpty else { return "" }
                                let trimmed = raw.count > 6 ? "\(raw.prefix(6))…" : raw
                                return " · 「\(trimmed)」"
                            }()
                            Text("首次点亮 \(info.firstDay ?? "") · 完成 \(info.count) 项\(sampleText)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.brand)
                                .lineLimit(1)
                        } else {
                            Text("未点亮 · 在 \(info.rangeLabel) 期间完成任意待办即可点亮")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.inkFaint)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(info.unlocked ? palette.brand.opacity(0.42) : palette.line, lineWidth: 1)
                )
            }
        }
    }
}

private struct SealStoneTileView: View {
    let seal: SeasonalSealEngine.StampedTermInfo
    let isCurrentTerm: Bool
    let isSelected: Bool
    let burstStartedAt: Date?
    let palette: OrchardPalette
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var hoverNormX: Double? = nil

    var body: some View {
        let chars = Array(seal.name)
        let firstChar = chars.first.map(String.init) ?? ""
        let secondChar = chars.count > 1 ? String(chars[1]) : ""

        Button(action: onTap) {
            ZStack {
                if seal.unlocked {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(seal.isIntaglio ? palette.sealVermilion : palette.cardRaised)

                    if !seal.isIntaglio {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(palette.sealVermilion, lineWidth: 1.6)
                            .padding(1.8)
                    }

                    if let hx = hoverNormX, !reduceMotion {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: max(0, hx - 0.30)),
                                .init(color: palette.rimSheen.opacity(seal.isIntaglio ? 0.42 : 0.34), location: min(1, max(0, hx))),
                                .init(color: Color.white.opacity(0.28), location: min(1, max(0, hx + 0.08))),
                                .init(color: .clear, location: min(1, hx + 0.32))
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }

                    VStack(spacing: -1) {
                        Text(firstChar)
                        Text(secondChar)
                    }
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(seal.isIntaglio ? palette.onSeal : palette.brand)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hoverNormX != nil ? palette.cardRaised : palette.wellBg)
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(hoverNormX != nil ? palette.lineStrong : palette.line, lineWidth: 0.9)

                    VStack(spacing: -1) {
                        Text(firstChar)
                        Text(secondChar)
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(hoverNormX != nil ? palette.inkSoft : palette.inkFaint)
                }

                if isCurrentTerm {
                    VStack {
                        HStack {
                            Spacer()
                            Circle()
                                .fill(palette.goldAccent)
                                .frame(width: 5, height: 5)
                                .padding(3)
                        }
                        Spacer()
                    }
                }

                if let start = burstStartedAt, !reduceMotion {
                    TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                        let elapsed = tl.date.timeIntervalSince(start)
                        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                            guard elapsed >= 0 && elapsed <= 0.46 else { return }
                            let t = min(1.0, elapsed / 0.44)
                            let cx = size.width * 0.5
                            let cy = size.height * 0.5
                            let fade = 1.0 - t
                            for k in 0..<10 {
                                let ang = Double(k) * (.pi * 0.2) + 0.15
                                let r = CGFloat(10.0 + t * 22.0)
                                let px = cx + CGFloat(Foundation.cos(ang)) * r
                                let py = cy + CGFloat(Foundation.sin(ang)) * r
                                let dotR: CGFloat = k.isMultiple(of: 2) ? 1.8 : 1.3
                                let col = k.isMultiple(of: 2) ? palette.goldAccent : palette.brand
                                ctx.fill(
                                    Path(ellipseIn: CGRect(x: px - dotR, y: py - dotR, width: dotR * 2, height: dotR * 2)),
                                    with: .color(col.opacity(0.88 * fade))
                                )
                            }
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .frame(height: 46)
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(isSelected ? palette.goldAccent : .clear, lineWidth: 1.5)
            )
            .rotationEffect(.degrees(seal.unlocked ? (seal.index.isMultiple(of: 3) ? -1.4 : 1.1) : 0))
            .scaleEffect(isSelected ? 1.04 : 1.0)
        }
        .buttonStyle(.plain)
        .onContinuousHover { phase in
            switch phase {
            case .active(let pt):
                hoverNormX = min(1.0, max(0.0, Double(pt.x / 48.0)))
            case .ended:
                hoverNormX = nil
            }
        }
    }
}

// MARK: - 2. 一键 2x Retina 杂志感宣纸日课微海报（统一 `388pt` 画框装裱，24pt 留白呼吸边永不切阴影）

public struct DaySummaryPosterSheetView: View {
    public let dayYMD: String
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let tasks: [TaskItem]
    public let unlockedSealCount: Int
    public let reflectionText: String?
    public let birthdayProfile: BirthdayEditionProfile?
    public let forceBirthdayStyle: Bool
    public let palette: OrchardPalette
    public var onOpenEveningReview: (() -> Void)?
    public let onClose: () -> Void

    @ViewState private var statusBanner: String? = nil
    @ViewState private var isStatusError: Bool = false
    @ViewState private var useBirthdayEditionStyle: Bool

    public init(
        dayYMD: String,
        almanac: SolarAlmanac.AlmanacSnapshot?,
        tasks: [TaskItem],
        unlockedSealCount: Int,
        reflectionText: String? = nil,
        birthdayProfile: BirthdayEditionProfile? = .embeddedGift,
        forceBirthdayStyle: Bool = false,
        palette: OrchardPalette,
        onOpenEveningReview: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.dayYMD = dayYMD
        self.almanac = almanac
        self.tasks = tasks
        self.unlockedSealCount = unlockedSealCount
        self.reflectionText = reflectionText
        self.birthdayProfile = birthdayProfile
        self.forceBirthdayStyle = forceBirthdayStyle
        self.palette = palette
        self.onOpenEveningReview = onOpenEveningReview
        self.onClose = onClose
        let defaultBirthdayStyle = forceBirthdayStyle || (birthdayProfile?.isBirthday(ymd: dayYMD) == true)
        self._useBirthdayEditionStyle = ViewState(initialValue: defaultBirthdayStyle)
    }

    private var activeBirthdayProfile: BirthdayEditionProfile? {
        useBirthdayEditionStyle ? birthdayProfile : nil
    }

    private var posterCanvasView: some View {
        DaySummaryPosterCardContent(
            dayYMD: dayYMD,
            almanac: almanac,
            tasks: tasks,
            unlockedSealCount: unlockedSealCount,
            reflectionText: reflectionText,
            birthdayProfile: activeBirthdayProfile,
            palette: palette
        )
    }

    public var body: some View {
        OrchardSheetScaffold(
            title: activeBirthdayProfile != nil ? "生日纪念卡" : "今日分享卡",
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "photo.artframe")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(activeBirthdayProfile != nil ? palette.goldInk : palette.brand)
            },
            headerTrailing: {
                HStack(spacing: 5) {
                    if birthdayProfile != nil {
                        OrchardSegmentedControl(
                            selection: $useBirthdayEditionStyle,
                            options: [
                                .init(value: true, title: "生日款", isGildedAccent: true),
                                .init(value: false, title: "日常款")
                            ],
                            height: 23,
                            palette: palette
                        )
                        .frame(width: 102)
                    }

                    if let openReview = onOpenEveningReview {
                        OrchardButton("今日小结", systemImage: "moon.stars.fill", variant: .subtleTint, compact: true, palette: palette) {
                            onClose()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
                                openReview()
                            }
                        }
                    }
                }
            }
        ) {
            ScrollView(.vertical, showsIndicators: false) {
                posterCanvasView
                    .holoTiltShimmer(
                        maxDegrees: 5.0,
                        shimmerOpacity: 0.16,
                        cornerRadius: OrchardRadius.m,
                        shimmerTint: palette.rimSheen
                    )
                    .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.14), radius: 10, y: 4)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxHeight: forceBirthdayStyle ? 468 : 372)

            if let msg = statusBanner {
                Text(msg)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isStatusError ? palette.brand : palette.onStatusJade)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(isStatusError ? palette.brandSoft : palette.statusJadeFill, in: Capsule())
                    .frame(maxWidth: .infinity)
            }

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                OrchardButton(
                    "复制图片",
                    systemImage: "doc.on.clipboard.fill",
                    variant: .primaryVermilion,
                    palette: palette
                ) {
                    HapticsEngine.stamp()
                    copyPosterToPasteboard()
                }

                OrchardButton(
                    "保存图片…",
                    systemImage: "square.and.arrow.down",
                    variant: .secondaryPaper,
                    palette: palette
                ) {
                    savePosterAsPNG()
                }
                Spacer(minLength: 0)
            }
        }
    }

    @MainActor
    private func render2xNSImage() -> NSImage? {
        let exportContent = posterCanvasView
            .environment(\.colorScheme, palette.isDark ? .dark : .light)
        let renderer = ImageRenderer(content: exportContent)
        renderer.scale = 2.0
        return renderer.nsImage
    }

    @MainActor
    private func copyPosterToPasteboard() {
        guard let img = render2xNSImage() else {
            isStatusError = true
            statusBanner = "生成卡片失败，请重试"
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        isStatusError = false
        statusBanner = "✓ 图片已复制到剪贴板"
    }

    @MainActor
    private func savePosterAsPNG() {
        guard let img = render2xNSImage(),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            isStatusError = true
            statusBanner = "生成 PNG 数据失败"
            return
        }

        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSSavePanel()
        panel.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        panel.title = activeBirthdayProfile != nil ? "保存生日纪念卡" : "保存今日完成卡"
        panel.allowedContentTypes = [.png]
        if let bp = activeBirthdayProfile {
            panel.nameFieldStringValue = "\(bp.recipientName)生日纪念卡-\(dayYMD).png"
        } else {
            panel.nameFieldStringValue = "果签今日纪念卡-\(dayYMD).png"
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try pngData.write(to: url, options: .atomic)
            isStatusError = false
            statusBanner = "✓ 已保存至 \(url.lastPathComponent)"
        } catch {
            isStatusError = true
            statusBanner = "保存失败：\(error.localizedDescription)"
        }
    }
}

/// 独立纯 SwiftUI 海报画芯（宽 312 pt，内芯严格 280 pt 左右对称，2x 离屏渲染为 `624 px` 宽杂志级宣纸海报）
public struct DaySummaryPosterCardContent: View {
    public let dayYMD: String
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let tasks: [TaskItem]
    public let unlockedSealCount: Int
    public let reflectionText: String?
    public let birthdayProfile: BirthdayEditionProfile?
    public let palette: OrchardPalette

    public init(
        dayYMD: String,
        almanac: SolarAlmanac.AlmanacSnapshot?,
        tasks: [TaskItem],
        unlockedSealCount: Int,
        reflectionText: String? = nil,
        birthdayProfile: BirthdayEditionProfile? = .embeddedGift,
        palette: OrchardPalette
    ) {
        self.dayYMD = dayYMD
        self.almanac = almanac
        self.tasks = tasks
        self.unlockedSealCount = unlockedSealCount
        self.reflectionText = reflectionText
        self.birthdayProfile = birthdayProfile
        self.palette = palette
    }

    private var doneTasks: [TaskItem] {
        tasks.filter { $0.status == .done }
    }

    private var pendingTasks: [TaskItem] {
        tasks.filter { $0.status == .pending }
    }

    public var body: some View {
        let ritualTitleSet = Set(birthdayProfile?.ritualSeeds.map(\.title) ?? [])
        let orderedSource = (doneTasks + pendingTasks).sorted { lhs, rhs in
            if !ritualTitleSet.isEmpty {
                let lr = ritualTitleSet.contains(lhs.title)
                let rr = ritualTitleSet.contains(rhs.title)
                if lr != rr { return lr }
            }
            if lhs.status != rhs.status {
                return lhs.status == .done
            }
            return false
        }
        let displayList = Array(orderedSource.prefix(6))
        let total = tasks.count
        let done = doneTasks.count
        let ratio = total > 0 ? Double(done) / Double(total) : 0.0

        VStack(alignment: .leading, spacing: 12) {
            // 1. 现代极简报头：公历日期 + 完成率胶囊
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(dayYMD.replacingOccurrences(of: "-", with: "."))
                        .font(.system(size: 19, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)

                    if let alm = almanac {
                        Text("农历\(alm.lunarText) · \(alm.currentTerm)")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                    }
                }

                Spacer()

                HStack(spacing: 4.5) {
                    Circle()
                        .fill(palette.islandGlowEnd)
                        .frame(width: 6, height: 6)
                    Text("\(Int((ratio * 100.0).rounded()))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.islandInk)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 4.5)
                .background(palette.islandBg, in: Capsule())
            }

            // 2. 灵动岛风格现代流光进度条
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("完成进度")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Text("\(done) / \(total)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(palette.ink)
                }
                GeometryReader { geo in
                    let w = max(16, geo.size.width)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(palette.recessedTop)
                            .frame(height: 5)
                        if ratio > 0.005 {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [palette.islandGlowStart, palette.islandGlowEnd],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(8, w * CGFloat(ratio)), height: 5)
                        }
                    }
                }
                .frame(height: 5)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))

            // 3. 扁平事项摘录
            VStack(alignment: .leading, spacing: 7) {
                if displayList.isEmpty {
                    Text("今天暂无记录事项")
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(palette.inkFaint)
                        .padding(.vertical, 12)
                } else {
                    ForEach(displayList) { item in
                        let isDone = (item.status == .done)
                        HStack(spacing: 8) {
                            // 严守 `AGENTS.md`：单果即状态（线稿未做 / 实色已完成，无果子任务走带色环 / 墨印，绝不出现圆勾 + 小果双图标）
                            if let fk = item.fruitKind {
                                FruitEmblemCanvas(
                                    kind: fk,
                                    size: 15,
                                    mode: isDone ? .flat : .line,
                                    solo: true,
                                    tiny: true,
                                    palette: palette
                                )
                            } else {
                                PlainRingOrStampView(
                                    size: 14,
                                    isDone: isDone,
                                    customColorHex: item.list?.color,
                                    palette: palette
                                )
                            }

                            Text(item.title)
                                .font(.system(size: 11.5, weight: isDone ? .medium : .regular))
                                .foregroundStyle(isDone ? palette.ink : palette.inkSoft)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(isDone ? "已完成" : "待办")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(isDone ? palette.statusJade : palette.inkFaint)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 1)
            )

            // 3b. 今日小结
            if let note = reflectionText?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("今日小结")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Text(note)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(palette.ink)
                        .lineLimit(3)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            }

            // 4. 极简底栏签名
            HStack {
                Text("果签 GuoQian")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                Spacer()
                Text(unlockedSealCount > 0 ? "节气徽章 \(unlockedSealCount)/24" : "今日效率卡片")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(palette.inkFaint)
            }
        }
        .frame(width: 280, alignment: .leading)
        .padding(16)
        .frame(width: 312, alignment: .center)
        .background(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .fill(palette.bg)
        )
        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }
}

/// 纯矢量宣纸丝缕与洒金微砂背景（不使用 `.drawingGroup()`，确保 `ImageRenderer` 2x 离屏导出锐利无降采样）
private struct PosterVectorFleckOverlay: View {
    let isBirthday: Bool
    let palette: OrchardPalette

    var body: some View {
        Canvas { (ctx: inout GraphicsContext, size: CGSize) in
            var s: UInt64 = 0x51A8_9E37_79B9_7F4A
            let count = isBirthday ? 36 : 22
            for i in 0..<count {
                s = s &* 6364136223846793005 &+ 1442695040888963407
                let rx = CGFloat((s >> 16) & 0xFFFF) / 65535.0
                s = s &* 6364136223846793005 &+ 1442695040888963407
                let ry = CGFloat((s >> 16) & 0xFFFF) / 65535.0
                let px = 10 + rx * max(10, size.width - 20)
                let py = 10 + ry * max(10, size.height - 20)
                if isBirthday {
                    let r: CGFloat = i.isMultiple(of: 3) ? 1.4 : 0.95
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                        with: .color(palette.goldAccent.opacity(i.isMultiple(of: 3) ? 0.24 : 0.14))
                    )
                } else {
                    var fiber = Path()
                    fiber.move(to: CGPoint(x: px, y: py))
                    fiber.addLine(to: CGPoint(x: px + 7, y: py + 1.5))
                    ctx.stroke(fiber, with: .color(palette.inkFaint.opacity(0.08)), lineWidth: 0.65)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
