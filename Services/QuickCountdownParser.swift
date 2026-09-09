import Foundation

/// 快速倒计时解析结果
struct ParsedCountdown {
    let name: String
    let targetDate: Date
    let durationSeconds: TimeInterval
}

/// 智能自然语言倒计时解析器
class QuickCountdownParser {
    
    /// 解析输入文本
    /// 支持格式：
    /// 1. 纯数字："10" -> 10分钟
    /// 2. 分钟+名称："10 休息", "25m 撰写方案", "45分钟 专注"
    /// 3. 具体时刻："15:30", "15:30 开会", "9:00 朝会"
    /// 4. 预置快捷词："下班", "午休"
    static func parse(_ input: String) -> ParsedCountdown? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        
        let now = Date()
        let calendar = Calendar.current
        
        // 1. 特殊快捷词处理
        if text.contains("下班") {
            // 默认下班时间 18:30，如果当前已过 18:30 则设为次日
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = 18
            comps.minute = 30
            comps.second = 0
            if let offWork = calendar.date(from: comps) {
                let target = offWork > now ? offWork : calendar.date(byAdding: .day, value: 1, to: offWork) ?? offWork
                let diff = target.timeIntervalSince(now)
                return ParsedCountdown(name: "距离下班", targetDate: target, durationSeconds: diff)
            }
        }
        
        if text.contains("午休") || text.contains("午餐") {
            var comps = calendar.dateComponents([.year, .month, .day], from: now)
            comps.hour = 12
            comps.minute = 0
            comps.second = 0
            if let lunchTime = calendar.date(from: comps) {
                let target = lunchTime > now ? lunchTime : calendar.date(byAdding: .day, value: 1, to: lunchTime) ?? lunchTime
                let diff = target.timeIntervalSince(now)
                return ParsedCountdown(name: "午休小憩", targetDate: target, durationSeconds: diff)
            }
        }
        
        // 2. 匹配具体时刻：HH:mm [名称] (如 "15:30 评审" 或 "15:30")
        let timeRegex = try? NSRegularExpression(pattern: #"^(\d{1,2})[:：](\d{2})(?:\s+(.*))?$"#)
        if let match = timeRegex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let hRange = Range(match.range(at: 1), in: text),
               let mRange = Range(match.range(at: 2), in: text),
               let hour = Int(text[hRange]),
               let minute = Int(text[mRange]),
               hour >= 0 && hour < 24 && minute >= 0 && minute < 60 {
                
                var title = "定时提醒"
                if match.numberOfRanges > 3, let tRange = Range(match.range(at: 3), in: text) {
                    let extracted = text[tRange].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extracted.isEmpty { title = extracted }
                }
                
                var comps = calendar.dateComponents([.year, .month, .day], from: now)
                comps.hour = hour
                comps.minute = minute
                comps.second = 0
                if let targetToday = calendar.date(from: comps) {
                    let target = targetToday > now ? targetToday : calendar.date(byAdding: .day, value: 1, to: targetToday) ?? targetToday
                    let diff = target.timeIntervalSince(now)
                    return ParsedCountdown(name: title, targetDate: target, durationSeconds: diff)
                }
            }
        }
        
        // 3. 匹配相对时长：数字 [m/min/分/分钟/h/小时/s/秒] [名称]
        // 例如："10", "10m", "25 方案", "45分钟 代码评审", "1.5h 专注"
        let durationRegex = try? NSRegularExpression(pattern: #"^(\d+(?:\.\d+)?)\s*([mMhHsS分秒时小时分钟]*)(?:\s+(.*))?$"#)
        if let match = durationRegex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let numRange = Range(match.range(at: 1), in: text),
               let value = Double(text[numRange]) {
                
                var unit = "m"
                if let uRange = Range(match.range(at: 2), in: text) {
                    let unitStr = text[uRange].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if !unitStr.isEmpty { unit = unitStr }
                }
                
                var durationInSeconds: TimeInterval = 0
                if unit == "h" || unit == "小时" || unit == "时" {
                    durationInSeconds = value * 3600
                } else if unit == "s" || unit == "秒" {
                    durationInSeconds = max(5, value)
                } else {
                    // 默认当作分钟
                    durationInSeconds = value * 60
                }
                
                var title = "专注时刻"
                if match.numberOfRanges > 3, let tRange = Range(match.range(at: 3), in: text) {
                    let extracted = text[tRange].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !extracted.isEmpty { title = extracted }
                } else {
                    if durationInSeconds <= 600 {
                        title = "片刻小憩"
                    } else if durationInSeconds <= 1800 {
                        title = "专注批阅"
                    } else {
                        title = "专心政务"
                    }
                }
                
                let target = now.addingTimeInterval(durationInSeconds)
                return ParsedCountdown(name: title, targetDate: target, durationSeconds: durationInSeconds)
            }
        }
        
        return nil
    }
}
