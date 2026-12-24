import AppKit
import GuoQianDeskCore
import SwiftUI

/// 零遮挡内联双态极速新建待办坞（Inline Two-State QuickCapture Dock）：
/// - 静息态（`36pt` 单行浮瓷坞）：整条满热区点击即聚焦（含左侧 `＋` 引导徽标），右侧仅保留安静的 `✨` AI 批量入口，零寄生干扰项；
/// - 聚焦 / 输入态（`64pt` 文档流内联平滑展开，绝不用 `.overlay` 悬空遮挡上方待办列表）：
///   • 第 1 行：实时归属清单微标 + 宽敞打字区（支持中文拼音 IME `hasMarkedText()` 防误提交、`Esc` 收起）+ 醒目中文 **`[添加]`** 主按钮；
///   • 第 2 行：一屏全可见紧凑三胶囊（日期解析合一 · 全清单下拉 · 一键循环优先级）+ 条件多句拆分与 `[☷]` 完整表单入口。
public struct QuickCaptureBarView: View {
    public let lists: [TaskList]
    public let tags: [TaskTag]
    public var todayYMD: String = ""
    public var actualTodayYMD: String = ""
    public var defaultCreateListID: Int? = nil
    public var defaultSomedayBucket: Bool = false
    public let timeZone: TimeZone
    public let palette: OrchardPalette
    public var autoFocus: Bool = false
    public var focusRequestToken: Int = 0
    public var dismissFocusToken: Int = 0
    public var forceExpandedPreviewText: String? = nil
    public var onFocusStateChanged: ((Bool) -> Void)?
    public var onOpenPalette: (() -> Void)?
    public var onOpenAiComposer: ((String) -> Void)?
    public var onCreateDetailedTask: ((TaskDetailedEditSubmission) -> Void)?
    public var onSubmitStructured: ((String, WorkspaceCoordinator.QuickCaptureOverrides) -> Void)?
    public let onSubmitText: (String) -> Void

    private enum ExplicitDateChoice: Equatable {
        case today
        case tomorrow
        case nextMonday
        case someday
        case customYMD(String)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var text: String = ""
    @ViewState private var explicitDate: ExplicitDateChoice? = nil
    @ViewState private var quickListSelection: WorkspaceCoordinator.QuickCaptureOverrides.ExplicitListSelection? = nil
    @ViewState private var quickPriority: Int = 0
    @ViewState private var showDatePopover: Bool = false
    @ViewState private var showCustomCalendarInPopover: Bool = false
    @ViewState private var customPickerDate: Date = Date()
    @ViewState private var showListPopover: Bool = false
    @ViewState private var showCreatePopover: Bool = false
    @ViewState private var isTrayCollapsedManually: Bool = false
    @ViewState private var isAiHovered: Bool = false
    @ViewState private var isSubmitHovered: Bool = false
    @ViewState private var isDetailHovered: Bool = false
    @FocusState private var isFocused: Bool

    public init(
        lists: [TaskList],
        tags: [TaskTag],
        todayYMD: String = "",
        actualTodayYMD: String = "",
        defaultCreateListID: Int? = nil,
        defaultSomedayBucket: Bool = false,
        timeZone: TimeZone,
        palette: OrchardPalette,
        autoFocus: Bool = false,
        focusRequestToken: Int = 0,
        dismissFocusToken: Int = 0,
        forceExpandedPreviewText: String? = nil,
        onFocusStateChanged: ((Bool) -> Void)? = nil,
        onOpenPalette: (() -> Void)? = nil,
        onOpenAiComposer: ((String) -> Void)? = nil,
        onCreateDetailedTask: ((TaskDetailedEditSubmission) -> Void)? = nil,
        onSubmitStructured: ((String, WorkspaceCoordinator.QuickCaptureOverrides) -> Void)? = nil,
        onSubmitText: @escaping (String) -> Void
    ) {
        self.lists = lists
        self.tags = tags
        self.todayYMD = todayYMD
        self.actualTodayYMD = actualTodayYMD
        self.defaultCreateListID = defaultCreateListID
        self.defaultSomedayBucket = defaultSomedayBucket
        self.timeZone = timeZone
        self.palette = palette
        self.autoFocus = autoFocus
        self.focusRequestToken = focusRequestToken
        self.dismissFocusToken = dismissFocusToken
        self.forceExpandedPreviewText = forceExpandedPreviewText
        self.onFocusStateChanged = onFocusStateChanged
        self.onOpenPalette = onOpenPalette
        self.onOpenAiComposer = onOpenAiComposer
        self.onCreateDetailedTask = onCreateDetailedTask
        self.onSubmitStructured = onSubmitStructured
        self.onSubmitText = onSubmitText
    }

    private var realTodayKey: String {
        actualTodayYMD.isEmpty ? TimeZoneHelper.todayKey(in: timeZone) : actualTodayYMD
    }

    private var contextDayKey: String {
        todayYMD.isEmpty ? realTodayKey : todayYMD
    }

    private var effectiveText: String {
        if let preview = forceExpandedPreviewText, text.isEmpty {
            return preview
        }
        return text
    }

    private var trimmedText: String {
        effectiveText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func resolveExplicitYMD(_ choice: ExplicitDateChoice) -> String? {
        let anchor = realTodayKey
        switch choice {
        case .today:
            return anchor
        case .tomorrow:
            return TimeZoneHelper.shiftYMD(anchor, days: 1)
        case .nextMonday:
            let dow = TimeZoneHelper.weekday0Sun(forYMD: anchor)
            let offset = (dow == 0) ? 1 : (8 - dow)
            return TimeZoneHelper.shiftYMD(anchor, days: offset)
        case .someday:
            return nil
        case .customYMD(let ymd):
            return ymd
        }
    }

    private var activeOverrides: WorkspaceCoordinator.QuickCaptureOverrides {
        var dateOverride: String? = nil
        if let choice = explicitDate {
            dateOverride = resolveExplicitYMD(choice)
        }
        return WorkspaceCoordinator.QuickCaptureOverrides(
            explicitDateYMD: dateOverride,
            explicitListSelection: quickListSelection,
            explicitPriority: quickPriority > 0 ? quickPriority : nil
        )
    }

    private var hasExplicitState: Bool {
        explicitDate != nil || quickListSelection != nil || quickPriority > 0
    }

    private var isAnySubPopoverOpen: Bool {
        showDatePopover || showListPopover || showCreatePopover
    }

    private var isExpandedDock: Bool {
        if forceExpandedPreviewText != nil { return true }
        if isAnySubPopoverOpen { return true }
        if isFocused && !isTrayCollapsedManually { return true }
        if (!trimmedText.isEmpty || hasExplicitState) && !isTrayCollapsedManually { return true }
        return false
    }

    private var looksLikeMultiClauseParagraph: Bool {
        let t = trimmedText
        if t.contains("\n") || t.contains("；") || t.contains(";") {
            return true
        }
        return t.count >= 26 && (t.contains("，") || t.contains(",") || t.contains("。"))
    }

    private var parsedLiveResult: QuickCaptureParser.ParsedCapture? {
        guard !trimmedText.isEmpty else { return nil }
        return QuickCaptureParser.parse(
            raw: trimmedText,
            lists: lists,
            tags: tags,
            in: timeZone,
            contextDayYMD: explicitDate.flatMap(resolveExplicitYMD) ?? (defaultSomedayBucket ? nil : contextDayKey)
        )
    }

    // MARK: - 实时融合胶囊语义推导

    private var resolvedDateBadge: (label: String, isHighlighted: Bool) {
        if let choice = explicitDate {
            switch choice {
            case .today: return ("今天", true)
            case .tomorrow: return ("明天", true)
            case .nextMonday: return ("下周一", true)
            case .someday: return ("待定", true)
            case .customYMD(let ymd):
                if let (_, m, d) = TimeZoneHelper.parseYMD(ymd) {
                    return ("\(m)/\(d)", true)
                }
                return (ymd, true)
            }
        }
        if let parsed = parsedLiveResult {
            if let recurChip = parsed.chips.first(where: { $0.kind == .recur }) {
                return (recurChip.text, true)
            }
            if let dateChip = parsed.chips.first(where: { $0.kind == .date || $0.kind == .deadline }) {
                return (dateChip.text, true)
            }
        }
        if defaultSomedayBucket {
            return ("待定", false)
        }
        if contextDayKey == realTodayKey {
            return ("今天", false)
        }
        if contextDayKey == TimeZoneHelper.shiftYMD(realTodayKey, days: 1) {
            return ("明天", false)
        }
        if let (_, m, d) = TimeZoneHelper.parseYMD(contextDayKey) {
            return ("\(m)/\(d)", false)
        }
        return ("今天", false)
    }

    private var resolvedTargetList: (list: TaskList?, isExplicitOrParsed: Bool) {
        if let sel = quickListSelection {
            switch sel {
            case .inbox:
                return (nil, true)
            case .listID(let lid):
                return (lists.first(where: { $0.id == lid }), true)
            }
        }
        if let parsed = parsedLiveResult, let lid = parsed.listId,
           let matched = lists.first(where: { $0.id == lid }) {
            let hasListChip = parsed.chips.contains(where: { $0.kind == .list })
            return (matched, hasListChip)
        }
        if let defID = defaultCreateListID,
           let defList = lists.first(where: { $0.id == defID }) {
            return (defList, false)
        }
        return (nil, false)
    }

    private var resolvedEffectivePriority: Int {
        if quickPriority > 0 { return quickPriority }
        if let parsed = parsedLiveResult, parsed.priority > 0 {
            return parsed.priority
        }
        return 0
    }

    private var extraSemanticChips: [QuickCaptureParser.CaptureChip] {
        guard let parsed = parsedLiveResult else { return [] }
        return parsed.chips.filter { chip in
            chip.kind == .tag || chip.kind == .reminder || chip.kind == .duration
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 第 1 行：纯粹宽敞打字主航道 + 明确中文「添加」主按钮
            HStack(spacing: 7) {
                leadingAnchorBadge

                ZStack(alignment: .leading) {
                    if forceExpandedPreviewText != nil && text.isEmpty {
                        Text(effectiveText)
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                    } else {
                        TextField(
                            "",
                            text: $text,
                            prompt: Text(isExpandedDock ? "输入待办内容，如：明早 9 点项目周会…" : "添加待办…")
                                .foregroundColor(palette.inkFaint)
                        )
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(palette.ink)
                        .focused($isFocused)
                        .onSubmit(commitInput)
                        .onExitCommand {
                            handleEscapeKey()
                        }
                        .onChange(of: text) { _, next in
                            if !next.isEmpty {
                                isTrayCollapsedManually = false
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture {
                    isTrayCollapsedManually = false
                    isFocused = true
                }

                trailingActionCluster
            }
            .padding(.horizontal, 9)
            .frame(height: 35)
            .contentShape(Rectangle())
            .onTapGesture {
                if !isFocused {
                    isTrayCollapsedManually = false
                    isFocused = true
                }
            }

            // 第 2 行：文档流内联展开属性与实时解析合一栏（零悬空遮挡、368pt 小窗 100% 一屏可见）
            if isExpandedDock {
                Rectangle()
                    .fill(palette.line.opacity(0.85))
                    .frame(height: 0.8)
                    .padding(.horizontal, 9)

                HStack(spacing: 5) {
                    dateSelectorPill
                    listSelectorPill
                    priorityCyclePill

                    if let firstExtra = extraSemanticChips.first {
                        Text(firstExtra.text)
                            .font(.system(size: 9.2, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .lineLimit(1)
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 2)
                            .background(palette.brandSoft, in: Capsule())
                    }

                    Spacer(minLength: 2)

                    if looksLikeMultiClauseParagraph, let openAI = onOpenAiComposer {
                        Button {
                            HapticsEngine.snap()
                            openAI(effectiveText)
                        } label: {
                            HStack(spacing: 2.5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 8.5, weight: .bold))
                                Text("拆多条")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 6.5)
                            .frame(height: 20)
                            .background(palette.brandSoft, in: Capsule(style: .circular))
                            .overlay(Capsule(style: .circular).strokeBorder(palette.brand.opacity(0.35), lineWidth: 0.85))
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .help("检测到多条事项 · 用 AI 智能拆分为多条待办（不会丢失当前草稿）")
                    }

                    if onCreateDetailedTask != nil {
                        detailFormPopoverButton
                    }
                }
                .padding(.horizontal, 8.5)
                .frame(height: 29)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                .fill(isExpandedDock ? palette.cardRaised : palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10.5, style: .continuous)
                .strokeBorder(
                    isExpandedDock ? palette.brand.opacity(palette.isDark ? 0.58 : 0.48) : palette.lineStrong.opacity(0.85),
                    lineWidth: isExpandedDock ? 1.15 : 1
                )
        )
        .shadow(
            color: palette.raisedShadowColor,
            radius: isExpandedDock ? 6 : 2.5,
            y: isExpandedDock ? 2 : 1
        )
        .animation(reduceMotion ? nil : OrchardMotion.snappy, value: isExpandedDock)
        .onChange(of: isFocused) { _, focused in
            if focused {
                isTrayCollapsedManually = false
            }
            onFocusStateChanged?(focused || isExpandedDock)
        }
        .onChange(of: focusRequestToken) { _, _ in
            isTrayCollapsedManually = false
            isFocused = true
        }
        .onChange(of: dismissFocusToken) { _, _ in
            if trimmedText.isEmpty && !hasExplicitState && !isAnySubPopoverOpen {
                withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                    isTrayCollapsedManually = true
                    isFocused = false
                }
            }
        }
        .onAppear {
            if autoFocus {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                    isFocused = true
                }
            }
        }
    }

    // MARK: - 子组件构建

    @ViewBuilder
    private var leadingAnchorBadge: some View {
        let target = resolvedTargetList
        Button {
            HapticsEngine.tick()
            isTrayCollapsedManually = false
            isFocused = true
        } label: {
            if isExpandedDock {
                if let lst = target.list {
                    if let fk = lst.kind.fruit {
                        FruitEmblemCanvas(kind: fk, size: 13.5, mode: .flat, solo: true, tiny: true, palette: palette)
                            .frame(width: 20, height: 20)
                    } else {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(Color(hex: lst.color))
                            .frame(width: 11, height: 11)
                            .frame(width: 20, height: 20)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.3)
                        .frame(width: 11, height: 11)
                        .frame(width: 20, height: 20)
                }
            } else {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(palette.brand)
                    .frame(width: 21, height: 21)
                    .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .help("点击输入新建待办")
    }

    @ViewBuilder
    private var trailingActionCluster: some View {
        if isExpandedDock || !trimmedText.isEmpty {
            HStack(spacing: 5) {
                if !text.isEmpty {
                    Button {
                        HapticsEngine.tick()
                        withAnimation(reduceMotion ? nil : OrchardMotion.microHover) {
                            text = ""
                        }
                        isFocused = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(palette.inkSoft)
                            .frame(width: 17, height: 17)
                            .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .help("清空当前文字")
                }

                let canSubmit = !trimmedText.isEmpty
                Button(action: commitInput) {
                    Text("添加")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(canSubmit ? palette.onBrand : palette.inkFaint)
                        .padding(.horizontal, 10)
                        .frame(height: 23)
                        .background(
                            canSubmit ? (isSubmitHovered ? palette.brandDeep : palette.brand) : palette.wellBg,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                }
                .buttonStyle(OrchardPressScaleStyle())
                .disabled(!canSubmit)
                .animation(reduceMotion ? nil : OrchardMotion.microHover, value: canSubmit)
                .onHover { isSubmitHovered = $0 }
                .help("添加这条待办（回车）")
            }
            .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))
        } else {
            HStack(spacing: 2) {
                if let openPal = onOpenPalette {
                    Button {
                        HapticsEngine.tick()
                        openPal()
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(palette.inkFaint)
                            .frame(width: 23, height: 23)
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .help("搜索待办与快捷命令（⌘K）")
                }

                if let openAI = onOpenAiComposer {
                    Button {
                        HapticsEngine.tick()
                        openAI("")
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isAiHovered ? palette.brand : palette.inkFaint)
                            .frame(width: 23, height: 23)
                            .background(
                                isAiHovered ? palette.brandSoft : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .animation(reduceMotion ? nil : OrchardMotion.microHover, value: isAiHovered)
                    .onHover { isAiHovered = $0 }
                    .help("AI 批量添加：粘贴多行消息或计划，自动识别拆成多条待办")
                }
            }
            .transition(.opacity)
        }
    }

    private var dateSelectorPill: some View {
        let info = resolvedDateBadge
        return Button {
            HapticsEngine.tick()
            let seedYMD = explicitDate.flatMap(resolveExplicitYMD) ?? contextDayKey
            if let (y, m, d) = TimeZoneHelper.parseYMD(seedYMD) {
                customPickerDate = TimeZoneHelper.instant(year: y, month: m, day: d, hour: 9, minute: 0, in: timeZone)
            }
            showCustomCalendarInPopover = false
            showDatePopover.toggle()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "calendar")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(info.isHighlighted ? palette.brand : palette.inkSoft)
                Text(info.label)
                    .font(.system(size: 9.8, weight: info.isHighlighted ? .semibold : .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .frame(height: 20)
            .background(info.isHighlighted ? palette.card : palette.wellBg, in: Capsule(style: .circular))
            .overlay(
                Capsule(style: .circular).strokeBorder(
                    info.isHighlighted ? palette.brand.opacity(0.38) : palette.line,
                    lineWidth: 0.85
                )
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .popover(isPresented: $showDatePopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    quickDatePopoverChip("今天", choice: .today)
                    quickDatePopoverChip("明天", choice: .tomorrow)
                    quickDatePopoverChip("下周一", choice: .nextMonday)
                    quickDatePopoverChip("待定", choice: .someday)
                }

                OrchardHairline(palette: palette, opacity: 0.75)

                if showCustomCalendarInPopover {
                    OrchardAlmanacDatePopover(
                        selection: $customPickerDate,
                        timeZone: timeZone,
                        todayYMD: realTodayKey,
                        isDueAccent: false,
                        palette: palette,
                        onPicked: {
                            let pickedYMD = TimeZoneHelper.ymd(of: TimeZoneHelper.formatISO(customPickerDate), in: timeZone) ?? realTodayKey
                            explicitDate = .customYMD(pickedYMD)
                            showDatePopover = false
                            isFocused = true
                        }
                    )
                } else {
                    OrchardMenuRow("自选具体日期…", systemImage: "calendar.badge.clock", palette: palette) {
                        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                            showCustomCalendarInPopover = true
                        }
                    }
                    if explicitDate != nil {
                        OrchardMenuRow("恢复默认日期", systemImage: "arrow.uturn.backward", palette: palette) {
                            explicitDate = nil
                            showDatePopover = false
                            isFocused = true
                        }
                    }
                }
            }
            .padding(8)
            .orchardPopoverChrome(palette: palette)
        }
        .help("选择日期（支持自然语言如“明早9点”）")
    }

    private func quickDatePopoverChip(_ label: String, choice: ExplicitDateChoice) -> some View {
        let active = (explicitDate == choice)
        return Button {
            HapticsEngine.tick()
            explicitDate = active ? nil : choice
            showDatePopover = false
            isFocused = true
        } label: {
            Text(label)
                .font(.system(size: 10, weight: active ? .bold : .medium))
                .foregroundStyle(active ? palette.onBrand : palette.ink)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? palette.brand : palette.trayBg, in: Capsule(style: .circular))
        }
        .buttonStyle(OrchardPressScaleStyle())
    }

    private var listSelectorPill: some View {
        let target = resolvedTargetList
        let labelText = target.list?.shortName ?? "收集箱"
        let fruit = target.list?.kind.fruit

        return Button {
            HapticsEngine.tick()
            showListPopover.toggle()
        } label: {
            HStack(spacing: 3.5) {
                if let fk = fruit {
                    FruitEmblemCanvas(kind: fk, size: 10.5, mode: .flat, solo: true, tiny: true, palette: palette)
                } else if let lst = target.list {
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .fill(Color(hex: lst.color))
                        .frame(width: 8.5, height: 8.5)
                } else {
                    RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                        .strokeBorder(palette.inkSoft, lineWidth: 1.1)
                        .frame(width: 8.5, height: 8.5)
                }
                let displayLabel = labelText.count > 7 ? String(labelText.prefix(6)) + "…" : labelText
                Text(displayLabel)
                    .font(.system(size: 9.8, weight: target.isExplicitOrParsed ? .semibold : .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(palette.inkFaint)
            }
            .foregroundStyle(palette.ink)
            .padding(.horizontal, 6.5)
            .frame(height: 20)
            .background(
                target.isExplicitOrParsed ? palette.card : palette.wellBg,
                in: Capsule(style: .circular)
            )
            .overlay(
                Capsule(style: .circular).strokeBorder(
                    target.isExplicitOrParsed ? palette.lineStrong : palette.line,
                    lineWidth: 0.85
                )
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .popover(isPresented: $showListPopover, arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text("放入清单")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)
                    .padding(.horizontal, 6)
                    .padding(.top, 2)
                OrchardHairline(palette: palette, opacity: 0.72)

                Button {
                    HapticsEngine.tick()
                    quickListSelection = .inbox
                    showListPopover = false
                    isFocused = true
                } label: {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                            .strokeBorder(palette.inkSoft, lineWidth: 1.2)
                            .frame(width: 10, height: 10)
                        Text("收集箱")
                            .font(.system(size: 11, weight: target.list == nil ? .bold : .medium))
                            .foregroundStyle(palette.ink)
                        Spacer()
                        if target.list == nil {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(palette.brand)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(target.list == nil ? palette.trayBg : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)

                ForEach(lists.filter { $0.kind != .lemon }) { lst in
                    let isSel = (target.list?.id == lst.id)
                    Button {
                        HapticsEngine.tick()
                        quickListSelection = .listID(lst.id)
                        showListPopover = false
                        isFocused = true
                    } label: {
                        HStack(spacing: 6) {
                            if let fk = lst.kind.fruit {
                                FruitEmblemCanvas(kind: fk, size: 12, mode: .flat, solo: true, tiny: true, palette: palette)
                            } else {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(Color(hex: lst.color))
                                    .frame(width: 10, height: 10)
                            }
                            Text(lst.shortName)
                                .font(.system(size: 11, weight: isSel ? .bold : .medium))
                                .foregroundStyle(palette.ink)
                            Spacer()
                            if isSel {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(palette.brand)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4.5)
                        .background(isSel ? palette.trayBg : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(7)
            .frame(width: 158)
            .orchardPopoverChrome(palette: palette)
        }
        .help("选择归属清单（含全部四果与自建清单）")
    }

    private var priorityCyclePill: some View {
        let p = resolvedEffectivePriority
        let label = p >= 2 ? "紧急" : (p == 1 ? "重要" : "普通")
        let tint: Color = p >= 2 ? palette.sealVermilion : (p == 1 ? palette.priorityImportantInk : palette.inkSoft)

        return Button {
            HapticsEngine.tick()
            withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
                quickPriority = (quickPriority + 1) % 3
            }
            isFocused = true
        } label: {
            HStack(spacing: 2.5) {
                Image(systemName: p > 0 ? "flag.fill" : "flag")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.system(size: 9.8, weight: p > 0 ? .semibold : .medium))
                    .foregroundStyle(p >= 2 ? palette.sealVermilion : palette.ink)
            }
            .padding(.horizontal, 6.5)
            .frame(height: 20)
            .background(p > 0 ? palette.card : palette.wellBg, in: Capsule(style: .circular))
            .overlay(
                Capsule(style: .circular).strokeBorder(p > 0 ? tint.opacity(0.42) : palette.line, lineWidth: 0.85)
            )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .help("点击循环切换优先级：普通 → 重要 → 紧急")
    }

    @ViewBuilder
    private var detailFormPopoverButton: some View {
        Button {
            HapticsEngine.tick()
            showCreatePopover = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(showCreatePopover || isDetailHovered ? palette.ink : palette.inkSoft)
                .frame(width: 22, height: 20)
                .background(
                    showCreatePopover || isDetailHovered ? palette.trayBg : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
        }
        .buttonStyle(OrchardPressScaleStyle())
        .onHover { isDetailHovered = $0 }
        .help("打开详细表单（添加备注、截止日或子任务）")
        .popover(isPresented: $showCreatePopover, arrowEdge: .top) {
            if let createAction = onCreateDetailedTask {
                let seedYMD = explicitDate.flatMap(resolveExplicitYMD) ?? contextDayKey
                let hasDate = (explicitDate != .someday) && !(defaultSomedayBucket && explicitDate == nil)
                let seedDateISO: String? = {
                    guard hasDate, let (y, m, d) = TimeZoneHelper.parseYMD(seedYMD) else { return nil }
                    return TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 0, minute: 0, in: timeZone))
                }()
                let seedListID = resolvedTargetList.list?.id
                let blankTask = TaskItem(
                    id: 0,
                    list_id: seedListID,
                    title: trimmedText,
                    priority: resolvedEffectivePriority,
                    plan_at: seedDateISO,
                    bucket: hasDate ? .active : .someday,
                    status: .pending
                )
                TaskEditPopoverView(
                    task: blankTask,
                    lists: lists,
                    availableTags: tags,
                    palette: palette,
                    timeZone: timeZone,
                    todayYMD: realTodayKey,
                    isCreateMode: true,
                    onSaveDetailed: { sub in
                        withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
                            createAction(sub)
                            text = ""
                            explicitDate = nil
                            quickListSelection = nil
                            quickPriority = 0
                            showCreatePopover = false
                        }
                    },
                    onCancel: {
                        showCreatePopover = false
                    }
                )
            }
        }
    }

    // MARK: - 提交与退焦门禁（严守中文拼音 IME `hasMarkedText` 安全）

    public static func hasActiveIMEMarkedText(in responder: NSResponder? = NSApp.keyWindow?.firstResponder) -> Bool {
        if let tv = responder as? NSTextView {
            return tv.hasMarkedText()
        }
        return false
    }

    private func handleEscapeKey() {
        guard !Self.hasActiveIMEMarkedText() else { return }
        HapticsEngine.tick()
        withAnimation(reduceMotion ? nil : OrchardMotion.snappy) {
            if hasExplicitState {
                explicitDate = nil
                quickListSelection = nil
                quickPriority = 0
            } else {
                isTrayCollapsedManually = true
                isFocused = false
            }
        }
    }

    private func commitInput() {
        guard !Self.hasActiveIMEMarkedText() else { return }
        let base = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return }

        let isSomedayExplicit = (explicitDate == .someday)
        let overrides = activeOverrides
        HapticsEngine.snap()

        withAnimation(reduceMotion ? nil : OrchardMotion.listSpring) {
            if isSomedayExplicit, let createDetailed = onCreateDetailedTask {
                createDetailed(TaskDetailedEditSubmission(
                    title: base,
                    notes: "",
                    priority: resolvedEffectivePriority,
                    listID: resolvedTargetList.list?.id,
                    hasDate: false,
                    dateYMD: contextDayKey,
                    dueDateYMD: nil,
                    hasTime: false,
                    hour: 9,
                    minute: 0,
                    hasReminder: false,
                    recurChoice: "none",
                    tagNames: [],
                    subtaskTitles: []
                ))
            } else if let submitStructured = onSubmitStructured {
                submitStructured(base, overrides)
            } else {
                onSubmitText(base)
            }
            text = ""
            quickPriority = 0
        }
        isFocused = true
    }
}

/// 任务列表顶部内联单行撤销提示条（`27pt` 高，`2.8s` 自动消散，文档流内联展示、零遮挡周历表头或底部新建待办坞）：
public struct StackedUndoToastOverlay: View {
    public let tickets: [WorkspaceCoordinator.UndoTicket]
    public let palette: OrchardPalette
    public let onUndo: (WorkspaceCoordinator.UndoTicket) -> Void
    public let onDismiss: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewState private var isHovered: Bool = false
    @ViewState private var isUndoButtonHovered: Bool = false

    public var body: some View {
        if let top = tickets.first {
            HStack(spacing: 8) {
                Circle()
                    .fill(palette.statusJade)
                    .frame(width: 6, height: 6)

                Text(top.message)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    HapticsEngine.snap()
                    onUndo(top)
                } label: {
                    Text("撤销")
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(isUndoButtonHovered ? palette.onBrand : palette.brand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(isUndoButtonHovered ? palette.brand : palette.brandSoft, in: Capsule(style: .circular))
                }
                .buttonStyle(OrchardPressScaleStyle())
                .onHover { isUndoButtonHovered = $0 }

                Button {
                    HapticsEngine.tick()
                    onDismiss(top.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(palette.inkFaint)
                        .frame(width: 17, height: 17)
                        .background(palette.trayBg, in: Circle())
                }
                .buttonStyle(OrchardPressScaleStyle())
            }
            .padding(.horizontal, 10)
            .frame(height: 27)
            .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.lineStrong, lineWidth: 1)
            )
            .transition(.opacity.combined(with: .move(edge: .top)))
            .onHover { isHovered = $0 }
            .task(id: top.id) {
                try? await Task.sleep(nanoseconds: 2_800_000_000)
                if !isHovered {
                    onDismiss(top.id)
                }
            }
        }
    }
}
