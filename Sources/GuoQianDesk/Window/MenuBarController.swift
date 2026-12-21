import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// macOS 顶部状态栏常驻果签控制器：
/// - 实时绘制手绘迷你竹签山楂矢量图标 + 今日进度（如 `2/5` 或番茄专注倒计时 `24:59`）；
/// - 左键按下（`leftMouseDown`）立即弹出与桌面贴纸同源同步、但独立持有折笺尺寸（`popoverStage`）的 `NSPopover` 签匣；
/// - 右键按下呼出原生快捷菜单（自动先收起已打开的弹窗防遮挡）；在打开系统文件选择器期间临时锁定弹窗防意外消失。
@MainActor
public final class MenuBarController: NSObject, NSPopoverDelegate {
    private let store: WorkspaceCoordinator
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let popoverVisibilityBox = SurfaceVisibilityBox(isSurfaceVisible: false, ownsGlobalSheets: false)
    private weak var stickerPanel: FloatingStickerPanel?
    private weak var quickCapturePanel: SpotlightQuickCapturePanel?
    private var cancellables = Set<AnyCancellable>()
    private nonisolated(unsafe) var beginModalObserver: NSObjectProtocol?
    private nonisolated(unsafe) var endModalObserver: NSObjectProtocol?

    public var isPopoverShown: Bool {
        popover.isShown
    }

    public init(
        store: WorkspaceCoordinator,
        stickerPanel: FloatingStickerPanel,
        quickCapturePanel: SpotlightQuickCapturePanel
    ) {
        self.store = store
        self.stickerPanel = stickerPanel
        self.quickCapturePanel = quickCapturePanel
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        updatePopoverSize(for: store.popoverStage)
        // 空占位：仅当点击菜单栏真正打开弹窗时才挂载 `StickerRootView`，彻底消除后台双视图并发与 `.sheet` 冲突
        popover.contentViewController = NSViewController()

        if let btn = statusItem.button {
            btn.image = Self.makeHawthornSkewerIcon()
            btn.imagePosition = .imageLeading
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            btn.target = self
            btn.action = #selector(handleStatusButtonClick(_:))
            btn.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }

        Publishers.CombineLatest4(
            store.$todayTasks,
            store.$arrivingKeys,
            store.$isFocusLocked,
            store.$focusRemainingSeconds
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.refreshStatusTitle()
        }
        .store(in: &cancellables)

        store.$popoverStage
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] stage in
                self?.updatePopoverSize(for: stage)
            }
            .store(in: &cancellables)

        beginModalObserver = NotificationCenter.default.addObserver(
            forName: .gqBeginModalFilePanel,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.popover.behavior = .applicationDefined
            }
        }

        endModalObserver = NotificationCenter.default.addObserver(
            forName: .gqEndModalFilePanel,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.popover.behavior = .transient
            }
        }

        refreshStatusTitle()
    }

    deinit {
        if let obs = beginModalObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = endModalObserver { NotificationCenter.default.removeObserver(obs) }
    }

    private func refreshStatusTitle() {
        statusItem.button?.title = " " + store.menuBarStatusTitle
    }

    private func updatePopoverSize(for stage: WorkspaceCoordinator.CardStage) {
        let effective = (stage == .expanded) ? WorkspaceCoordinator.CardStage.expanded : .compact
        let raw = FloatingStickerPanel.size(for: effective)
        let maxH = (NSScreen.main?.visibleFrame.height ?? 900) - 28
        popover.contentSize = NSSize(width: raw.width, height: min(raw.height, max(260, maxH)))
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseDown || event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            presentContextMenu(from: sender)
        } else {
            togglePopover(sender)
        }
    }

    public func closePopover(_ sender: Any? = nil) {
        if popover.isShown {
            popover.performClose(sender)
        }
    }

    public func togglePopover(_ sender: Any?) {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            // 智能礼让（Smart Auto-Yield）：若桌面贴纸正在屏幕显示，先让其临时隐去并交出 Sheet 宿主权，绝不出现双窗口并列！
            stickerPanel?.yieldToMenuBarPopover()
            popoverVisibilityBox.isSurfaceVisible = true
            popoverVisibilityBox.ownsGlobalSheets = true

            let root = StickerRootView(
                store: store,
                isMenuBarPopover: true,
                visibilityBox: popoverVisibilityBox,
                onRequestStageResize: { [weak self] next in
                    self?.updatePopoverSize(for: next)
                },
                onRequestClosePopover: { [weak self] in
                    self?.closePopover()
                }
            )
            popover.contentViewController = NSHostingController(rootView: root)
            updatePopoverSize(for: store.popoverStage)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        popoverVisibilityBox.isSurfaceVisible = false
        popoverVisibilityBox.ownsGlobalSheets = false
        // 卸载弹窗承载视图树，令隐藏期间保持 0% 渲染开销并把 Sheet 宿主权与桌面可见态平滑归还给桌面贴纸
        popover.contentViewController = NSViewController()
        stickerPanel?.restoreAfterMenuBarPopover()
    }

    private func presentContextMenu(from button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        }

        let menu = NSMenu()
        let hkToggleHint = store.globalHotkeysEnabled ? " (⌃⌥G)" : ""
        let hkQuickHint = store.globalHotkeysEnabled ? " (⌃⌥K)" : ""

        let toggleStickerTitle = (!store.isDesktopStickerHidden)
            ? "隐藏桌面贴纸\(hkToggleHint)"
            : "显示桌面贴纸\(hkToggleHint)"
        let itemToggle = NSMenuItem(title: toggleStickerTitle, action: #selector(menuToggleSticker), keyEquivalent: "")
        itemToggle.target = self
        menu.addItem(itemToggle)

        let itemQuick = NSMenuItem(title: "一句话全局速记\(hkQuickHint)", action: #selector(menuOpenQuickCapture), keyEquivalent: "")
        itemQuick.target = self
        menu.addItem(itemQuick)

        menu.addItem(.separator())

        for mode in WorkspaceCoordinator.WindowPinMode.allCases {
            let mItem = NSMenuItem(title: "驻留：\(mode.label)", action: #selector(menuSelectPinMode(_:)), keyEquivalent: "")
            mItem.target = self
            mItem.representedObject = mode.rawValue
            mItem.state = (store.pinMode == mode) ? .on : .off
            menu.addItem(mItem)
        }

        menu.addItem(.separator())

        let localItem = NSMenuItem(title: "单机本地存储模式", action: #selector(menuSwitchStandalone), keyEquivalent: "")
        localItem.target = self
        localItem.state = (store.storageMode == .standalone) ? .on : .off
        menu.addItem(localItem)

        if store.authSession != nil {
            let onlineItem = NSMenuItem(title: "联机网络同步模式", action: #selector(menuSwitchOnline), keyEquivalent: "")
            onlineItem.target = self
            onlineItem.state = (store.storageMode == .online) ? .on : .off
            menu.addItem(onlineItem)

            let syncItem = NSMenuItem(title: "立即与果签服务端同步", action: #selector(menuSyncNow), keyEquivalent: "")
            syncItem.target = self
            menu.addItem(syncItem)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出果签桌面端", action: #selector(menuQuitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuToggleSticker() {
        if store.isDesktopStickerHidden {
            stickerPanel?.revealAndActivate()
        } else {
            store.hideDesktopSticker()
        }
    }

    @objc private func menuOpenQuickCapture() {
        quickCapturePanel?.togglePopup()
    }

    @objc private func menuSelectPinMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = WorkspaceCoordinator.WindowPinMode(rawValue: raw) else { return }
        store.pinMode = mode
    }

    @objc private func menuSwitchStandalone() {
        store.switchStorageMode(.standalone)
    }

    @objc private func menuSwitchOnline() {
        store.switchStorageMode(.online)
    }

    @objc private func menuSyncNow() {
        Task { await store.triggerSyncNow() }
    }

    @objc private func menuQuitApp() {
        NSApp.terminate(nil)
    }

    /// 手绘菜单栏竹签双山楂矢量图标（自适应 macOS 亮/暗菜单栏反色 templateImage）
    private static func makeHawthornSkewerIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 17, height: 17), flipped: false) { _ in
            NSColor.labelColor.setStroke()
            NSColor.labelColor.setFill()

            let stick = NSBezierPath()
            stick.lineWidth = 1.6
            stick.lineCapStyle = .round
            stick.move(to: NSPoint(x: 3.0, y: 2.5))
            stick.line(to: NSPoint(x: 14.5, y: 14.5))
            stick.stroke()

            let b1 = NSBezierPath(ovalIn: NSRect(x: 3.6, y: 3.6, width: 5.4, height: 5.4))
            b1.fill()

            let b2 = NSBezierPath(ovalIn: NSRect(x: 8.2, y: 8.2, width: 5.8, height: 5.8))
            b2.fill()

            return true
        }
        img.isTemplate = true
        return img
    }
}
