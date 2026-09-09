import Foundation
import SwiftUI
import Combine

/// 健康行为日志条目
struct HealthLog: Codable {
    let type: String // "water", "stand"
    let timestamp: Date
}

/// 健康助手管理服务
class HealthManager: ObservableObject {
    static let shared = HealthManager()
    
    private let fileManager = FileManager.default
    private var healthDirectory: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Near/HealthLogs")
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    
    private var currentLogFile: URL {
        let formatter = SharedUtils.dateFormatter(format: "yyyy-MM-dd")
        return healthDirectory.appendingPathComponent("\(formatter.string(from: Date())).json")
    }
    
    @Published var waterCount: Int = 0
    @Published var standCount: Int = 0
    
    // 自适应人体工学伏案时长追踪
    @Published var continuousDeskSeconds: TimeInterval = 0
    private var lastActiveTime: Date = Date()
    private var wasAway: Bool = false
    
    private init() {
        loadTodayStats()
    }
    
    /// 获取 macOS 全局用户空闲秒数
    func getSystemIdleSeconds() -> Double {
        let anyInputEventType = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInputEventType)
    }
    
    /// 自适应工位状态脉冲检测（建议每 30 秒~1 分钟调用一次）
    /// - returns: 如果用户离席 > 5 分钟后刚回到工位，返回 true，供进言欢迎
    func updateAdaptiveDeskTime(stepSeconds: TimeInterval) -> Bool {
        let idleSec = getSystemIdleSeconds()
        
        // 如果系统空闲超过 5 分钟 (300s)，判定用户离开工位
        if idleSec >= 300.0 {
            wasAway = true
            continuousDeskSeconds = 0 // 伏案时长自动归零
            return false
        }
        
        // 用户处于在岗活跃状态
        var justReturned = false
        if wasAway {
            wasAway = false
            continuousDeskSeconds = 0
            justReturned = true
        } else {
            continuousDeskSeconds += stepSeconds
        }
        
        return justReturned
    }
    
    /// 手动重置伏案时长（如站立微步后）
    func resetContinuousDeskTime() {
        continuousDeskSeconds = 0
    }
    
    /// 加载今日统计数据
    func loadTodayStats() {
        guard let data = try? Data(contentsOf: currentLogFile),
              let logs = try? JSONDecoder().decode([HealthLog].self, from: data) else {
            waterCount = 0
            standCount = 0
            return
        }
        waterCount = logs.filter { $0.type == "water" }.count
        standCount = logs.filter { $0.type == "stand" }.count
    }
    
    /// 记录健康行为
    func recordActivity(type: String) {
        var logs = loadLogs()
        logs.append(HealthLog(type: type, timestamp: Date()))
        saveLogs(logs)
        
        // 更新内存状态
        if type == "water" {
            waterCount += 1
        } else if type == "stand" {
            standCount += 1
            resetContinuousDeskTime()
        }
    }
    
    private func loadLogs() -> [HealthLog] {
        guard let data = try? Data(contentsOf: currentLogFile),
              let logs = try? JSONDecoder().decode([HealthLog].self, from: data) else {
            return []
        }
        return logs
    }
    
    private func saveLogs(_ logs: [HealthLog]) {
        if let data = try? JSONEncoder().encode(logs) {
            try? data.write(to: currentLogFile)
        }
    }
    
    /// 生成今日简报
    func generateDailySummary() -> String {
        if waterCount == 0 && standCount == 0 {
            return "启奏陛下：今日朝政繁忙，尚未录得起居饮汤或微步记录，陛下切记劳逸相兼、珍重龙体呀！"
        }
        
        let waterMsg = waterCount >= 8 ? "饮用甘露八盏，全满达成！" : "进用温汤 \(waterCount) 盏，持之以恒~"
        let standMsg = standCount >= 5 ? "御前微步伸展 \(standCount) 回，英姿焕发！" : "御前微步 \(standCount) 次，稍后不妨再起身走动走动。"
        
        return "📜 今日起居实录：\n陛下今日\(waterMsg)\n\(standMsg)\n愿陛下龙体永康，神采奕奕！"
    }
    
    func cleanupOldLogs() {
        // 健康数据价值较高，默认永久保留
    }
}
