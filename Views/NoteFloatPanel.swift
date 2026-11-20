import AppKit
import SwiftUI

/// 桌面灵动便签窗口（全新 2.0 独立便利贴形态）：
/// 支持全屏自由拖拽、边框缩放、纸色主题、置顶切换与位置自动持久化
class NoteFloatPanel: NSPanel {
    let noteID: UUID
    private var moveObserver: Any?
    private var resizeObserver: Any?
    
    init(note: Note, centerOnMouse: Bool = false) {
        self.noteID = note.id
        
        // 初始尺寸与位置计算
        let defaultWidth: CGFloat = 240
        let defaultHeight: CGFloat = 260
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        
        var rect: NSRect
        if centerOnMouse {
            let mouse = NSEvent.mouseLocation
            rect = NSRect(
                x: min(max(mouse.x - defaultWidth / 2, screen.minX + 10), screen.maxX - defaultWidth - 10),
                y: min(max(mouse.y - defaultHeight / 2, screen.minY + 10), screen.maxY - defaultHeight - 10),
                width: defaultWidth,
                height: defaultHeight
            )
        } else if let x = note.floatFrameX, let y = note.floatFrameY,
           let w = note.floatFrameW, let h = note.floatFrameH,
           w >= 180 && h >= 160 {
            rect = NSRect(x: x, y: y, width: w, height: h)
            // 确保窗口在有效屏幕范围内
            if !screen.intersects(rect) {
                rect.origin.x = screen.midX - w / 2
                rect.origin.y = screen.midY - h / 2
            }
        } else {
            rect = NSRect(
                x: screen.maxX - defaultWidth - 40,
                y: screen.maxY - defaultHeight - 60,
                width: defaultWidth,
                height: defaultHeight
            )
        }
        
        super.init(
            contentRect: rect,
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        
        self.titleVisibility = .hidden
        self.titlebarAppearsTransparent = true
        self.standardWindowButton(.closeButton)?.isHidden = true
        self.standardWindowButton(.miniaturizeButton)?.isHidden = true
        self.standardWindowButton(.zoomButton)?.isHidden = true
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.minSize = NSSize(width: 190, height: 160)
        self.isMovableByWindowBackground = true
        // 桌面独立便利贴默认始终浮动在桌面各窗口之上，绝不被普通应用盖住
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        let contentView = NoteFloatContentView(noteID: note.id, panel: self)
        let hostingView = NSHostingView(rootView: contentView)
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
        
        setupObservers()
    }
    
    private func setupObservers() {
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            self?.persistFrame()
        }
        
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            self?.persistFrame()
        }
    }
    
    private func persistFrame() {
        NoteStore.shared.updateFloatFrame(id: noteID, frame: self.frame)
    }
    
    deinit {
        if let m = moveObserver { NotificationCenter.default.removeObserver(m) }
        if let r = resizeObserver { NotificationCenter.default.removeObserver(r) }
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    // MARK: - 快捷键拦截 (⌘W 关闭便签, ⌘1~8 换色, ⌘P 置顶)
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if chars == "w" {
            NoteFloatManager.shared.close(noteID: noteID)
            return true
        }
        if chars == "p" {
            NoteStore.shared.togglePin(noteID)
            if let note = NoteStore.shared.notes.first(where: { $0.id == noteID }) {
                self.level = note.isPinned ? .floating : .normal
            }
            return true
        }
        if let num = Int(chars), num >= 1 && num <= 8 {
            NoteStore.shared.setColor(num - 1, for: noteID)
            return true
        }
        
        return super.performKeyEquivalent(with: event)
    }
}
