import GuoQianDeskCore
import SwiftUI

/// 水彩荧光笔实时分词一句话速记框（输入即刻弹出斜切水彩荧光笔色带胶囊，回车入签）+ Sonner 层叠弹簧撤销小笺。
public struct QuickCaptureBarView: View {
    public let lists: [TaskList]
    public let tags: [TaskTag]
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var autoFocus: Bool = false
    public var onOpenPalette: (() -> Void)?
    public var onOpenAiComposer: ((String) -> Void)?
    public let onSubmitText: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var text: String = ""
    @ViewState private var promptIndex: Int = 0
    @ViewState private var vanishingGhostText: String? = nil
    @ViewState private var vanishProgress: Bool = false
    @FocusState private var isFocused: Bool

    private let inspirationPrompts = [
        "一句话记签：明早9点组会 @糖葫芦",
        "试着记：每周一三五慢跑 @网球",
        "试着记：周五前交终稿 45m !!",
        "多句纪要？点右侧「灵犀」秒拆"
    ]

    public init(
        lists: [TaskList],
        tags: [TaskTag],
        timeZone: TimeZone,
        palette: OrchardPalette,
        autoFocus: Bool = false,
        onOpenPalette: (() -> Void)? = nil,
        onOpenAiComposer: ((String) -> Void)? = nil,
        onSubmitText: @escaping (String) -> Void
    ) {
        self.lists = lists
        self.tags = tags
        self.timeZone = timeZone
        self.palette = palette
        self.autoFocus = autoFocus
        self.onOpenPalette = onOpenPalette
        self.onOpenAiComposer = onOpenAiComposer
        self.onSubmitText = onSubmitText
    }

    private var looksLikeMultiClauseParagraph: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("\n") || trimmed.contains("；") || trimmed.contains(";") {
            return true
        }
        return trimmed.count >= 26 && (trimmed.contains("，") || trimmed.contains(",") || trimmed.contains("。"))
    }

    private var liveParsed: QuickCaptureParser.ParsedCapture? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return QuickCaptureParser.parse(raw: trimmed, lists: lists, tags: tags, in: timeZone)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // 粘贴长文本或多句描述时自动浮现「一键转入灵犀拆成多条果签」柔性提示
            if looksLikeMultiClauseParagraph, let openAI = onOpenAiComposer {
                Button {
                    HapticsEngine.snap()
                    let seed = text
                    text = ""
                    openAI(seed)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                        Text("检测到多段日程描述 · 点此用「灵犀拟签」自动拆成多条待办")
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.brand)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.brandSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.brand.opacity(0.35), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }

            // 实时水彩荧光笔分词预览胶囊带
            if let parsed = liveParsed, !parsed.chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(parsed.chips) { chip in
                            HighlighterTokenChip(chip: chip, palette: palette)
                                .transition(.scale(scale: 0.84).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 2)
                }
                .animation(.spring(response: 0.25, dampingFraction: 0.78), value: parsed.chips)
            }

            HStack(spacing: 7) {
                Image(systemName: "pencil.tip")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isFocused ? palette.brand : palette.inkFaint)

                ZStack(alignment: .leading) {
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(inspirationPrompts[promptIndex % inspirationPrompts.count])
                            .foregroundColor(palette.inkFaint)
                    )
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(palette.ink)
                    .focused($isFocused)
                    .onSubmit(commitInput)

                    if let ghost = vanishingGhostText, !reduceMotion {
                        Text(ghost)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .lineLimit(1)
                            .offset(y: vanishProgress ? -18 : 0)
                            .opacity(vanishProgress ? 0.0 : 0.9)
                            .blur(radius: vanishProgress ? 2.5 : 0)
                            .allowsHitTesting(false)
                    }
                }

                if !text.isEmpty {
                    if let openAI = onOpenAiComposer {
                        Button {
                            HapticsEngine.snap()
                            let seed = text
                            text = ""
                            openAI(seed)
                        } label: {
                            HStack(spacing: 2) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text("拆签")
                                    .font(.system(size: 9.5, weight: .bold))
                            }
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 5.5)
                            .frame(height: 20)
                            .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("用「灵犀拟签」把这段描述拆解为多条待办与子任务串")
                    }

                    Button(action: commitInput) {
                        Image(systemName: "arrow.turn.down.left")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .frame(width: 22, height: 20)
                            .background(palette.brand, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    if let openAI = onOpenAiComposer {
                        Button {
                            HapticsEngine.tick()
                            openAI("")
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(palette.brand)
                                Text("灵犀")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(palette.inkSoft)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                        .help("打开「灵犀拟签台」：粘贴自然语言段落或目标自动生成多条 Todo")
                    }

                    if let openPalette = onOpenPalette {
                        Button {
                            HapticsEngine.tick()
                            openPalette()
                        } label: {
                            Text("⌘K")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.inkFaint)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("唤出「寻签令」双栖搜签与命令面板（⌘K）")
                    }
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(palette.cardRaised.opacity(0.92), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                    .strokeBorder(isFocused ? palette.brand.opacity(0.75) : palette.lineStrong.opacity(0.75), lineWidth: 1)
            )
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_500_000_000)
                if text.isEmpty && !isFocused {
                    promptIndex = (promptIndex + 1) % inspirationPrompts.count
                }
            }
        }
        .onAppear {
            if autoFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    isFocused = true
                }
            }
        }
    }

    private func commitInput() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.snap()
        if !reduceMotion {
            vanishingGhostText = trimmed
            vanishProgress = false
            withAnimation(.easeOut(duration: 0.28)) {
                vanishProgress = true
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 300_000_000)
                vanishingGhostText = nil
                vanishProgress = false
            }
        }
        onSubmitText(trimmed)
        text = ""
    }
}

private struct HighlighterTokenChip: View {
    let chip: QuickCaptureParser.CaptureChip
    let palette: OrchardPalette

    private var strokeTint: Color {
        if let fk = chip.fruitKind {
            return palette.fruitCat(fk)
        }
        switch chip.kind {
        case .priority, .deadline, .reminder: return palette.brand
        case .recur: return palette.fruitCat(.tennis)
        case .date, .duration: return palette.fruitCat(.bread)
        case .tag, .list, .bucket: return palette.inkSoft
        }
    }

    private var washTint: Color {
        if let fk = chip.fruitKind {
            return palette.fruitTone(fk)
        }
        switch chip.kind {
        case .priority, .deadline, .reminder: return palette.brandSoft
        case .recur: return palette.fruitTone(.tennis)
        case .date, .duration: return palette.fruitTone(.lemon)
        case .tag, .list, .bucket: return palette.trayBg
        }
    }

    var body: some View {
        HStack(spacing: 3.5) {
            if let fk = chip.fruitKind {
                FruitEmblemCanvas(kind: fk, size: 12, mode: .flat, solo: true, tiny: true, palette: palette)
            }
            Text(chip.text)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(strokeTint)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(
            // 水彩荧光笔微斜切色带底衬
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(washTint)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(strokeTint.opacity(0.35), lineWidth: 0.8)
        )
    }
}

/// Sonner 风层叠弹簧撤销小笺（最多近大远小叠放 3 层，悬停暂停消失，一键「摘回」撤销）。
public struct StackedUndoToastOverlay: View {
    public let tickets: [WorkspaceCoordinator.UndoTicket]
    public let palette: OrchardPalette
    public let onUndo: (WorkspaceCoordinator.UndoTicket) -> Void
    public let onDismiss: (String) -> Void

    @ViewState private var isHovered: Bool = false

    public var body: some View {
        if let top = tickets.first {
            let sliced = Array(tickets.prefix(3).enumerated()).reversed()
            ZStack(alignment: .bottom) {
                ForEach(Array(sliced), id: \.element.id) { pair in
                    undoCardRow(idx: pair.offset, item: pair.element)
                }
            }
            .onHover { h in
                withAnimation(.spring(response: 0.26, dampingFraction: 0.80)) {
                    isHovered = h
                }
            }
            .task(id: top.id) {
                try? await Task.sleep(nanoseconds: 4_500_000_000)
                if !isHovered {
                    withAnimation(.easeOut(duration: 0.22)) {
                        onDismiss(top.id)
                    }
                }
            }
        }
    }

    private func undoCardRow(idx: Int, item: WorkspaceCoordinator.UndoTicket) -> some View {
        let cardScale: CGFloat = isHovered ? 1.0 : (1.0 - CGFloat(idx) * 0.045)
        let cardOffsetY: CGFloat = isHovered ? CGFloat(-idx * 34) : CGFloat(-idx * 5)
        let cardOpacity: Double = (idx == 0 || isHovered) ? 1.0 : max(0.35, 0.85 - Double(idx) * 0.25)

        return HStack(spacing: 8) {
            Text(item.message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("摘回") {
                HapticsEngine.snap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                    onUndo(item)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(palette.brand)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(palette.brandSoft, in: Capsule())

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    onDismiss(item.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(palette.inkFaint)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(palette.cardRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
        .shadow(color: Color.black.opacity(palette.isDark ? 0.45 : 0.14), radius: 7, y: 3)
        .scaleEffect(cardScale)
        .offset(y: cardOffsetY)
        .opacity(cardOpacity)
    }
}
