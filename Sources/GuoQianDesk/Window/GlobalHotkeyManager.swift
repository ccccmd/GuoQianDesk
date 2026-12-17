import AppKit
import Carbon
import Foundation

/// 系统级全局快捷键管理器（无需辅助功能隐私授权即可通过 Carbon `RegisterEventHotKey` 响应）：
/// - `⌃ + ⌥ + G`：在任意应用内一键显示 / 隐藏果签桌面贴纸（避开 Finder `⌘⇧G` 等系统快捷键）；
/// - `⌃ + ⌥ + K`：在当前光标所在屏幕正中唤出一句话自然语言速记胶囊；
/// - 支持在设置面板中随时开启或关闭全局快捷键，析构时完整注销系统句柄。
@MainActor
public final class GlobalHotkeyManager {
    private var togglePanelRef: EventHotKeyRef?
    private var quickCaptureRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var isRegistered: Bool = false

    private let onToggleSticker: () -> Void
    private let onQuickCapture: () -> Void

    private static weak var sharedInstance: GlobalHotkeyManager?

    public init(
        initiallyEnabled: Bool = true,
        onToggleSticker: @escaping () -> Void,
        onQuickCapture: @escaping () -> Void
    ) {
        self.onToggleSticker = onToggleSticker
        self.onQuickCapture = onQuickCapture
        Self.sharedInstance = self
        if initiallyEnabled {
            registerHotkeys()
        }
    }

    public func setEnabled(_ enabled: Bool) {
        if enabled {
            registerHotkeys()
        } else {
            unregisterHotkeys()
        }
    }

    private func registerHotkeys() {
        guard !isRegistered else { return }

        if eventHandlerRef == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyPressed)
            )
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ -> OSStatus in
                    guard let event = event else { return OSStatus(eventNotHandledErr) }
                    var hotKeyID = EventHotKeyID()
                    let err = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hotKeyID
                    )
                    if err == noErr {
                        let id = hotKeyID.id
                        Task { @MainActor in
                            if id == 1 {
                                GlobalHotkeyManager.sharedInstance?.onToggleSticker()
                            } else if id == 2 {
                                GlobalHotkeyManager.sharedInstance?.onQuickCapture()
                            }
                        }
                    }
                    return noErr
                },
                1,
                &eventType,
                nil,
                &eventHandlerRef
            )
            guard status == noErr else { return }
        }

        // 使用 `Control + Option`（⌃⌥）组合，彻底避免与系统 Finder `⌘⇧G` 冲突
        let modifiers = UInt32(controlKey | optionKey)
        let id1 = EventHotKeyID(signature: OSType(0x4751444B), id: 1) // 'GQDK'
        RegisterEventHotKey(UInt32(kVK_ANSI_G), modifiers, id1, GetApplicationEventTarget(), 0, &togglePanelRef)

        let id2 = EventHotKeyID(signature: OSType(0x4751444B), id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_K), modifiers, id2, GetApplicationEventTarget(), 0, &quickCaptureRef)
        isRegistered = true
    }

    private func unregisterHotkeys() {
        if let r1 = togglePanelRef {
            UnregisterEventHotKey(r1)
            togglePanelRef = nil
        }
        if let r2 = quickCaptureRef {
            UnregisterEventHotKey(r2)
            quickCaptureRef = nil
        }
        isRegistered = false
    }

    deinit {
        if let r1 = togglePanelRef {
            UnregisterEventHotKey(r1)
        }
        if let r2 = quickCaptureRef {
            UnregisterEventHotKey(r2)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }
}
