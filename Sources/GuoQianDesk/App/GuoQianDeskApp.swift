import AppKit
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

    public static func main() {
        let app = NSApplication.shared
        let delegate = GuoQianDeskAppDelegate()
        app.delegate = delegate
        // 菜单栏 + 桌面悬浮贴纸原生形态：不污染 Dock 与 Cmd+Tab
        app.setActivationPolicy(.accessory)
        app.run()
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
        let args = CommandLine.arguments

        // 支持构建验收自动化快照模式：`--render-preview <compact.png> <expanded.png>`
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
            onToggleSticker: { [weak self] in
                self?.stickerPanel.toggleVisibility()
            },
            onQuickCapture: { [weak self] in
                self?.quickCapturePanel.togglePopup()
            }
        )

        if store.pinMode != .menuBarOnly {
            stickerPanel.orderFrontRegardless()
        }
    }

    private func renderPreviewSnapshotsAndExit(compactPath: String, expandedPath: String, version: String) {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("gq-preview-\(UUID().uuidString)")
        let previewStore = WorkspaceCoordinator(
            appSupportRoot: tempDir,
            defaults: UserDefaults(suiteName: "com.ccccmd.guoqiandesk.preview") ?? .standard,
            appVersion: version
        )
        previewStore.themeStyle = .solarPaper
        // 点亮其中一项以展示竹签亮果与橡皮擦抹净条
        if let breadTask = previewStore.todayTasks.first(where: { $0.fruitKind == .bread }) {
            previewStore.toggleComplete(breadTask)
            previewStore.dismissUndo(previewStore.undoStack.first?.id ?? "")
        }
        RunLoop.current.run(until: Date().addingTimeInterval(0.48))

        // 1. 紧凑贴纸渲染
        previewStore.cardStage = .compact
        let compactSize = FloatingStickerPanel.size(for: .compact)
        saveViewPNG(
            StickerRootView(store: previewStore).frame(width: compactSize.width, height: compactSize.height),
            size: compactSize,
            isDark: false,
            to: compactPath
        )

        // 2. 展卷全览笺渲染（含拉链专注舱、6×7 节气月历、四果磨砂果袋、任务流与橡皮擦抹净条）
        previewStore.cardStage = .expanded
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
