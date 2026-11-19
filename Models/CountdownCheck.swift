import Foundation

/// 倒计时到点检测：纯函数，不碰通知、不改数据。
///
/// 原来这套逻辑埋在 `CountdownManager.updateFilteredCountdowns()` 的副作用里 ——
/// 那个方法既被 60 秒定时器调、又被每一次增删改调，于是有三个问题：
/// 1. 改一下时间就可能当场误响（编辑的那一刻正好把检查触发了）；
/// 2. 同时过期好几条时，倒计时通知是单槽位，后一条顶掉前一条，用户只看得到最后一条；
/// 3. 没有「错过」这一档：合上盖子一天再打开，过期的条目要么静默消失、要么突然炸一串。
///
/// 这里只算「此刻哪几条该响、哪几条算错过、下次最早什么时候再看」，
/// 由 `CountdownManager` 负责落 `isNotified` 和发通知。
enum CountdownCheck {
    /// 晚了多久以内照常响；再晚就算错过，几条合成一条告诉用户
    static let lateLimit: TimeInterval = 5 * 60

    struct Result: Equatable {
        /// 现在该响的（按列表顺序）
        var fire: [UUID] = []
        /// 错过的（晚了超过 `lateLimit`）
        var missed: [UUID] = []
        /// 下一次最早什么时候要再看；nil = 没有要等的
        var next: Date?
    }

    /// 此刻的检查。已经通知过（`isNotified`）的条目不算。
    static func check(_ list: [CountdownEvent], now: Date) -> Result {
        var result = Result()
        for event in list where !event.isNotified {
            if event.targetDate > now {
                // 还在等：记下最早的那个，调用方据此决定多久后再看
                result.next = min(result.next ?? event.targetDate, event.targetDate)
            } else if now.timeIntervalSince(event.targetDate) <= lateLimit {
                result.fire.append(event.id)
            } else {
                result.missed.append(event.id)
            }
        }
        return result
    }

    /// 系统时间往回调过：已经通知过、目标时刻却跑到将来去了的条目，把标记清掉重新倒数。
    /// 不清的话它永远不再响，要等真实时间重新追上那个假的「未来」。
    static func resetIfClockWentBack(_ list: [CountdownEvent], now: Date) -> Set<UUID> {
        Set(list.filter { $0.isNotified && $0.targetDate > now }.map(\.id))
    }

    /// 新加 / 改过的条目目标时刻已经过了：应当直接记成已通知。
    /// 否则「把倒计时改到昨天」会在保存的那一刻弹一条过期提醒。
    static func shouldSkip(_ targetDate: Date, now: Date) -> Bool {
        targetDate <= now
    }
}
