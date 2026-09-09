import AppKit
import Foundation

/// 纯 AppKit 实现的高性能大图预览面板，彻底消除 SwiftUI NSHostingView 窗口尺寸极值约束循环导致的 AppKit 崩溃
class ImageQuickLookPanel: NSPanel {
    static let shared = ImageQuickLookPanel()
    
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    
    // UI 控件
    private let visualEffectView = NSVisualEffectView()
    private let imageView = NSImageView()
    private let closeButton = NSButton()
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 480),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = true
        
        setupViews()
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    private func setupViews() {
        // 毛玻璃背景容器
        visualEffectView.blendingMode = .behindWindow
        visualEffectView.material = .hudWindow
        visualEffectView.state = .active
        visualEffectView.wantsLayer = true
        visualEffectView.layer?.cornerRadius = 16
        visualEffectView.layer?.masksToBounds = true
        visualEffectView.layer?.borderWidth = 1.0
        visualEffectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.2).cgColor
        visualEffectView.autoresizingMask = [.width, .height]
        
        // 图片展示控件
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = 10
        imageView.layer?.masksToBounds = true
        
        // 关闭按钮
        closeButton.bezelStyle = .regularSquare
        closeButton.isBordered = false
        closeButton.wantsLayer = true
        let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .regular)
        let closeImg = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "关闭")?.withSymbolConfiguration(config)
        closeButton.image = closeImg
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.85)
        closeButton.target = self
        closeButton.action = #selector(dismissPanel)
        
        visualEffectView.addSubview(imageView)
        visualEffectView.addSubview(closeButton)
        self.contentView = visualEffectView
    }
    
    /// 展示指定路径的大图预览
    func show(imagePath: String) {
        // 1. 文件存在性与有效性校验
        guard FileManager.default.fileExists(atPath: imagePath) else {
            Logger.shared.log("[ImageQuickLookPanel] 预览失败：文件在磁盘不存在 \(imagePath)")
            NotificationManager.shared.post(NearNotification(message: "该画卷原文件已被清理或不存在！", type: .system, autoDismissDelay: 2.5))
            return
        }
        
        guard let nsImage = NSImage(contentsOfFile: imagePath), nsImage.isValid else {
            Logger.shared.log("[ImageQuickLookPanel] 预览失败：无法解码图片 \(imagePath)")
            NotificationManager.shared.post(NearNotification(message: "画卷格式损坏，无法打开预览！", type: .system, autoDismissDelay: 2.5))
            return
        }
        
        // 2. 根据主屏幕与图片长宽比计算合理显示尺寸
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = min(750, screen.width * 0.75)
        let maxH = min(620, screen.height * 0.75)
        
        var imgW = nsImage.size.width
        var imgH = nsImage.size.height
        
        if imgW <= 0 || imgH <= 0 {
            imgW = 300
            imgH = 200
        }
        
        let ratio = min(maxW / imgW, maxH / imgH, 1.0)
        var targetW = max(220, imgW * ratio)
        var targetH = max(160, imgH * ratio)
        
        if targetW > maxW { targetW = maxW }
        if targetH > maxH { targetH = maxH }
        
        let padding: CGFloat = 12
        let windowW = targetW + padding * 2
        let windowH = targetH + padding * 2
        
        let targetX = screen.midX - windowW / 2
        let targetY = screen.midY - windowH / 2
        
        // 3. 布局原生视图
        imageView.image = nsImage
        imageView.frame = NSRect(x: padding, y: padding, width: targetW, height: targetH)
        
        let btnSize: CGFloat = 26
        closeButton.frame = NSRect(x: windowW - btnSize - 8, y: windowH - btnSize - 8, width: btnSize, height: btnSize)
        
        // 4. 显示窗口
        self.setFrame(NSRect(x: targetX, y: targetY, width: windowW, height: windowH), display: true)
        self.alphaValue = 0
        self.makeKeyAndOrderFront(nil)
        
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            self.animator().alphaValue = 1.0
        }
        
        NSApp.activate(ignoringOtherApps: true)
        setupEventMonitors()
    }
    
    @objc func dismissPanel() {
        removeEventMonitors()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            self.animator().alphaValue = 0.0
        }, completionHandler: {
            self.orderOut(nil)
            self.imageView.image = nil
        })
    }
    
    private func setupEventMonitors() {
        removeEventMonitors()
        
        // 监听 ESC 键与窗口外点击
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.type == .keyDown && event.keyCode == 53 { // ESC 键退出
                self.dismissPanel()
                return nil
            }
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                let clickLocation = NSEvent.mouseLocation
                if !self.frame.contains(clickLocation) {
                    self.dismissPanel()
                    return event
                }
            }
            return event
        }
        
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            let clickLocation = NSEvent.mouseLocation
            if !self.frame.contains(clickLocation) {
                DispatchQueue.main.async {
                    self.dismissPanel()
                }
            }
        }
    }
    
    private func removeEventMonitors() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalEventMonitor {
            NSEvent.removeMonitor(global)
            globalEventMonitor = nil
        }
    }
}
