import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// macOS 顶部状态栏常驻果签控制器：
/// - 实时绘制手绘迷你竹签山楂矢量图标 + 今日进度（如 `2/5` 或番茄专注倒计时 `24:59`）；
/// - 左键按下（`leftMouseDown`）立即弹出与桌面贴纸同源同步、独立持有折笺尺寸（`popoverStage`）的 `NSPopover` 签匣；
/// - 右键按下呼出全定制宋韵「状态栏快控匣」（`OrchardMenuBarQuickPopoverView`，彻底根除原生冷灰 `NSMenu`）。
@MainActor
public final class MenuBarController: NSObject, NSPopoverDelegate {
    private let store: WorkspaceCoordinator
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let quickControlPopover: NSPopover
    private let popoverVisibilityBox = SurfaceVisibilityBox(isSurfaceVisible: false, ownsGlobalSheets: false)
    private var cachedMainHostingController: NSHostingController<StickerRootView>?
    private weak var stickerPanel: FloatingStickerPanel?
    private weak var quickCapturePanel: SpotlightQuickCapturePanel?
    private var cancellables = Set<AnyCancellable>()
    private nonisolated(unsafe) var beginModalObserver: NSObjectProtocol?
    private nonisolated(unsafe) var endModalObserver: NSObjectProtocol?

    public var isPopoverShown: Bool {
        popover.isShown || quickControlPopover.isShown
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
        self.quickControlPopover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        updatePopoverSize(for: store.popoverStage)
        popover.contentViewController = NSViewController()

        quickControlPopover.behavior = .transient
        quickControlPopover.animates = true
        quickControlPopover.delegate = self
        quickControlPopover.contentViewController = NSViewController()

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
            store.focusSession.$remainingSeconds
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _, _, _ in
            self?.refreshStatusTitle()
        }
        .store(in: &cancellables)

        store.$popoverStage
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] stage in
                self?.updatePopoverSize(for: stage, animated: true)
            }
            .store(in: &cancellables)

        store.$themeStyle
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] style in
                guard let self else { return }
                let app = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
                self.popover.appearance = app
                self.quickControlPopover.appearance = app
                self.tintPopoverWindow(self.popover, style: style)
                self.tintPopoverWindow(self.quickControlPopover, style: style)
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

    private func updatePopoverSize(for stage: WorkspaceCoordinator.CardStage, animated: Bool = false) {
        let effective = (stage == .expanded) ? WorkspaceCoordinator.CardStage.expanded : .compact
        let raw = FloatingStickerPanel.size(for: effective)
        let maxH = (NSScreen.main?.visibleFrame.height ?? 900) - 28
        let nextSize = NSSize(width: raw.width, height: min(raw.height, max(260, maxH)))
        guard abs(popover.contentSize.width - nextSize.width) >= 1 ||
              abs(popover.contentSize.height - nextSize.height) >= 1 else { return }

        if animated && popover.isShown && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.23
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                self.popover.contentSize = nextSize
            }
        } else {
            popover.contentSize = nextSize
        }
    }

    private func tintPopoverWindow(_ target: NSPopover, style: WorkspaceCoordinator.ThemeStyle) {
        guard let win = target.contentViewController?.view.window else { return }
        let pal = OrchardPalette.resolve(style)
        win.appearance = NSAppearance(named: pal.isDark ? .darkAqua : .aqua)
        win.backgroundColor = NSColor(pal.bg)
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseDown || event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            toggleQuickControlPopover(from: sender)
        } else {
            togglePopover(sender)
        }
    }

    public func closePopover(_ sender: Any? = nil) {
        if popover.isShown {
            popover.performClose(sender)
        }
        if quickControlPopover.isShown {
            quickControlPopover.performClose(sender)
        }
    }

    public func togglePopover(_ sender: Any?) {
        guard let btn = statusItem.button else { return }
        if quickControlPopover.isShown {
            quickControlPopover.performClose(sender)
        }
        if popover.isShown {
            popover.performClose(sender)
        } else if let panel = stickerPanel, panel.hasActiveModalOrSheet {
            panel.revealAndActivate()
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            stickerPanel?.yieldToMenuBarPopover()
            popoverVisibilityBox.isSurfaceVisible = true
            popoverVisibilityBox.ownsGlobalSheets = true

            if cachedMainHostingController == nil {
                let root = StickerRootView(
                    store: store,
                    isMenuBarPopover: true,
                    visibilityBox: popoverVisibilityBox,
                    onRequestStageResize: { [weak self] next in
                        self?.updatePopoverSize(for: next, animated: true)
                    },
                    onRequestClosePopover: { [weak self] in
                        self?.closePopover()
                    }
                )
                let hc = NSHostingController(rootView: root)
                hc.sizingOptions = []
                cachedMainHostingController = hc
            }
            popover.appearance = NSAppearance(named: store.themeStyle.isDark ? .darkAqua : .aqua)
            if popover.contentViewController !== cachedMainHostingController, let hc = cachedMainHostingController {
                popover.contentViewController = hc
            }
            updatePopoverSize(for: store.popoverStage, animated: false)
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            tintPopoverWindow(popover, style: store.themeStyle)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func toggleQuickControlPopover(from button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        }
        if quickControlPopover.isShown {
            quickControlPopover.performClose(nil)
            return
        }

        let quickView = OrchardMenuBarQuickPopoverView(
            store: store,
            onDismiss: { [weak self] in
                self?.quickControlPopover.performClose(nil)
            },
            onToggleSticker: { [weak self] in
                self?.menuToggleSticker()
            },
            onOpenQuickCapture: { [weak self] in
                self?.quickCapturePanel?.togglePopup()
            },
            onReplayBirthdayGift: { [weak self] in
                guard let self else { return }
                self.store.showDesktopSticker()
                self.store.replayBirthdayOpeningCeremony()
                self.stickerPanel?.revealAndActivate()
            },
            onOpenSettings: { [weak self] in
                self?.menuOpenSettings()
            },
            onQuitApp: {
                NSApp.terminate(nil)
            }
        )

        quickControlPopover.appearance = NSAppearance(named: store.themeStyle.isDark ? .darkAqua : .aqua)
        quickControlPopover.contentViewController = NSHostingController(rootView: quickView)
        NSApp.activate(ignoringOtherApps: true)
        quickControlPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        tintPopoverWindow(quickControlPopover, style: store.themeStyle)
        quickControlPopover.contentViewController?.view.window?.makeKey()
    }

    public func popoverDidShow(_ notification: Notification) {
        if let shown = notification.object as? NSPopover {
            tintPopoverWindow(shown, style: store.themeStyle)
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover, closed === quickControlPopover {
            quickControlPopover.contentViewController = NSViewController()
            return
        }
        popoverVisibilityBox.isSurfaceVisible = false
        popoverVisibilityBox.ownsGlobalSheets = false
        popoverVisibilityBox.clearInteractiveHovers()
        stickerPanel?.restoreAfterMenuBarPopover()
    }

    private func menuToggleSticker() {
        if store.isDesktopStickerHidden {
            stickerPanel?.revealAndActivate()
        } else {
            store.hideDesktopSticker()
        }
    }

    private func menuOpenSettings() {
        if store.isDesktopStickerHidden {
            store.showDesktopSticker()
        }
        stickerPanel?.revealAndActivate()
        NotificationCenter.default.post(name: .gqPresentSurfaceSheet, object: "settings")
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
