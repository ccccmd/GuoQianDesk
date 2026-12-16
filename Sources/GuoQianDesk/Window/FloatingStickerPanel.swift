import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// 无边框透明圆角桌面贴纸 `NSPanel`：
/// - 支持「钉在桌面壁纸层（`kCGDesktopIconWindowLevel + 1`，写代码看文档零遮挡）」与「全局悬浮置顶（`.floating`）」；
/// - 支持拖拽靠近屏幕左/右缘 `42pt` 自动磁吸贴边，并平滑变形为 `26pt` 宽竹签呼吸感应条；
/// - 附带全局快捷键呼出的屏幕中央独立「一句话速记胶囊窗」。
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

    public static func size(for stage: WorkspaceCoordinator.CardStage) -> NSSize {
        switch stage {
        case .edgeRibbon:
            return NSSize(width: 26, height: 192)
        case .compact:
            return NSSize(width: 368, height: 364)
        case .expanded:
            return NSSize(width: 404, height: 736)
        }
    }

    public init(store: WorkspaceCoordinator) {
        self.store = store
        let initialSize = Self.size(for: store.cardStage)
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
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

        NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkMagneticEdgeSnapAfterDrag()
            }
        }
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public func applyPinMode(_ mode: WorkspaceCoordinator.WindowPinMode) {
        switch mode {
        case .desktopWallpaper:
            let desktopLevel = Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
            self.level = NSWindow.Level(rawValue: desktopLevel)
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
            makeKeyAndOrderFront(nil)
        }
    }

    public func morphWindowFrame(to stage: WorkspaceCoordinator.CardStage) {
        guard let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let targetSize = Self.size(for: stage)
        let oldFrame = self.frame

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
            if dockedSide == .left || abs(oldFrame.minX - visible.minX) < 40 {
                newX = visible.minX + 16
            } else if dockedSide == .right || abs(visible.maxX - oldFrame.maxX) < 40 {
                newX = visible.maxX - targetSize.width - 18
            } else {
                newX = oldFrame.maxX - targetSize.width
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
        guard !isAnimatingFrame, store.cardStage != .edgeRibbon,
              let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let snapThreshold: CGFloat = 22
        if frame.minX - visible.minX < snapThreshold && frame.minX > visible.minX + 2 {
            dockedSide = .left
        } else if visible.maxX - frame.maxX < snapThreshold && frame.maxX < visible.maxX - 2 {
            dockedSide = .right
        }
    }
}

/// 全局快捷键呼出的屏幕中央独立「一句话灵动速记胶囊窗」（记完回车自动隐去，不打断当前全屏编码心流）。
@MainActor
public final class SpotlightQuickCapturePanel: NSPanel {
    private let store: WorkspaceCoordinator

    public init(store: WorkspaceCoordinator) {
        self.store = store
        let size = NSSize(width: 440, height: 84)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(
            x: screen.midX - size.width / 2,
            y: screen.minY + screen.height * 0.64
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

    public func togglePopup() {
        if isVisible {
            orderOut(nil)
        } else {
            rebuildContent()
            if let screen = NSScreen.main?.visibleFrame {
                let origin = NSPoint(x: screen.midX - frame.width / 2, y: screen.minY + screen.height * 0.64)
                setFrameOrigin(origin)
            }
            NSApp.activate(ignoringOtherApps: true)
            makeKeyAndOrderFront(nil)
        }
    }

    private func rebuildContent() {
        let palette = OrchardPalette.resolve(store.themeStyle)
        let view = ZStack {
            XuanGlassCardSurface(
                palette: palette,
                themeStyle: store.themeStyle,
                paperOpacity: 0.94,
                cornerRadius: 14
            )
            QuickCaptureBarView(
                lists: store.lists,
                tags: store.tags,
                timeZone: store.activeTimeZone,
                palette: palette,
                autoFocus: true
            ) { [weak self] raw in
                self?.store.quickAdd(rawInput: raw)
                self?.orderOut(nil)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(width: 440, height: 84)

        self.contentView = NSHostingView(rootView: view)
    }
}
