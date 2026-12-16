import AppKit
import Foundation

/// MacBook Force Touch 触控板机械触觉反馈封装（桌面外接鼠标无触控板时自动静默无副作用）。
@MainActor
public enum HapticsEngine {
    /// 细密棘轮段落感：拉链链齿咬合、旋钮每过 5 分钟刻度、橡皮擦摩擦节点
    public static func tick() {
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    /// 清脆磁吸卡扣感：3D 鎏金果币落入竖槽、贴边磁吸到位、切换果袋
    public static func snap() {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// 厚重盖印落槌感：任务完成手盖墨印、今日全部清零落下「收签」朱印
    public static func stamp() {
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }
}
