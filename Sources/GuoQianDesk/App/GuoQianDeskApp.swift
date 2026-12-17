import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

@main
@MainActor
public final class GuoQianDeskAppDelegate: NSObject, NSApplicationDelegate {
    private var store: WorkspaceCoordinator!
    private var stickerPanel: FloatingStickerPanel!
    private var quickCapturePanel: SpotlightQuickCapturePanel!
    private var menuBarController: MenuBarController!
    private var hotkeyManager: GlobalHotkeyManager!
    private var cancellables = Set<AnyCancellable>()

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

        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "2.1.0"
        let args = CommandLine.arguments

        // 支持构建验收自动化快照模式：`--render-preview <compact.png> <expanded.png> [dark.png]`
        if let idx = args.firstIndex(of: "--render-preview"), idx + 2 < args.count {
            let compactOut = args[idx + 1]
            let expandedOut = args[idx + 2]
            renderPreviewSnapshotsAndExit(compactPath: compactOut, expandedPath: expandedOut, version: version)
            return
        }

        store = WorkspaceCoordinator(appVersion: version)
        stickerPanel = FloatingStickerPanel(store: store)
        quickCapturePanel = SpotlightQuickCapturePanel(store: store)
        menuBarController = MenuBarController(
            store: store,
            stickerPanel: stickerPanel,
            quickCapturePanel: quickCapturePanel
        )
        hotkeyManager = GlobalHotkeyManager(
            initiallyEnabled: store.globalHotkeysEnabled,
            onToggleSticker: { [weak self] in
                self?.stickerPanel.toggleVisibility()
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

        if store.pinMode != .menuBarOnly {
            stickerPanel.orderFrontRegardless()
        }
    }

    private func installStandardMainMenu() {
        let mainMenu = NSMenu()

        // 1. 应用菜单（⌘Q 退出）
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "果签桌面端")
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

        NSApp.mainMenu = mainMenu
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
        RunLoop.current.run(until: Date().addingTimeInterval(0.48))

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
            let cabinetSize = NSSize(width: 392, height: 404)
            let cabinetCard = SeasonalSealCabinetView(
                seals: seals,
                currentTermName: previewStore.almanac?.currentTerm ?? "大雪",
                palette: palette,
                onClose: {}
            )
            .padding(14)
            .frame(width: cabinetSize.width, height: cabinetSize.height)
            .background(
                XuanGlassCardSurface(palette: palette, themeStyle: .solarPaper, paperOpacity: 0.97, cornerRadius: OrchardRadius.l, trackHoverRim: false)
            )
            saveViewPNG(
                cabinetCard,
                size: cabinetSize,
                isDark: false,
                to: args[idx + 5]
            )
        }

        try? FileManager.default.removeItem(at: tempDir)
        NSApp.terminate(nil)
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
