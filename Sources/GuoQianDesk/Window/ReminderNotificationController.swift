import AppKit
import GuoQianDeskCore
import SwiftUI
import UserNotifications

/// 双通道准点桌面提醒守护器（macOS）：
/// 1. 跨权限 100% 可达的屏幕右上角宣纸「朱砂响铃浮签」（`NSPanel` 无抢焦滑入，支持一键完成、+10m、+1h、明早9点）；
/// 2. `.app` 包环境下同步投递系统原生 `UNUserNotificationCenter` 交互式横幅通知（安全判别 `.app` 包路径，防止裸 CLI 测试闪退）。
@MainActor
public final class ReminderNotificationController: NSObject, UNUserNotificationCenterDelegate {
    private static let categoryID = "GQ_REMINDER_CATEGORY"
    private static let actionComplete = "GQ_ACTION_COMPLETE"
    private static let actionSnooze10m = "GQ_ACTION_SNOOZE_10M"
    private static let actionSnooze1h = "GQ_ACTION_SNOOZE_1H"

    private let store: WorkspaceCoordinator
    private var bannerPanel: NSPanel?

    private var isRunningInAppBundle: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    public init(store: WorkspaceCoordinator) {
        self.store = store
        super.init()

        store.onReminderFired = { [weak self] task in
            self?.presentReminder(for: task)
        }

        if isRunningInAppBundle {
            configureSystemNotificationCenter()
        }
    }

    private func configureSystemNotificationCenter() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let completeAct = UNNotificationAction(identifier: Self.actionComplete, title: "完成划销", options: [])
        let snooze10Act = UNNotificationAction(identifier: Self.actionSnooze10m, title: "推迟 10 分钟", options: [])
        let snooze1hAct = UNNotificationAction(identifier: Self.actionSnooze1h, title: "推迟 1 小时", options: [])
        let category = UNNotificationCategory(
            identifier: Self.categoryID,
            actions: [completeAct, snooze10Act, snooze1hAct],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
        center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    public func presentReminder(for task: TaskItem) {
        showFloatingBannerPanel()

        guard isRunningInAppBundle else { return }
        let content = UNMutableNotificationContent()
        let hm = TimeZoneHelper.hm(of: task.reminder_at ?? task.effectiveISO, in: store.activeTimeZone) ?? "准点"
        content.title = "果签准点提醒 · \(hm)"
        content.body = task.title
        content.categoryIdentifier = Self.categoryID

        let req = UNNotificationRequest(
            identifier: "gq_rem_\(task.realTaskID)_\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }

    public func showFloatingBannerPanel() {
        guard !store.activeReminderAlerts.isEmpty else {
            bannerPanel?.orderOut(nil)
            return
        }

        let size = NSSize(width: 344, height: 112)
        if bannerPanel == nil {
            let p = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            bannerPanel = p
        }

        guard let panel = bannerPanel else { return }
        let host = NSHostingView(
            rootView: FloatingReminderBannerView(
                store: store,
                onDismissEmpty: { [weak self] in
                    self?.bannerPanel?.orderOut(nil)
                }
            )
        )
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetOrigin = NSPoint(
            x: screenFrame.maxX - size.width - 16,
            y: screenFrame.maxY - size.height - 14
        )
        panel.setFrame(NSRect(origin: targetOrigin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let idStr = response.notification.request.identifier
        let actionID = response.actionIdentifier
        let parts = idStr.split(separator: "_")
        if parts.count >= 3, let taskID = Int(parts[2]) {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let matched = self.store.activeReminderAlerts.first(where: { $0.realTaskID == taskID })
                    ?? self.store.todayTasks.first(where: { $0.realTaskID == taskID })
                guard let task = matched else { return }
                switch actionID {
                case Self.actionComplete:
                    self.store.completeFromReminder(task)
                case Self.actionSnooze10m:
                    self.store.snoozeReminder(task, minutes: 10)
                case Self.actionSnooze1h:
                    self.store.snoozeReminder(task, minutes: 60)
                default:
                    break
                }
                if self.store.activeReminderAlerts.isEmpty {
                    self.bannerPanel?.orderOut(nil)
                }
            }
        }
        completionHandler()
    }
}

private struct FloatingReminderBannerView: View {
    @ObservedObject var store: WorkspaceCoordinator
    let onDismissEmpty: () -> Void

    var body: some View {
        let palette = OrchardPalette.resolve(store.themeStyle)
        if let topTask = store.activeReminderAlerts.first {
            let hm = TimeZoneHelper.hm(of: topTask.reminder_at ?? topTask.effectiveISO, in: store.activeTimeZone) ?? "现在"
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    if let fk = topTask.fruitKind {
                        FruitEmblemCanvas(kind: fk, size: 16, mode: .flat, solo: true, tiny: true, palette: palette)
                    } else {
                        Circle()
                            .strokeBorder(palette.brand, lineWidth: 1.8)
                            .frame(width: 13, height: 13)
                    }

                    Text("果签准点提醒 · \(hm)")
                        .font(.system(size: 10.5, weight: .bold, design: .serif))
                        .foregroundStyle(palette.brand)

                    if store.activeReminderAlerts.count > 1 {
                        Text("+\(store.activeReminderAlerts.count - 1)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(palette.onBrand)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(palette.brand, in: Capsule())
                    }

                    Spacer()

                    Button {
                        store.dismissReminderAlert(taskID: topTask.realTaskID)
                        checkEmpty()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(palette.inkFaint)
                    }
                    .buttonStyle(.plain)
                }

                Text(topTask.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    actionPill("✓ 完成", prominent: true, palette: palette) {
                        HapticsEngine.stamp()
                        store.completeFromReminder(topTask)
                        checkEmpty()
                    }
                    actionPill("+10分钟", prominent: false, palette: palette) {
                        HapticsEngine.tick()
                        store.snoozeReminder(topTask, minutes: 10)
                        checkEmpty()
                    }
                    actionPill("+1小时", prominent: false, palette: palette) {
                        HapticsEngine.tick()
                        store.snoozeReminder(topTask, minutes: 60)
                        checkEmpty()
                    }
                    actionPill("明早9点", prominent: false, palette: palette) {
                        HapticsEngine.tick()
                        store.snoozeReminderTomorrowMorning(topTask)
                        checkEmpty()
                    }
                }
            }
            .padding(12)
            .frame(width: 344, height: 112)
            .background(
                XuanGlassCardSurface(
                    palette: palette,
                    themeStyle: store.themeStyle,
                    paperOpacity: 0.96,
                    cornerRadius: OrchardRadius.m,
                    trackHoverRim: false
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                    .strokeBorder(palette.brand.opacity(0.60), lineWidth: 1.2)
            )
        } else {
            Color.clear
                .onAppear(perform: onDismissEmpty)
        }
    }

    private func actionPill(_ title: String, prominent: Bool, palette: OrchardPalette, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(prominent ? palette.onBrand : palette.ink)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(prominent ? palette.brand : palette.card, in: Capsule())
                .overlay(
                    Capsule().strokeBorder(prominent ? Color.clear : palette.lineStrong, lineWidth: 0.9)
                )
        }
        .buttonStyle(.plain)
    }

    private func checkEmpty() {
        if store.activeReminderAlerts.isEmpty {
            onDismissEmpty()
        }
    }
}
