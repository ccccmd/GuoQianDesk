import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// 支持首次非激活点击直通（`acceptsFirstMouse`）的 `NSHostingView`，确保从其他窗口单击底部输入框一次即可获得焦点与输入法响应。
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

public enum SurfaceSheetRequest: String, Sendable {
    case settings
    case sealCabinet
    case dayPoster
}

/// 窗口交互抬升与模态文件选择器协调通知（确保壁纸层贴纸在输入中文或弹出二级面板时不丢焦点、菜单栏弹窗在选目录时不意外收起）。
public extension Notification.Name {
    static let gqBeginInteractiveElevation = Notification.Name("com.ccccmd.guoqiandesk.beginElevation")
    static let gqEndInteractiveElevation = Notification.Name("com.ccccmd.guoqiandesk.endElevation")
    static let gqBeginModalFilePanel = Notification.Name("com.ccccmd.guoqiandesk.beginModalFilePanel")
    static let gqEndModalFilePanel = Notification.Name("com.ccccmd.guoqiandesk.endModalFilePanel")
    static let gqPresentSurfaceSheet = Notification.Name("com.ccccmd.guoqiandesk.presentSurfaceSheet")
}

/// 追踪桌面贴纸或菜单栏表面当前是否处于屏幕可见态与 Sheet 宿主权限，以暂停后台隐藏态的 24fps 氛围渲染并根绝双窗口同时抢占 `.sheet`。
@MainActor
public final class SurfaceVisibilityBox: ObservableObject {
    @Published public var isSurfaceVisible: Bool
    @Published public var ownsGlobalSheets: Bool
    @Published public var isWindowUnoccluded: Bool = true
    @Published public var isScreenAwake: Bool = true
    @Published public var isLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    /// 当鼠标悬停在顶栏/竹签区内的可点击按钮或印章上时置为 >0，阻止窗口拖拽拦截点击手势
    public var interactiveHoverDepth: Int = 0
    /// 顶栏灵动岛悬浮卡等全卡浮层开启时置为 true，防止底层窗口拖拽误劫持
    public var isTopOverlayOpen: Bool = false

    public init(isSurfaceVisible: Bool, ownsGlobalSheets: Bool) {
        self.isSurfaceVisible = isSurfaceVisible
        self.ownsGlobalSheets = ownsGlobalSheets
    }

    /// 零瓦特待机总门禁：仅当表面可见、未被全屏窗口遮挡、屏幕亮起且未开系统低电量模式时允许持续帧循环
    public var canRunContinuousAnimation: Bool {
        isSurfaceVisible && isWindowUnoccluded && isScreenAwake && !isLowPowerMode
    }

    public func updateInteractiveHover(_ hovering: Bool) {
        interactiveHoverDepth = max(0, interactiveHoverDepth + (hovering ? 1 : -1))
    }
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
    private let visibilityBox: SurfaceVisibilityBox
    private var cancellables = Set<AnyCancellable>()
    private var dockedSide: DockSide = .right
    private var isAnimatingFrame: Bool = false
    private var interactiveElevationDepth: Int = 0
    private var isTextEditingElevated: Bool = false
    /// 当顶部菜单栏 `NSPopover` 打开时，若桌面贴纸原本可见则自动临时礼让隐去，待菜单栏弹窗收起后平滑归位，彻底杜绝屏幕上同时出现两个一模一样的果签界面！
    public private(set) var isYieldedToMenuBarPopover: Bool = false
    private var windowDragStartScreenPt: NSPoint?
    private var windowDragStartOrigin: NSPoint?
    private var isActivelyDraggingWindow: Bool = false
    private var savedCompactOriginBeforeExpand: NSPoint?
    private var lastKnownStage: WorkspaceCoordinator.CardStage
    private nonisolated(unsafe) var didMoveObserver: NSObjectProtocol?
    private nonisolated(unsafe) var beginElevObserver: NSObjectProtocol?
    private nonisolated(unsafe) var endElevObserver: NSObjectProtocol?
    private nonisolated(unsafe) var occlusionObserver: NSObjectProtocol?
    private nonisolated(unsafe) var screenSleepObserver: NSObjectProtocol?
    private nonisolated(unsafe) var screenWakeObserver: NSObjectProtocol?
    private nonisolated(unsafe) var powerModeObserver: NSObjectProtocol?

    /// 当前桌面面板是否正承载活跃的模态 Sheet 或草稿输入层（菜单栏点击时优先唤醒现有草稿，绝不强拆丢失）
    public var hasActiveModalOrSheet: Bool {
        guard isVisible && !isYieldedToMenuBarPopover else { return false }
        if !sheets.isEmpty { return true }
        return store.isAiComposerOpen
            || store.isDailyPlanSheetOpen
            || store.isDailyReviewSheetOpen
            || store.isCountdownCabinetOpen
            || store.isTrashSheetOpen
            || store.isBirthdayCeremonyPresented
    }

    public static func size(for stage: WorkspaceCoordinator.CardStage) -> NSSize {
        switch stage {
        case .edgeRibbon:
            return NSSize(width: 26, height: 192)
        case .focusPill:
            return NSSize(width: 186, height: 38)
        case .compact:
            return NSSize(width: 368, height: 384)
        case .expanded:
            return NSSize(width: 404, height: 576)
        }
    }

    public init(store: WorkspaceCoordinator) {
        self.store = store
        self.lastKnownStage = store.desktopStage
        let initiallyVisible = (store.pinMode != .menuBarOnly)
        self.visibilityBox = SurfaceVisibilityBox(isSurfaceVisible: initiallyVisible, ownsGlobalSheets: initiallyVisible)
        self.dockedSide = (store.dockedEdgeRaw == "left") ? .left : .right

        let defaultScreenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let rawSize = Self.size(for: store.desktopStage)
        let initialSize = NSSize(
            width: rawSize.width,
            height: min(rawSize.height, max(38, defaultScreenFrame.height - 20))
        )
        let initialOrigin: NSPoint
        if let saved = store.savedWindowOrigin {
            let candidate = NSPoint(x: saved.x, y: saved.y)
            let targetScreen = NSScreen.screens.first(where: {
                $0.visibleFrame.intersects(NSRect(origin: candidate, size: initialSize))
            })?.visibleFrame ?? defaultScreenFrame
            if store.desktopStage == .edgeRibbon {
                let x = (store.dockedEdgeRaw == "left")
                    ? (targetScreen.minX + 4)
                    : (targetScreen.maxX - initialSize.width - 4)
                let y = min(targetScreen.maxY - initialSize.height - 16, max(targetScreen.minY + 24, candidate.y))
                initialOrigin = NSPoint(x: x, y: y)
            } else {
                let clampedX = min(targetScreen.maxX - initialSize.width - 8, max(targetScreen.minX + 8, candidate.x))
                let clampedY = min(targetScreen.maxY - initialSize.height - 8, max(targetScreen.minY + 8, candidate.y))
                initialOrigin = NSPoint(x: clampedX, y: clampedY)
            }
        } else if store.desktopStage == .edgeRibbon {
            let x = (store.dockedEdgeRaw == "left")
                ? (defaultScreenFrame.minX + 4)
                : (defaultScreenFrame.maxX - initialSize.width - 4)
            initialOrigin = NSPoint(x: x, y: defaultScreenFrame.midY - initialSize.height / 2)
        } else {
            initialOrigin = NSPoint(
                x: defaultScreenFrame.maxX - initialSize.width - 22,
                y: defaultScreenFrame.maxY - initialSize.height - 24
            )
        }

        super.init(
            contentRect: NSRect(origin: initialOrigin, size: initialSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        // 禁用全窗口背景劫持拖拽，改为仅在顶栏/竹签带/浮囊/贴边条响应拖拽，彻底保护拉链、橡皮擦、清酸扑克与任务拖拽手势！
        self.isMovableByWindowBackground = false
        self.hidesOnDeactivate = false
        self.isReleasedWhenClosed = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let rootView = StickerRootView(
            store: store,
            isMenuBarPopover: false,
            visibilityBox: visibilityBox,
            onRequestStageResize: { [weak self] nextStage in
                self?.morphWindowFrame(to: nextStage)
            },
            onRequestDockEdge: { [weak self] in
                self?.snapToNearestEdgeAndCollapse()
            }
        )
        let hosting = FirstMouseHostingView(rootView: rootView)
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

        self.appearance = NSAppearance(named: store.themeStyle.isDark ? .darkAqua : .aqua)
        store.$themeStyle
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] style in
                self?.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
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

        // 零瓦特后台待机：实时追踪窗口遮挡（如被全屏 IDE/浏览器遮盖）、显示器休眠与系统低电量模式
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let visibleNow = self.occlusionState.contains(.visible)
                if self.visibilityBox.isWindowUnoccluded != visibleNow {
                    self.visibilityBox.isWindowUnoccluded = visibleNow
                }
            }
        }

        screenSleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.visibilityBox.isScreenAwake = false
            }
        }

        screenWakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.visibilityBox.isScreenAwake = true
            }
        }

        powerModeObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.visibilityBox.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }

    deinit {
        if let obs = didMoveObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = beginElevObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = endElevObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = occlusionObserver { NotificationCenter.default.removeObserver(obs) }
        if let obs = screenSleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
        if let obs = screenWakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
        if let obs = powerModeObserver { NotificationCenter.default.removeObserver(obs) }
    }

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    /// 精细化窗口拖拽分流：仅在卡片顶部 82pt（台历头 + 竹签进度区）、外侧 8pt 纸缘、`focusPill` 胶囊或 `edgeRibbon` 贴边条内且拖拽位移 ≥ 4pt 时移动窗口，
    /// 卡片中下部的拉链、橡皮擦、清酸扑克、四象限拖卡与十二时辰拉伸手势 100% 归还给 SwiftUI！
    public override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            isActivelyDraggingWindow = false
            if canBeginWindowDrag(at: event.locationInWindow) {
                windowDragStartScreenPt = NSEvent.mouseLocation
                windowDragStartOrigin = self.frame.origin
            } else {
                windowDragStartScreenPt = nil
                windowDragStartOrigin = nil
            }
            super.sendEvent(event)

        case .leftMouseDragged:
            if let startPt = windowDragStartScreenPt, let startOrigin = windowDragStartOrigin {
                let curScreen = NSEvent.mouseLocation
                let dx = curScreen.x - startPt.x
                let dy = curScreen.y - startPt.y
                if isActivelyDraggingWindow || hypot(dx, dy) >= 4.0 {
                    isActivelyDraggingWindow = true
                    var nextOrigin = NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
                    if store.desktopStage == .edgeRibbon, let screen = self.screen ?? NSScreen.main {
                        let vis = screen.visibleFrame
                        if curScreen.x < vis.midX {
                            dockedSide = .left
                            store.dockedEdgeRaw = "left"
                            nextOrigin.x = vis.minX + 4
                        } else {
                            dockedSide = .right
                            store.dockedEdgeRaw = "right"
                            nextOrigin.x = vis.maxX - self.frame.width - 4
                        }
                        nextOrigin.y = min(vis.maxY - self.frame.height - 16, max(vis.minY + 24, nextOrigin.y))
                    }
                    self.setFrameOrigin(nextOrigin)
                    return
                }
            }
            super.sendEvent(event)

        case .leftMouseUp:
            let wasDragging = isActivelyDraggingWindow
            windowDragStartScreenPt = nil
            windowDragStartOrigin = nil
            isActivelyDraggingWindow = false
            if wasDragging {
                savedCompactOriginBeforeExpand = nil
                checkMagneticEdgeSnapAfterDrag()
                store.saveWindowOrigin(x: self.frame.origin.x, y: self.frame.origin.y)
            }
            super.sendEvent(event)

        default:
            super.sendEvent(event)
        }
    }

    private func canBeginWindowDrag(at locInWindow: NSPoint) -> Bool {
        guard self.sheets.isEmpty else { return false }
        guard visibilityBox.interactiveHoverDepth == 0 else { return false }
        if let hitView = self.contentView?.hitTest(locInWindow),
           (hitView is NSControl || hitView is NSTextView) {
            return false
        }
        if visibilityBox.isTopOverlayOpen || store.isBirthdayCeremonyPresented || store.isCommandPaletteOpen || store.isOverdueTriageOpen || store.isIncenseCurtainOpen || store.activeSealCeremonyTitle != nil {
            return locInWindow.y >= self.frame.height - 38
        }
        switch store.desktopStage {
        case .focusPill, .edgeRibbon:
            return true
        case .compact, .expanded:
            let inTopHeaderBlank = locInWindow.y >= self.frame.height - 38
            let inOuterMargin = locInWindow.x <= 8 || locInWindow.x >= self.frame.width - 8
            return inTopHeaderBlank || inOuterMargin
        }
    }

    /// 当贴纸内任意 `TextField` / `SecureField` / `TextEditor` 进入输入焦点时，自动激活应用并临时抬升窗口层级；
    /// 保持 Key Window 期间点击面板内快捷胶囊或「添加」按钮绝不提前降回壁纸层，统一在 `resignKey()` 时安全恢复。
    public override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let isEditingText = (responder is NSTextView) || (responder is NSTextField)
        if isEditingText && !isTextEditingElevated {
            isTextEditingElevated = true
            refreshEffectiveWindowLevel(activateIfNeeded: true)
        }
        return super.makeFirstResponder(responder)
    }

    public override func resignKey() {
        super.resignKey()
        if isTextEditingElevated && self.sheets.isEmpty && (self.childWindows?.isEmpty ?? true) {
            isTextEditingElevated = false
            refreshEffectiveWindowLevel(activateIfNeeded: false)
        }
    }

    private func pushInteractiveElevation() {
        guard visibilityBox.ownsGlobalSheets && !isYieldedToMenuBarPopover else { return }
        interactiveElevationDepth += 1
        refreshEffectiveWindowLevel(activateIfNeeded: isVisible)
    }

    private func popInteractiveElevation() {
        guard interactiveElevationDepth > 0 else { return }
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
            if !isYieldedToMenuBarPopover {
                if !isVisible { orderFrontRegardless() }
                visibilityBox.isSurfaceVisible = true
                visibilityBox.ownsGlobalSheets = true
            }
        case .floatingTop:
            self.level = .floating
            if !isYieldedToMenuBarPopover {
                if !isVisible { orderFrontRegardless() }
                visibilityBox.isSurfaceVisible = true
                visibilityBox.ownsGlobalSheets = true
            }
        case .menuBarOnly:
            visibilityBox.isSurfaceVisible = false
            visibilityBox.ownsGlobalSheets = false
            self.orderOut(nil)
        }
    }

    /// 顶部菜单栏 `NSPopover` 打开前调用：桌面贴纸 120ms 柔和淡隐礼让并让出 Sheet 宿主权，防止同屏双胞胎窗口与双 `.sheet` 冲突
    public func yieldToMenuBarPopover() {
        isYieldedToMenuBarPopover = true
        interactiveElevationDepth = 0
        isTextEditingElevated = false
        visibilityBox.isSurfaceVisible = false
        visibilityBox.ownsGlobalSheets = false
        if isVisible {
            if !self.sheets.isEmpty {
                for sh in self.sheets {
                    self.endSheet(sh)
                }
            }
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                orderOut(nil)
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.12
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.animator().alphaValue = 0.0
                } completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self = self, self.isYieldedToMenuBarPopover else { return }
                        self.orderOut(nil)
                        self.alphaValue = 1.0
                    }
                }
            }
        }
    }

    /// 顶部菜单栏 `NSPopover` 关闭后调用：若用户未将贴纸设为隐藏（`menuBarOnly`），在原桌面位置 140ms 柔和淡入恢复
    public func restoreAfterMenuBarPopover() {
        guard isYieldedToMenuBarPopover else { return }
        isYieldedToMenuBarPopover = false
        if store.pinMode != .menuBarOnly {
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                self.alphaValue = 0.0
            }
            applyPinMode(store.pinMode)
            if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.14
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.animator().alphaValue = 1.0
                }
            } else {
                self.alphaValue = 1.0
            }
        }
    }

    public func revealAndActivate() {
        isYieldedToMenuBarPopover = false
        if store.pinMode == .menuBarOnly {
            store.showDesktopSticker()
        }
        applyPinMode(store.pinMode)
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
    }

    public func toggleVisibility() {
        if isVisible && store.pinMode != .menuBarOnly {
            store.hideDesktopSticker()
        } else {
            revealAndActivate()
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
        if lastKnownStage == .compact && stage == .expanded {
            savedCompactOriginBeforeExpand = oldFrame.origin
        }
        lastKnownStage = stage

        if abs(oldFrame.width - targetSize.width) < 1 && abs(oldFrame.height - targetSize.height) < 1 && stage != .edgeRibbon {
            return
        }

        var newX: CGFloat
        var newY = oldFrame.maxY - targetSize.height

        if stage == .compact, let savedCompact = savedCompactOriginBeforeExpand {
            savedCompactOriginBeforeExpand = nil
            newX = min(visible.maxX - targetSize.width - 10, max(visible.minX + 10, savedCompact.x))
            newY = min(visible.maxY - targetSize.height - 10, max(visible.minY + 12, savedCompact.y))
        } else if stage == .edgeRibbon {
            let midX = oldFrame.midX
            if midX < visible.midX {
                dockedSide = .left
                store.dockedEdgeRaw = "left"
                newX = visible.minX + 4
            } else {
                dockedSide = .right
                store.dockedEdgeRaw = "right"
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
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            self.setFrame(targetFrame, display: true)
            self.store.saveWindowOrigin(x: targetFrame.origin.x, y: targetFrame.origin.y)
            return
        }
        isAnimatingFrame = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            self.animator().setFrame(targetFrame, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                self.isAnimatingFrame = false
                self.store.saveWindowOrigin(x: self.frame.origin.x, y: self.frame.origin.y)
            }
        }
    }

    public func snapToNearestEdgeAndCollapse() {
        guard let screen = self.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        dockedSide = (frame.midX < visible.midX) ? .left : .right
        store.dockedEdgeRaw = (dockedSide == .left) ? "left" : "right"
    }

    private func checkMagneticEdgeSnapAfterDrag() {
        guard !isAnimatingFrame,
              let screen = self.screen ?? NSScreen.main else { return }
        if store.desktopStage != .edgeRibbon {
            let visible = screen.visibleFrame
            let snapThreshold: CGFloat = 28
            if frame.minX - visible.minX <= snapThreshold {
                dockedSide = .left
                store.dockedEdgeRaw = "left"
            } else if visible.maxX - frame.maxX <= snapThreshold {
                dockedSide = .right
                store.dockedEdgeRaw = "right"
            } else {
                dockedSide = .none
            }
        }
        store.saveWindowOrigin(x: frame.origin.x, y: frame.origin.y)
    }
}

/// 全局快捷键（`⌃⌥K`）呼出的当前鼠标所在屏幕中央独立「寻签令 · 双栖搜签与速记面板」（记完回车或按 `Esc` 立即隐去）。
@MainActor
public final class SpotlightQuickCapturePanel: NSPanel {
    private let store: WorkspaceCoordinator
    private let onRequestRevealMainSurface: ((WorkspaceCoordinator.CardStage?, SurfaceSheetRequest?) -> Void)?

    public init(
        store: WorkspaceCoordinator,
        onRequestRevealMainSurface: ((WorkspaceCoordinator.CardStage?, SurfaceSheetRequest?) -> Void)? = nil
    ) {
        self.store = store
        self.onRequestRevealMainSurface = onRequestRevealMainSurface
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
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                orderOut(nil)
            } else {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.11
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    self.animator().alphaValue = 0.0
                } completionHandler: { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.orderOut(nil)
                        self?.alphaValue = 1.0
                    }
                }
            }
        } else {
            rebuildContent()
            let screen = Self.activeCursorScreenVisibleFrame()
            let finalOrigin = NSPoint(x: screen.midX - frame.width / 2, y: screen.minY + screen.height * 0.64)
            if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                setFrameOrigin(finalOrigin)
                alphaValue = 1.0
                NSApp.activate(ignoringOtherApps: true)
                makeKeyAndOrderFront(nil)
            } else {
                setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y + 8))
                alphaValue = 0.0
                NSApp.activate(ignoringOtherApps: true)
                makeKeyAndOrderFront(nil)
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.16
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.30, 1.0)
                    self.animator().alphaValue = 1.0
                    self.animator().setFrameOrigin(finalOrigin)
                }
            }
        }
    }

    private func rebuildContent() {
        let palette = OrchardPalette.resolve(store.themeStyle)
        let view = CommandPaletteOverlayView(
            store: store,
            palette: palette,
            onOpenSealCabinet: { [weak self] in
                self?.orderOut(nil)
                self?.onRequestRevealMainSurface?(nil, .sealCabinet)
            },
            onOpenDayPoster: { [weak self] in
                self?.orderOut(nil)
                self?.onRequestRevealMainSurface?(nil, .dayPoster)
            },
            onSelectTask: { [weak self] tapped in
                guard let self = self else { return }
                self.orderOut(nil)
                self.onRequestRevealMainSurface?(nil, nil)
                self.store.focusAndHighlightTask(tapped)
            },
            onBeforePresentStoreModal: { [weak self] preferredStage in
                self?.orderOut(nil)
                self?.onRequestRevealMainSurface?(preferredStage, nil)
            },
            onClose: { [weak self] in
                self?.orderOut(nil)
            }
        )
        .frame(width: 452, height: 296, alignment: .top)
        .environment(\.colorScheme, palette.isDark ? .dark : .light)

        self.appearance = NSAppearance(named: palette.isDark ? .darkAqua : .aqua)
        self.contentView = NSHostingView(rootView: view)
    }
}
