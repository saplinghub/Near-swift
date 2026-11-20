import AppKit
import Foundation

/// 拖拽时摇晃鼠标检测器（仿 Dropover / Yoink 体验）：
/// 当用户在全局拖拽文件/文本时（左键按住拖动），若快速左右摇晃鼠标，即可就地呼出百宝托盘
final class MouseShakeDetector {
    static let shared = MouseShakeDetector()
    
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private weak var storageManager: StorageManager?
    
    // 摇晃检测状态变量
    private var lastPoint: NSPoint?
    private var lastDirection: Int = 0 // +1 右, -1 左
    private var reversals: Int = 0
    private var shakeStartTime: TimeInterval = 0
    private var totalHorizontalTravel: CGFloat = 0
    private var lastTriggerTime: TimeInterval = 0
    
    private init() {}
    
    func start(storageManager: StorageManager) {
        self.storageManager = storageManager
        stop()
        
        // 全局监听左键拖拽（Finder / 其他 App 拖拽文件时触发）与释放
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.handleEvent(event)
        }
        
        // 本地监听（本 App 内部拖动）
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.handleEvent(event)
            return event
        }
    }
    
    func stop() {
        if let g = globalMonitor {
            NSEvent.removeMonitor(g)
            globalMonitor = nil
        }
        if let l = localMonitor {
            NSEvent.removeMonitor(l)
            localMonitor = nil
        }
        reset()
    }
    
    private func reset() {
        lastPoint = nil
        lastDirection = 0
        reversals = 0
        shakeStartTime = 0
        totalHorizontalTravel = 0
    }
    
    private func handleEvent(_ event: NSEvent) {
        guard let sm = storageManager, sm.isShakeToSummonShelfEnabled else { return }
        
        if event.type == .leftMouseUp {
            reset()
            return
        }
        
        guard event.type == .leftMouseDragged else { return }
        
        // 若托盘已经处于可见状态，不再重复检测
        if DropShelfPanel.shared.isVisible {
            reset()
            return
        }
        
        let now = ProcessInfo.processInfo.systemUptime
        // 触发冷却时间（1.2 秒内不重复召唤）
        if now - lastTriggerTime < 1.2 {
            return
        }
        
        let currentPoint = NSEvent.mouseLocation
        guard let prev = lastPoint else {
            lastPoint = currentPoint
            shakeStartTime = now
            return
        }
        
        let dx = currentPoint.x - prev.x
        let dt = now - shakeStartTime
        
        // 如果两次采样间隔或超时超过 0.45 秒，重新计数
        if dt > 0.45 {
            reversals = 0
            shakeStartTime = now
            totalHorizontalTravel = 0
        }
        
        // 水平位移显著阈值（过滤微颤）
        if abs(dx) > 12 {
            let currentDir = dx > 0 ? 1 : -1
            totalHorizontalTravel += abs(dx)
            
            if lastDirection != 0 && currentDir != lastDirection {
                reversals += 1
                
                // 连续 3 次反向（右->左->右 或 左->右->左），且累计水平位移达到 50pt，用时在 0.45 秒内
                if reversals >= 3 && totalHorizontalTravel >= 50 && (now - shakeStartTime) <= 0.45 {
                    triggerSummon(at: currentPoint)
                    lastTriggerTime = now
                    reset()
                    return
                }
            }
            
            lastDirection = currentDir
            lastPoint = currentPoint
        }
    }
    
    private func triggerSummon(at point: NSPoint) {
        DispatchQueue.main.async {
            DropShelfPanel.shared.showNearMouse(mousePoint: point)
        }
    }
}
