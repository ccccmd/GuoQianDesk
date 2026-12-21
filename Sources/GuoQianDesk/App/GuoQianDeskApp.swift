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

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.3.1"
        let args = CommandLine.arguments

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

        store = WorkspaceCoordinator(appVersion: version)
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
            stickerPanel.orderFrontRegardless()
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
        let appMenu = NSMenu(title: "果签桌面端")
        let hideItem = NSMenuItem(
            title: "隐藏桌面贴纸",
            action: #selector(handleHideDesktopShortcut),
            keyEquivalent: "h"
        )
        hideItem.target = self
        appMenu.addItem(hideItem)
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: "退出果签桌面端",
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
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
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
            previewStore.toggleFocusZipper(locked: true, taskTitle: "撰写第三章实验与消融分析")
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
                .init(dayYMD: "2026-02-05", count: 3, sampleTitle: "立春开笔立签"),
                .init(dayYMD: "2026-03-21", count: 4, sampleTitle: "春分校准实验基线"),
                .init(dayYMD: "2026-04-05", count: 5, sampleTitle: "清明整理文献札记"),
                .init(dayYMD: "2026-05-22", count: 4, sampleTitle: "小满复盘周度任务"),
                .init(dayYMD: "2026-06-21", count: 6, sampleTitle: "夏至晨间核心推进"),
                .init(dayYMD: "2026-09-23", count: 5, sampleTitle: "秋分归档季度成果"),
                .init(dayYMD: "2026-11-08", count: 4, sampleTitle: "立冬收拢项目长串"),
                .init(dayYMD: "2026-12-08", count: 7, sampleTitle: "大雪温茶撰写第三章"),
                .init(dayYMD: "2026-12-17", count: 3, sampleTitle: "发布果签桌面端 v2.1.0")
            ]
            let seals = SeasonalSealEngine.computeSeals(from: showcaseRecords)
            let palette = OrchardPalette.resolve(.solarPaper)
            let cabinetSize = NSSize(width: 376, height: 372)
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
            previewStore.aiComposerSeedText = "明早9点半组会汇报（梳理核心结论大纲、汇总消融对比图表） 提前15分钟提醒 #科研 !!；下午2点半核对第三章表格 45m，晚上8点有氧慢跑30分钟"
            let composerSize = NSSize(width: 404, height: 508)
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
                    title: "汇报消融实验结论",
                    list_id: hawID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 10, minute: 30, in: tz)),
                    priority: 2,
                    duration_min: 60
                ))
                _ = previewStore.createTask(draft: TaskDraft(
                    title: "精读顶会新论文两篇",
                    list_id: tennisID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y + 0, month: m, day: d, hour: 15, minute: 0, in: tz)),
                    priority: 1,
                    duration_min: 45
                ))
                _ = previewStore.createTask(draft: TaskDraft(
                    title: "回复审稿邮件与报销单",
                    list_id: breadID,
                    plan_at: TimeZoneHelper.formatISO(TimeZoneHelper.instant(year: y, month: m, day: d, hour: 13, minute: 30, in: tz)),
                    priority: 0,
                    duration_min: 30
                ))
            }
            previewStore.undoStack.forEach { previewStore.dismissUndo($0.id) }
            previewStore.calendarDisplayMode = .daylightTimeline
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
            if let sealedProj = atelierStore.createTask(draft: TaskDraft(title: "果签桌面 v2.2 双端交付", list_id: hawID)) {
                _ = atelierStore.createTask(draft: TaskDraft(title: "三时区单元测试全绿", list_id: hawID, parent_id: sealedProj.id))
                _ = atelierStore.createTask(draft: TaskDraft(title: "发布双平台签名安装包", list_id: hawID, parent_id: sealedProj.id))
                atelierStore.toggleComplete(sealedProj)
            }
            if let c1 = atelierStore.createTask(draft: TaskDraft(title: "整理第三章消融实验数据", list_id: hawID)) {
                atelierStore.toggleComplete(c1)
                _ = atelierStore.appendContinuationTask(after: c1, title: "绘制主表与显著性误差线")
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
            let quadGridSize = NSSize(width: 824, height: 916)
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

    private func atelierPreviewTile(fruit: FruitKind, store: WorkspaceCoordinator, palette: OrchardPalette) -> some View {
        let tileSize = CGSize(width: 394, height: 412)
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
