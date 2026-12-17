import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// 窗口交互抬升与模态文件选择器协调通知（确保壁纸层贴纸在输入中文或弹出二级面板时不丢焦点、菜单栏弹窗在选目录时不意外收起）。
public extension Notification.Name {
    static let gqBeginInteractiveElevation = Notification.Name("com.ccccmd.guoqiandesk.beginElevation")
    static let gqEndInteractiveElevation = Notification.Name("com.ccccmd.guoqiandesk.endElevation")
    static let gqBeginModalFilePanel = Notification.Name("com.ccccmd.guoqiandesk.beginModalFilePanel")
    static let gqEndModalFilePanel = Notification.Name("com.ccccmd.guoqiandesk.endModalFilePanel")
}

/// 无边框透明圆角桌面贴纸 `NSPanel`：
/// - 支持「钉在桌面壁纸层（`kCGDesktopIconWindowLevel + 1`，写代码看文档零遮挡）」与「全局悬浮置顶（`.floating`）」；
/// - 输入框获焦或打开编辑抽屉/设置面板时自动激活应用并临时抬升至 `.floating`，确保中文输入法候选窗与弹层稳定响应；
/// - 支持拖拽靠近屏幕左/右缘自动磁吸记录停靠边，拖至屏幕中部自动归位 `.none`，兼容 13 寸矮屏高度自适应钳制。
@MainActor
public final class FloatingStickerPanel: NSPanel {
    public enum DockSide {
        case none
        case left
        case right
    }

    private let store: WorkspaceCoordinator
    private var cancellables = Set<AnyCancellable>()
    private var dockedSide: DockSide = .right
    private var isAnimatingFrame: Bool = false
    private var interactiveElevationDepth: Int = 0
    private var isTextEditingElevated: Bool = false
    private nonisolated(unsafe) var didMoveObserver: NSObjectProtocol?
    private nonisolated(unsafe) var beginElevObserver: NSObjectProtocol?
    private nonisolated(unsafe) var endElevObserver: NSObjectProtocol?

    public static func size(for stage: WorkspaceCoordinator.CardStage) -> NSSize {
        switch stage {
        case .edgeRibbon:
            return NSSize(width: 26, height: 192)
        case .focusPill:
            return NSSize(width: 186, height: 38)
        case .compact:
            return NSSize(width: 368, height: 364)
        case .expanded:
            return NSSize(width: 404, height: 736)
        }
    }

    public init(store: WorkspaceCoordinator) {
        self.store = store
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rawSize = Self.size(for: store.desktopStage)
        let initialSize = NSSize(
            width: rawSize.width,
            height: min(rawSize.height, max(38, screenFrame.height - 20))
        )
        let initialOrigin = NSPoint(
            x: screenFrame.maxX - initialSize.width - 22,
            y: screenFrame.maxY - initialSize.height - 24
        )

        super.init(
            contentRect: NSRect(origin: initialOrigin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let rootView = StickerRootView(
            store: store,
            isMenuBarPopover: false,
            onRequestStageResize: { [weak self] nextStage in
                self?.morphWindowFrame(to: nextStage)
            },
            onRequestDockEdge: { [weak self] in
                self?.snapToNearestEdgeAndCollapse()
            }
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(origin: .zero, size: initialSize)
        self.contentView = hosting

        applyPinMode(store.pinMode)

        store.$pinMode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                self?.applyPinMode(mode)
            }
            .store(in: &cancellables)

        store.$desktopStage
            .removeDuplicates()
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] stage in
                self?.morphWindowFrame(to: stage)
            }
            .store(in: &cancellables)

        didMoveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkMagneticEdgeSnapAfterDrag()
            }
        }

        beginElevObserver = NotificationCenter.default.addObserver(
            forName: .gqBeginInteractiveElevation,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pushInteractiveElevation()
            }
        }

        endElevObserver = NotificationCenter.default.addObserver(
            forName: .gqEndInteractiveElevation,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.popInteractiveElevation()
            }
        }
    }

    deinit {
        if let obs = didMoveObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = beginElevObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = endElevObserver { NotificationCenter.default.removeObserver(obs) }
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    /// 当贴纸内任意 `TextField` / `SecureField` / `TextEditor` 进入输入焦点时，自动激活应用并临时抬升窗口层级，保障中文输入法候选框与快捷键正常
    public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let ok = super.makeFirstResponder(responder)
        if ok {
            let isEditingText = (responder is NSTextView) || (responder is NSTextField)
            if isEditingText {
                if !isTextEditingElevated {
                    isTextEditingElevated = true
                    refreshEffectiveWindowLevel(activateIfNeeded: true)
                }
            } else if isTextEditingElevated {
                isTextEditingElevated = false
                refreshEffectiveWindowLevel(activateIfNeeded: false)
            }
        }
        return ok
    }

    public override func resignKey() {
        super.resignKey()
        if isTextEditingElevated {
            isTextEditingElevated = false
            refreshEffectiveWindowLevel(activateIfNeeded: false)
        }
    }

    private func pushInteractiveElevation() {
        interactiveElevationDepth += 1
        refreshEffectiveWindowLevel(activateIfNeeded: isVisible)
    }

    private func popInteractiveElevation() {
        interactiveElevationDepth = max(0, interactiveElevationDepth - 1)
        refreshEffectiveWindowLevel(activateIfNeeded: false)
    }

    private func refreshEffectiveWindowLevel(activateIfNeeded: Bool) {
        guard store.pinMode != .menuBarOnly else { return }
        if store.pinMode == .floatingTop || interactiveElevationDepth > 0 || isTextEditingElevated {
            self.level = .floating
            if activateIfNeeded && isVisible {
                NSApp.activate(ignoringOtherApps: true)
                makeKeyAndOrderFront(nil)
            }
        } else {
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            self.level = NSWindow.Level(rawValue: desktopLevel)
        }
    }

    public func applyPinMode(_ mode: WorkspaceCoordinator.WindowPinMode) {
        switch mode {
        case .desktopWallpaper:
            refreshEffectiveWindowLevel(activateIfNeeded: false)
            if !isVisible { orderFrontRegardless() }
        case .floatingTop:
            self.level = .floating
            if !isVisible { orderFrontRegardless() }
        case .menuBarOnly:
            self.orderOut(nil)
        }
    }

    public func toggleVisibility() {
        if isVisible {
            orderOut(nil)
        } else {
            if store.pinMode == .menuBarOnly {
                store.pinMode = .floatingTop
            }
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        }
    }

    public func morphWindowFrame(to stage: WorkspaceCoordinator.CardStage) {
        guard let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let rawSize = Self.size(for: stage)
        // 对 13 寸等矮屏幕自动钳制高度，避免底部沉入 Dock 之下被截断
        let targetSize = NSSize(
            width: rawSize.width,
            height: min(rawSize.height, max(38, visible.height - 20))
        )
        let oldFrame = self.frame
        if abs(oldFrame.width - targetSize.width) < 1 && abs(oldFrame.height - targetSize.height) < 1 && stage != .edgeRibbon {
            return
        }

        var newX: CGFloat
        var newY = oldFrame.maxY - targetSize.height

        if stage == .edgeRibbon {
            let midX = oldFrame.midX
            if midX < visible.midX {
                dockedSide = .left
                newX = visible.minX + 4
            } else {
                dockedSide = .right
                newX = visible.maxX - targetSize.width - 4
            }
            newY = min(visible.maxY - targetSize.height - 20, max(visible.minY + 40, oldFrame.maxY - targetSize.height))
        } else {
            if dockedSide == .left {
                newX = visible.minX + 16
            } else if dockedSide == .right {
                newX = visible.maxX - targetSize.width - 18
            } else {
                // 自由停放在屏幕中间时，以卡片中心/上沿锚定原地展开或收拢
                newX = oldFrame.midX - targetSize.width / 2
            }
            newX = min(visible.maxX - targetSize.width - 10, max(visible.minX + 10, newX))
            newY = min(visible.maxY - targetSize.height - 10, max(visible.minY + 12, newY))
        }

        let targetFrame = NSRect(origin: NSPoint(x: newX, y: newY), size: targetSize)
        isAnimatingFrame = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.20, 0.88, 0.24, 1.0)
            self.animator().setFrame(targetFrame, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                self?.isAnimatingFrame = false
            }
        }
    }

    public func snapToNearestEdgeAndCollapse() {
        guard let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        dockedSide = (frame.midX < visible.midX) ? .left : .right
    }

    private func checkMagneticEdgeSnapAfterDrag() {
        guard !isAnimatingFrame, store.desktopStage != .edgeRibbon,
              let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let snapThreshold: CGFloat = 28
        if frame.minX - visible.minX <= snapThreshold {
            dockedSide = .left
        } else if visible.maxX - frame.maxX <= snapThreshold {
            dockedSide = .right
        } else {
            dockedSide = .none
        }
    }
}

/// 全局快捷键（`⌃⌥K`）呼出的当前鼠标所在屏幕中央独立「寻签令 · 双栖搜签与速记面板」（记完回车或按 `Esc` 立即隐去）。
@MainActor
public final class SpotlightQuickCapturePanel: NSPanel {
    private let store: WorkspaceCoordinator

    public init(store: WorkspaceCoordinator) {
        self.store = store
        let size = NSSize(width: 452, height: 288)
        let screen = Self.activeCursorScreenVisibleFrame()
        let origin = NSPoint(
            x: screen.midX - size.width / 2,
            y: screen.minY + screen.height * 0.56
        )
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.level = .statusBar
        self.hidesOnDeactivate = true
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        rebuildContent()
    }

    public override var canBecomeKey: Bool { true }

    /// 支持按 `Esc`（`cancelOperation:`）随时收起速记弹窗
    public override func cancelOperation(_ sender: Any?) {
        orderOut(nil)
    }

    public override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape
            orderOut(nil)
            return
        }
        super.keyDown(with: event)
    }

    private static func activeCursorScreenVisibleFrame() -> NSRect {
        let mouseLoc = NSEvent.mouseLocation
        if let hit = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) {
            return hit.visibleFrame
        }
        return NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    }

    public func togglePopup() {
        if isVisible {
            orderOut(nil)
        } else {
            rebuildContent()
            let screen = Self.activeCursorScreenVisibleFrame()
            let origin = NSPoint(x: screen.midX - frame.width / 2, y: screen.minY + screen.height * 0.64)
            setFrameOrigin(origin)
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        }
    }

    private func rebuildContent() {
        let palette = OrchardPalette.resolve(store.themeStyle)
        let view = CommandPaletteOverlayView(
            store: store,
            palette: palette,
            onOpenSealCabinet: { [weak self] in
                self?.orderOut(nil)
            },
            onOpenDayPoster: { [weak self] in
                self?.orderOut(nil)
            },
            onSelectTask: { [weak self] tapped in
                guard let self = self else { return }
                if let ymd = TimeZoneHelper.ymd(of: tapped.effectiveISO, in: self.store.activeTimeZone) {
                    self.store.selectDay(ymd)
                }
                self.orderOut(nil)
            },
            onClose: { [weak self] in
                self?.orderOut(nil)
            }
        )
        .frame(width: 452, height: 288)

        self.contentView = NSHostingView(rootView: view)
    }
}
