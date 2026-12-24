import AppKit
import Combine
import Darwin
import GuoQianDeskCore
import SwiftUI

@main
@MainActor
public final class GuoQianDeskAppDelegate: NSObject, NSApplicationDelegate {
    private static let wakeupNotificationName = Notification.Name("com.ccccmd.guoqiandesk.wakeupInstance")

    private var store: WorkspaceCoordinator!
    private var stickerPanel: FloatingStickerPanel!
    private var quickCapturePanel: SpotlightQuickCapturePanel!
    private var menuBarController: MenuBarController!
    private var hotkeyManager: GlobalHotkeyManager!
    private var reminderController: ReminderNotificationController!
    private var cancellables = Set<AnyCancellable>()
    private var instanceLockFD: Int32 = -1
    private nonisolated(unsafe) var distributedWakeObserver: NSObjectProtocol?

    public static func main() {
        let app = NSApplication.shared
        let delegate = GuoQianDeskAppDelegate()
        app.delegate = delegate
        // 菜单栏 + 桌面悬浮贴纸原生形态：不污染 Dock 与 Cmd+Tab
        app.setActivationPolicy(.accessory)
        app.run()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // 挂载标准隐藏式主菜单，确保 `.accessory` 模式下全局输入框 `⌘C / ⌘V / ⌘X / ⌘A / ⌘Z` 沿 Responder Chain 正常派发
        installStandardMainMenu()

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "3.1.0"
        let args = CommandLine.arguments

        // 六色东方文房主题画廊与定制设置工坊 2x Retina 验收快照导出：`--render-design-showcase <out_dir>`
        if let dIdx = args.firstIndex(of: "--render-design-showcase"), dIdx + 1 < args.count {
            renderDesignShowcaseSnapshotsAndExit(outputDir: args[dIdx + 1], version: version)
            return
        }

        // 生辰特制版专属五幕 2x Retina 验收快照导出：`--render-birthday-preview <out_dir>`
        if let bIdx = args.firstIndex(of: "--render-birthday-preview"), bIdx + 1 < args.count {
            renderBirthdayEditionSnapshotsAndExit(outputDir: args[bIdx + 1], version: version)
            return
        }

        // 支持构建验收自动化快照模式：`--render-preview <compact.png> <expanded.png> [dark.png]`
        if let idx = args.firstIndex(of: "--render-preview"), idx + 2 < args.count {
            let compactOut = args[idx + 1]
            let expandedOut = args[idx + 2]
            renderPreviewSnapshotsAndExit(compactPath: compactOut, expandedPath: expandedOut, version: version)
            return
        }

        // 单实例文件排他锁：防止同时启动 `dist/GuoQianDesk.app` 与 `/Applications/GuoQianDesk.app` 产生双菜单栏图标与双贴纸窗口
        if !acquireSingleInstanceLockOrSignalExisting() {
            NSApp.terminate(nil)
            return
        }

        store = WorkspaceCoordinator(appVersion: version, enableBirthdayEditionBootstrap: false)
        stickerPanel = FloatingStickerPanel(store: store)
        quickCapturePanel = SpotlightQuickCapturePanel(
            store: store,
            onRequestRevealMainSurface: { [weak self] targetStage, sheetKind in
                self?.revealMainSurfaceFromQuickCommand(preferredStage: targetStage, sheetKind: sheetKind)
            }
        )
        menuBarController = MenuBarController(
            store: store,
            stickerPanel: stickerPanel,
            quickCapturePanel: quickCapturePanel
        )
        reminderController = ReminderNotificationController(store: store)
        hotkeyManager = GlobalHotkeyManager(
            initiallyEnabled: store.globalHotkeysEnabled,
            onToggleSticker: { [weak self] in
                guard let self = self else { return }
                if self.menuBarController.isPopoverShown {
                    self.menuBarController.closePopover()
                }
                self.stickerPanel.toggleVisibility()
            },
            onQuickCapture: { [weak self] in
                self?.quickCapturePanel.togglePopup()
            }
        )

        store.$globalHotkeysEnabled
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                self?.hotkeyManager.setEnabled(enabled)
            }
            .store(in: &cancellables)

        distributedWakeObserver = DistributedNotificationCenter.default().addObserver(
            forName: Self.wakeupNotificationName,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleExternalWakeupRequest()
            }
        }

        if store.pinMode != .menuBarOnly {
            if store.isBirthdayCeremonyPresented {
                stickerPanel.revealAndActivate()
            } else {
                stickerPanel.orderFrontRegardless()
            }
        }
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        handleExternalWakeupRequest()
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        if let obs = distributedWakeObserver {
            DistributedNotificationCenter.default().removeObserver(obs)
            distributedWakeObserver = nil
        }
        if instanceLockFD >= 0 {
            var unlock = Darwin.flock(
                l_start: 0,
                l_len: 0,
                l_pid: Darwin.getpid(),
                l_type: Int16(F_UNLCK),
                l_whence: Int16(SEEK_SET)
            )
            _ = Darwin.fcntl(instanceLockFD, F_SETLK, &unlock)
            Darwin.close(instanceLockFD)
            instanceLockFD = -1
        }
    }

    private func acquireSingleInstanceLockOrSignalExisting() -> Bool {
        let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        let lockDir = supportDir.appendingPathComponent("GuoQianDesk", isDirectory: true)
        try? FileManager.default.createDirectory(at: lockDir, withIntermediateDirectories: true)
        let lockPath = lockDir.appendingPathComponent("instance.lock").path

        let fd = Darwin.open(lockPath, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH)
        guard fd >= 0 else { return true }
        var wrLock = Darwin.flock(
            l_start: 0,
            l_len: 0,
            l_pid: Darwin.getpid(),
            l_type: Int16(F_WRLCK),
            l_whence: Int16(SEEK_SET)
        )
        if Darwin.fcntl(fd, F_SETLK, &wrLock) == -1 {
            Darwin.close(fd)
            DistributedNotificationCenter.default().postNotificationName(
                Self.wakeupNotificationName,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            return false
        }
        let pidText = "\(ProcessInfo.processInfo.processIdentifier)\n"
        _ = Darwin.ftruncate(fd, 0)
        pidText.withCString { ptr in
            _ = Darwin.write(fd, ptr, strlen(ptr))
        }
        instanceLockFD = fd
        return true
    }

    private func handleExternalWakeupRequest() {
        guard store != nil, stickerPanel != nil else { return }
        if menuBarController?.isPopoverShown == true {
            menuBarController.closePopover()
        }
        store.showDesktopSticker()
        stickerPanel.revealAndActivate()
    }

    private func revealMainSurfaceFromQuickCommand(
        preferredStage: WorkspaceCoordinator.CardStage?,
        sheetKind: SurfaceSheetRequest?
    ) {
        guard store != nil, stickerPanel != nil else { return }
        if menuBarController?.isPopoverShown == true {
            if let st = preferredStage, st == .expanded {
                store.popoverStage = .expanded
            }
        } else {
            store.showDesktopSticker()
            if let st = preferredStage {
                store.desktopStage = st
            } else if store.desktopStage == .edgeRibbon || store.desktopStage == .focusPill {
                store.desktopStage = .compact
            }
            stickerPanel.revealAndActivate()
        }
        if let kind = sheetKind {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                NotificationCenter.default.post(name: .gqPresentSurfaceSheet, object: kind.rawValue)
            }
        }
    }

    private func installStandardMainMenu() {
        let mainMenu = NSMenu()

        // 1. 应用菜单（⌘H 隐藏桌面贴纸 / ⌘Q 退出）
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "果签")
        let prefsItem = NSMenuItem(
            title: "设置…",
            action: #selector(handleOpenPreferencesShortcut),
            keyEquivalent: ","
        )
        prefsItem.target = self
        appMenu.addItem(prefsItem)
        appMenu.addItem(.separator())
        let hideItem = NSMenuItem(
            title: "隐藏桌面窗口",
            action: #selector(handleHideDesktopShortcut),
            keyEquivalent: "h"
        )
        hideItem.target = self
        appMenu.addItem(hideItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "退出果签",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        appMenuItem.submenu = appMenu

        // 2. 标准编辑菜单（恢复 NSTextView Field Editor 剪贴板与撤销快捷键）
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        // 3. 窗口菜单（⌘W 关闭当前弹层或收起桌面贴纸至顶部菜单栏）
        let winMenuItem = NSMenuItem()
        mainMenu.addItem(winMenuItem)
        let winMenu = NSMenu(title: "窗口")
        let closeOrHideItem = NSMenuItem(
            title: "关闭弹窗或收起至菜单栏",
            action: #selector(handleCloseOrHideWindowShortcut),
            keyEquivalent: "w"
        )
        closeOrHideItem.target = self
        winMenu.addItem(closeOrHideItem)
        winMenuItem.submenu = winMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func handleOpenPreferencesShortcut() {
        guard store != nil else { return }
        revealMainSurfaceFromQuickCommand(preferredStage: .expanded, sheetKind: .settings)
    }

    @objc private func handleHideDesktopShortcut() {
        guard store != nil else { return }
        if menuBarController?.isPopoverShown == true {
            menuBarController.closePopover()
        }
        store.hideDesktopSticker()
    }

    @objc private func handleCloseOrHideWindowShortcut() {
        guard store != nil else { return }
        if quickCapturePanel?.isVisible == true {
            quickCapturePanel.orderOut(nil)
            return
        }
        if let keyWin = NSApp.keyWindow, keyWin.sheetParent != nil {
            keyWin.sheetParent?.endSheet(keyWin)
            return
        }
        if menuBarController?.isPopoverShown == true {
            menuBarController.closePopover()
            return
        }
        if store.isBirthdayCeremonyPresented {
            store.dismissBirthdayOpeningCeremony(markUnsealed: true)
            return
        }
        if store.activeSealCeremonyTitle != nil {
            store.dismissSealCeremony()
            return
        }
        if store.isCommandPaletteOpen {
            store.isCommandPaletteOpen = false
            return
        }
        if store.isOverdueTriageOpen {
            store.isOverdueTriageOpen = false
            return
        }
        if store.isIncenseCurtainOpen {
            store.isIncenseCurtainOpen = false
            return
        }
        store.hideDesktopSticker()
    }

    private func renderPreviewSnapshotsAndExit(compactPath: String, expandedPath: String, version: String) {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-preview-\(UUID().uuidString)")
        let previewDefaults = UserDefaults(suiteName: "com.ccccmd.guoqiandesk.preview.\(UUID().uuidString)") ?? .standard
        let previewStore = WorkspaceCoordinator(
            appSupportRoot: tempDir,
            defaults: previewDefaults,
            appVersion: version
        )
        previewStore.themeStyle = .solarPaper
        // 点亮其中一项以展示竹签亮果与橡皮擦收纳条
        if let breadTask = previewStore.todayTasks.first(where: { $0.fruitKind == .bread }) {
            previewStore.toggleComplete(breadTask)
            previewStore.dismissUndo(previewStore.undoStack.first?.id ?? "")
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.62))

        // 1. 紧凑贴纸渲染
        previewStore.desktopStage = .compact
        let compactSize = FloatingStickerPanel.size(for: .compact)
        saveViewPNG(
            StickerRootView(store: previewStore).frame(width: compactSize.width, height: compactSize.height),
            size: compactSize,
            isDark: false,
            to: compactPath
        )

        // 2. 展卷全览笺渲染（含拉链专注舱、6×7 节气月历、四果磨砂果袋、任务流与橡皮擦收纳条）
        previewStore.desktopStage = .expanded
        previewStore.toggleFocusZipper(locked: true)
        let expandedSize = FloatingStickerPanel.size(for: .expanded)
        saveViewPNG(
            StickerRootView(store: previewStore).frame(width: expandedSize.width, height: expandedSize.height),
            size: expandedSize,
            isDark: false,
            to: expandedPath
        )

        // 3. 炉火夜读暗色主题展卷态（如传入第 3 个输出路径）
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--render-preview"), idx + 3 < args.count {
            previewStore.themeStyle = .emberNight
            saveViewPNG(
                StickerRootView(store: previewStore).frame(width: expandedSize.width, height: expandedSize.height),
                size: expandedSize,
                isDark: true,
                to: args[idx + 3]
            )
        }

        // 4. 「宋式焚香」26 节点可破风拨烟流体专注幕（如传入第 4 个输出路径）
        if let idx = args.firstIndex(of: "--render-preview"), idx + 4 < args.count {
            previewStore.themeStyle = .solarPaper
            previewStore.desktopStage = .expanded
            previewStore.toggleFocusZipper(locked: true, taskTitle: "整理本周重点工作计划")
            previewStore.isIncenseCurtainOpen = true
            saveViewPNG(
                StickerRootView(store: previewStore).frame(width: expandedSize.width, height: expandedSize.height),
                size: expandedSize,
                isDark: false,
                to: args[idx + 4]
            )
            previewStore.isIncenseCurtainOpen = false
        }

        // 5. 「鎏金扫光」二十四节气阴阳藏印匣 4×6 金石印谱（如传入第 5 个输出路径）
        if let idx = args.firstIndex(of: "--render-preview"), idx + 5 < args.count {
            let showcaseRecords: [SeasonalSealEngine.CompletionDayRecord] = [
                .init(dayYMD: "2026-02-05", count: 3, sampleTitle: "制定新年计划"),
                .init(dayYMD: "2026-03-21", count: 4, sampleTitle: "完成春季读书清单"),
                .init(dayYMD: "2026-04-05", count: 5, sampleTitle: "整理旅行出行准备"),
                .init(dayYMD: "2026-05-22", count: 4, sampleTitle: "回顾本月待办事项"),
                .init(dayYMD: "2026-06-21", count: 6, sampleTitle: "推进重点项目"),
                .init(dayYMD: "2026-09-23", count: 5, sampleTitle: "归档季度总结"),
                .init(dayYMD: "2026-11-08", count: 4, sampleTitle: "整理年底计划"),
                .init(dayYMD: "2026-12-08", count: 7, sampleTitle: "准备年末工作汇报"),
                .init(dayYMD: "2026-12-17", count: 3, sampleTitle: "采购节日礼物")
            ]
            let seals = SeasonalSealEngine.computeSeals(from: showcaseRecords)
            let palette = OrchardPalette.resolve(.solarPaper)
            let cabinetSize = NSSize(width: 388, height: 392)
            let cabinetCard = SeasonalSealCabinetView(
                seals: seals,
                currentTermName: previewStore.almanac?.currentTerm ?? "大雪",
                palette: palette,
                onClose: {}
            )
            .frame(width: cabinetSize.width, height: cabinetSize.height)
            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous)
                    .strokeBorder(palette.lineStrong, lineWidth: 1)
            )
            saveViewPNG(
                cabinetCard,
                size: cabinetSize,
                isDark: false,
                to: args[idx + 5]
            )
        }

        // 6. v2.2.0 「灵犀拟签台」自然语言段落批量提炼与子任务拆解审阅笺（如传入第 6 个输出路径）
        if let idx = args.firstIndex(of: "--render-preview"), idx + 6 < args.count {
            let palette = OrchardPalette.resolve(.solarPaper)
            previewStore.aiComposerSeedText = "明早9点半开项目周会（整理汇报提纲、准备数据图表） 提前15分钟提醒 #工作 !!；下午2点半核对报销单 30m，晚上8点慢跑30分钟"
            let composerSize = NSSize(width: 388, height: 524)
            let composerCard = AiDraftComposerSheetView(
                store: previewStore,
                palette: palette,
                onClose: {}
            )
            .frame(width: composerSize.width, height: composerSize.height)
            .background(
                XuanGlassCardSurface(palette: palette, themeStyle: .solarPaper, paperOpacity: 0.97, cornerRadius: OrchardRadius.l, trackHoverRim: false)
            )
            saveViewPNG(
                composerCard,
                size: composerSize,
                isDark: false,
                to: args[idx + 6]
            )
        }

        // 7. v2.2.0 「吉日倒数置顶签 + 十二时辰真实时长 ICS 双车道光轴 + 科学四象限宫格」全览笺（如传入第 7 个输出路径）
        if let idx = args.firstIndex(of: "--render-preview"), idx + 7 < args.count {
            previewStore.themeStyle = .solarPaper
            previewStore.desktopStage = .expanded
            previewStore.toggleFocusZipper(locked: false)
            let tz = previewStore.activeTimeZone
            let today = previewStore.todayYMD
            _ = previewStore.saveCountdown(
                title: "论文终稿截稿",
                targetYMD: TimeZoneHelper.shiftYMD(today, days: 18),
                recurrence: .none,
                fruitKind: .tanghulu,
                isPinned: true
            )
            _ = previewStore.saveCountdown(
                title: "立项纪念日",
                targetYMD: TimeZoneHelper.shiftYMD(today, days: -365),
                recurrence: .none,
                fruitKind: .bread,
                isPinned: true
            )
            let ymdCompact = today.replacingOccurrences(of: "-", with: "")
            let demoICS = """
            BEGIN:VCALENDAR
            VERSION:2.0
            BEGIN:VEVENT
            SUMMARY:实验室季度进展评审会
            DTSTART:\(ymdCompact)T100000
            DTEND:\(ymdCompact)T113000
            END:VEVENT
            END:VCALENDAR
            """
            previewStore.importLocalIcsContent(icsText: demoICS, name: "飞书日历", color: "#3B6E8C")
            if let (y, m, d) = TimeZoneHelper.parseYMD(today) {
                let hawID = previewStore.lists.first(where: { $0.kind == .tanghulu })?.id
                let tennisID = previewStore.lists.first(where: { $0.kind == .tennis })?.id
                let breadID = previewStore.lists.first(where: { $0.kind == .bread })?.id
                _ = previewStore.createTask(draft: TaskDraft(
                    title: "准备下午项目进度汇报",
                    list_id: hawID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 10, minute: 30, in: tz)),
                    priority: 2,
                    duration_min: 60
                ))
                _ = previewStore.createTask(draft: TaskDraft(
                    title: "阅读专业书籍两章",
                    list_id: tennisID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y + 0, month: m, day: d, hour: 15, minute: 0, in: tz)),
                    priority: 1,
                    duration_min: 45
                ))
                _ = previewStore.createTask(draft: TaskDraft(
                    title: "回复工作邮件与报销单",
                    list_id: breadID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 13, minute: 30, in: tz)),
                    priority: 0,
                    duration_min: 30
                ))
            }
            previewStore.undoStack.forEach { previewStore.dismissUndo($0.id) }
            previewStore.primaryTab = .today
            previewStore.taskListDisplayMode = .quadrantMatrix
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))

            saveViewPNG(
                StickerRootView(store: previewStore).frame(width: expandedSize.width, height: expandedSize.height),
                size: expandedSize,
                isDark: false,
                to: args[idx + 7]
            )
        }

        // 8. v2.3.0 「四果百戏 · 专属微工坊」2×2 全景展示拼图（串签坊 + 对打球场 + 三炉烘焙坊 + 鲜榨破冰台，如传入第 8 个输出路径）
        if let idx = args.firstIndex(of: "--render-preview"), idx + 8 < args.count {
            let atelierDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-atelier-preview-\(UUID().uuidString)")
            let atelierDefaults = UserDefaults(suiteName: "com.ccccmd.guoqiandesk.atelier.\(UUID().uuidString)") ?? .standard
            let atelierStore = WorkspaceCoordinator(
                appSupportRoot: atelierDir,
                defaults: atelierDefaults,
                appVersion: version
            )
            atelierStore.themeStyle = .solarPaper
            atelierStore.desktopStage = .expanded
            atelierStore.isExpandedCalendarCollapsed = true
            let tz = atelierStore.activeTimeZone
            let today = atelierStore.todayYMD
            let hawID = atelierStore.lists.first(where: { $0.kind == .tanghulu })?.id
            let tennisID = atelierStore.lists.first(where: { $0.kind == .tennis })?.id
            let breadID = atelierStore.lists.first(where: { $0.kind == .bread })?.id
            let lemonID = atelierStore.lists.first(where: { $0.kind == .lemon })?.id

            // (a) 造一根已收签陈列项 + 一条延续链
            if let sealedProj = atelierStore.createTask(draft: TaskDraft(title: "年末旅行出行准备", list_id: hawID)) {
                _ = atelierStore.createTask(draft: TaskDraft(title: "预订往返车票与酒店", list_id: hawID, parent_id: sealedProj.id))
                _ = atelierStore.createTask(draft: TaskDraft(title: "整理随身行李清单", list_id: hawID, parent_id: sealedProj.id))
                atelierStore.toggleComplete(sealedProj)
            }
            if let c1 = atelierStore.createTask(draft: TaskDraft(title: "整理月度汇报数据", list_id: hawID)) {
                atelierStore.toggleComplete(c1)
                _ = atelierStore.appendContinuationTask(after: c1, title: "制作汇报幻灯片")
            }

            // (b) 网球待定拍任务 + 已回球循环任务
            _ = atelierStore.createTask(draft: TaskDraft(title: "傍晚核心拉伸 15m", list_id: tennisID))
            if let (y, m, d) = TimeZoneHelper.parseYMD(today) {
                if let rallyTask = atelierStore.createTask(draft: TaskDraft(
                    title: "晨间英语听力精听",
                    list_id: tennisID,
                    due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 8, minute: 0, in: tz)),
                    recur: RecurRule(freq: .daily, interval: 1)
                )) {
                    atelierStore.toggleComplete(rallyTask)
                }

                // (c) 面包早/午/晚三炉口粮
                _ = atelierStore.seedBreadStaplePreset(.morningWater)
                if let noonBread = atelierStore.seedBreadStaplePreset(.noonEyeRest) {
                    atelierStore.toggleComplete(noonBread)
                }
                _ = atelierStore.createTask(draft: TaskDraft(
                    title: "睡前翻阅闲书十页",
                    list_id: breadID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 22, minute: 0, in: tz))
                ))
            }

            // (d) 柠檬积酸待办 + 5m 破冰切片
            let threeDaysAgo = TimeZoneHelper.shiftYMD(today, days: -4)
            if let (oy, om, od) = TimeZoneHelper.parseYMD(threeDaysAgo),
               let sour1 = atelierStore.createTask(draft: TaskDraft(
                   title: "整理季度财务报销票据与水单",
                   list_id: lemonID,
                   due_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: oy, month: om, day: od, hour: 10, minute: 0, in: tz)),
                   priority: 1
               )) {
                _ = atelierStore.sliceLemonIcebreaker(sour1, startFiveMinFocus: false)
            }
            for t in atelierStore.undoStack { atelierStore.dismissUndo(t.id) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))

            let palette = OrchardPalette.resolve(.solarPaper)
            let quadGridSize = NSSize(width: 824, height: 924)
            let showcaseGrid = VStack(spacing: 12) {
                HStack(spacing: 12) {
                    atelierPreviewTile(fruit: .tanghulu, store: atelierStore, palette: palette)
                    atelierPreviewTile(fruit: .tennis, store: atelierStore, palette: palette)
                }
                HStack(spacing: 12) {
                    atelierPreviewTile(fruit: .bread, store: atelierStore, palette: palette)
                    atelierPreviewTile(fruit: .lemon, store: atelierStore, palette: palette)
                }
            }
            .padding(12)
            .frame(width: quadGridSize.width, height: quadGridSize.height)
            .background(palette.bg)

            saveViewPNG(showcaseGrid, size: quadGridSize, isDark: false, to: args[idx + 8])
            try? FileManager.default.removeItem(at: atelierDir)
        }

        try? FileManager.default.removeItem(at: tempDir)
        NSApp.terminate(nil)
    }

    private func renderBirthdayEditionSnapshotsAndExit(outputDir: String, version: String) {
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("GuoQianBirthdayPreview_\(UUID().uuidString)", isDirectory: true)
        let suiteName = "com.ccccmd.guoqiandesk.bdaypreview.\(UUID().uuidString)"
        let previewDefaults = UserDefaults(suiteName: suiteName) ?? .standard
        defer {
            previewDefaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempDir)
        }

        let bStore = WorkspaceCoordinator(
            appSupportRoot: tempDir,
            defaults: previewDefaults,
            appVersion: version,
            enableBirthdayEditionBootstrap: true
        )
        // 保持写死的 12 月 26 日生辰吉日档案（贺卷右上角展示「12月26日 · 吉日良辰」，工作台展示 12月26日倒数与周六泥金生辰格）
        // 点亮「吃一块喜欢的蛋糕与甜点」生辰微仪式签，令顶部「许愿烛签」燃起暖金摇曳微烛火
        if let cakeRitual = bStore.todayTasks.first(where: { $0.title.contains("蛋糕") && $0.status == .pending }) {
            bStore.toggleComplete(cakeRitual)
        } else if let firstPending = bStore.todayTasks.first(where: { $0.status == .pending }) {
            bStore.toggleComplete(firstPending)
        }
        for u in bStore.undoStack { bStore.dismissUndo(u.id) }
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))

        let festivePalette = OrchardPalette.resolve(.festiveGilded)
        let expandedSize = NSSize(width: 404, height: 576)
        let outRoot = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: outRoot, withIntermediateDirectories: true)

        // 0. 专项回归快照：模拟用户反馈截图的「0 / 8 全待办（0 完成）」高密度场景，验证海报画芯严格居中对称、竹签零溢出、零偏左
        do {
            let zeroEightDir = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("GuoQianZeroEight_\(UUID().uuidString)", isDirectory: true)
            let zeSuite = "com.ccccmd.guoqiandesk.ze.\(UUID().uuidString)"
            let zeDefaults = UserDefaults(suiteName: zeSuite) ?? .standard
            defer {
                zeDefaults.removePersistentDomain(forName: zeSuite)
                try? FileManager.default.removeItem(at: zeroEightDir)
            }
            let zeStore = WorkspaceCoordinator(
                appSupportRoot: zeroEightDir,
                defaults: zeDefaults,
                appVersion: version,
                enableBirthdayEditionBootstrap: false
            )
            _ = zeStore.seedBirthdayRitualTasks(force: true)
            let zeroPosterSize = NSSize(width: 388, height: 540)
            let zeroPosterView = DaySummaryPosterSheetView(
                dayYMD: zeStore.todayYMD,
                almanac: zeStore.almanac,
                tasks: zeStore.todayTasks,
                unlockedSealCount: 0,
                reflectionText: nil,
                birthdayProfile: zeStore.birthdayProfile,
                forceBirthdayStyle: true,
                palette: festivePalette,
                onClose: {}
            )
            .frame(width: zeroPosterSize.width, height: zeroPosterSize.height)
            saveViewPNG(zeroPosterView, size: zeroPosterSize, isDark: false, to: outRoot.appendingPathComponent("birthday-poster-zero-of-eight.png").path)
        }

        // 1. 第一幕：泥金火漆拆封礼帖
        let act1View = BirthdayCeremonyOverlayView(
            profile: bStore.birthdayProfile,
            palette: festivePalette,
            initialAct: .waxEnvelope,
            staticSnapshotMode: true,
            onOpenBirthdayPoster: {},
            onFinish: {}
        )
        .frame(width: expandedSize.width, height: expandedSize.height)
        saveViewPNG(act1View, size: expandedSize, isDark: false, to: outRoot.appendingPathComponent("birthday-act1-wax-envelope.png").path)

        // 2. 第二幕：四果叠塔生辰糕与摇曳许愿烛
        let act2View = BirthdayCeremonyOverlayView(
            profile: bStore.birthdayProfile,
            palette: festivePalette,
            initialAct: .cakeCandleWish,
            staticSnapshotMode: true,
            onOpenBirthdayPoster: {},
            onFinish: {}
        )
        .frame(width: expandedSize.width, height: expandedSize.height)
        saveViewPNG(act2View, size: expandedSize, isDark: true, to: outRoot.appendingPathComponent("birthday-act2-cake-candle.png").path)

        // 3. 第三幕：手书祝福卷与纪念吉印
        let act3View = BirthdayCeremonyOverlayView(
            profile: bStore.birthdayProfile,
            palette: festivePalette,
            initialAct: .blessingScroll,
            staticSnapshotMode: true,
            onOpenBirthdayPoster: {},
            onFinish: {}
        )
        .frame(width: expandedSize.width, height: expandedSize.height)
        saveViewPNG(act3View, size: expandedSize, isDark: false, to: outRoot.appendingPathComponent("birthday-act3-blessing-scroll.png").path)

        // 4. 揭幕后的主界面预览
        bStore.dismissBirthdayOpeningCeremony(markUnsealed: true)
        bStore.isExpandedCalendarCollapsed = true
        let workspaceView = StickerRootView(store: bStore)
            .frame(width: expandedSize.width, height: expandedSize.height)
        saveViewPNG(workspaceView, size: expandedSize, isDark: false, to: outRoot.appendingPathComponent("birthday-festive-workspace.png").path)

        // 5. 2x 泥金生辰纪念海报
        let posterSize = NSSize(width: 388, height: 540)
        let posterView = DaySummaryPosterSheetView(
            dayYMD: bStore.todayYMD,
            almanac: bStore.almanac,
            tasks: bStore.todayTasks,
            unlockedSealCount: max(1, bStore.unlockedSealCount),
            reflectionText: "愿新的一岁平安喜乐，岁岁常欢。",
            birthdayProfile: bStore.birthdayProfile,
            forceBirthdayStyle: true,
            palette: festivePalette,
            onClose: {}
        )
        .frame(width: posterSize.width, height: posterSize.height)
        saveViewPNG(posterView, size: posterSize, isDark: false, to: outRoot.appendingPathComponent("birthday-commemorative-poster.png").path)

        NSApp.terminate(nil)
    }

    private func renderDesignShowcaseSnapshotsAndExit(outputDir: String, version: String) {
        let outRoot = URL(fileURLWithPath: outputDir, isDirectory: true)
        try? FileManager.default.createDirectory(at: outRoot, withIntermediateDirectories: true)

        let compactSize = FloatingStickerPanel.size(for: .compact)

        // 1. 为六套主题分别建立独立预览实例并合成一张 3 × 2 博物馆级全景对比图
        let styles = WorkspaceCoordinator.ThemeStyle.allCases
        var storesByStyle: [WorkspaceCoordinator.ThemeStyle: WorkspaceCoordinator] = [:]
        for style in styles {
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-theme-\(style.rawValue)-\(UUID().uuidString)")
            let defs = UserDefaults(suiteName: "gq.theme.\(style.rawValue).\(UUID().uuidString)") ?? .standard
            let st = WorkspaceCoordinator(
                appSupportRoot: dir,
                defaults: defs,
                appVersion: version,
                enableBirthdayEditionBootstrap: false
            )
            if style == .festiveGilded {
                st.dismissBirthdayOpeningCeremony(markUnsealed: true)
            }
            st.themeStyle = style
            st.desktopStage = .compact
            if let doneCand = st.todayTasks.first(where: { $0.fruitKind == .bread && $0.status == .pending }) {
                st.toggleComplete(doneCand)
                for u in st.undoStack { st.dismissUndo(u.id) }
            }
            storesByStyle[style] = st
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.55))

        let gridCols = Array(repeating: GridItem(.fixed(compactSize.width), spacing: 18), count: 3)
        let galleryView = VStack(spacing: 14) {
            LazyVGrid(columns: gridCols, spacing: 18) {
                ForEach(styles, id: \.rawValue) { style in
                    if let st = storesByStyle[style] {
                        VStack(spacing: 7) {
                            StickerRootView(store: st)
                                .frame(width: compactSize.width, height: compactSize.height)
                                .shadow(color: Color.black.opacity(0.22), radius: 12, y: 5)

                            HStack(spacing: 5) {
                                Image(systemName: style.iconName)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(hex: "#111315"))
                                Text("\(style.title) · \(style.materialSubtitle)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(hex: "#111315"))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4.5)
                            .background(Color.white.opacity(0.92), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(22)
        .background(
            LinearGradient(
                colors: [Color(hex: "#F1F3F6"), Color(hex: "#E6E9EF")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        let gallerySize = NSSize(
            width: compactSize.width * 3 + 18 * 2 + 44,
            height: (compactSize.height + 34) * 2 + 18 + 44
        )
        saveViewPNG(galleryView, size: gallerySize, isDark: false, to: outRoot.appendingPathComponent("six-themes-showcase.png").path)

        // 2. 五分栏定制设置工坊（默认纯净浅白 Atlas 主题：外观画廊页 + 桌面操控页 + 存储云端页）
        if let defaultStore = storesByStyle[.solarPaper] {
            let fp = OrchardPalette.resolve(.solarPaper)
            let settingsSize = NSSize(width: 388, height: 544)

            saveViewPNG(
                StorageSettingsSheet(store: defaultStore, palette: fp, initialTab: .appearance, onOpenBirthdayPoster: nil, onClose: {})
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1)),
                size: settingsSize,
                isDark: false,
                to: outRoot.appendingPathComponent("settings-studio-appearance.png").path
            )

            saveViewPNG(
                StorageSettingsSheet(store: defaultStore, palette: fp, initialTab: .desktop, onOpenBirthdayPoster: nil, onClose: {})
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1)),
                size: settingsSize,
                isDark: false,
                to: outRoot.appendingPathComponent("settings-studio-desktop.png").path
            )

            saveViewPNG(
                StorageSettingsSheet(store: defaultStore, palette: fp, initialTab: .storage, onOpenBirthdayPoster: nil, onClose: {})
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1)),
                size: settingsSize,
                isDark: false,
                to: outRoot.appendingPathComponent("settings-studio-storage.png").path
            )

            // 3. 顶栏定制快捷菜单弹层（自适应真实排版高度，零上下死区）
            let controlView = OrchardControlCenterPopover(
                store: defaultStore,
                palette: fp,
                isMenuBarPopover: false,
                shouldShowBirthdayFeatures: false,
                onDismiss: {},
                onOpenEveningReview: {},
                onOpenDayPoster: {},
                onOpenCountdownCabinet: {},
                onOpenSealCabinet: {},
                onOpenSmartPlanner: {},
                onCreateNewCustomList: {},
                onOpenTrash: {},
                onOpenSettings: {}
            )
            .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1))
            let probeHost = NSHostingView(rootView: controlView)
            let fittedH = max(340, ceil(probeHost.fittingSize.height))
            let controlSize = NSSize(width: 294, height: fittedH)
            saveViewPNG(
                controlView,
                size: controlSize,
                isDark: false,
                to: outRoot.appendingPathComponent("control-center-popover.png").path
            )

            // 4. 全站现代定制控件矩阵（2 × 2 对称平衡布局：选日器 + 右键任务菜单 / 24h 选时器 + 菜单栏快捷卡，零右下角空洞）
            let sampleDate = TimeZoneHelper.instant(year: 2026, month: 12, day: 26, hour: 14, minute: 30, in: defaultStore.activeTimeZone)
            let sampleTask = defaultStore.todayTasks.first(where: { $0.status == .pending }) ?? TaskItem(id: 1, title: "准备下午项目进度汇报", priority: 2)
            let instrumentsBoard = VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    OrchardAlmanacDatePopover(
                        selection: .constant(sampleDate),
                        timeZone: defaultStore.activeTimeZone,
                        todayYMD: defaultStore.todayYMD,
                        isDueAccent: false,
                        palette: fp,
                        onPicked: {}
                    )
                    .orchardPopoverChrome(palette: fp)
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)

                    OrchardTaskActionPopover(
                        task: sampleTask,
                        lists: defaultStore.lists,
                        todayYMD: defaultStore.todayYMD,
                        overdueDays: 0,
                        isSubtasksExpanded: false,
                        activeQuadrant: nil,
                        palette: fp,
                        onEdit: {},
                        onFocus: {},
                        onReschedule: { _ in },
                        onMoveToSomeday: {},
                        onMoveList: { _ in },
                        onToggleExpandSubtasks: {},
                        onPinAsCountdown: {},
                        onEnterBatchMode: {},
                        onDelete: {},
                        dismiss: {}
                    )
                    .orchardPopoverChrome(palette: fp)
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)
                }

                HStack(alignment: .top, spacing: 16) {
                    OrchardShichenTimePopover(
                        selection: .constant(sampleDate),
                        timeZone: defaultStore.activeTimeZone,
                        palette: fp,
                        onDone: {}
                    )
                    .orchardPopoverChrome(palette: fp)
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)

                    OrchardMenuBarQuickPopoverView(
                        store: defaultStore,
                        onDismiss: {},
                        onToggleSticker: {},
                        onOpenQuickCapture: {},
                        onReplayBirthdayGift: {},
                        onOpenSettings: {},
                        onQuitApp: {}
                    )
                    .orchardPopoverChrome(palette: fp)
                    .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous).strokeBorder(fp.lineStrong, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 10, y: 4)
                }
            }
            .padding(22)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#F1F3F6"), Color(hex: "#E6E9EF")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            let probeGrid = NSHostingView(rootView: instrumentsBoard)
            let fittedBoardSize = probeGrid.fittingSize
            let instrumentsSize = NSSize(
                width: max(580, ceil(fittedBoardSize.width)),
                height: max(620, ceil(fittedBoardSize.height))
            )
            saveViewPNG(
                instrumentsBoard,
                size: instrumentsSize,
                isDark: false,
                to: outRoot.appendingPathComponent("bespoke-pickers-and-menus.png").path
            )

            // 5. 清单单行分类过滤 + 签板与扁平项目列表展示
            let hawListID = defaultStore.lists.first(where: { $0.kind == .tanghulu })?.id
            if let proj2 = defaultStore.createTask(draft: TaskDraft(
                title: "梳理季度重点项目里程碑与交付清单",
                list_id: hawListID,
                priority: 1
            )) {
                _ = defaultStore.createTask(draft: TaskDraft(title: "对齐核心体验设计稿", list_id: hawListID, parent_id: proj2.id))
                _ = defaultStore.createTask(draft: TaskDraft(title: "完成跨平台回归验收", list_id: hawListID, parent_id: proj2.id))
            }
            for u in defaultStore.undoStack { defaultStore.dismissUndo(u.id) }
            defaultStore.desktopStage = .expanded
            defaultStore.primaryTab = .lists
            defaultStore.basketFilter = .fruit(.tanghulu)
            let expandedSize = FloatingStickerPanel.size(for: .expanded)
            saveViewPNG(
                StickerRootView(store: defaultStore)
                    .frame(width: expandedSize.width, height: expandedSize.height),
                size: expandedSize,
                isDark: false,
                to: outRoot.appendingPathComponent("lists-signboard-showcase.png").path
            )

            // 6. Snap-01 零遮挡专项验收快照：368pt 紧凑小窗 · 底部输入框聚焦展开态 + 自然语言分词 + 顶部 Undo Toast 同时在场（先等待飞果落签动画完结，零半空残影）
            defaultStore.desktopStage = .compact
            defaultStore.primaryTab = .today
            defaultStore.basketFilter = .all
            if let firstPending = defaultStore.todayTasks.first(where: { $0.status == .pending }) {
                defaultStore.toggleComplete(firstPending)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.62))
            let compactSize = FloatingStickerPanel.size(for: .compact)
            saveViewPNG(
                StickerRootView(
                    store: defaultStore,
                    forceExpandedCapturePreviewText: "明早 9 点和产品团队对齐方案 @项目 !"
                )
                .frame(width: compactSize.width, height: compactSize.height),
                size: compactSize,
                isDark: false,
                to: outRoot.appendingPathComponent("compact-capture-zero-occlusion.png").path
            )
        }

        NSApp.terminate(nil)
    }

    private func atelierPreviewTile(fruit: FruitKind, store: WorkspaceCoordinator, palette: OrchardPalette) -> some View {
        let tileSize = CGSize(width: 394, height: 438)
        return ZStack {
            XuanGlassCardSurface(
                palette: palette,
                themeStyle: .solarPaper,
                paperOpacity: 0.96,
                cornerRadius: OrchardRadius.l,
                trackHoverRim: false
            )
            FourFruitAtelierContainerView(
                fruit: fruit,
                store: store,
                palette: palette,
                cardSize: tileSize,
                dragSession: StickerDragSession(),
                onSelectTask: { _ in }
            )
            .padding(11)
        }
        .frame(width: tileSize.width, height: tileSize.height)
        .clipShape(RoundedRectangle(cornerRadius: OrchardRadius.l, style: .continuous))
    }

    private func saveViewPNG<V: View>(_ view: V, size: NSSize, isDark: Bool, to path: String) {
        let win = NSWindow(
            contentRect: NSRect(origin: NSPoint(x: -5000, y: -5000), size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.backgroundColor = .clear
        win.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)

        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        win.contentView = hosting
        win.displayIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))
        hosting.layoutSubtreeIfNeeded()

        if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                let outURL = URL(fileURLWithPath: path)
                try? FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? png.write(to: outURL)
            }
        }
        win.orderOut(nil)
    }
}
