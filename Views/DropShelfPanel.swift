import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 百宝灵动托盘窗口（仿 Dropover / Yoink 体验）：拖拽文件靠近桌宠时或暂存文件时在身旁优雅展开
class DropShelfPanel: NSPanel {
    static let shared = DropShelfPanel()
    
    private var localMonitor: Any?
    private var globalMonitor: Any?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 280),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isMovableByWindowBackground = false
        
        let hostingView = DropShelfHostingView(rootView: DropShelfContentView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    
    func showNearPet(petFrame: NSRect) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 220
        let h: CGFloat = 280
        
        // 优先显示在桌宠右侧；若太靠右则摆在左侧
        var targetX = petFrame.maxX + 12
        if targetX + w > screen.maxX - 10 {
            targetX = petFrame.minX - w - 12
        }
        var targetY = petFrame.midY - h / 2
        if targetY < screen.minY + 10 { targetY = screen.minY + 10 }
        if targetY + h > screen.maxY - 10 { targetY = screen.maxY - h - 10 }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: w, height: h), display: true)
        self.orderFrontRegardless()
        setupMonitors()
    }
    
    /// 当用户拖拽文件摇晃鼠标时，直接在光标旁就地展开托盘
    func showNearMouse(mousePoint: NSPoint) {
        let screen = NSScreen.screens.first(where: { NSPointInRect(mousePoint, $0.frame) })?.visibleFrame ?? (NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
        let w: CGFloat = 220
        let h: CGFloat = 280
        
        // 默认显示在鼠标右下方，留出 20pt 间隙便于直接松手拖放
        var targetX = mousePoint.x + 20
        if targetX + w > screen.maxX - 10 {
            targetX = mousePoint.x - w - 20
        }
        var targetY = mousePoint.y - h / 2
        if targetY < screen.minY + 10 { targetY = screen.minY + 10 }
        if targetY + h > screen.maxY - 10 { targetY = screen.maxY - h - 10 }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: w, height: h), display: true)
        self.orderFrontRegardless()
        setupMonitors()
        
        PetManager.shared.saySomething(text: "陛下摇晃召唤，百宝托盘奉上！📦", type: .system)
    }
    
    func toggleNearPet(petFrame: NSRect) {
        if isVisible {
            dismissShelf()
        } else {
            showNearPet(petFrame: petFrame)
        }
    }
    
    func dismissShelf() {
        removeMonitors()
        self.orderOut(nil)
    }
    
    private func setupMonitors() {
        removeMonitors()
        
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.keyCode == 53 { // ESC 退出
                self.dismissShelf()
                return nil
            }
            return event
        }
        
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            let loc = NSEvent.mouseLocation
            if !self.frame.contains(loc) {
                DispatchQueue.main.async {
                    self.dismissShelf()
                }
            }
        }
    }
    
    private func removeMonitors() {
        if let l = localMonitor { NSEvent.removeMonitor(l); localMonitor = nil }
        if let g = globalMonitor { NSEvent.removeMonitor(g); globalMonitor = nil }
    }
}

/// 百宝托盘内部视图
struct DropShelfContentView: View {
    @ObservedObject var dropMgr = DropStationManager.shared
    @State private var isTargetedForDrop = false
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.orange)
                    Text("百宝托盘")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.primary)
                }
                
                Spacer()
                
                if !dropMgr.items.isEmpty {
                    Text("\(dropMgr.items.count)")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.15))
                        .foregroundColor(.orange)
                        .clipShape(Capsule())
                    
                    Button(action: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            dropMgr.clearAll()
                        }
                    }) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("清空托盘")
                }
                
                Button(action: {
                    DropShelfPanel.shared.dismissShelf()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.4))
            
            Divider()
            
            if dropMgr.items.isEmpty {
                // 空状态吸附区
                VStack(spacing: 8) {
                    Image(systemName: isTargetedForDrop ? "arrow.down.circle.fill" : "plus.rectangle.on.rectangle")
                        .font(.system(size: 28))
                        .foregroundColor(isTargetedForDrop ? .orange : .secondary.opacity(0.6))
                        .scaleEffect(isTargetedForDrop ? 1.15 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isTargetedForDrop)
                    
                    Text(isTargetedForDrop ? "松开即可暂存" : "拖入文件或文字暂存")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(
                            isTargetedForDrop ? Color.orange : Color.secondary.opacity(0.2),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                        )
                        .padding(10)
                )
            } else {
                // 已暂存列表
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 8) {
                        ForEach(dropMgr.items) { item in
                            ShelfCardRow(item: item) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    dropMgr.removeItem(id: item.id)
                                }
                            }
                        }
                    }
                    .padding(10)
                }
            }
        }
        .frame(width: 220, height: 280)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                Color.white.opacity(0.6)
            }
        )
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.6), lineWidth: 1)
        )
        .onDrop(of: [.fileURL, .text, .plainText], isTargeted: $isTargetedForDrop) { providers in
            handleDrop(providers: providers)
        }
    }
    
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                    if let urlData = data as? Data, let url = URL(dataRepresentation: urlData, relativeTo: nil) {
                        DispatchQueue.main.async {
                            dropMgr.storeFiles(urls: [url])
                        }
                    } else if let url = data as? URL {
                        DispatchQueue.main.async {
                            dropMgr.storeFiles(urls: [url])
                        }
                    }
                }
                handled = true
            } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.text.identifier, options: nil) { data, _ in
                    if let str = data as? String {
                        DispatchQueue.main.async {
                            dropMgr.storeText(str)
                        }
                    }
                }
                handled = true
            }
        }
        return handled
    }
}

/// 托盘中的单个卡片（支持再次拖拽飞出）
struct ShelfCardRow: View {
    let item: DropStationItem
    var onRemove: () -> Void
    @State private var isHovered = false
    
    var body: some View {
        HStack(spacing: 8) {
            let isMissing: Bool = {
                guard let url = item.fileURL else { return false }
                return !FileManager.default.fileExists(atPath: url.path)
            }()

            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .fill(isMissing ? Color.red.opacity(0.12) : (item.isImage ? Color.purple.opacity(0.12) : Color.orange.opacity(0.12)))
                    .frame(width: 28, height: 28)
                Image(systemName: isMissing ? "exclamationmark.triangle.fill" : (item.isImage ? "photo" : (item.fileURL != nil ? "doc.fill" : "text.quote")))
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isMissing ? .orange : (item.isImage ? .purple : .orange))
            }
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 11, weight: .medium))
                        .strikethrough(isMissing, color: .secondary)
                        .lineLimit(1)
                        .foregroundColor(isMissing ? .secondary : .nearTextPrimary)
                    
                    if isMissing {
                        Text("已移失")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.orange)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }
                
                Text(timeString(from: item.addedAt))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
            
            Spacer(minLength: 0)
            
            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(isHovered ? 0.95 : 0.8))
                .shadow(color: .black.opacity(isHovered ? 0.08 : 0.02), radius: isHovered ? 4 : 1, y: 1)
        )
        .onHover { h in
            isHovered = h
        }
        .onTapGesture(count: 2) {
            // 双击快速打开或访达定位
            if let url = item.fileURL {
                if FileManager.default.fileExists(atPath: url.path) {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } else {
                    NotificationManager.shared.post(NearNotification(
                        message: "「\(item.title)」在原文件夹已被删除或移动！",
                        type: .system,
                        autoDismissDelay: 3.0
                    ))
                }
            } else if let text = item.textContent {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        }
        .onDrag {
            if let url = item.fileURL {
                return NSItemProvider(object: url as NSURL)
            } else if let text = item.textContent {
                return NSItemProvider(object: text as NSString)
            }
            return NSItemProvider()
        }
    }
    
    private func timeString(from date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        return "\(diff / 3600) 小时前"
    }
}

/// 原生 AppKit 拖拽接收宿主（双重保障，支持直接拖入展开后的百宝托盘）
class DropShelfHostingView<Content: View>: NSHostingView<Content> {
    @MainActor required dynamic init(rootView: Content) {
        super.init(rootView: rootView)
        registerForDraggedTypes([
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
    
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }
    
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        return .copy
    }
    
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let pboard = sender.draggingPasteboard
        var urls: [URL] = []
        
        if let readUrls = pboard.readObjects(forClasses: [NSURL.self], options: [
            NSPasteboard.ReadingOptionKey.urlReadingFileURLsOnly: true
        ]) as? [URL], !readUrls.isEmpty {
            urls = readUrls
        } else if let readUrls = pboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !readUrls.isEmpty {
            urls = readUrls.filter { $0.isFileURL }
        }
        
        if urls.isEmpty, let fileList = pboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = fileList.map { URL(fileURLWithPath: $0) }
        }
        
        if !urls.isEmpty {
            DispatchQueue.main.async {
                DropStationManager.shared.storeFiles(urls: urls)
            }
            return true
        }
        
        if let string = pboard.string(forType: .string), !string.isEmpty {
            DispatchQueue.main.async {
                DropStationManager.shared.storeText(string)
            }
            return true
        }
        
        return false
    }
}
