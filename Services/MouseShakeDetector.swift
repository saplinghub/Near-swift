import AppKit
import Foundation

/// 拖拽时摇晃鼠标检测器（仿 Dropover / Yoink 体验）：
/// 当用户在全局（Finder / 其他 App）拖拽外部文件/文本时（左键按住拖动），若快速左右摇晃鼠标，即可就地呼出百宝托盘。
///
/// 核心防误触保护（三重熔断机制）：
/// 1. 严格区分「拖动应用窗口」与「拖拽文件」：
///    - 拖动普通应用窗口（Chrome/VS Code/访达标题栏）时，系统绝不创建 NSPasteboard.Name.drag 会话，changeCount 不变；
///    - 只有当真正拖拽文件/文本时，NSPasteboard.Name.drag 才会写入数据并递增 changeCount。
///    - 绝不在普通拖动窗口时误触！
/// 2. 严格排除桌宠拖拽（PetManager.isDragging）与桌宠/本 App 窗口范围。
/// 3. 摇晃速率、幅度与反向次数多重滤波。
final class MouseShakeDetector {
    static let shared = MouseShakeDetector()
    
    private var globalMonitor: Any?
    private weak var storageManager: StorageManager?
    
    // 粘贴板拖拽会话探测
    private var lastDragChangeCount: Int = -1
    private var mouseDownDragChangeCount: Int = -1
    private var isActualDragActive: Bool = false
    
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
        
        lastDragChangeCount = NSPasteboard(name: .drag).changeCount
        mouseDownDragChangeCount = lastDragChangeCount
        
        // 监听外部全局鼠标事件
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            self?.handleEvent(event)
        }
    }
    
    func stop() {
        if let g = globalMonitor {
            NSEvent.removeMonitor(g)
            globalMonitor = nil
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
        
        let dragPboard = NSPasteboard(name: .drag)
        let currentChangeCount = dragPboard.changeCount
        
        if event.type == .leftMouseDown {
            mouseDownDragChangeCount = currentChangeCount
            isActualDragActive = false
            reset()
            return
        }
        
        if event.type == .leftMouseUp {
            isActualDragActive = false
            lastDragChangeCount = currentChangeCount
            reset()
            return
        }
        
        guard event.type == .leftMouseDragged else { return }
        
        // 1. 严格判断是否处于真实的文件/数据拖拽会话中
        // 普通移动应用窗口绝对不会导致 dragPboard 的 changeCount 变动！
        if currentChangeCount != mouseDownDragChangeCount || currentChangeCount != lastDragChangeCount {
            if let types = dragPboard.types, !types.isEmpty {
                let hasDraggableData = types.contains(where: {
                    $0 == .fileURL ||
                    $0.rawValue.contains("file") ||
                    $0.rawValue == "NSFilenamesPboardType" ||
                    $0 == .string ||
                    $0 == .png ||
                    $0 == .tiff
                })
                if hasDraggableData {
                    isActualDragActive = true
                    lastDragChangeCount = currentChangeCount
                }
            }
        }
        
        // 关键防线：若用户只是按住鼠标左键在移动普通窗口，坚决不响应摇晃！
        guard isActualDragActive else {
            return
        }
        
        // 2. 若桌宠正在被用户拖拽移动，绝对不触发中转站！
        if PetManager.shared.model.isDragging {
            reset()
            return
        }
        
        let currentPoint = NSEvent.mouseLocation
        
        // 3. 若鼠标当前位于桌宠窗口或附近（用户正在拖拽或把玩桌宠），严格忽略
        if let petWin = PetManager.shared.petWindow, petWin.isVisible {
            if petWin.frame.insetBy(dx: -25, dy: -25).contains(currentPoint) {
                reset()
                return
            }
        }
        
        // 4. 若鼠标当前位于 Near 的任何已有可见窗口内，严格忽略内部拖拽
        for window in NSApp.windows where window.isVisible {
            guard !(window is DropShelfPanel) else { continue }
            if window.frame.contains(currentPoint) {
                reset()
                return
            }
        }
        
        // 5. 若托盘已经处于可见状态，不再重复检测
        if DropShelfPanel.shared.isVisible {
            reset()
            return
        }
        
        let now = ProcessInfo.processInfo.systemUptime
        // 触发冷却时间（1.2 秒内不重复召唤）
        if now - lastTriggerTime < 1.2 {
            return
        }
        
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
