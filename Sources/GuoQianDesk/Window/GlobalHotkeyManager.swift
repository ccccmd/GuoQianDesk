import AppKit
import Carbon
import Foundation

/// 系统级全局快捷键管理器（无需辅助功能隐私授权即可通过 Carbon `RegisterEventHotKey` 响应）：
/// - `⌘ + ⇧ + G`：在任意应用内一键显示 / 隐藏果签桌面贴纸；
/// - `⌘ + ⇧ + K`：在屏幕正中唤出一句话自然语言速记胶囊。
@MainActor
public final class GlobalHotkeyManager {
    private var togglePanelRef: EventHotKeyRef?
    private var quickCaptureRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    private let onToggleSticker: () -> Void
    private let onQuickCapture: () -> Void

    private static weak var sharedInstance: GlobalHotkeyManager?

    public init(
        onToggleSticker: @escaping () -> Void,
        onQuickCapture: @escaping () -> Void
    ) {
        self.onToggleSticker = onToggleSticker
        self.onQuickCapture = onQuickCapture
        Self.sharedInstance = self
        registerHotkeys()
    }

    private func registerHotkeys() {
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

        let modifiers = UInt32(cmdKey | shiftKey)
        // 'G' = kVK_ANSI_G (0x05)
        let id1 = EventHotKeyID(signature: OSType(0x4751444B), id: 1) // 'GQDK'
        RegisterEventHotKey(UInt32(kVK_ANSI_G), modifiers, id1, GetApplicationEventTarget(), 0, &togglePanelRef)

        // 'K' = kVK_ANSI_K (0x28)
        let id2 = EventHotKeyID(signature: OSType(0x4751444B), id: 2)
        RegisterEventHotKey(UInt32(kVK_ANSI_K), modifiers, id2, GetApplicationEventTarget(), 0, &quickCaptureRef)
    }
}
