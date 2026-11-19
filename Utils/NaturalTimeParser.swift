import Foundation

/// 自然语言时间解析（纯本地，不联网）。
///
/// 背景：`AddCountdownView` 里「AI 解析」这条路径要先连大模型才能把「下周五」「三天后」变成日期，
/// 断网、没配 key、或模型抽风时按钮就是死的。这里把常见写法用正则 + 日历在本地认一遍，
/// 作为 AI 的兜底（AI 成功就用 AI 的，失败再降级到这里）。
///
/// 认的写法：
/// - 多久之后：`3天` / `3天半` / `2周` / `1个月` / `半年` / `30分钟` / `2小时` / `1小时30分`，
///   后面可带「后 / 以后 / 之后」，前面可带「再过 / 再」「in」。
/// - 哪天：今天 / 明天 / 后天 / 大后天、今晚 / 明晚 / 今早 / 明早，
///   周五 / 星期五 / 礼拜五（今天就是周五而时刻还没过就是今天，否则下一个）、下周五、本周五，
///   12月25日 / 12月25号（过了就是明年）、25日 / 25号（过了就是这个月下个月）。
/// - 几点：9点 / 9点半 / 9点15 / 9点5分 / 9:30，前面可带 早上 / 上午 / 中午 / 下午 / 傍晚 / 晚上 / 凌晨。
///   「点」和分钟之间不许有空格；不带「分」时分钟要两位（「明天9点 3号会议室」是 9:00，不是 9:03）。
///   只写「9点」没说上午下午时取最近的那个将来时刻（现在 10:00 输「9点」= 今晚 21:00；只有 1–11 点两可）。
///   只写哪天没写几点 = 那天 9:00；写了「中午 / 下午 / 晚上」没写几点 = 12 / 15 / 20 点。
/// - 一句话里既有「多久之后」又有「哪天几点」时，按先出现的那个。
///
/// 不认（返回 nil，交给调用方提示）：年份、农历、汉字数字（「十分钟」）、重复（「每天」）。
/// 全角数字和冒号先换成半角。
enum NaturalTimeParser {

    // MARK: - 结果

    struct Parsed: Equatable {
        /// 解析出的目标时刻
        var date: Date
        /// 去掉时间那一段后剩下的内容；没剩下就是 nil
        var title: String?
    }

    // MARK: - 入口

    /// 解析一句话。认不出时间给 nil。
    /// - Parameters:
    ///   - raw: 用户原话，比如「下周五下午3点 交周报」
    ///   - now: 当前时刻（单测传固定值）
    ///   - calendar: 用来做日期运算的日历
    static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> Parsed? {
        let text = halfWidth(raw)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard !isRepeating(text) else { return nil }

        let span = duration(in: text)
        let point = moment(in: text, now: now, calendar: calendar)

        // 两样都有时按先出现的那个
        if let span, point == nil || span.1.lowerBound < point!.1.lowerBound {
            let date = now.addingTimeInterval(span.0)
            return Parsed(date: date, title: title(text, removing: span.1))
        }
        if let point {
            return Parsed(date: point.0, title: title(text, removing: point.1))
        }
        return nil
    }

    /// 只做全角转半角，方便单测和调用方复用
    static func halfWidth(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            switch scalar.value {
            case 0xFF10...0xFF19: Unicode.Scalar(scalar.value - 0xFF10 + 0x30) ?? scalar
            case 0xFF1A: ":"
            default: scalar
            }
        }))
    }

    // MARK: - 重复

    /// 写的是重复的写法（「每天9点」「每隔一小时」）：这类该去设置里建，不在这里解析
    static func isRepeating(_ text: String) -> Bool {
        ["每天", "每周", "每月", "每年", "每隔", "每小时", "每个", "每晚", "每早", "工作日", "周末"]
            .contains { text.contains($0) }
    }

    // MARK: - 多久之后

    /// 汉字写的固定时长；长的排在短的后面会让「一个半小时」先被认成 30 分钟，所以按长度从长到短排
    private static let fixedSpans: [(String, TimeInterval)] = [
        ("一个半小时", 90 * 60), ("一个半钟头", 90 * 60),
        ("半小时", 30 * 60), ("半个小时", 30 * 60),
        ("一刻钟", 15 * 60),
        ("一小时", 60 * 60), ("一个小时", 60 * 60),
        ("半天", 12 * 60 * 60),
        ("一天", 24 * 60 * 60), ("两天", 2 * 24 * 60 * 60), ("三天", 3 * 24 * 60 * 60),
        ("一周", 7 * 24 * 60 * 60), ("一个星期", 7 * 24 * 60 * 60), ("两周", 14 * 24 * 60 * 60),
        ("一个月", 30 * 24 * 60 * 60), ("一月", 30 * 24 * 60 * 60),
        ("半年", 180 * 24 * 60 * 60), ("一年", 365 * 24 * 60 * 60),
    ]

    /// 「3天」「2周」「1个月」「2小时」「1小时30分」这类带数字的
    private static let numberSpanPattern = try! NSRegularExpression(
        pattern: #"(?:再过|再|in\s+)?\s*([0-9]+(?:\.[0-9]+)?)\s*(个\s*)?(天|日|周|星期|月|年|小时|钟头|分钟|分|秒)(半)?(?:\s*([0-9]+)\s*(分钟|分))?(?:\s*(?:以后|之后|后))?"#,
        options: [.caseInsensitive])

    /// 「多久之后」有几分钟、在原文的哪一段（夹在 1 分钟…10 年）
    static func duration(in text: String) -> (TimeInterval, Range<String.Index>)? {
        var found: [(TimeInterval, Range<String.Index>)] = []

        if let parsed = numberSpan(in: text) {
            found.append(parsed)
        }

        // 汉字写法：取最先出现的那个
        for (word, seconds) in fixedSpans {
            guard let range = text.range(of: word) else { continue }
            found.append((seconds, expanded(range, in: text)))
            break
        }

        return found.min {
            $0.1.lowerBound != $1.1.lowerBound
                ? $0.1.lowerBound < $1.1.lowerBound
                : $0.1.upperBound > $1.1.upperBound
        }
    }

    private static func numberSpan(in text: String) -> (TimeInterval, Range<String.Index>)? {
        let ns = text as NSString
        var location = 0
        while location < ns.length {
            guard
                let match = numberSpanPattern.firstMatch(
                    in: text, range: NSRange(location: location, length: ns.length - location))
            else { return nil }
            guard match.range.length > 0 else {
                location = match.range.location + 1
                continue
            }
            let group = { (index: Int) -> String? in
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            defer { location = match.range.location + match.range.length }

            guard let amount = Double(group(1) ?? ""), let unit = group(3),
                  let range = Range(match.range, in: text)
            else { continue }

            // 前面紧挨着「点」的不是时长，是钟点（「3点15分」已经由 numberSpan 的「分」分支走了，这里兜底）
            let base: TimeInterval
            switch unit {
            case "秒": base = 1
            case "分", "分钟": base = 60
            case "小时", "钟头": base = 3600
            case "天", "日": base = 86_400
            case "周", "星期": base = 7 * 86_400
            case "月": base = 30 * 86_400
            case "年": base = 365 * 86_400
            default: continue
            }

            var seconds = amount * base
            // 「3天半」「1小时半」：半 = 该单位的一半
            if group(4) != nil { seconds += base / 2 }
            // 「1小时30分」：额外的分钟
            if let extra = Double(group(5) ?? "") { seconds += extra * 60 }

            guard let clamped = clamp(seconds: seconds) else { continue }
            return (clamped, expanded(range, in: text))
        }
        return nil
    }

    /// 把「后 / 以后 / 之后」也算进时间那一段，免得标题里留下一个「后」
    private static func expanded(_ range: Range<String.Index>, in text: String) -> Range<String.Index> {
        var upper = range.upperBound
        for word in ["以后", "之后", "后"] where text[upper...].hasPrefix(word) {
            upper = text.index(upper, offsetBy: word.count)
            break
        }
        var lower = range.lowerBound
        for word in ["再过", "再"] where text[..<lower].hasSuffix(word) {
            lower = text.index(lower, offsetBy: -word.count)
            break
        }
        return lower..<upper
    }

    /// 夹在 1 分钟到 10 年之间
    private static func clamp(seconds: TimeInterval) -> TimeInterval? {
        seconds >= 60 && seconds <= 10 * 365 * 86_400 ? seconds : nil
    }

    // MARK: - 哪天几点

    // 组：1 今天…明早  2 下/本/这  3 星期几  4 月  5 带月的日  6 不带月的日
    //     7 早上…凌晨  8–9 时:分  10 点  11 半  12 N分  13 两位分钟
    private static let momentPattern = try! NSRegularExpression(
        pattern:
            #"(?:(大后天|后天|明天|今天|今晚|明晚|今早|明早)|(下|本|这)?\s*(?:周|星期|礼拜)([一二三四五六日天1-7])|([0-9]{1,2})\s*月\s*([0-9]{1,2})\s*[日号]|([0-9]{1,2})\s*[日号])?\s*(早上|上午|中午|下午|傍晚|晚上|凌晨)?\s*(?:([0-9]{1,2})\s*:\s*([0-9]{2})|([0-9]{1,2})\s*点(?:(半)|([0-9]{1,2})分|([0-9]{2})(?![0-9]))?)?"#
    )

    private static let weekdays: [Character: Int] = [
        "日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7,
        "1": 2, "2": 3, "3": 4, "4": 5, "5": 6, "6": 7, "7": 1,
    ]

    private static let relativeDays: [String: (days: Int, period: String?)] = [
        "今天": (0, nil), "明天": (1, nil), "后天": (2, nil), "大后天": (3, nil),
        "今晚": (0, "晚上"), "明晚": (1, "晚上"), "今早": (0, "早上"), "明早": (1, "早上"),
    ]

    /// 写了哪段时间、没写几点：几点
    private static let periodHours = [
        "早上": 8, "上午": 9, "中午": 12, "下午": 15, "傍晚": 18, "晚上": 20, "凌晨": 1,
    ]

    /// 「哪天几点」是哪一刻、在原文的哪一段
    private static func moment(
        in text: String, now: Date, calendar: Calendar
    ) -> (Date, Range<String.Index>)? {
        let ns = text as NSString
        var location = 0
        while location < ns.length {
            guard
                let match = momentPattern.firstMatch(
                    in: text, range: NSRange(location: location, length: ns.length - location))
            else { return nil }
            guard match.range.length > 0 else {
                location = match.range.location + 1
                continue
            }
            let group = { (index: Int) -> String? in
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            // 分组：1 今天…明早  2 下/本/这  3 星期几  4 月  5 带月的日  6 不带月的日
            //       7 早上…凌晨  8–9 时:分  10 点  11 半  12 N分  13 两位分钟
            let relative = group(1).flatMap { relativeDays[$0] }
            let hasDay = relative != nil || group(3) != nil || group(4) != nil || group(6) != nil
            let hasTime = group(8) != nil || group(10) != nil
            // 只有「下午」这类词、没有日期也没有钟点：不算
            guard hasDay || hasTime, let range = Range(match.range, in: text) else {
                location = match.range.location + match.range.length
                continue
            }

            let period = group(7) ?? relative?.period
            var hour = period.flatMap { periodHours[$0] } ?? 9
            var minute = 0
            if let h = group(8), let m = group(9) {
                (hour, minute) = (Int(h) ?? -1, Int(m) ?? -1)
            } else if let h = group(10) {
                hour = Int(h) ?? -1
                minute = group(11) != nil ? 30
                    : (group(12) ?? group(13)).flatMap { Int($0) } ?? 0
            }
            if hasTime { hour = adjusted(hour, period: period) }
            guard (0...23).contains(hour), (0...59).contains(minute) else {
                location = match.range.location + match.range.length
                continue
            }

            let ambiguous = hasTime && period == nil && (1...11).contains(hour)
            // 「下周五」= 下一周那一周里的周五；「本周五 / 这周五」= 这一周里的周五（可能已经过去）
            let modifier = group(2)
            let day = resolveDay(
                offset: relative?.days, nextWeek: modifier == "下",
                thisWeek: modifier == "本" || modifier == "这",
                weekday: group(3)?.first, month: group(4).flatMap { Int($0) },
                monthDay: group(5).flatMap { Int($0) },
                dayOfMonth: group(6).flatMap { Int($0) },
                hour: hour, minute: minute, ambiguous: ambiguous, now: now, calendar: calendar)

            if let day { return (day, range) }
            location = match.range.location + match.range.length
        }
        return nil
    }

    /// 按「下午 / 晚上」改成 24 小时制
    private static func adjusted(_ hour: Int, period: String?) -> Int {
        switch period {
        case "下午", "傍晚": return hour < 12 ? hour + 12 : hour
        case "晚上": return hour == 12 ? 0 : hour < 12 ? hour + 12 : hour
        case "中午": return hour < 11 ? hour + 12 : hour
        case "凌晨", "早上", "上午": return hour == 12 ? 0 : hour
        default: return hour
        }
    }

    private static func resolveDay(
        offset: Int?, nextWeek: Bool, thisWeek: Bool, weekday: Character?,
        month: Int?, monthDay: Int?, dayOfMonth: Int?, hour: Int, minute: Int, ambiguous: Bool,
        now: Date, calendar: Calendar
    ) -> Date? {
        let today = calendar.startOfDay(for: now)
        func at(_ day: Date, _ hour: Int) -> Date? {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)
        }
        func plus(_ days: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: today) }

        if let offset {
            return plus(offset).flatMap { at($0, hour) }
        }

        if let weekday, let target = weekdays[weekday] {
            let current = calendar.component(.weekday, from: today)
            if nextWeek {
                // 下周 = 从下周一起的那一周（周一算一周的开始）
                let toMonday = (9 - current) % 7 == 0 ? 7 : (9 - current) % 7
                let fromMonday = (target + 5) % 7
                return plus(toMonday + fromMonday).flatMap { at($0, hour) }
            }
            var delta = (target - current + 7) % 7
            if thisWeek {
                // 本周：已经过去的那天不再往后滚，算出来是过去的时刻就交给调用方判断
                return plus(delta).flatMap { at($0, hour) }
            }
            if delta == 0, let todayAt = at(today, hour), todayAt <= now { delta = 7 }
            return plus(delta).flatMap { at($0, hour) }
        }

        if let month, let monthDay, (1...12).contains(month) {
            let year = calendar.component(.year, from: now)
            for candidate in [year, year + 1] {
                var parts = DateComponents(year: candidate, month: month, day: monthDay)
                parts.hour = hour
                parts.minute = minute
                guard let date = calendar.date(from: parts),
                      calendar.component(.day, from: date) == monthDay,
                      calendar.component(.month, from: date) == month
                else { continue }
                if date > now { return date }
            }
            return nil
        }

        // 只写了「25日」：这个月还没过就是本月，过了就是下个月
        if let dayOnly = dayOfMonth, (1...31).contains(dayOnly) {
            var parts = DateComponents(
                year: calendar.component(.year, from: now),
                month: calendar.component(.month, from: now), day: dayOnly)
            parts.hour = hour
            parts.minute = minute
            if let date = calendar.date(from: parts),
               calendar.component(.day, from: date) == dayOnly, date > now {
                return date
            }
            if let nextMonth = calendar.date(byAdding: .month, value: 1, to: today) {
                var parts = DateComponents(
                    year: calendar.component(.year, from: nextMonth),
                    month: calendar.component(.month, from: nextMonth), day: dayOnly)
                parts.hour = hour
                parts.minute = minute
                if let date = calendar.date(from: parts),
                   calendar.component(.day, from: date) == dayOnly {
                    return date
                }
            }
            return nil
        }

        // 没写哪天：今天里最近的那个将来时刻，都过了就是明天
        let hours = ambiguous ? [hour, hour + 12] : [hour]
        if let soonest = hours.compactMap({ at(today, $0) }).filter({ $0 > now }).min() {
            return soonest
        }
        return plus(1).flatMap { at($0, hour) }
    }

    // MARK: - 标题

    /// 去掉时间那一段，剩下的收拾一下当标题
    private static func title(_ text: String, removing range: Range<String.Index>) -> String? {
        var rest = text
        rest.removeSubrange(range)
        let trimmed = rest.trimmingCharacters(
            in: .whitespacesAndNewlines.union(.init(charactersIn: "，,、。:：,.")))
        // 「提醒我 in 10 min to stretch」：开头的 to 不算标题
        let cleaned = trimmed.hasPrefix("to ") ? trimmed.dropFirst(3) : trimmed[...]
        let oneLine = cleaned
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return oneLine.isEmpty ? nil : String(oneLine.prefix(60))
    }
}
