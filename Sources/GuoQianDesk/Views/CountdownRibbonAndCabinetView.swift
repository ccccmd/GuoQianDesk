import AppKit
import GuoQianDeskCore
import SwiftUI

/// 「吉日倒数签」置顶折角签牌带（悬于竹签下方展示 1~2 枚重要倒数/正数纪念日）。
public struct CountdownPinnedRibbonView: View {
    public let pinnedItems: [CountdownItem]
    public let todayYMD: String
    public let palette: OrchardPalette
    public let onOpenCabinet: () -> Void

    public init(
        pinnedItems: [CountdownItem],
        todayYMD: String,
        palette: OrchardPalette,
        onOpenCabinet: @escaping () -> Void
    ) {
        self.pinnedItems = pinnedItems
        self.todayYMD = todayYMD
        self.palette = palette
        self.onOpenCabinet = onOpenCabinet
    }

    @ViewState private var hoveredID: Int? = nil

    public var body: some View {
        if !pinnedItems.isEmpty {
            HStack(spacing: 6) {
                ForEach(pinnedItems.prefix(2)) { item in
                    let delta = item.daysDelta(from: todayYMD)
                    let isHov = (hoveredID == item.id)
                    Button {
                        HapticsEngine.tick()
                        onOpenCabinet()
                    } label: {
                        HStack(spacing: 5) {
                            FruitEmblemCanvas(kind: item.fruit_kind, size: 11, mode: .flat, solo: true, tiny: true, palette: palette)
                            Text(item.title)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            Text(deltaLabel(delta))
                                .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                                .monospacedDigit()
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(delta == 0 ? palette.statusJade : palette.inkSoft)
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .frame(maxWidth: .infinity)
                        .background(
                            isHov ? palette.cardRaised : palette.wellBg,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(isHov ? palette.lineStrong : palette.line, lineWidth: 0.85)
                        )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                    .onHover { h in
                        if h { hoveredID = item.id } else if hoveredID == item.id { hoveredID = nil }
                    }
                    .help("\(item.badgeSummary(from: todayYMD))（点击管理倒数日）")
                }
            }
        }
    }

    private func deltaLabel(_ delta: Int) -> String {
        if delta > 0 {
            return "\(delta)天后"
        } else if delta == 0 {
            return "就在今天"
        } else {
            return "已过\(-delta)天"
        }
    }
}

/// 「吉日倒数匣」珍宝匣模态工坊（统一 `388pt` 黄金宽度、严格账号时区求值、内联点选编辑、两步防误删与零原生滚动条）。
public struct CountdownCabinetSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var editingID: Int? = nil
    @ViewState private var editingIsPinned: Bool = true
    @ViewState private var editingNotes: String = ""
    @ViewState private var formTitle: String = ""
    @ViewState private var formDate: Date
    @ViewState private var formRecurrence: CountdownRecurrence = .none
    @ViewState private var formFruit: FruitKind = .tanghulu
    @ViewState private var confirmDeleteID: Int? = nil

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose

        // 严守 `AGENTS.md`：日期一律按工作区/账号时区求值，绝不直接调用 `Calendar.current` / `Date()`
        let tz = store.activeTimeZone
        let seedYMD = TimeZoneHelper.shiftYMD(store.todayYMD, days: 14)
        let (y, m, d) = TimeZoneHelper.parseYMD(seedYMD) ?? (2026, 12, 26)
        self._formDate = ViewState(initialValue: TimeZoneHelper.instant(year: y, month: m, day: d, hour: 12, minute: 0, in: tz))
    }

    private func resetFormToCreate() {
        editingID = nil
        editingIsPinned = true
        editingNotes = ""
        formTitle = ""
        formRecurrence = .none
        formFruit = .tanghulu
        let tz = store.activeTimeZone
        let seedYMD = TimeZoneHelper.shiftYMD(store.todayYMD, days: 14)
        if let (y, m, d) = TimeZoneHelper.parseYMD(seedYMD) {
            formDate = TimeZoneHelper.instant(year: y, month: m, day: d, hour: 12, minute: 0, in: tz)
        }
    }

    private func loadItemForEditing(_ item: CountdownItem) {
        HapticsEngine.tick()
        editingID = item.id
        editingIsPinned = item.is_pinned
        editingNotes = item.notes
        formTitle = item.title
        formRecurrence = item.recurrence
        formFruit = item.fruit_kind
        if let (y, m, d) = TimeZoneHelper.parseYMD(item.target_ymd) {
            formDate = TimeZoneHelper.instant(year: y, month: m, day: d, hour: 12, minute: 0, in: store.activeTimeZone)
        }
    }

    public var body: some View {
        OrchardSheetScaffold(
            title: "倒数日与纪念日",
            subtitle: "最多可把 2 个重要日子固定在主界面顶部；未来的日子显示倒计时，过去的日子显示已过天数",
            badgeText: "顶部显示 \(store.pinnedCountdowns.count)/2",
            width: 388,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                FruitEmblemCanvas(kind: .tanghulu, size: 17, mode: .flat, solo: true, palette: palette)
            }
        ) {
            // 新建 / 内联编辑倒数日表单卡
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    OrchardTextField(
                        editingID == nil ? "输入重要日子（如：考试 / 截止日 / 纪念日）" : "修改名称",
                        text: $formTitle,
                        palette: palette,
                        onSubmit: commitForm
                    )

                    OrchardDatePill(
                        selection: $formDate,
                        timeZone: store.activeTimeZone,
                        todayYMD: store.todayYMD,
                        palette: palette
                    )
                }

                HStack(spacing: 6) {
                    ForEach(FruitKind.allCases) { fk in
                        let active = (formFruit == fk)
                        Button {
                            HapticsEngine.tick()
                            formFruit = fk
                        } label: {
                            FruitEmblemCanvas(kind: fk, size: 14, mode: .flat, solo: true, tiny: true, palette: palette)
                                .padding(4.5)
                                .background(active ? palette.fruitTone(fk) : palette.trayBg, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(active ? palette.fruitCat(fk) : palette.line, lineWidth: active ? 1.05 : 0.8)
                                )
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .help("选用「\(fk.label)」果标")
                    }

                    OrchardSegmentedControl(
                        selection: $formRecurrence,
                        options: [
                            .init(value: .none, title: "单次"),
                            .init(value: .yearly, title: "每年")
                        ],
                        height: 24,
                        palette: palette
                    )
                    .frame(width: 96)

                    Spacer(minLength: 2)

                    if editingID != nil {
                        OrchardButton("取消", variant: .secondaryPaper, compact: true, palette: palette) {
                            resetFormToCreate()
                        }
                    }

                    OrchardButton(
                        editingID == nil ? "添加" : "保存",
                        variant: .primaryVermilion,
                        compact: true,
                        isDisabled: formTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                        palette: palette,
                        action: commitForm
                    )
                }
            }
            .padding(10)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .strokeBorder(editingID != nil ? palette.brand.opacity(0.6) : palette.line, lineWidth: 1)
            )

            // 倒数日列表
            if store.countdowns.isEmpty {
                VStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 22, mode: .flat, solo: true, palette: palette)
                    Text("还没有添加倒数日或纪念日")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Text("添加考试、截止日或生日纪念日，重要日子一眼就能看到")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 124)
                .background(palette.card.opacity(0.6), in: RoundedRectangle(cornerRadius: OrchardRadius.m))
                .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m).strokeBorder(palette.line, lineWidth: 1))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 6) {
                        ForEach(store.countdowns) { item in
                            let delta = item.daysDelta(from: store.todayYMD)
                            let isBirthdayGift = store.isRecipientBirthdayCountdown(item)
                            let isEditingThis = (editingID == item.id)
                            let isConfirmingDel = (confirmDeleteID == item.id)

                            HStack(spacing: 8) {
                                FruitEmblemCanvas(kind: item.fruit_kind, size: 17, mode: .flat, solo: true, tiny: true, palette: palette)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(item.title)
                                            .font(.system(size: 11.8, weight: .bold))
                                            .foregroundStyle(palette.ink)
                                            .lineLimit(1)
                                        if isBirthdayGift {
                                            Text("\(store.birthdayProfile.formattedBirthdayLabel) 生日")
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(palette.goldInk)
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(palette.goldSoft, in: Capsule())
                                        } else if item.recurrence == .yearly {
                                            Text("每年")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(palette.fruitCat(.tennis))
                                                .lineLimit(1)
                                                .fixedSize(horizontal: true, vertical: false)
                                                .padding(.horizontal, 4.5)
                                                .padding(.vertical, 1)
                                                .background(palette.fruitTone(.tennis), in: Capsule())
                                        }
                                    }
                                    Text("目标日：\(item.resolvedTargetYMD(from: store.todayYMD))")
                                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                                        .foregroundStyle(palette.inkFaint)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    guard !isBirthdayGift else { return }
                                    loadItemForEditing(item)
                                }

                                Spacer()

                                Text(delta > 0 ? "\(delta) 天后" : (delta == 0 ? "就在今天" : "已过 \(-delta) 天"))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isBirthdayGift ? palette.goldInk : (delta >= 0 ? palette.brand : palette.fruitCat(.bread)))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)

                                Button {
                                    HapticsEngine.tick()
                                    store.saveCountdown(
                                        id: item.id,
                                        title: item.title,
                                        targetYMD: item.target_ymd,
                                        recurrence: item.recurrence,
                                        fruitKind: item.fruit_kind,
                                        isPinned: !item.is_pinned,
                                        notes: item.notes
                                    )
                                } label: {
                                    Image(systemName: item.is_pinned ? "pin.fill" : "pin.slash")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(item.is_pinned ? palette.brand : palette.inkSoft)
                                }
                                .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: item.is_pinned, size: 22))
                                .help(item.is_pinned ? "取消顶部显示" : "固定到主界面顶部")

                                if !isBirthdayGift {
                                    Button {
                                        loadItemForEditing(item)
                                    } label: {
                                        Image(systemName: "pencil")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(isEditingThis ? palette.brand : palette.inkSoft)
                                    }
                                    .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: isEditingThis, size: 22))
                                    .help("编辑此纪念日")

                                    if isConfirmingDel {
                                        Button {
                                            if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                            confirmDeleteID = nil
                                            if editingID == item.id { resetFormToCreate() }
                                            HapticsEngine.snap()
                                            store.deleteCountdown(id: item.id)
                                        } label: {
                                            Text("确认删除")
                                                .font(.system(size: 9.2, weight: .bold))
                                                .foregroundStyle(palette.onSeal)
                                                .padding(.horizontal, 7)
                                                .frame(height: 22)
                                                .background(palette.sealVermilion, in: Capsule())
                                        }
                                        .buttonStyle(OrchardPressScaleStyle())
                                        .help("再次点击确认删除此纪念日")
                                    } else {
                                        Button {
                                            if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                            HapticsEngine.tick()
                                            confirmDeleteID = item.id
                                            let tid = item.id
                                            Task { @MainActor in
                                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                                if confirmDeleteID == tid { confirmDeleteID = nil }
                                            }
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 9.5, weight: .medium))
                                                .foregroundStyle(palette.inkSoft)
                                        }
                                        .buttonStyle(StationeryIconButtonStyle(palette: palette, isHighlighted: false, size: 22))
                                        .help("两步确认删除此纪念日")
                                    }
                                }
                            }
                            .padding(9)
                            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                    .strokeBorder(
                                        isEditingThis
                                            ? palette.brand
                                            : (isBirthdayGift ? palette.goldAccent.opacity(0.60) : (item.is_pinned ? palette.brand.opacity(0.35) : palette.line)),
                                        lineWidth: isEditingThis ? 1.2 : 1
                                    )
                            )
                        }
                    }
                }
                .frame(maxHeight: 206)
            }
        }
    }

    private func commitForm() {
        let trimmed = formTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.stamp()
        let ymd = TimeZoneHelper.wallParts(of: formDate, in: store.activeTimeZone).ymd
        store.saveCountdown(
            id: editingID,
            title: trimmed,
            targetYMD: ymd,
            recurrence: formRecurrence,
            fruitKind: formFruit,
            isPinned: editingID == nil ? true : editingIsPinned,
            notes: editingNotes
        )
        resetFormToCreate()
    }
}
