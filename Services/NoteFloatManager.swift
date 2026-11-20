import AppKit
import SwiftUI
import Combine

/// 桌面灵动便签窗口管理器：统筹管理所有独立悬浮在桌面上的便利贴（Sticky Notes）
@MainActor
final class NoteFloatManager: ObservableObject {
    static let shared = NoteFloatManager()
    
    /// 当前正在桌面悬浮展示的便签窗口映射 (Note ID -> Panel)
    var openPanels: [UUID: NoteFloatPanel] = [:]
    
    private init() {}
    
    /// 计算新打开或新建便签在屏幕右侧的下一个不重叠阶梯坐标
    func nextAvailableCascadeFrame(defaultSize: NSSize = NSSize(width: 280, height: 300)) -> NSRect {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let topMargin: CGFloat = 60
        let rightMargin: CGFloat = 28
        let spacing: CGFloat = 16
        
        let availableHeight = screen.height - topMargin - 40
        let maxRows = max(1, Int(availableHeight / (defaultSize.height + spacing)))
        
        let openCount = openPanels.count
        let row = openCount % maxRows
        let col = openCount / maxRows
        
        let targetX = screen.maxX - rightMargin - defaultSize.width - CGFloat(col) * (defaultSize.width + spacing)
        let targetY = screen.maxY - topMargin - defaultSize.height - CGFloat(row) * (defaultSize.height + spacing)
        
        return NSRect(
            x: max(screen.minX + 10, targetX),
            y: max(screen.minY + 10, targetY),
            width: defaultSize.width,
            height: defaultSize.height
        )
    }

    /// 获取所有目前处于贴边收纳状态的面板
    var tuckedPanels: [NoteFloatPanel] {
        openPanels.values.filter { $0.state.isTucked }
    }

    /// 为贴边收纳的面板分配一个不与其他贴边卡片重叠的垂直 Y 坐标
    func allocateTuckedSlotY(for panel: NoteFloatPanel) -> CGFloat {
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        let otherTucked = openPanels.values.filter { $0.noteID != panel.noteID && $0.state.isTucked }
        
        // 初始尝试保持当前 panel 自身的 Y
        let candidateY = panel.frame.origin.y
        let minSpacing: CGFloat = 90
        
        // 检查是否有垂直重叠冲突
        let isColliding = otherTucked.contains { abs($0.frame.origin.y - candidateY) < minSpacing }
        if !isColliding {
            return min(max(candidateY, visible.minY + 20), visible.maxY - panel.frame.height - 20)
        }
        
        // 如果冲突，从屏幕顶部往下寻找第一个空隙插槽
        let topY = visible.maxY - 60 - panel.frame.height
        for slot in 0..<(otherTucked.count + 2) {
            let testY = topY - CGFloat(slot) * (minSpacing + 10)
            if !otherTucked.contains(where: { abs($0.frame.origin.y - testY) < minSpacing }) && testY >= visible.minY + 20 {
                return testY
            }
        }
        
        return min(max(candidateY, visible.minY + 20), visible.maxY - panel.frame.height - 20)
    }
    
    /// 打开单条便签作为桌面独立便利贴
    func open(noteID: UUID, centerOnMouse: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        
        // 若已打开，直接置顶激活并可重新定位
        if let existing = openPanels[noteID] {
            if centerOnMouse {
                let mouse = NSEvent.mouseLocation
                existing.setFrameOrigin(NSPoint(x: mouse.x - existing.frame.width / 2, y: mouse.y - existing.frame.height / 2))
            }
            existing.makeKeyAndOrderFront(nil)
            return
        }
        
        guard let note = NoteStore.shared.notes.first(where: { $0.id == noteID && $0.isActive }) else {
            return
        }
        
        let panel = NoteFloatPanel(note: note, centerOnMouse: centerOnMouse)
        openPanels[noteID] = panel
        
        if !note.isFloating {
            NoteStore.shared.toggleFloating(noteID)
        }
        
        panel.makeKeyAndOrderFront(nil)
    }
    
    /// 关闭单条桌面便利贴（收纳归档/收回便签库，不删数据）
    func close(noteID: UUID) {
        if let panel = openPanels.removeValue(forKey: noteID) {
            panel.orderOut(nil)
        }
        if let note = NoteStore.shared.notes.first(where: { $0.id == noteID }), note.isFloating {
            NoteStore.shared.toggleFloating(noteID)
        }
    }
    
    /// 新建一条便签并直接以桌面便利贴形态飞出展示（强制新建全新便签，未指定纸色时自动轮换彩虹和纸）
    @discardableResult
    func createAndFloat(title: String = "", body: String = "", color: Int? = nil) -> Note {
        let note = NoteStore.shared.create(title: title, body: body, color: color, forceNew: true)
        open(noteID: note.id, centerOnMouse: true)
        return note
    }
    
    /// 恢复上次退出时所有置于桌面上的便利贴
    func restoreFloatingNotes() {
        guard NoteFeature.isEnabled else { return }
        let floatingNotes = NoteStore.shared.activeNotes.filter(\.isFloating)
        for note in floatingNotes {
            open(noteID: note.id, centerOnMouse: false)
        }
    }
    
    /// 关闭所有桌面便利贴
    func closeAll() {
        for (_, panel) in openPanels {
            panel.orderOut(nil)
        }
        openPanels.removeAll()
    }
}
