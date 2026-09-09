import AppKit
import SwiftUI

/// 悬停在桌宠侧方环状/弧形展开的剪贴板与中转卡片面板
class RadialClipboardPanel: NSPanel {
    static let shared = RadialClipboardPanel()
    
    private var dismissWorkItem: DispatchWorkItem?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 380),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        let hostingView = NSHostingView(rootView: RadialClipboardView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    
    func showNearPet(petFrame: NSRect, isDockedLeft: Bool, isDockedRight: Bool) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelW: CGFloat = 280
        let panelH: CGFloat = 360
        
        // 智能侧向展开位置计算：若靠近屏幕右边缘，向左展开；否则向右展开
        var targetX: CGFloat = 0
        if isDockedRight || petFrame.midX > screen.midX {
            targetX = petFrame.minX - panelW - 12
        } else {
            targetX = petFrame.maxX + 12
        }
        
        var targetY = petFrame.midY - panelH / 2
        // 边界保护
        if targetY + panelH > screen.maxY - 10 {
            targetY = screen.maxY - panelH - 10
        }
        if targetY < screen.minY + 10 {
            targetY = screen.minY + 10
        }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: panelW, height: panelH), display: true)
        self.orderFrontRegardless()
    }
    
    func scheduleDismiss(delay: TimeInterval = 0.5) {
        dismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.orderOut(nil)
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    
    func cancelDismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
    }
    
    func dismissImmediately() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        self.orderOut(nil)
    }
}

/// 侧向卡片列表视图
struct RadialClipboardView: View {
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶部栏：标签与统计
            HStack {
                Label("御前文书暂存", systemImage: "tray.full.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.nearPrimary)
                
                Spacer()
                
                if !dropMgr.items.isEmpty {
                    Button(action: {
                        dropMgr.clearAll()
                    }) {
                        Text("清空中转")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            
            // 内容区域
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 8) {
                    // 1. 中转站专属项 (优先置顶)
                    if !dropMgr.items.isEmpty {
                        ForEach(dropMgr.items) { item in
                            DropItemRow(item: item)
                        }
                        Divider().padding(.horizontal, 10)
                    }
                    
                    // 2. 剪贴板最近项目 (最多展示 6 项)
                    if clipboardMgr.history.isEmpty && dropMgr.items.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 20))
                                .foregroundColor(.secondary.opacity(0.5))
                            Text("暂无文书与剪贴记录")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 30)
                    } else {
                        ForEach(clipboardMgr.history.prefix(6)) { item in
                            ClipboardItemRow(item: item)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
        }
        .frame(width: 280, height: 360)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 18)
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.2), radius: 14, x: 0, y: 6)
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
            }
        )
        // 鼠标移入卡片区域时保持显示，移出时计划隐藏
        .onHover { isHovered in
            if isHovered {
                RadialClipboardPanel.shared.cancelDismiss()
            } else {
                RadialClipboardPanel.shared.scheduleDismiss(delay: 0.4)
            }
        }
    }
}

/// 暂存中转项行
struct DropItemRow: View {
    let item: DropStationItem
    @ObservedObject var dropMgr = DropStationManager.shared
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.isImage ? "photo.fill" : (item.fileURL != nil ? "doc.fill" : "text.quote"))
                .font(.system(size: 13))
                .foregroundColor(.orange)
            
            Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            
            Spacer()
            
            Button(action: {
                dropMgr.removeItem(id: item.id)
            }) {
                Image(systemName: "xmark.circle")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.orange.opacity(0.3), lineWidth: 0.8)
        )
        // 左键点击直接打开文件或复制文本
        .onTapGesture {
            handleLeftClick()
        }
        // 右键快捷菜单
        .contextMenu {
            Button("复制内容") {
                copyContent()
            }
            if let url = item.fileURL {
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            Divider()
            Button("移除中转", role: .destructive) {
                dropMgr.removeItem(id: item.id)
            }
        }
        // 支持拖拽出窗口
        .onDrag {
            provideDragItem()
        }
    }
    
    private func handleLeftClick() {
        if let url = item.fileURL {
            NSWorkspace.shared.open(url)
        } else if let text = item.textContent {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄墨宝！", type: .fun, autoDismissDelay: 2.0))
        }
    }
    
    private func copyContent() {
        NSPasteboard.general.clearContents()
        if let url = item.fileURL {
            NSPasteboard.general.writeObjects([url as NSURL])
        } else if let text = item.textContent {
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
    
    private func provideDragItem() -> NSItemProvider {
        if let url = item.fileURL {
            return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        } else if let text = item.textContent {
            return NSItemProvider(object: text as NSString)
        }
        return NSItemProvider()
    }
}

/// 剪贴板记录单行
struct ClipboardItemRow: View {
    let item: ClipboardHistoryItem
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    
    var body: some View {
        HStack(spacing: 8) {
            // 图标 / 缩略图
            Group {
                switch item.type {
                case .text:
                    Image(systemName: "text.alignleft")
                        .font(.system(size: 12))
                        .foregroundColor(.blue)
                case .image:
                    if let path = item.imageCachePath, let nsImg = NSImage(contentsOfFile: path) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 22, height: 22)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 12))
                            .foregroundColor(.purple)
                    }
                case .file:
                    Image(systemName: "doc.text")
                        .font(.system(size: 12))
                        .foregroundColor(.green)
                }
            }
            .frame(width: 22, height: 22)
            
            // 文本信息
            VStack(alignment: .leading, spacing: 2) {
                Text(item.previewTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundColor(.primary)
                
                Text(timeAgo(date: item.timestamp))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.orange)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.6))
        )
        .contentShape(Rectangle())
        // 左键点击统一行为：
        // 1. 文本：复制到剪贴板
        // 2. 图片：弹出大图毛玻璃预览
        // 3. 文件：直接打开
        .onTapGesture {
            handleLeftClick()
        }
        // 右键点击统一行为：
        .contextMenu {
            Button(item.isPinned ? "取消固定" : "固定此项") {
                clipboardMgr.togglePin(id: item.id)
            }
            Button("复制到剪贴板") {
                clipboardMgr.copyItemToPasteboard(item)
                NotificationManager.shared.post(NearNotification(message: "已为陛下复制文卷！", type: .fun, autoDismissDelay: 2.0))
            }
            if item.type == .image, let path = item.imageCachePath {
                Button("全屏预览") {
                    ImageQuickLookPanel.shared.show(imagePath: path)
                }
            }
            if item.type == .file, let url = item.fileURL {
                Button("在访达中定位") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            Divider()
            Button("删除记录", role: .destructive) {
                clipboardMgr.deleteItem(id: item.id)
            }
        }
        // 支持拖拽出窗口
        .onDrag {
            provideDragItem()
        }
    }
    
    private func handleLeftClick() {
        switch item.type {
        case .text:
            clipboardMgr.copyItemToPasteboard(item)
            NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄完毕！📋", type: .fun, autoDismissDelay: 2.0))
        case .image:
            if let path = item.imageCachePath {
                ImageQuickLookPanel.shared.show(imagePath: path)
            }
        case .file:
            if let url = item.fileURL {
                NSWorkspace.shared.open(url)
            }
        }
    }
    
    private func provideDragItem() -> NSItemProvider {
        switch item.type {
        case .text:
            return NSItemProvider(object: (item.textContent ?? "") as NSString)
        case .image:
            if let path = item.imageCachePath {
                let url = URL(fileURLWithPath: path)
                return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
            }
        case .file:
            if let url = item.fileURL {
                return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
            }
        }
        return NSItemProvider()
    }
    
    private func timeAgo(date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分钟前" }
        if diff < 86400 { return "\(Int(diff / 3600))小时前" }
        return "\(Int(diff / 86400))天前"
    }
}
