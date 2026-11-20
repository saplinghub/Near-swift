import AppKit
import SwiftUI

class PetWindow: NSPanel {
    private var model: PetModel
    private var bundle: PetBundle?
    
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
    }
    
    @objc private func windowMoved() {
        PetManager.shared.handleWindowMoved()
        DropShelfPanel.shared.dismissShelf()
        ClipboardDrawerPanel.shared.dismissDrawer()
    }
    
    // 鼠标抬起时触发吸附检查与双击呼出抽屉
    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        PetManager.shared.finishDragging()
        
        // 双击桌宠：秒速切换随行文书阁抽屉！
        if event.clickCount == 2 {
            ClipboardDrawerPanel.shared.toggleNearPet(petFrame: self.frame)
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
        self.registerForDraggedTypes([
            .fileURL,
            NSPasteboard.PasteboardType("NSFilenamesPboardType"),
            .string,
            .tiff,
            .png
        ])
    }
    
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    @MainActor required dynamic init(rootView: Content) {
        super.init(rootView: rootView)
        self.registerForDraggedTypes([
            .fileURL,
            NSPasteboard.PasteboardType("NSFilenamesPboardType"),
            .string,
            .tiff,
            .png
        ])
    }
    
    // MARK: - NSDraggingDestination
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let pboard = sender.draggingPasteboard
        if let types = pboard.types, !types.isEmpty {
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                PetManager.shared.saySomething(text: "陛下要暂存此物？交给奴才便是！📦", type: .system)
                if let win = self.targetWindow {
                    DropShelfPanel.shared.showNearPet(petFrame: win.frame)
                }
            }
            return .copy
        }
        return []
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        // 关键：macOS 拖拽在更新移动时必须持续返回 .copy，否则系统会判定不允许放置并终止 drop
        return .copy
    }
    
    override func draggingExited(_ sender: NSDraggingInfo?) {
        // 鼠标移出桌宠区域时，不自动关闭托盘，方便用户继续将文件放入托盘
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pboard = sender.draggingPasteboard
        var urls: [URL] = []
        
        // 1. 尝试读取 NSURL 文件（优先 fileURL）
        if let readUrls = pboard.readObjects(forClasses: [NSURL.self], options: [
            NSPasteboard.ReadingOptionKey.urlReadingFileURLsOnly: true
        ]) as? [URL], !readUrls.isEmpty {
            urls = readUrls
        } else if let readUrls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !readUrls.isEmpty {
            urls = readUrls.filter { $0.isFileURL }
        }
        
        // 2. 兼容历史/传统 NSFilenamesPboardType
        if urls.isEmpty, let fileList = pboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = fileList.map { URL(fileURLWithPath: $0) }
        }
        
        // 3. 兼容字符串如果是 file:// 协议路径
        if urls.isEmpty, let str = pboard.string(forType: .string) {
            if str.hasPrefix("file://"), let u = URL(string: str) {
                urls = [u]
            } else if FileManager.default.fileExists(atPath: str) {
                urls = [URL(fileURLWithPath: str)]
            }
        }
        
        if !urls.isEmpty {
            DispatchQueue.main.async { [weak self] in
                DropStationManager.shared.storeFiles(urls: urls)
                if let win = self?.targetWindow {
                    DropShelfPanel.shared.showNearPet(petFrame: win.frame)
                }
            }
            return true
        }
        
        // 4. 尝试接收纯文本
        if let string = pboard.string(forType: .string), !string.isEmpty {
            DispatchQueue.main.async { [weak self] in
                DropStationManager.shared.storeText(string)
                if let win = self?.targetWindow {
                    DropShelfPanel.shared.showNearPet(petFrame: win.frame)
                }
            }
            return true
        }
        
        return false
    }
}
