import AppKit
import Foundation
import GuoQianDeskCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. 「鎏金扫光」二十四节气阴阳藏印匣（Seasonal Seal Cabinet）

/// 点击顶栏 `[大雪·三候]` 节气印章掀开的 `4 × 6` 二十四节气金石篆印匣：
/// - 已解锁节气交替钤盖「阴文满朱」与「阳文朱框」方印，表面随鼠标位置实时游走斜向鎏金印泥高光带；
/// - 点击印石触发重锤下压回弹与朱砂金粉冲击波粒子，并在底部题跋栏展读初钤日期与节气收果记录。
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

        VStack(alignment: .leading, spacing: 11) {
            // 顶部标题栏
            HStack {
                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 6) {
                        Text("四时印谱 · 二十四节气藏印匣")
                            .font(.system(size: 13.5, weight: .bold, design: .serif))
                            .foregroundStyle(palette.ink)
                        Text("已钤 \(unlockedTotal)/24")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(palette.brand, in: Capsule())
                    }
                    Text("于任一节气时段内点亮果签，即镌刻该节气专属阴阳金石方印")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }

                Spacer()

                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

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
                    // 放大篆印鉴赏样章
                    ZStack {
                        if info.unlocked {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(info.isIntaglio ? palette.brand : palette.cardRaised)
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.brand, lineWidth: info.isIntaglio ? 0 : 2.0)
                                .padding(info.isIntaglio ? 0 : 1.5)
                            Text(info.name)
                                .font(.system(size: 15, weight: .bold, design: .serif))
                                .foregroundStyle(info.isIntaglio ? Color(hex: "#FFF9EE") : palette.brand)
                        } else {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(palette.lineStrong, style: StrokeStyle(lineWidth: 1.1, dash: [3, 2]))
                            Text(info.name)
                                .font(.system(size: 14, weight: .semibold, design: .serif))
                                .foregroundStyle(palette.inkFaint.opacity(0.6))
                        }
                    }
                    .frame(width: 46, height: 46)
                    .holoTiltShimmer(maxDegrees: 9, shimmerOpacity: info.unlocked ? 0.30 : 0.08, cornerRadius: 6)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("\(info.season)季 · \(info.name)（\(info.rangeLabel)）")
                                .font(.system(size: 11.5, weight: .bold, design: .serif))
                                .foregroundStyle(palette.ink)
                            Text(info.isIntaglio ? "阴文朱印" : "阳文朱印")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(info.unlocked ? palette.brand : palette.inkFaint)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(info.unlocked ? palette.brandSoft : palette.trayBg, in: Capsule())
                        }

                        Text("「\(info.motto)」")
                            .font(.system(size: 10.5, weight: .medium, design: .serif))
                            .foregroundStyle(palette.inkSoft)

                        if info.unlocked {
                            let sampleText: String = {
                                guard let raw = info.sampleTitle, !raw.isEmpty else { return "" }
                                let trimmed = raw.count > 6 ? "\(raw.prefix(6))…" : raw
                                return " · 「\(trimmed)」"
                            }()
                            Text("初钤 \(info.firstDay ?? "") · 收果 \(info.count) 颗\(sampleText)")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(palette.brand)
                                .lineLimit(1)
                        } else {
                            Text("尚待落印 · 在 \(info.rangeLabel) 期间完成任意果签即可解锁")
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
        .padding(14)
        .frame(width: 376)
        .background(palette.bg)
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
                        .fill(seal.isIntaglio ? palette.brand : palette.cardRaised)

                    if !seal.isIntaglio {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(palette.brand, lineWidth: 1.6)
                            .padding(1.8)
                    }

                    // 随光标实时游走的斜向鎏金印泥高光带（Gold-Foil Specular Sweep）
                    if let hx = hoverNormX, !reduceMotion {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: max(0, hx - 0.30)),
                                .init(color: Color(hex: "#FFE7A3").opacity(seal.isIntaglio ? 0.42 : 0.34), location: min(1, max(0, hx))),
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
                    .font(.system(size: 11.5, weight: .bold, design: .serif))
                    .foregroundStyle(seal.isIntaglio ? Color(hex: "#FFF9EE") : palette.brand)
                } else {
                    // 未解锁：宣纸空凸暗印压痕
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.trayBg.opacity(0.65))
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(palette.line, lineWidth: 0.9)

                    VStack(spacing: -1) {
                        Text(firstChar)
                        Text(secondChar)
                    }
                    .font(.system(size: 11, weight: .medium, design: .serif))
                    .foregroundStyle(palette.inkFaint.opacity(0.45))
                }

                // 当令节气小金点
                if isCurrentTerm {
                    VStack {
                        HStack {
                            Spacer()
                            Circle()
                                .fill(Color(hex: "#F6C85A"))
                                .frame(width: 5, height: 5)
                                .padding(3)
                        }
                        Spacer()
                    }
                }

                // 点击盖印朱砂金粉冲击波粒子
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
                                let col = k.isMultiple(of: 2) ? Color(hex: "#F6C85A") : palette.brand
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
                    .strokeBorder(isSelected ? Color(hex: "#E5A54B") : .clear, lineWidth: 1.5)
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

// MARK: - 2. 一键 2x Retina 杂志感宣纸日课微海报（Day Summary Poster）

/// 点击今日竹签右侧 `X / Y` 分数牌掀开的 2x 竖版宣纸日课海报预览与导出器：
/// 纯矢量四果与立体竹签排版（零 Emoji），支持一键复制 2x 高清图进系统剪贴板或另存为 PNG。
public struct DaySummaryPosterSheetView: View {
    public let dayYMD: String
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let tasks: [TaskItem]
    public let unlockedSealCount: Int
    public let reflectionText: String?
    public let palette: OrchardPalette
    public var onOpenEveningReview: (() -> Void)?
    public let onClose: () -> Void

    @ViewState private var statusBanner: String? = nil

    public init(
        dayYMD: String,
        almanac: SolarAlmanac.AlmanacSnapshot?,
        tasks: [TaskItem],
        unlockedSealCount: Int,
        reflectionText: String? = nil,
        palette: OrchardPalette,
        onOpenEveningReview: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        self.dayYMD = dayYMD
        self.almanac = almanac
        self.tasks = tasks
        self.unlockedSealCount = unlockedSealCount
        self.reflectionText = reflectionText
        self.palette = palette
        self.onOpenEveningReview = onOpenEveningReview
        self.onClose = onClose
    }

    private var posterCanvasView: some View {
        DaySummaryPosterCardContent(
            dayYMD: dayYMD,
            almanac: almanac,
            tasks: tasks,
            unlockedSealCount: unlockedSealCount,
            reflectionText: reflectionText,
            palette: palette
        )
    }

    public var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text("今日宣纸日课海报 · 2x 高清制笺")
                    .font(.system(size: 13, weight: .bold, design: .serif))
                    .foregroundStyle(palette.ink)
                Spacer()
                if let openReview = onOpenEveningReview {
                    Button {
                        HapticsEngine.tick()
                        onClose()
                        openReview()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "moon.stars.fill")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("夕拾题跋")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(palette.brandSoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

            posterCanvasView
                .holoTiltShimmer(maxDegrees: 5.5, shimmerOpacity: 0.16, cornerRadius: OrchardRadius.m)
                .shadow(color: Color.black.opacity(palette.isDark ? 0.48 : 0.14), radius: 12, y: 5)

            if let msg = statusBanner {
                Text(msg)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.fruitCat(.tennis))
            }

            HStack(spacing: 10) {
                Button {
                    HapticsEngine.stamp()
                    copyPosterToPasteboard()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "doc.on.clipboard.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("复制 2x 高清海报图")
                            .font(.system(size: 11.5, weight: .bold))
                    }
                    .foregroundStyle(palette.onBrand)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(palette.brand, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    HapticsEngine.tick()
                    savePosterAsPNG()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 11, weight: .semibold))
                        Text("保存 PNG…")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(palette.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(width: 344)
        .background(palette.bg)
    }

    @MainActor
    private func render2xNSImage() -> NSImage? {
        let renderer = ImageRenderer(content: posterCanvasView)
        renderer.scale = 2.0
        return renderer.nsImage
    }

    @MainActor
    private func copyPosterToPasteboard() {
        guard let img = render2xNSImage() else {
            statusBanner = "渲染海报失败，请重试"
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        statusBanner = "✓ 已复制 2x Retina 宣纸海报至系统剪贴板"
    }

    @MainActor
    private func savePosterAsPNG() {
        guard let img = render2xNSImage(),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            statusBanner = "生成 PNG 数据失败"
            return
        }

        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSSavePanel()
        panel.title = "保存 2x 宣纸日课海报"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "果签日课-\(dayYMD).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try pngData.write(to: url, options: .atomic)
            statusBanner = "✓ 已保存至 \(url.lastPathComponent)"
        } catch {
            statusBanner = "保存失败：\(error.localizedDescription)"
        }
    }
}

/// 独立纯 SwiftUI 海报画芯（宽 312 pt，2x 离屏渲染为 `624 px` 宽杂志级宣纸海报）
public struct DaySummaryPosterCardContent: View {
    public let dayYMD: String
    public let almanac: SolarAlmanac.AlmanacSnapshot?
    public let tasks: [TaskItem]
    public let unlockedSealCount: Int
    public let reflectionText: String?
    public let palette: OrchardPalette

    public init(
        dayYMD: String,
        almanac: SolarAlmanac.AlmanacSnapshot?,
        tasks: [TaskItem],
        unlockedSealCount: Int,
        reflectionText: String? = nil,
        palette: OrchardPalette
    ) {
        self.dayYMD = dayYMD
        self.almanac = almanac
        self.tasks = tasks
        self.unlockedSealCount = unlockedSealCount
        self.reflectionText = reflectionText
        self.palette = palette
    }

    private var doneTasks: [TaskItem] {
        tasks.filter { $0.status == .done }
    }

    private var pendingTasks: [TaskItem] {
        tasks.filter { $0.status == .pending }
    }

    public var body: some View {
        let displayList = Array((doneTasks + pendingTasks).prefix(6))

        VStack(alignment: .leading, spacing: 11) {
            // 1. 报头：公历大字 + 竖排节气花签
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(dayYMD.replacingOccurrences(of: "-", with: " . "))
                        .font(.system(size: 19, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)

                    if let alm = almanac {
                        Text("\(alm.lunarText) · \(alm.currentTerm)\(alm.pentadOrder) · \(alm.phenology)")
                            .font(.system(size: 10, weight: .medium, design: .serif))
                            .foregroundStyle(palette.inkSoft)
                    }
                }

                Spacer()

                if let alm = almanac {
                    VStack(spacing: 1) {
                        ForEach(Array(alm.currentTerm), id: \.self) { ch in
                            Text(String(ch))
                                .font(.system(size: 11, weight: .bold, design: .serif))
                        }
                    }
                    .foregroundStyle(Color(hex: "#FFF9EE"))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(palette.brand, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }

            // 2. 今日竹签成果浓缩串
            ProgressSkewerView(
                tasks: tasks,
                arrivingKeys: [],
                palette: palette,
                maxVisible: 8,
                orbSize: 21
            )
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(palette.cardRaised.opacity(0.82), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 0.9)
            )

            // 3. 日课清单摘录
            VStack(alignment: .leading, spacing: 6) {
                if displayList.isEmpty {
                    Text("今日素笺留白 · 静候新果入签")
                        .font(.system(size: 11, weight: .medium, design: .serif))
                        .foregroundStyle(palette.inkFaint)
                        .padding(.vertical, 14)
                } else {
                    ForEach(displayList) { item in
                        let isDone = (item.status == .done)
                        HStack(spacing: 7) {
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
                                .font(.system(size: 11.5, weight: isDone ? .semibold : .regular))
                                .foregroundStyle(isDone ? palette.ink : palette.inkSoft)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            Text(isDone ? "已成" : "待办")
                                .font(.system(size: 9, weight: .semibold, design: .serif))
                                .foregroundStyle(isDone ? palette.brand : palette.inkFaint)
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardRaised.opacity(0.68), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(palette.line, lineWidth: 0.8)
            )

            // 3b. 夕拾复盘三言题跋（若当日已写复盘手札，则钤印于日课海报下方）
            if let note = reflectionText?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("夕拾手札")
                        .font(.system(size: 9, weight: .bold, design: .serif))
                        .foregroundStyle(palette.brand)
                    Text(note)
                        .font(.system(size: 10.5, weight: .regular, design: .serif))
                        .foregroundStyle(palette.inkSoft)
                        .lineLimit(3)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.brandSoft.opacity(0.45), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                        .strokeBorder(palette.brand.opacity(0.30), lineWidth: 0.8)
                )
            }

            // 4. 落款与朱砂方印
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("今日收果 \(doneTasks.count) / \(tasks.count) 颗  ·  四时藏印 \(unlockedSealCount) 枚")
                        .font(.system(size: 9.5, weight: .semibold, design: .serif))
                        .foregroundStyle(palette.inkSoft)
                    Text("四果铺 · 宣纸琉璃日课笺")
                        .font(.system(size: 9, weight: .regular, design: .serif))
                        .foregroundStyle(palette.inkFaint)
                }

                Spacer()

                Text("果签\n日课")
                    .font(.system(size: 9.5, weight: .bold, design: .serif))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(palette.brand)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5)
                            .strokeBorder(palette.brand, lineWidth: 1.5)
                    )
                    .rotationEffect(.degrees(-6))
            }
        }
        .padding(16)
        .frame(width: 312)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .fill(palette.bg)
                LinearGradient(
                    colors: [
                        palette.isDark ? Color(hex: "#EF7A63").opacity(0.08) : Color(hex: "#FFF8E6").opacity(0.65),
                        .clear,
                        palette.brand.opacity(0.05)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1.1)
        )
    }
}
