import AppKit
import SwiftUI
import Combine

/// 桌面灵动便签窗口管理器：统筹管理所有独立悬浮在桌面上的便利贴（Sticky Notes）
@MainActor
final class NoteFloatManager: ObservableObject {
    static let shared = NoteFloatManager()
    
    /// 当前正在桌面悬浮展示的便签窗口映射 (Note ID -> Panel)
    private var openPanels: [UUID: NoteFloatPanel] = [:]
    
    private init() {}
    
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
