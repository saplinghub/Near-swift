import Foundation

/// 剩余时间怎么显示：**远粗近细**。
///
/// 挂在菜单栏 / 卡片上的数字不该一直跳：剩 3 天时逐秒刷新既没用，又白白让菜单栏闪烁；
/// 但剩最后几分钟时不显示秒，用户又会觉得「卡住了」。所以按距离分档：
///
/// | 剩余        | 主显示      | 说明                         |
/// |------------|------------|-----------------------------|
/// | > 1 天      | `3天`       | 只到天，一天才变一次          |
/// | 1 小时–1 天 | `5小时`     | 不到天就写小时                |
/// | 10–60 分钟  | `42分钟`    | 按分钟，每分钟才变一次        |
/// | < 10 分钟   | `09:35`     | 走秒，最后一刻要看得见它在动   |
/// | 已结束      | `已结束`    |                              |
///
/// 菜单栏位置更窄，用 `compact` 再压一档（「3天」「5时」「42分」），
/// 和参考项目里刘海耳朵只有 36 pt 所以只写「4小时」是同一个道理。
enum CountdownFormatter {
    /// 剩余 < 这个秒数就开始走秒
    static let tickingSpan: TimeInterval = 10 * 60

    /// 卡片 / 列表里的读数
    static func reading(remaining seconds: TimeInterval) -> String {
        if seconds <= 0 { return "已结束" }

        let days = Int(seconds / 86_400)
        if days > 0 { return "\(days)天" }

        let hours = Int(seconds / 3600)
        if hours > 0 { return "\(hours)小时" }

        // 不足 10 分钟就走秒：这一档用户会盯着看，得能看出它在动
        if seconds < tickingSpan {
            let total = Int(seconds.rounded(.up))
            return String(format: "%02d:%02d", total / 60, total % 60)
        }

        return "\(max(Int(seconds / 60), 1))分钟"
    }

    /// 菜单栏那种窄位置：能省字就省（「3天」「5时」「42分」「09:35」）
    static func compact(remaining seconds: TimeInterval) -> String {
        if seconds <= 0 { return "已结束" }

        let days = Int(seconds / 86_400)
        if days > 0 { return "\(days)天" }

        let hours = Int(seconds / 3600)
        if hours > 0 { return "\(hours)时" }

        // 不足 10 分钟走秒（同 reading）
        if seconds < tickingSpan {
            let total = Int(seconds.rounded(.up))
            return String(format: "%02d:%02d", total / 60, total % 60)
        }

        return "\(max(Int(seconds / 60), 1))分"
    }

    /// 最后 1 分钟（还没到 0）：界面可以换成强调色提醒。
    /// 注意「不闪烁」——参考项目试过闪，挂在眼角一直闪很烦
    static func isClosing(remaining seconds: TimeInterval) -> Bool {
        seconds > 0 && seconds <= 60
    }

    /// 这个读数是不是每秒都在变（决定要不要挂逐秒刷新）
    static func ticks(remaining seconds: TimeInterval) -> Bool {
        seconds > 0 && seconds < tickingSpan
    }
}
