import Combine
import Foundation

/// 独立 1Hz 番茄专注计时状态源：
/// - 将每秒跳变的 `remainingSeconds` 从 `WorkspaceCoordinator` 剥离；
/// - 仅由专注拉链舱、宋式焚香幕、迷你胶囊与顶部菜单栏订阅，使主待办列表在 25 分钟专注期间保持 **0 次无效重绘**。
@MainActor
public final class FocusSessionStore: ObservableObject {
    @Published public var remainingSeconds: Int

    public init(initialSeconds: Int = 25 * 60) {
        self.remainingSeconds = max(0, initialSeconds)
    }

    public var formattedClock: String {
        let clamped = max(0, remainingSeconds)
        let mm = clamped / 60
        let ss = clamped % 60
        return String(format: "%02d:%02d", mm, ss)
    }
}
