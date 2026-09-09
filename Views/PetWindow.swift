import AppKit
import SwiftUI

class PetWindow: NSPanel {
    private var model: PetModel
    private var bundle: PetBundle?
    private var trackingArea: NSTrackingArea?
    
    // 鼠标悬停计时器：等待用户停留 0.8 秒后方展开，避免鼠标快速滑过时误触闪烁
    private var hoverShowWorkItem: DispatchWorkItem?
    
    init(contentRect: NSRect, model: PetModel, bundle: PetBundle? = nil) {
        self.model = model
        self.bundle = bundle
        
        // 强制窗口大小为 60x60
        let fixedRect = NSRect(x: contentRect.origin.x, y: contentRect.origin.y, width: 60, height: 60)
        
        super.init(
            contentRect: fixedRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.level = .floating 
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        // 允许背景拖拽
        self.isMovableByWindowBackground = true
        self.acceptsMouseMovedEvents = true
        
        let petView = PetContentView(model: model, bundle: bundle)
        let hostingView = PetHostingView(rootView: petView, window: self)
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
        
        // 监听移动以同步气泡与侧向面板
        NotificationCenter.default.addObserver(self, selector: #selector(windowMoved), name: NSWindow.didMoveNotification, object: self)
        
        setupTrackingArea()
    }
    
    private func setupTrackingArea() {
        guard let view = self.contentView else { return }
        if let old = trackingArea {
            view.removeTrackingArea(old)
        }
        let area = NSTrackingArea(
            rect: view.bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        view.addTrackingArea(area)
        self.trackingArea = area
    }
    
    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        
        // 规则 1：如果此时倒计时单行输入框正在展示，则坚决不展开剪贴板面板，防止冲突
        guard !QuickCountdownPanel.shared.isPanelVisible else { return }
        
        // 规则 2：鼠标移动到桌宠上方，延时 0.8 秒后平滑展开（既不会觉得慢，又杜绝了鼠标划过的误触发）
        hoverShowWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            // 再次校验：倒计时输入框如果在这 0.8s 内被唤起，取消展开
            if QuickCountdownPanel.shared.isPanelVisible { return }
            
            let isLeft = self.model.dockEdge == .left
            let isRight = self.model.dockEdge == .right
            RadialClipboardPanel.shared.showNearPet(petFrame: self.frame, isDockedLeft: isLeft, isDockedRight: isRight)
        }
        self.hoverShowWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: workItem)
    }
    
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        
        // 取消尚未触发的展开定时器
        hoverShowWorkItem?.cancel()
        hoverShowWorkItem = nil
        
        // 鼠标离开桌宠：延迟检查并收起剪贴板面板
        RadialClipboardPanel.shared.scheduleDismiss(delay: 0.5)
    }
    
    @objc private func windowMoved() {
        PetManager.shared.handleWindowMoved()
        // 移动桌宠时取消待展开任务并收起展开面板
        hoverShowWorkItem?.cancel()
        hoverShowWorkItem = nil
        RadialClipboardPanel.shared.dismissImmediately()
    }
    
    // 鼠标抬起时触发吸附检查与双击检查
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        PetManager.shared.finishDragging()
        
        // 双击桌宠检测：
        // 规则 3：双击桌宠时，无论当前是待展开还是已经展开剪贴板面板，立即强制完全收回，转而呼出倒计时输入框
        if event.clickCount == 2 {
            hoverShowWorkItem?.cancel()
            hoverShowWorkItem = nil
            RadialClipboardPanel.shared.dismissImmediately()
            QuickCountdownPanel.shared.showNearPet(petFrame: self.frame)
        }
    }
    
    // 桌宠不抢夺键盘焦点
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

/// 自定义 HostingView 处理拖拽中转站（NSView 原生实现 NSDraggingDestination）
class PetHostingView<Content: View>: NSHostingView<Content> {
    weak var targetWindow: PetWindow?
    
    init(rootView: Content, window: PetWindow) {
        self.targetWindow = window
        super.init(rootView: rootView)
        self.registerForDraggedTypes([.fileURL, .string, .tiff, .png])
    }
    
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @MainActor required dynamic init(rootView: Content) {
        super.init(rootView: rootView)
    }
    
    // MARK: - NSDraggingDestination
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let pboard = sender.draggingPasteboard
        if let types = pboard.types, !types.isEmpty {
            PetManager.shared.saySomething(text: "陛下要暂存此物？交给奴才便是！📦", type: .system)
            return .copy
        }
        return []
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pboard = sender.draggingPasteboard
        
        // 1. 尝试接收文件
        if let urls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            DropStationManager.shared.storeFiles(urls: urls)
            return true
        }
        
        // 2. 尝试接收文本
        if let string = pboard.string(forType: .string), !string.isEmpty {
            DropStationManager.shared.storeText(string)
            return true
        }
        
        return false
    }
}
