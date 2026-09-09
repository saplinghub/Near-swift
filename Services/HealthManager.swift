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
    
    private init() {
        loadTodayStats()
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
    
    /// 保留所有健康日志（不再自动清理）
    func cleanupOldLogs() {
        // 健康数据价值较高，默认永久保留，不再执行删除操作
    }
}
