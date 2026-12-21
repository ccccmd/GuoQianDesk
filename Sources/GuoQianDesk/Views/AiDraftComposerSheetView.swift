import AppKit
import GuoQianDeskCore
import SwiftUI

/// 「灵犀拟签台」——三合一自然语言段落批量提炼、模糊大目标拆解与审阅确认笺：
/// 联机复用果签服务端 `/api/v1/ai/parse-batch` -> 单机 Keychain 加密密钥直连 DeepSeek/千问/OpenAI/本地 Ollama -> 离线多句上下文日期继承分词秒级兜底。
public struct AiDraftComposerSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var rawInput: String = ""
    @ViewState private var drafts: [ProposedTaskDraft] = []
    @ViewState private var isGenerating: Bool = false
    @ViewState private var engineBadge: String?
    @ViewState private var noticeText: String?

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
        self._rawInput = ViewState(initialValue: store.aiComposerSeedText)
    }

    private var selectedCount: Int {
        drafts.filter { $0.selected && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶部标题栏
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(palette.brand)
                    Text("灵犀拟签 · 自然语言自动生签与拆解")
                        .font(.system(size: 13.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                    if let badge = engineBadge {
                        Text(badge)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.brand)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(palette.brandSoft, in: Capsule())
                    }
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

            Text("粘贴会议纪要、微信通知或输入模糊目标（如“下周五下午3点项目答辩”），自动提炼待办、排期、提醒与子任务串")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.inkFaint)

            // 一键填入示例灵感胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    exampleChip("示例：明日三段连续行程") {
                        rawInput = "明早9点半组会汇报 提前15分钟提醒 #科研 !!；下午2点半核对第三章消融实验图表 45m，晚上8点有氧慢跑30分钟"
                        runOfflineInstantParse()
                    }
                    exampleChip("示例：下周五答辩目标拆解") {
                        rawInput = "下周五下午3点毕业开题答辩（梳理核心结论大纲、汇总实验对比图表、完成PPT排版与讲稿、计时试讲演练） 提前30分钟提醒 !!"
                        runSmartParse()
                    }
                    exampleChip("示例：带缩进子任务清单") {
                        rawInput = """
                        1. 周三前发布果签桌面端新版 @糖葫芦 !
                          - 核验双端 SQLite Schema v3 迁移测试
                          - 导出 2x Retina 宣纸视觉快照
                        2. 每天早上8点半晨间理签与温水 @网球
                        """
                        runOfflineInstantParse()
                    }
                }
            }

            // 多行自然语言输入区
            ZStack(alignment: .topLeading) {
                TextEditor(text: $rawInput)
                    .font(.system(size: 12))
                    .scrollContentBackground(.hidden)
                    .foregroundStyle(palette.ink)
                    .padding(6)
                    .frame(height: 84)
                    .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .strokeBorder(palette.lineStrong, lineWidth: 1)
                    )

                if rawInput.isEmpty {
                    Text("在此粘贴多行文字、通知纪要或大目标描述…")
                        .font(.system(size: 11.5))
                        .foregroundStyle(palette.inkFaint.opacity(0.75))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 13)
                        .allowsHitTesting(false)
                }
            }

            // 操作按钮栏
            HStack(spacing: 8) {
                Button {
                    runSmartParse()
                } label: {
                    HStack(spacing: 4) {
                        if isGenerating {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                        }
                        Text(isGenerating ? "灵犀推演中…" : "灵犀智能生签")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(palette.onBrand)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(palette.brand, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isGenerating || rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    runOfflineInstantParse()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 10, weight: .semibold))
                        Text("离线秒拆")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(palette.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(palette.lineStrong, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Spacer()

                if !store.aiConfig.enabled && store.storageMode == .standalone {
                    Text("可在「设置」填入 DeepSeek/千问/Ollama 开启深度推理")
                        .font(.system(size: 9.5))
                        .foregroundStyle(palette.inkFaint)
                        .lineLimit(1)
                }
            }

            if let note = noticeText {
                Text(note)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.fruitCat(.lemon))
                    .lineLimit(2)
            }

            // 拟签审阅列表
            if drafts.isEmpty {
                VStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 28, mode: .line, solo: true, palette: palette)
                    Text("输入自然语言描述后点击「灵犀智能生签」，在此审阅并微调拟建果签")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 158)
                .background(palette.card.opacity(0.65), in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                        .strokeBorder(palette.line, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                )
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 6) {
                        ForEach($drafts) { $draft in
                            draftCardRow(draft: $draft)
                        }
                    }
                    .padding(2)
                }
                .frame(maxHeight: 205)

                // 底部批量确认栏
                HStack {
                    Button(selectedCount == drafts.count ? "取消全选" : "全选 (\(drafts.count))") {
                        let selectAll = selectedCount < drafts.count
                        for idx in drafts.indices {
                            drafts[idx].selected = selectAll
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(palette.inkSoft)

                    Spacer()

                    Button("取消") {
                        onClose()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        HapticsEngine.stamp()
                        _ = store.commitProposedBatch(drafts)
                        onClose()
                    } label: {
                        Text("一并入签（\(selectedCount) 项）")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(selectedCount > 0 ? palette.brand : palette.inkFaint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedCount == 0)
                }
            }
        }
        .padding(14)
        .frame(width: 392)
        .background(palette.bg)
        .onAppear {
            if !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && drafts.isEmpty {
                runOfflineInstantParse()
            }
        }
    }

    private func exampleChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            HapticsEngine.tick()
            action()
        } label: {
            Text(label)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(palette.inkSoft)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(palette.card, in: Capsule())
                .overlay(Capsule().strokeBorder(palette.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func draftCardRow(draft: Binding<ProposedTaskDraft>) -> some View {
        let item = draft.wrappedValue
        let tz = store.activeTimeZone
        let fk = item.fruitKind ?? .bread

        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                // 朱砂描边多选框（遵守 `AGENTS.md`：朱砂描边+朱砂勾、不填满红底）
                Button {
                    HapticsEngine.tick()
                    draft.wrappedValue.selected.toggle()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(item.selected ? palette.brand : palette.lineStrong, lineWidth: 1.3)
                            .frame(width: 14, height: 14)
                        if item.selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(palette.brand)
                        }
                    }
                }
                .buttonStyle(.plain)

                // 点击循环切换归属果篮（实色展示位果子，遵守 `AGENTS.md`）
                Button {
                    HapticsEngine.tick()
                    let cycle: [FruitKind] = [.tanghulu, .tennis, .bread]
                    let nextIdx = ((cycle.firstIndex(of: fk) ?? 0) + 1) % cycle.count
                    let nextFruit = cycle[nextIdx]
                    draft.wrappedValue.fruitKind = nextFruit
                    draft.wrappedValue.listId = store.lists.first(where: { $0.kind.fruit == nextFruit })?.id
                } label: {
                    FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, tiny: true, palette: palette)
                }
                .buttonStyle(.plain)
                .help("点击切换果篮（当前：\(fk.label)）")

                TextField("待办标题", text: draft.title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(item.selected ? palette.ink : palette.inkFaint)

                // 优先级循环胶囊
                Button {
                    draft.wrappedValue.priority = (item.priority + 1) % 3
                } label: {
                    let pLabel = item.priority == 2 ? "急" : (item.priority == 1 ? "要紧" : "平常")
                    Text(pLabel)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(item.priority > 0 ? palette.brand : palette.inkFaint)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(item.priority > 0 ? palette.brandSoft : palette.trayBg, in: RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
            }

            // 时间、提醒、耗时与标签摘要行
            HStack(spacing: 5) {
                if let iso = item.dueISO ?? item.planISO,
                   let ymd = TimeZoneHelper.ymd(of: iso, in: tz) {
                    let hm = TimeZoneHelper.hm(of: iso, in: tz)
                    let clockPart = (hm != nil && hm != "00:00") ? " \(hm!)" : ""
                    let prefix = item.dueISO != nil ? "截止 " : ""
                    metaBadge("\(prefix)\(ymd.suffix(5))\(clockPart)", tint: palette.fruitCat(.bread), bg: palette.fruitTone(.lemon))
                }
                if let rem = item.reminderISO, let rhm = TimeZoneHelper.hm(of: rem, in: tz) {
                    metaBadge("铃 \(rhm)", tint: palette.brand, bg: palette.brandSoft)
                }
                if let dur = item.durationMin {
                    metaBadge("\(dur)m", tint: palette.inkSoft, bg: palette.trayBg)
                }
                ForEach(item.tagNames, id: \.self) { tg in
                    metaBadge("#\(tg)", tint: palette.inkSoft, bg: palette.trayBg)
                }
                if !item.subtasks.isEmpty {
                    metaBadge("串 \(item.subtasks.count) 步", tint: palette.fruitCat(.tanghulu), bg: palette.fruitTone(.tanghulu))
                }
            }
            .padding(.leading, 20)

            // 嵌套子任务串预览
            if !item.subtasks.isEmpty {
                VStack(alignment: .leading, spacing: 2.5) {
                    ForEach(Array(item.subtasks.enumerated()), id: \.offset) { sIdx, subTitle in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(palette.fruitCat(.tanghulu))
                                .frame(width: 4.5, height: 4.5)
                            Text(subTitle)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.inkSoft)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                draft.wrappedValue.subtasks.remove(at: sIdx)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(palette.inkFaint)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.leading, 24)
                .padding(.top, 1)
            }
        }
        .padding(8)
        .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                .strokeBorder(item.selected ? palette.brand.opacity(0.38) : palette.line, lineWidth: 1)
        )
    }

    private func metaBadge(_ text: String, tint: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(tint)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(bg, in: RoundedRectangle(cornerRadius: 4))
    }

    private func runOfflineInstantParse() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.tick()
        drafts = NaturalLanguageBatchEngine.parseBatch(
            rawText: trimmed,
            lists: store.lists,
            tags: store.tags,
            in: store.activeTimeZone
        )
        engineBadge = AiAssistantClient.EngineSource.offlineRule.rawValue
        noticeText = nil
    }

    private func runSmartParse() {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.snap()
        isGenerating = true
        noticeText = nil
        let key = store.loadSavedAiApiKey()
        Task { @MainActor in
            let res = await store.aiClient.generateBatchDrafts(
                rawText: trimmed,
                preferOfflineOnly: false,
                onlineSession: store.storageMode == .online ? store.authSession : nil,
                directConfig: store.aiConfig,
                directApiKey: key,
                lists: store.lists,
                tags: store.tags,
                todayYMD: store.todayYMD,
                in: store.activeTimeZone
            )
            drafts = res.drafts
            engineBadge = res.source.rawValue
            noticeText = res.fallbackNotice
            isGenerating = false
        }
    }
}
