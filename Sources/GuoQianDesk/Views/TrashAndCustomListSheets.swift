import AppKit
import GuoQianDeskCore
import SwiftUI

/// 回收站（最近删除）馆藏珍宝匣：统一 `388 × 428` 骨架与六色器物肌理，支持一键还原（连同同刻删除的子步骤）或两步防误触彻底删除。
public struct TrashCabinetSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var confirmEmptyAll: Bool = false
    @ViewState private var confirmPermDeleteID: Int? = nil
    @ViewState private var hoveredDeleteID: Int? = nil

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
    }

    public var body: some View {
        OrchardSheetScaffold(
            title: "回收站 · 最近删除",
            badgeText: "\(store.trashItems.count)",
            width: 388,
            height: 428,
            palette: palette,
            onClose: onClose,
            leadingIcon: {
                Image(systemName: "trash")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.brand)
            },
            headerTrailing: {
                if !store.trashItems.isEmpty {
                    Button {
                        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                        if !confirmEmptyAll {
                            HapticsEngine.tick()
                            confirmEmptyAll = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmEmptyAll = false
                            }
                        } else {
                            confirmEmptyAll = false
                            HapticsEngine.snap()
                            store.emptyAllTrash()
                        }
                    } label: {
                        Text(confirmEmptyAll ? "确认清空全部" : "清空回收站")
                            .font(.system(size: 10, weight: confirmEmptyAll ? .bold : .semibold))
                            .foregroundStyle(confirmEmptyAll ? palette.onBrand : palette.inkSoft)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 4)
                            .background(confirmEmptyAll ? palette.brand : palette.card, in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(confirmEmptyAll ? Color.clear : palette.line, lineWidth: 0.9)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }
            }
        ) {
            if store.trashItems.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    ZStack {
                        RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                            .fill(palette.card)
                            .frame(width: 44, height: 44)
                            .overlay(
                                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                    .strokeBorder(palette.line, lineWidth: 1)
                            )
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .strokeBorder(palette.inkFaint, lineWidth: 1.4)
                            .frame(width: 16, height: 16)
                    }
                    Text("回收站空空如也")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(palette.inkSoft)
                    Text("删除的待办会暂存在这里，随时可以一键还原找回")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(palette.inkFaint)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(store.trashItems) { item in
                            let confirmingPerm = (confirmPermDeleteID == item.id)
                            HStack(spacing: 8) {
                                // 严守 `AGENTS.md`：四果用实色圆果标，自建清单用矿物色方印，收集箱用空心小方框
                                if let fk = item.fruitKind {
                                    FruitEmblemCanvas(kind: fk, size: 15, mode: .flat, solo: true, tiny: true, palette: palette)
                                } else if let hex = item.listColor, !(item.listName ?? "").isEmpty {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(Color(hex: hex))
                                        .frame(width: 11, height: 11)
                                } else {
                                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                        .strokeBorder(palette.inkSoft, lineWidth: 1.2)
                                        .frame(width: 11, height: 11)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(palette.ink)
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text((item.listName?.isEmpty == false) ? item.listName! : "收集箱")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(palette.inkFaint)
                                        if item.subtaskCount > 0 {
                                            Text("含 \(item.subtaskCount) 个子任务")
                                                .font(.system(size: 9.5, weight: .medium))
                                                .foregroundStyle(palette.inkFaint)
                                        }
                                        if let ymd = TimeZoneHelper.ymd(of: item.deletedAt, in: store.activeTimeZone) {
                                            Text("\(ymd) 删除")
                                                .font(.system(size: 9.5, design: .monospaced))
                                                .foregroundStyle(palette.inkFaint)
                                        }
                                    }
                                }

                                Spacer()

                                OrchardButton(
                                    "还原",
                                    variant: .subtleTint,
                                    compact: true,
                                    palette: palette
                                ) {
                                    HapticsEngine.snap()
                                    store.restoreTrashItem(item)
                                }

                                let isDelHov = (hoveredDeleteID == item.id)
                                Button {
                                    if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                                    if !confirmingPerm {
                                        HapticsEngine.tick()
                                        confirmPermDeleteID = item.id
                                        let targetID = item.id
                                        Task { @MainActor in
                                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                                            if confirmPermDeleteID == targetID {
                                                confirmPermDeleteID = nil
                                            }
                                        }
                                    } else {
                                        confirmPermDeleteID = nil
                                        HapticsEngine.snap()
                                        store.permanentlyDeleteTrashItem(item)
                                    }
                                } label: {
                                    if confirmingPerm {
                                        Text("彻底删除")
                                            .font(.system(size: 9.2, weight: .bold))
                                            .foregroundStyle(palette.onSeal)
                                            .padding(.horizontal, 6.5)
                                            .frame(height: 22)
                                            .background(palette.sealVermilion, in: Capsule())
                                    } else {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9, weight: .bold))
                                            .foregroundStyle(isDelHov ? palette.brand : palette.inkSoft)
                                            .frame(width: 22, height: 22)
                                            .background(isDelHov ? palette.brandSoft : palette.wellBg, in: RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                                    }
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .onHover { h in
                                    if h { hoveredDeleteID = item.id } else if hoveredDeleteID == item.id { hoveredDeleteID = nil }
                                }
                                .help("两步确认彻底删除此项")
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(palette.cardRaised, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                            .overlay(
                                RoundedRectangle(cornerRadius: OrchardRadius.s)
                                    .strokeBorder(palette.line, lineWidth: 0.85)
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - 2. 自建矿物色签清单新建 / 编辑浮层 + 纸签上下排序管理匣

public struct CustomListEditorPopoverView: View {
    public let existingList: TaskList?
    public let palette: OrchardPalette
    public let onSave: (String, String) -> Void
    public var onDelete: (() -> Void)?
    public let onCancel: () -> Void

    public static let mineralSwatches: [(hex: String, name: String)] = [
        ("#9E473B", "砖红"),
        ("#4A6B5D", "松绿"),
        ("#3B6E8C", "海蓝"),
        ("#6E5A7F", "烟紫"),
        ("#7D6448", "暖棕"),
        ("#4F6D7A", "灰蓝")
    ]

    @ViewState private var name: String
    @ViewState private var selectedColor: String
    @ViewState private var confirmDelete: Bool = false

    public init(
        existingList: TaskList? = nil,
        palette: OrchardPalette,
        onSave: @escaping (String, String) -> Void,
        onDelete: (() -> Void)? = nil,
        onCancel: @escaping () -> Void
    ) {
        self.existingList = existingList
        self.palette = palette
        self.onSave = onSave
        self.onDelete = onDelete
        self.onCancel = onCancel
        self._name = ViewState(initialValue: existingList?.name ?? "")
        self._selectedColor = ViewState(initialValue: existingList?.color ?? "#3B6E8C")
    }

    private var selectedMineralName: String {
        Self.mineralSwatches.first(where: { $0.hex.uppercased() == selectedColor.uppercased() })?.name ?? "自定义色"
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(existingList == nil ? "新建清单" : "编辑清单")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(palette.ink)
                Spacer()
                OrchardCloseButton(palette: palette, action: onCancel)
            }

            OrchardTextField(
                "清单名称（如：工作、学习、旅行）",
                text: $name,
                palette: palette,
                onSubmit: commitSave
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("清单颜色")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.inkSoft)
                    Spacer()
                    Text(selectedMineralName)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                }

                HStack(spacing: 7) {
                    ForEach(Self.mineralSwatches, id: \.hex) { swatch in
                        let active = (selectedColor.uppercased() == swatch.hex.uppercased())
                        Button {
                            HapticsEngine.tick()
                            selectedColor = swatch.hex
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(Color(hex: swatch.hex))
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                            .strokeBorder(active ? palette.ink : palette.line, lineWidth: active ? 1.8 : 0.8)
                                    )
                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(Color.white)
                                }
                            }
                            .scaleEffect(active ? 1.06 : 1.0)
                        }
                        .buttonStyle(OrchardPressScaleStyle())
                        .help(swatch.name)
                    }
                }
            }

            OrchardHairline(palette: palette, opacity: 0.72)

            if confirmDelete {
                Text("删除清单后，其中的待办不会丢失，将自动移回收集箱")
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(palette.brand)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                if existingList != nil, let del = onDelete {
                    Button {
                        if NSApp.currentEvent?.type == .keyDown && NSApp.currentEvent?.isARepeat == true { return }
                        if !confirmDelete {
                            HapticsEngine.tick()
                            confirmDelete = true
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 3_000_000_000)
                                confirmDelete = false
                            }
                        } else {
                            confirmDelete = false
                            HapticsEngine.snap()
                            del()
                        }
                    } label: {
                        Text(confirmDelete ? "确认删除" : "删除")
                            .font(.system(size: 10, weight: confirmDelete ? .bold : .semibold))
                            .foregroundStyle(confirmDelete ? palette.onSeal : palette.inkSoft)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(confirmDelete ? palette.sealVermilion : palette.card, in: Capsule())
                            .overlay(
                                Capsule().strokeBorder(confirmDelete ? Color.clear : palette.line, lineWidth: 0.9)
                            )
                    }
                    .buttonStyle(OrchardPressScaleStyle())
                }

                Spacer()

                OrchardButton("取消", variant: .secondaryPaper, compact: true, palette: palette, action: onCancel)

                OrchardButton(
                    existingList == nil ? "创建清单" : "保存修改",
                    variant: .primaryVermilion,
                    compact: true,
                    isDisabled: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    palette: palette,
                    action: commitSave
                )
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(width: 262)
        .orchardPopoverChrome(palette: palette)
    }

    private func commitSave() {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        HapticsEngine.stamp()
        onSave(clean, selectedColor)
    }
}

/// 自建矿物色签清单纸签排序与快捷管理浮层
public struct CustomListManagerPopoverView: View {
    public let customLists: [TaskList]
    public let palette: OrchardPalette
    public let onSelectEdit: (TaskList) -> Void
    public let onReorder: ([Int]) -> Void
    public let onCreateNew: () -> Void
    public let onClose: () -> Void

    public init(
        customLists: [TaskList],
        palette: OrchardPalette,
        onSelectEdit: @escaping (TaskList) -> Void,
        onReorder: @escaping ([Int]) -> Void,
        onCreateNew: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.customLists = customLists
        self.palette = palette
        self.onSelectEdit = onSelectEdit
        self.onReorder = onReorder
        self.onCreateNew = onCreateNew
        self.onClose = onClose
    }

    @ViewState private var hoveredRowID: Int? = nil

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("管理我的清单")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(palette.ink)
                Spacer()
                OrchardCloseButton(palette: palette, action: onClose)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4.5) {
                    ForEach(Array(customLists.enumerated()), id: \.element.id) { idx, lst in
                        let isHov = (hoveredRowID == lst.id)
                        HStack(spacing: 7) {
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(Color(hex: lst.color))
                                .frame(width: 10, height: 10)

                            Text(lst.name)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            if customLists.count >= 2 {
                                Button {
                                    guard idx > 0 else { return }
                                    var ids = customLists.map(\.id)
                                    ids.swapAt(idx, idx - 1)
                                    HapticsEngine.tick()
                                    onReorder(ids)
                                } label: {
                                    Image(systemName: "chevron.up")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(idx > 0 ? palette.inkSoft : palette.line)
                                        .frame(width: 18, height: 18)
                                        .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 4))
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .disabled(idx == 0)

                                Button {
                                    guard idx + 1 < customLists.count else { return }
                                    var ids = customLists.map(\.id)
                                    ids.swapAt(idx, idx + 1)
                                    HapticsEngine.tick()
                                    onReorder(ids)
                                } label: {
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(idx + 1 < customLists.count ? palette.inkSoft : palette.line)
                                        .frame(width: 18, height: 18)
                                        .background(palette.wellBg, in: RoundedRectangle(cornerRadius: 4))
                                }
                                .buttonStyle(OrchardPressScaleStyle())
                                .disabled(idx + 1 >= customLists.count)
                            }

                            Button {
                                HapticsEngine.tick()
                                onSelectEdit(lst)
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(palette.brand)
                                    .frame(width: 18, height: 18)
                                    .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: 4))
                            }
                            .buttonStyle(OrchardPressScaleStyle())
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(isHov ? palette.cardRaised : palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.xs))
                        .overlay(RoundedRectangle(cornerRadius: OrchardRadius.xs).strokeBorder(isHov ? palette.lineStrong : palette.line, lineWidth: 0.85))
                        .onHover { h in
                            if h { hoveredRowID = lst.id } else if hoveredRowID == lst.id { hoveredRowID = nil }
                        }
                    }
                }
            }
            .frame(maxHeight: 180)

            HStack {
                Spacer()
                OrchardButton("+ 新建清单", variant: .subtleTint, compact: true, palette: palette, action: onCreateNew)
            }
        }
        .padding(11)
        .frame(width: 248)
        .orchardPopoverChrome(palette: palette)
    }
}
