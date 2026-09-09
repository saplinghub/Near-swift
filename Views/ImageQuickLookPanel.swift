import AppKit
import SwiftUI

/// 极简图片大图预览面板（点击图片条目快速弹出，按 ESC 或点击空白退出）
class ImageQuickLookPanel: NSPanel {
    static let shared = ImageQuickLookPanel()
    
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    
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
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    func show(imagePath: String) {
        guard let nsImage = NSImage(contentsOfFile: imagePath) else { return }
        
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = min(700, screen.width * 0.7)
        let maxH = min(600, screen.height * 0.7)
        
        var targetW = nsImage.size.width
        var targetH = nsImage.size.height
        
        if targetW > maxW || targetH > maxH {
            let ratio = min(maxW / targetW, maxH / targetH)
            targetW *= ratio
            targetH *= ratio
        }
        
        targetW = max(200, targetW)
        targetH = max(150, targetH)
        
        let targetX = screen.midX - targetW / 2
        let targetY = screen.midY - targetH / 2
        
        let rootView = ImageQuickLookView(image: nsImage, path: imagePath, onDismiss: { [weak self] in
            self?.dismissPanel()
        })
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: targetW, height: targetH), display: true)
        self.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        setupEventMonitors()
    }
    
    func dismissPanel() {
        removeEventMonitors()
        self.orderOut(nil)
    }
    
    private func setupEventMonitors() {
        removeEventMonitors()
        
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.type == .keyDown && event.keyCode == 53 { // ESC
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

struct ImageQuickLookView: View {
    let image: NSImage
    let path: String
    var onDismiss: () -> Void
    
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .padding(8)
            
            // 关闭按钮
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundColor(.white.opacity(0.8))
                    .padding(12)
            }
            .buttonStyle(.plain)
        }
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.25), lineWidth: 1)
        )
    }
}
