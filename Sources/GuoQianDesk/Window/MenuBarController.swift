import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// macOS 顶部状态栏常驻果签控制器：
/// - 实时绘制手绘迷你竹签山楂矢量图标 + 今日进度（如 `2/5` 或番茄专注倒计时 `24:59`）；
/// - 左键点击弹出与桌面贴纸同源同步的 `NSPopover` 签匣；
/// - 右键点击呼出原生快捷菜单（显隐贴纸、切换桌面壁纸层/悬浮置顶、切换单机/联机、立即同步、退出）。
@MainActor
public final class MenuBarController: NSObject {
    private let store: WorkspaceCoordinator
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private weak var stickerPanel: FloatingStickerPanel?
    private weak var quickCapturePanel: SpotlightQuickCapturePanel?
    private var cancellables = Set<AnyCancellable>()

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
        updatePopoverSize(for: store.cardStage)

        let root = StickerRootView(
            store: store,
            isMenuBarPopover: true,
            onRequestStageResize: { [weak self] next in
                self?.updatePopoverSize(for: next)
            }
        )
        popover.contentViewController = NSHostingController(rootView: root)

        if let btn = statusItem.button {
            btn.image = Self.makeHawthornSkewerIcon()
            btn.imagePosition = .imageLeading
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            btn.target = self
            btn.action = #selector(handleStatusButtonClick(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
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

        refreshStatusTitle()
    }

    private func refreshStatusTitle() {
        statusItem.button?.title = " " + store.menuBarStatusTitle
    }

    private func updatePopoverSize(for stage: WorkspaceCoordinator.CardStage) {
        let effective = (stage == .expanded) ? WorkspaceCoordinator.CardStage.expanded : .compact
        popover.contentSize = FloatingStickerPanel.size(for: effective)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp {
            presentContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    public func togglePopover(_ sender: Any?) {
        guard let btn = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            updatePopoverSize(for: store.cardStage)
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func presentContextMenu() {
        let menu = NSMenu()

        let toggleStickerTitle = (stickerPanel?.isVisible == true) ? "隐藏桌面贴纸 (⌘⇧G)" : "显示桌面贴纸 (⌘⇧G)"
        let itemToggle = NSMenuItem(title: toggleStickerTitle, action: #selector(menuToggleSticker), keyEquivalent: "")
        itemToggle.target = self
        menu.addItem(itemToggle)

        let itemQuick = NSMenuItem(title: "一句话全局速记 (⌘⇧K)", action: #selector(menuOpenQuickCapture), keyEquivalent: "")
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

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggleSticker() {
        stickerPanel?.toggleVisibility()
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
