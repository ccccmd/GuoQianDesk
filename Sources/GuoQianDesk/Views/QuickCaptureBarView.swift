import GuoQianDeskCore
import SwiftUI

/// 水彩荧光笔实时分词一句话速记框（结构化覆盖项零丢参 + 斜锋水彩笔触胶囊 + Sonner 层叠弹簧撤销小笺）。
public struct QuickCaptureBarView: View {
    public let lists: [TaskList]
    public let tags: [TaskTag]
    public var todayYMD: String = ""
    public var defaultCreateListID: Int? = nil
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var autoFocus: Bool = false
    public var onOpenPalette: (() -> Void)?
    public var onOpenAiComposer: ((String) -> Void)?
    public var onCreateDetailedTask: ((TaskDetailedEditSubmission) -> Void)?
    public var onSubmitStructured: ((String, WorkspaceCoordinator.QuickCaptureOverrides) -> Void)?
    public let onSubmitText: (String) -> Void

    private enum QuickDatePreset: String, CaseIterable {
        case today = "今天"
        case tomorrow = "明天"
        case nextMon = "下周一"
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var text: String = ""
    @ViewState private var quickDate: QuickDatePreset? = nil
    @ViewState private var quickListSelection: WorkspaceCoordinator.QuickCaptureOverrides.ExplicitListSelection? = nil
    @ViewState private var quickPriority: Int = 0
    @ViewState private var promptIndex: Int = 0
    @ViewState private var vanishingGhostText: String? = nil
    @ViewState private var vanishProgress: Bool = false
    @ViewState private var showCreatePopover: Bool = false
    @ViewState private var isAiHovered: Bool = false
    @ViewState private var isPaletteHovered: Bool = false
    @ViewState private var isSubmitHovered: Bool = false
    @FocusState private var isFocused: Bool

    private let inspirationPrompts = [
        "添加待办，回车创建（点＋选日期清单）",
        "支持直接写时间：明早 9 点开会",
        "支持写重复周期：每周一三五慢跑",
        "多条安排？点右侧「AI」自动拆分"
    ]

    public init(
        lists: [TaskList],
        tags: [TaskTag],
        todayYMD: String = "",
        defaultCreateListID: Int? = nil,
        timeZone: TimeZone,
        palette: OrchardPalette,
        autoFocus: Bool = false,
        onOpenPalette: (() -> Void)? = nil,
        onOpenAiComposer: ((String) -> Void)? = nil,
        onCreateDetailedTask: ((TaskDetailedEditSubmission) -> Void)? = nil,
        onSubmitStructured: ((String, WorkspaceCoordinator.QuickCaptureOverrides) -> Void)? = nil,
        onSubmitText: @escaping (String) -> Void
    ) {
        self.lists = lists
        self.tags = tags
        self.todayYMD = todayYMD
        self.defaultCreateListID = defaultCreateListID
        self.timeZone = timeZone
        self.palette = palette
        self.autoFocus = autoFocus
        self.onOpenPalette = onOpenPalette
        self.onOpenAiComposer = onOpenAiComposer
        self.onCreateDetailedTask = onCreateDetailedTask
        self.onSubmitStructured = onSubmitStructured
        self.onSubmitText = onSubmitText
    }

    private var effectiveBaseTodayYMD: String {
        todayYMD.isEmpty ? TimeZoneHelper.todayKey(in: timeZone) : todayYMD
    }

    private func resolvePresetYMD(_ preset: QuickDatePreset) -> String {
        let anchor = TimeZoneHelper.todayKey(in: timeZone)
        switch preset {
        case .today:
            return anchor
        case .tomorrow:
            return TimeZoneHelper.shiftYMD(anchor, days: 1)
        case .nextMon:
            let dow = TimeZoneHelper.weekday0Sun(forYMD: anchor)
            let offset = (dow == 0) ? 1 : (8 - dow)
            return TimeZoneHelper.shiftYMD(anchor, days: offset)
        }
    }

    private var activeOverrides: WorkspaceCoordinator.QuickCaptureOverrides {
        WorkspaceCoordinator.QuickCaptureOverrides(
            explicitDateYMD: quickDate.map(resolvePresetYMD),
            explicitListSelection: quickListSelection,
            explicitPriority: quickPriority > 0 ? quickPriority : nil
        )
    }

    private var looksLikeMultiClauseParagraph: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("\n") || trimmed.contains("；") || trimmed.contains(";") {
            return true
        }
        return trimmed.count >= 26 && (trimmed.contains("，") || trimmed.contains(",") || trimmed.contains("。"))
    }

    private var liveChips: [QuickCaptureParser.CaptureChip] {
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var merged: [QuickCaptureParser.CaptureChip] = []

        if let qd = quickDate {
            merged.append(.init(kind: .date, text: qd.rawValue))
        }
        if let sel = quickListSelection {
            switch sel {
            case .inbox:
                merged.append(.init(kind: .list, text: "收集箱", fruitKind: nil))
            case .listID(let lid):
                if let lst = lists.first(where: { $0.id == lid }) {
                    merged.append(.init(kind: .list, text: lst.shortName, fruitKind: lst.kind.fruit))
                }
            }
        }
        if quickPriority >= 2 {
            merged.append(.init(kind: .priority, text: "紧急"))
        } else if quickPriority == 1 {
            merged.append(.init(kind: .priority, text: "重要"))
        }

        if !base.isEmpty {
            let parsed = QuickCaptureParser.parse(
                raw: base,
                lists: lists,
                tags: tags,
                in: timeZone,
                contextDayYMD: quickDate.map(resolvePresetYMD)
            )
            for chip in parsed.chips {
                if chip.kind == .date && quickDate != nil && !chip.text.contains(":") {
                    continue
                }
                if chip.kind == .list && quickListSelection != nil {
                    continue
                }
                if chip.kind == .priority && quickPriority > 0 {
                    continue
                }
                if !merged.contains(where: { $0.id == chip.id }) {
                    merged.append(chip)
                }
            }
        }
        return merged
    }

    private var shouldShowFloatingAssistBubble: Bool {
        looksLikeMultiClauseParagraph || isFocused || !text.isEmpty || !activeOverrides.isEmpty
    }

    @ViewBuilder
    private var floatingAssistBubble: some View {
        let chips = liveChips
        VStack(alignment: .leading, spacing: 5.5) {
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
                        Text("检测到多条事项 · 点此用 AI 自动拆成多条待办")
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(palette.brand)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.brandSoft, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.brand.opacity(0.38), lineWidth: 0.85))
                }
                .buttonStyle(OrchardPressScaleStyle())
            }

            if isFocused || !text.isEmpty || !activeOverrides.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(QuickDatePreset.allCases, id: \.rawValue) { preset in
                            let sel = (quickDate == preset)
                            Button {
                                HapticsEngine.tick()
                                quickDate = sel ? nil : preset
                            } label: {
                                Text(preset.rawValue)
                                    .font(.system(size: 9.5, weight: sel ? .bold : .medium))
                                    .foregroundStyle(sel ? palette.onBrand : palette.inkSoft)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2.5)
                                    .background(sel ? palette.brand : palette.cardRaised, in: Capsule())
                                    .overlay(Capsule().strokeBorder(sel ? Color.clear : palette.line, lineWidth: 0.85))
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                        }

                        Rectangle()
                            .fill(palette.lineStrong.opacity(0.75))
                            .frame(width: 1, height: 11)
                            .padding(.horizontal, 1)

                        // 收集箱（空心圆角小方框，严守 `AGENTS.md`）
                        let inboxSelected = (quickListSelection == .inbox)
                        Button {
                            HapticsEngine.tick()
                            quickListSelection = inboxSelected ? nil : .inbox
                        } label: {
                            HStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                    .strokeBorder(inboxSelected ? palette.ink : palette.inkSoft, lineWidth: 1.15)
                                    .frame(width: 9, height: 9)
                                Text("收集箱")
                                    .font(.system(size: 9.5, weight: inboxSelected ? .bold : .medium))
                            }
                            .foregroundStyle(inboxSelected ? palette.ink : palette.inkSoft)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(inboxSelected ? palette.trayBg : palette.cardRaised, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(inboxSelected ? palette.inkSoft : palette.line, lineWidth: inboxSelected ? 1.0 : 0.85)
                            )
                        }
                        .buttonStyle(OrchardPressScaleStyle())

                        // 三大实体四果清单（严守 `AGENTS.md`：标签位一律实色 flat + 显示真果名）
                        ForEach(lists.filter { $0.kind != .lemon }) { lst in
                            let targetSel: WorkspaceCoordinator.QuickCaptureOverrides.ExplicitListSelection = .listID(lst.id)
                            let sel = (quickListSelection == targetSel)
                            let customCol = Color(hex: lst.color)
                            Button {
                                HapticsEngine.tick()
                                quickListSelection = sel ? nil : targetSel
                            } label: {
                                HStack(spacing: 3) {
                                    if let fk = lst.kind.fruit {
                                        FruitEmblemCanvas(kind: fk, size: 11.5, mode: .flat, solo: true, tiny: true, palette: palette)
                                    } else {
                                        RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                            .fill(customCol)
                                            .frame(width: 9, height: 9)
                                    }
                                    Text(lst.shortName)
                                        .font(.system(size: 9.5, weight: sel ? .bold : .medium))
                                }
                                .foregroundStyle(sel ? palette.ink : palette.inkSoft)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(
                                    sel
                                        ? (lst.kind.fruit.map { palette.fruitTone($0) } ?? customCol.opacity(palette.isDark ? 0.24 : 0.14))
                                        : palette.cardRaised,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule().strokeBorder(
                                        sel ? (lst.kind.fruit.map { palette.fruitCat($0) } ?? customCol) : palette.line,
                                        lineWidth: sel ? 1.0 : 0.85
                                    )
                                )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                            .help(lst.kind.fruit.map { "归入「\($0.roleTag)」清单" } ?? "归入「\(lst.name)」清单")
                        }

                        Rectangle()
                            .fill(palette.lineStrong.opacity(0.75))
                            .frame(width: 1, height: 11)
                            .padding(.horizontal, 1)

                        ForEach([(1, "重要"), (2, "紧急")], id: \.0) { pVal, pLabel in
                            let sel = (quickPriority == pVal)
                            let pInk = (pVal >= 2) ? palette.brand : palette.priorityImportantInk
                            Button {
                                HapticsEngine.tick()
                                quickPriority = sel ? 0 : pVal
                            } label: {
                                Text(pLabel)
                                    .font(.system(size: 9.5, weight: sel ? .bold : .medium))
                                    .foregroundStyle(sel ? pInk : palette.inkSoft)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(sel ? palette.brandSoft : palette.cardRaised, in: Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(sel ? pInk.opacity(0.65) : palette.line, lineWidth: sel ? 1.0 : 0.85)
                                    )
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                        }
                    }
                    .padding(.horizontal, 1)
                }
            }

            if !chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5.5) {
                        ForEach(chips) { chip in
                            HighlighterTokenChip(chip: chip, palette: palette)
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
        }
        .padding(.horizontal, 8.5)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .fill(palette.card)
                .shadow(color: Color.black.opacity(palette.isDark ? 0.36 : 0.12), radius: 9, x: 0, y: -3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(palette.lineStrong, lineWidth: 1)
        )
    }

    public var body: some View {
        HStack(spacing: 7) {
            if let createAction = onCreateDetailedTask {
                Button {
                    HapticsEngine.tick()
                    showCreatePopover = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(showCreatePopover ? palette.brand : palette.inkSoft)
                }
                .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: showCreatePopover, size: 22))
                .help("打开完整表单新建待办（支持选择日期、截止日、时刻、重复与标签）")
                .popover(isPresented: $showCreatePopover, arrowEdge: .top) {
                    let effToday = effectiveBaseTodayYMD
                    let seedYMD = quickDate.map(resolvePresetYMD) ?? effToday
                    let seedDateISO: String? = {
                        guard let (y, m, d) = TimeZoneHelper.parseYMD(seedYMD) else { return nil }
                        return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, in: timeZone))
                    }()
                    let seedListID: Int? = {
                        if let sel = quickListSelection {
                            switch sel {
                            case .inbox: return nil
                            case .listID(let lid): return lid
                            }
                        }
                        return defaultCreateListID
                    }()
                    let blankTask = TaskItem(
                        id: 0,
                        list_id: seedListID,
                        title: text.trimmingCharacters(in: .whitespacesAndNewlines),
                        priority: quickPriority,
                        plan_at: seedDateISO,
                        bucket: .active,
                        status: .pending
                    )
                    TaskEditPopoverView(
                        task: blankTask,
                        lists: lists,
                        availableTags: tags,
                        palette: palette,
                        timeZone: timeZone,
                        todayYMD: effToday,
                        isCreateMode: true,
                        onSaveDetailed: { sub in
                            createAction(sub)
                            text = ""
                            quickDate = nil
                            quickListSelection = nil
                            quickPriority = 0
                            showCreatePopover = false
                        },
                        onCancel: {
                            showCreatePopover = false
                        }
                    )
                }
            } else {
                Image(systemName: "pencil.tip")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isFocused ? palette.brand : palette.inkFaint)
            }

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
                        HStack(spacing: 2.5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .bold))
                            Text("AI 拆分")
                                .font(.system(size: 9.5, weight: .bold))
                        }
                        .foregroundStyle(palette.brand)
                        .padding(.horizontal, 6.5)
                        .frame(height: 21)
                        .background(
                            isAiHovered ? palette.brandSoft : palette.brandSoft.opacity(0.72),
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(palette.brand.opacity(isAiHovered ? 0.55 : 0.28), lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isAiHovered = $0 }
                    .help("用 AI 将这段文字拆解为多条待办与子任务")
                }

                Button(action: commitInput) {
                    Image(systemName: "arrow.turn.down.left")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(palette.onBrand)
                        .frame(width: 24, height: 21)
                        .background(
                            isSubmitHovered ? palette.brandDeep : palette.brand,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .onHover { isSubmitHovered = $0 }
                .help("创建待办（回车）")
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
                            Text("AI")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(isAiHovered ? palette.ink : palette.inkSoft)
                        }
                        .padding(.horizontal, 6.5)
                        .frame(height: 20)
                        .background(
                            isAiHovered ? palette.cardRaised : palette.trayBg,
                            in: RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(isAiHovered ? palette.lineStrong : palette.line, lineWidth: 0.9)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isAiHovered = $0 }
                    .help("打开 AI 智能创建：粘贴长段文字或目标，自动生成多条待办")
                }

                if let openPalette = onOpenPalette {
                    Button {
                        HapticsEngine.tick()
                        openPalette()
                    } label: {
                        OrchardKeycapBadge(["⌘", "K"], palette: palette)
                            .opacity(isPaletteHovered ? 1.0 : 0.90)
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { isPaletteHovered = $0 }
                    .help("打开搜索与快捷命令面板（⌘K）")
                }
            }
        }
        .padding(.horizontal, 8.5)
        .frame(height: 32)
        .background(palette.cardRaised.opacity(0.94), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(isFocused ? palette.brand.opacity(0.78) : palette.lineStrong.opacity(0.78), lineWidth: 1)
        )
        .overlay(alignment: .top) {
            if shouldShowFloatingAssistBubble {
                floatingAssistBubble
                    .fixedSize(horizontal: false, vertical: true)
                    .alignmentGuide(.top) { d in d[.bottom] + 6 }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .zIndex(shouldShowFloatingAssistBubble ? 28 : 1)
        .task(id: isFocused) {
            guard !isFocused else { return }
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
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return }
        let overrides = activeOverrides
        HapticsEngine.snap()
        if !reduceMotion {
            vanishingGhostText = base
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

        if let submitStructured = onSubmitStructured {
            submitStructured(base, overrides)
        } else {
            var fallbackParts: [String] = []
            if let qd = quickDate { fallbackParts.append(qd.rawValue) }
            fallbackParts.append(base)
            onSubmitText(fallbackParts.joined(separator: " "))
        }

        text = ""
        quickDate = nil
        quickListSelection = nil
        quickPriority = 0
    }
}

/// 斜切平头水彩荧光笔分词色带（`3.5°` 书法斜锋首尾 + 左侧浓墨起笔边 + 语义微图标）
private struct SlantedHighlighterShape: Shape {
    var slant: CGFloat = 3.2

    func path(in rect: CGRect) -> Path {
        let s = min(slant, rect.width * 0.16)
        let r: CGFloat = 3.2
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + s + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - 0.4, y: rect.minY + r),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        p.addLine(to: CGPoint(x: rect.maxX - s + 0.4, y: rect.maxY - r))
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX - s - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX - s, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + 0.4, y: rect.maxY - r),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        p.addLine(to: CGPoint(x: rect.minX + s - 0.4, y: rect.minY + r))
        p.addQuadCurve(
            to: CGPoint(x: rect.minX + s + r, y: rect.minY),
            control: CGPoint(x: rect.minX + s, y: rect.minY)
        )
        p.closeSubpath()
        return p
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

    private var microIconName: String? {
        guard chip.fruitKind == nil else { return nil }
        switch chip.kind {
        case .date: return "calendar"
        case .deadline: return "flag.fill"
        case .recur: return "repeat"
        case .priority: return "exclamationmark"
        case .duration: return "hourglass"
        case .reminder: return "bell.fill"
        case .bucket: return "archivebox"
        case .tag, .list: return nil
        }
    }

    var body: some View {
        let shape = SlantedHighlighterShape(slant: 3.2)
        HStack(spacing: 3.5) {
            if let fk = chip.fruitKind {
                FruitEmblemCanvas(kind: fk, size: 11.5, mode: .flat, solo: true, tiny: true, palette: palette)
            } else if chip.kind == .list {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .strokeBorder(strokeTint, lineWidth: 1.1)
                    .frame(width: 8.5, height: 8.5)
            } else if let ic = microIconName {
                Image(systemName: ic)
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(strokeTint)
            }
            Text(chip.text)
                .font(.system(size: 10.2, weight: .semibold))
                .foregroundStyle(strokeTint)
                .lineLimit(1)
        }
        .padding(.leading, 8.5)
        .padding(.trailing, 7.5)
        .padding(.vertical, 2.5)
        .background(
            ZStack(alignment: .leading) {
                shape.fill(washTint)
                // 起笔浓彩水痕边
                Canvas { (ctx: inout GraphicsContext, size: CGSize) in
                    var nib = Path()
                    nib.move(to: CGPoint(x: 4.0, y: 1.5))
                    nib.addLine(to: CGPoint(x: 1.2, y: size.height - 1.5))
                    ctx.stroke(
                        nib,
                        with: .color(strokeTint.opacity(0.75)),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                }
                .frame(width: 6)
            }
        )
        .overlay(
            shape.stroke(strokeTint.opacity(0.42), lineWidth: 0.85)
        )
    }
}

/// Sonner 风层叠弹簧撤销小笺（最多近大远小叠放 3 层，悬停暂停消失，一键「撤销」）。
public struct StackedUndoToastOverlay: View {
    public let tickets: [WorkspaceCoordinator.UndoTicket]
    public let palette: OrchardPalette
    public let onUndo: (WorkspaceCoordinator.UndoTicket) -> Void
    public let onDismiss: (String) -> Void

    @ViewState private var isHovered: Bool = false
    @ViewState private var hoveredUndoID: String? = nil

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
        let undoHov = (hoveredUndoID == item.id)

        return HStack(spacing: 8) {
            Text(item.message)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button {
                HapticsEngine.snap()
                withAnimation(.spring(response: 0.28, dampingFraction: 0.80)) {
                    onUndo(item)
                }
            } label: {
                Text("撤销")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(undoHov ? palette.onBrand : palette.brand)
                    .padding(.horizontal, 7.5)
                    .padding(.vertical, 2.5)
                    .background(undoHov ? palette.brand : palette.brandSoft, in: Capsule())
                    .overlay(
                        Capsule().strokeBorder(palette.brand.opacity(0.42), lineWidth: 0.8)
                    )
            }
            .buttonStyle(OrchardPressScaleStyle())
            .onHover { h in
                hoveredUndoID = h ? item.id : (hoveredUndoID == item.id ? nil : hoveredUndoID)
            }

            Button {
                HapticsEngine.tick()
                withAnimation(.easeOut(duration: 0.18)) {
                    onDismiss(item.id)
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.inkSoft)
                    .frame(width: 17, height: 17)
                    .background(palette.trayBg, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
            .buttonStyle(OrchardPressScaleStyle())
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
