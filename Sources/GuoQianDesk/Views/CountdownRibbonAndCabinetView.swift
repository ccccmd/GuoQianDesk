import GuoQianDeskCore
import SwiftUI

/// 「吉日倒数签」置顶折角签牌带（无置顶项时自动完全收起 0pt，有置顶项时悬于竹签下方展示 1~2 枚重要倒数/正数纪念日）。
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

    public var body: some View {
        if !pinnedItems.isEmpty {
            HStack(spacing: 6) {
                ForEach(pinnedItems.prefix(2)) { item in
                    let delta = item.daysDelta(from: todayYMD)
                    Button {
                        HapticsEngine.tick()
                        onOpenCabinet()
                    } label: {
                        HStack(spacing: 5) {
                            FruitEmblemCanvas(kind: item.fruit_kind, size: 13, mode: .flat, solo: true, tiny: true, palette: palette)
                            Text(item.title)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)

                            Spacer(minLength: 2)

                            Text(deltaLabel(delta))
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(delta == 0 ? palette.onBrand : (delta > 0 ? palette.brand : palette.fruitCat(.bread)))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1.5)
                                .background(
                                    delta == 0 ? palette.brand : (delta > 0 ? palette.brandSoft : palette.fruitTone(.lemon)),
                                    in: RoundedRectangle(cornerRadius: 4, style: .continuous)
                                )
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 25)
                        .frame(maxWidth: .infinity)
                        .background(palette.card.opacity(0.90), in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                .strokeBorder(delta == 0 ? palette.brand.opacity(0.65) : palette.line, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .holoTiltShimmer(maxDegrees: 4, shimmerOpacity: 0.16, cornerRadius: OrchardRadius.s)
                    .help("\(item.badgeSummary(from: todayYMD))（目标日：\(item.resolvedTargetYMD(from: todayYMD))，点击打开吉日倒数匣）")
                }
            }
        }
    }

    private func deltaLabel(_ delta: Int) -> String {
        if delta > 0 {
            return "还有 \(delta)天"
        } else if delta == 0 {
            return "就在今天"
        } else {
            return "已 \(-delta)天"
        }
    }
}

/// 「吉日倒数匣」——对标时光序「倒数纪念日」完整增删改查面板（支持未来倒数、过往正数纪念与每年循环生日/周年）。
public struct CountdownCabinetSheetView: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var newTitle: String = ""
    @ViewState private var newDate: Date = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date()
    @ViewState private var newRecurrence: CountdownRecurrence = .none
    @ViewState private var newFruit: FruitKind = .tanghulu

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 18, mode: .flat, solo: true, palette: palette)
                    Text("吉日倒数签 · 重要纪念日匣")
                        .font(.system(size: 13.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.ink)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

            Text("置顶最多显示 2 枚折角倒数签在桌面贴纸顶部；未来日期自动倒数，过去日期自动正数纪念")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.inkFaint)

            // 新建倒数日表单卡
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    TextField("重要日子名称（如：论文截稿 / 考研 / 结婚纪念日）", text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))

                    DatePicker("", selection: $newDate, displayedComponents: .date)
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .controlSize(.small)
                }

                HStack(spacing: 6) {
                    ForEach(FruitKind.allCases) { fk in
                        let active = (newFruit == fk)
                        Button {
                            newFruit = fk
                        } label: {
                            FruitEmblemCanvas(kind: fk, size: 14, mode: .flat, solo: true, tiny: true, palette: palette)
                                .padding(4)
                                .background(active ? palette.brandSoft : palette.trayBg, in: RoundedRectangle(cornerRadius: 5))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .strokeBorder(active ? palette.brand : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    Button(newRecurrence == .yearly ? "每年循环" : "单次日期") {
                        newRecurrence = (newRecurrence == .yearly) ? .none : .yearly
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(newRecurrence == .yearly ? palette.brand : palette.inkSoft)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3.5)
                    .background(newRecurrence == .yearly ? palette.brandSoft : palette.trayBg, in: Capsule())

                    Spacer()

                    Button {
                        addCountdown()
                    } label: {
                        Text("添入吉日")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(palette.brand, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(10)
            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(palette.line, lineWidth: 1))

            // 倒数日列表
            if store.countdowns.isEmpty {
                VStack(spacing: 5) {
                    Text("尚无吉日倒数签")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(palette.inkSoft)
                    Text("添加考试、截稿、发版或周年纪念日，抬眼即见关键节点")
                        .font(.system(size: 10))
                        .foregroundStyle(palette.inkFaint)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 120)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(spacing: 6) {
                        ForEach(store.countdowns) { item in
                            let delta = item.daysDelta(from: store.todayYMD)
                            HStack(spacing: 8) {
                                FruitEmblemCanvas(kind: item.fruit_kind, size: 18, mode: .flat, solo: true, tiny: true, palette: palette)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(item.title)
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(palette.ink)
                                        if item.recurrence == .yearly {
                                            Text("每年")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(palette.fruitCat(.tennis))
                                                .padding(.horizontal, 4.5)
                                                .padding(.vertical, 1)
                                                .background(palette.fruitTone(.tennis), in: Capsule())
                                        }
                                    }
                                    Text("目标日：\(item.resolvedTargetYMD(from: store.todayYMD))")
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(palette.inkFaint)
                                }

                                Spacer()

                                Text(delta > 0 ? "还有 \(delta) 天" : (delta == 0 ? "就在今天" : "已 \(-delta) 天"))
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(delta >= 0 ? palette.brand : palette.fruitCat(.bread))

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
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(item.is_pinned ? palette.brand : palette.inkFaint)
                                        .frame(width: 22, height: 22)
                                        .background(item.is_pinned ? palette.brandSoft : palette.trayBg, in: Circle())
                                }
                                .buttonStyle(.plain)
                                .help(item.is_pinned ? "取消顶栏置顶" : "置顶到桌面贴纸顶部")

                                Button {
                                    HapticsEngine.tick()
                                    store.deleteCountdown(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.inkFaint)
                                        .frame(width: 22, height: 22)
                                }
                                .buttonStyle(.plain)
                                .help("删除此吉日")
                            }
                            .padding(9)
                            .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: OrchardRadius.s, style: .continuous)
                                    .strokeBorder(item.is_pinned ? palette.brand.opacity(0.35) : palette.line, lineWidth: 1)
                            )
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
        }
        .padding(14)
        .frame(width: 380)
        .background(palette.bg)
    }

    private func addCountdown() {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        HapticsEngine.stamp()
        let ymd = TimeZoneHelper.wallParts(of: newDate, in: store.activeTimeZone).ymd
        store.saveCountdown(
            title: trimmed,
            targetYMD: ymd,
            recurrence: newRecurrence,
            fruitKind: newFruit,
            isPinned: true
        )
        newTitle = ""
    }
}
