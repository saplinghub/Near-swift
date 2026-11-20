import AppKit
import SwiftUI

/// 桌面便签交互与缩边状态模型
final class NoteFloatState: ObservableObject {
    @Published var isTucked: Bool = false
    @Published var isTuckedCollapsed: Bool = false
}

/// 桌面灵动便签窗口（全新 2.0 独立便利贴形态）：
/// 支持全屏自由拖拽、边框缩放、8色和纸、可靠置顶切换、屏幕右侧贴边自动缩边与位置自动持久化
class NoteFloatPanel: NSPanel {
    let noteID: UUID
    let state = NoteFloatState()
    
    private var moveObserver: Any?
    private var resizeObserver: Any?
    private var tuckTrackingTimer: Timer?
    private var tuckLeaveTicks: Int = 0
    private var untuckedX: CGFloat?
    
    init(note: Note, centerOnMouse: Bool = false) {
        self.noteID = note.id
        
        // 初始尺寸与位置计算：升级为 280x300，彻底解决工具栏拥挤展示不全的问题
        let defaultWidth: CGFloat = 280
        let defaultHeight: CGFloat = 300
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
           w >= 220 && h >= 180 {
            rect = NSRect(x: x, y: y, width: w, height: h)
            if !screen.intersects(rect) {
                rect = NoteFloatManager.shared.nextAvailableCascadeFrame(defaultSize: NSSize(width: defaultWidth, height: defaultHeight))
            }
        } else {
            // 采用多便签自动向下阶梯防重叠布局
            rect = NoteFloatManager.shared.nextAvailableCascadeFrame(defaultSize: NSSize(width: defaultWidth, height: defaultHeight))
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
        self.minSize = NSSize(width: 250, height: 200)
        self.isMovableByWindowBackground = true
        
        // 关键设置：作为非自动隐藏浮动面板，跨空间常驻
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        // 遵循存储记录精准初始化窗口层级（解决置顶失效与被外部应用遮挡）
        updatePinLevel(isPinned: note.isPinned)
        
        let contentView = NoteFloatContentView(noteID: note.id, panel: self, state: self.state)
        let hostingView = NSHostingView(rootView: contentView)
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
        
        setupObservers()
    }
    
    // 允许窗口部分移出屏幕以便呈现优雅的右侧边缘标签（Tab）形态
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    // MARK: - 可靠置顶层级控制
    func updatePinLevel(isPinned: Bool) {
        if isPinned {
            // 置顶状态：极高浮动层级（永不被其他应用普通或浮动窗口覆盖）
            self.level = NSWindow.Level(Int(CGWindowLevelForKey(.floatingWindow)) + 2)
        } else {
            // 正常状态：普通窗口层级，前台活跃时浮现，切换至其他应用时自然让位
            self.level = .normal
        }
    }
    
    // MARK: - 贴边收纳与自动缩边 (Edge Tuck & Tab)
    
    func toggleEdgeTuck() {
        if state.isTucked {
            untuck()
        } else {
            tuckToRightEdge()
        }
    }
    
    func tuckToRightEdge() {
        let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        untuckedX = self.frame.origin.x
        state.isTucked = true
        
        // 自动计算独立不重叠的贴边 Y 插槽
        let targetY = NoteFloatManager.shared.allocateTuckedSlotY(for: self)
        
        // 3D 歇靠卡片停靠宽度（屏幕内露出 76pt 立体预览折页）
        let tuckedVisibleWidth: CGFloat = 76
        let targetFrame = NSRect(
            x: visible.maxX - tuckedVisibleWidth,
            y: targetY,
            width: self.frame.width,
            height: self.frame.height
        )
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().setFrame(targetFrame, display: true)
        }
        state.isTuckedCollapsed = true
        startTuckTracking()
    }
    
    func untuck() {
        guard state.isTucked else { return }
        stopTuckTracking()
        state.isTucked = false
        state.isTuckedCollapsed = false
        
        let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        let targetX = untuckedX ?? (visible.maxX - self.frame.width - 28)
        let safeX = min(max(targetX, visible.minX + 10), visible.maxX - self.frame.width - 10)
        
        let targetFrame = NSRect(
            x: safeX,
            y: self.frame.origin.y,
            width: self.frame.width,
            height: self.frame.height
        )
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().setFrame(targetFrame, display: true)
        }
        persistFrame()
    }
    
    private func expandTucked() {
        guard state.isTucked && state.isTuckedCollapsed else { return }
        state.isTuckedCollapsed = false
        self.orderFront(nil) // 展开时浮于顶层，避免被其他贴边卡片遮挡
        
        let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        let targetFrame = NSRect(
            x: visible.maxX - self.frame.width - 12,
            y: self.frame.origin.y,
            width: self.frame.width,
            height: self.frame.height
        )
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.animator().setFrame(targetFrame, display: true)
        }
    }
    
    private func collapseTucked() {
        guard state.isTucked && !state.isTuckedCollapsed else { return }
        state.isTuckedCollapsed = true
        
        let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let visible = screen.visibleFrame
        let tuckedVisibleWidth: CGFloat = 76
        let targetFrame = NSRect(
            x: visible.maxX - tuckedVisibleWidth,
            y: self.frame.origin.y,
            width: self.frame.width,
            height: self.frame.height
        )
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.26
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            self.animator().setFrame(targetFrame, display: true)
        }
    }
    
    private func startTuckTracking() {
        stopTuckTracking()
        tuckLeaveTicks = 0
        tuckTrackingTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            self?.checkTuckHover()
        }
    }
    
    private func stopTuckTracking() {
        tuckTrackingTimer?.invalidate()
        tuckTrackingTimer = nil
        tuckLeaveTicks = 0
    }
    
    private func checkTuckHover() {
        guard state.isTucked else {
            stopTuckTracking()
            return
        }
        let mouse = NSEvent.mouseLocation
        let isOver = self.frame.insetBy(dx: -4, dy: -4).contains(mouse)
        
        if isOver {
            tuckLeaveTicks = 0
            if state.isTuckedCollapsed {
                expandTucked()
            }
        } else {
            if !state.isTuckedCollapsed {
                tuckLeaveTicks += 1
                if tuckLeaveTicks >= 3 { // 鼠标离开 0.36 秒自动缩入边缘标签
                    collapseTucked()
                }
            }
        }
    }
    
    private func setupObservers() {
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            // 若用户手动将便签往屏幕中间拖拽，优雅解除贴边收纳
            if self.state.isTucked && !self.state.isTuckedCollapsed {
                let screen = self.screen ?? NSScreen.main ?? NSScreen.screens.first!
                if self.frame.maxX < screen.visibleFrame.maxX - 40 {
                    self.stopTuckTracking()
                    self.state.isTucked = false
                    self.state.isTuckedCollapsed = false
                }
            }
            if !self.state.isTucked {
                self.persistFrame()
            }
        }
        
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification,
            object: self,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, !self.state.isTucked else { return }
            self.persistFrame()
        }
    }
    
    private func persistFrame() {
        NoteStore.shared.updateFloatFrame(id: noteID, frame: self.frame)
    }
    
    deinit {
        stopTuckTracking()
        if let m = moveObserver { NotificationCenter.default.removeObserver(m) }
        if let r = resizeObserver { NotificationCenter.default.removeObserver(r) }
    }
    
    // MARK: - 快捷键拦截 (⌘W 关闭, ⌘P 置顶, ⌘E 贴边收纳, ⌘1~8 换色)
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
            if let note = NoteStore.shared.notes.first(where: { $0.id == noteID }) {
                let nextPinned = !note.isPinned
                NoteStore.shared.togglePin(noteID)
                updatePinLevel(isPinned: nextPinned)
            }
            return true
        }
        if chars == "e" {
            toggleEdgeTuck()
            return true
        }
        if let num = Int(chars), num >= 1 && num <= 8 {
            NoteStore.shared.setColor(num - 1, for: noteID)
            return true
        }
        
        return super.performKeyEquivalent(with: event)
    }
}
