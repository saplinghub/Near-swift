import AppKit
import SwiftUI

/// 完整矩形剪贴板与中转站管理窗口（类似 Dock 栏点击展开后的完整网格弹窗）
class ClipboardHistoryModalPanel: NSPanel {
    static let shared = ClipboardHistoryModalPanel()
    
    private var localMonitor: Any?
    private var globalMonitor: Any?
    
    private var isDraggingWindow = false
    private var dragInitialMouseLoc: NSPoint = .zero
    private var dragInitialWindowOrigin: NSPoint = .zero

    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 500),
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
        
        let hostingView = NSHostingView(rootView: ClipboardHistoryModalView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    func startDraggingWindow() {
        self.dragInitialMouseLoc = NSEvent.mouseLocation
        self.dragInitialWindowOrigin = self.frame.origin
        self.isDraggingWindow = true
    }
    
    func updateDraggingWindow() {
        guard isDraggingWindow else { return }
        let currentMouse = NSEvent.mouseLocation
        let dx = currentMouse.x - dragInitialMouseLoc.x
        let dy = currentMouse.y - dragInitialMouseLoc.y
        let newOrigin = NSPoint(x: dragInitialWindowOrigin.x + dx, y: dragInitialWindowOrigin.y + dy)
        self.setFrameOrigin(newOrigin)
    }
    
    func endDraggingWindow() {
        self.isDraggingWindow = false
    }
    
    func showNearPet(petFrame: NSRect) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 340
        let h: CGFloat = 500
        
        var targetX = petFrame.midX - w / 2
        var targetY = petFrame.maxY + 15
        
        if targetY + h > screen.maxY - 10 {
            targetY = petFrame.minY - h - 15
        }
        if targetX < screen.minX + 10 { targetX = screen.minX + 10 }
        if targetX + w > screen.maxX - 10 { targetX = screen.maxX - w - 10 }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: w, height: h), display: true)
        self.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        setupMonitors()
    }
    
    func dismissPanel() {
        removeMonitors()
        self.orderOut(nil)
    }
    
    private func setupMonitors() {
        removeMonitors()
        
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.type == .keyDown && event.keyCode == 53 { // ESC 键取消退出
                self.dismissPanel()
                return nil
            }
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                let loc = NSEvent.mouseLocation
                if !self.frame.contains(loc) {
                    self.dismissPanel()
                    return event
                }
            }
            return event
        }
        
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            let loc = NSEvent.mouseLocation
            if !self.frame.contains(loc) {
                DispatchQueue.main.async {
                    self.dismissPanel()
                }
            }
        }
    }
    
    private func removeMonitors() {
        if let l = localMonitor { NSEvent.removeMonitor(l); localMonitor = nil }
        if let g = globalMonitor { NSEvent.removeMonitor(g); globalMonitor = nil }
    }
}

/// 分类标签
enum ModalFilterTab: String, CaseIterable {
    case all = "全部"
    case drop = "中转"
    case clipboard = "剪贴"
    case pinned = "置顶"
}

/// 弹窗展示的统一条目结构（中转站与剪贴板统一按操作时间排序）
enum ModalUnifiedItem: Identifiable {
    case drop(DropStationItem)
    case clipboard(ClipboardHistoryItem)
    
    var id: String {
        switch self {
        case .drop(let item): return "drop_\(item.id.uuidString)"
        case .clipboard(let item): return "clip_\(item.id.uuidString)"
        }
    }
    
    /// 操作时间：用户何时复制、剪切或拖拽放入中转站
    var timestamp: Date {
        switch self {
        case .drop(let item): return item.addedAt
        case .clipboard(let item): return item.timestamp
        }
    }
    
    var isPinned: Bool {
        switch self {
        case .drop: return false
        case .clipboard(let item): return item.isPinned
        }
    }
}

/// 完整毛玻璃现代弹窗视图
struct ClipboardHistoryModalView: View {
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    @State private var searchText: String = ""
    @State private var selectedTab: ModalFilterTab = .all
    @State private var hoveredRowId: String? = nil
    @State private var showClearConfirm: Bool = false
    
    // 过滤中转数据（按添加操作时间倒序：最新在最前）
    var filteredDrop: [DropStationItem] {
        if selectedTab == .clipboard || selectedTab == .pinned { return [] }
        var list = dropMgr.items
        if !searchText.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                ($0.textContent?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }
        return list.sorted { $0.addedAt > $1.addedAt }
    }
    
    // 过滤剪贴板数据（按剪贴操作时间倒序：最新在最前）
    var filteredClipboard: [ClipboardHistoryItem] {
        if selectedTab == .drop { return [] }
        var list = clipboardMgr.history
        if selectedTab == .pinned {
            list = list.filter { $0.isPinned }
        }
        if !searchText.isEmpty {
            list = list.filter {
                $0.previewTitle.localizedCaseInsensitiveContains(searchText) ||
                ($0.textContent?.localizedCaseInsensitiveContains(searchText) ?? false)
            }
        }
        return list.sorted { $0.timestamp > $1.timestamp }
    }
    
    // 统一排序列表：置顶优先，其余按用户操作时间倒序（最新的排在最前面）
    var unifiedItems: [ModalUnifiedItem] {
        var items: [ModalUnifiedItem] = []
        for d in filteredDrop {
            items.append(.drop(d))
        }
        for c in filteredClipboard {
            items.append(.clipboard(c))
        }
        return items.sorted { a, b in
            if a.isPinned != b.isPinned {
                return a.isPinned && !b.isPinned
            }
            return a.timestamp > b.timestamp
        }
    }
    
    var totalCount: Int {
        unifiedItems.count
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶部标题与快速搜索栏（支持全区域拖动）
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    // 渐变图标
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [.nearPrimary, .nearSecondary], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 24, height: 24)
                        Image(systemName: "tray.full.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    
                    Text("随行文书阁")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.primary)
                    
                    Spacer()
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { gesture in
                            if gesture.translation.width != 0 || gesture.translation.height != 0 {
                                ClipboardHistoryModalPanel.shared.updateDraggingWindow()
                            }
                        }
                        .onEnded { _ in
                            ClipboardHistoryModalPanel.shared.endDraggingWindow()
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { gesture in
                            if gesture.translation == .zero {
                                ClipboardHistoryModalPanel.shared.startDraggingWindow()
                            }
                        }
                )
                .overlay(
                    HStack {
                        Spacer()
                        // 一键清理未置顶文书
                        Button(action: {
                            showClearConfirm = true
                        }) {
                            Image(systemName: "trash.circle")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("一键清理未置顶的历史剪贴与中转站")
                        
                        // 关闭按钮
                        Button(action: {
                            ClipboardHistoryModalPanel.shared.dismissPanel()
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary.opacity(0.6))
                        }
                        .buttonStyle(.plain)
                    }
                )
                
                // 搜索框
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                        .font(.system(size: 11))
                    
                    TextField("检索文本、图片与文书...", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                    
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                                .font(.system(size: 11))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.primary.opacity(0.08), lineWidth: 0.8)
                        )
                )
                
                // 分类切换胶囊 Tab
                HStack(spacing: 4) {
                    ForEach(ModalFilterTab.allCases, id: \.self) { tab in
                        Button(action: {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                                selectedTab = tab
                            }
                        }) {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: selectedTab == tab ? .semibold : .regular))
                                .foregroundColor(selectedTab == tab ? .white : .secondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(selectedTab == tab ? Color.nearPrimary : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)
            
            Divider().opacity(0.4)
            
            // MARK: - 滚动内容列表（按操作时间倒序统一排列）
            ScrollView {
                LazyVStack(spacing: 6) {
                    // 如果有内容，直接按统一步调呈现（置顶优先，其余按操作时间由新到旧排列）
                    if !unifiedItems.isEmpty {
                        ForEach(unifiedItems) { item in
                            switch item {
                            case .drop(let dropItem):
                                ModalDropCardRow(
                                    item: dropItem,
                                    isHovered: hoveredRowId == item.id,
                                    onHover: { h in
                                        hoveredRowId = h ? item.id : nil
                                    }
                                )
                            case .clipboard(let clipItem):
                                ModalClipboardCardRow(
                                    item: clipItem,
                                    isHovered: hoveredRowId == item.id,
                                    onHover: { h in
                                        hoveredRowId = h ? item.id : nil
                                    }
                                )
                            }
                        }
                    } else {
                        // 空态展示
                        VStack(spacing: 10) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 30))
                                .foregroundColor(.secondary.opacity(0.35))
                            
                            Text(searchText.isEmpty ? "暂无文书记录\n拖放文件到桌宠或复制即可收录" : "未找到匹配的文书")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(3)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 50)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            
            Divider().opacity(0.4)
            
            // MARK: - 底部快捷操作与辅助信息
            HStack {
                Text("共 \(totalCount) 项文书")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                
                Spacer()
                
                HStack(spacing: 8) {
                    Text("单击复制/打开")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.7))
                    
                    Text("ESC退出")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.7))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.2))
        }
        .frame(width: 340, height: 500)
        .background(
            ZStack {
                // 系统原生高质量磨砂毛玻璃
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
                    .allowsHitTesting(false)
                
                // 优雅细腻浅白渐变描边
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.35), Color.white.opacity(0.1)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .alert("确定一键清理文书吗？", isPresented: $showClearConfirm) {
            Button("确认清理", role: .destructive) {
                clipboardMgr.clearUnpinnedHistory()
                dropMgr.clearAll()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清空所有临时中转文件，以及剪贴板中未置顶的历史记录（已置顶的文书将安全保留）。")
        }
    }
}

// MARK: - 现代化中转站卡片行
struct ModalDropCardRow: View {
    let item: DropStationItem
    let isHovered: Bool
    var onHover: (Bool) -> Void
    
    @ObservedObject var dropMgr = DropStationManager.shared
    @State private var thumbnail: NSImage? = nil
    
    var body: some View {
        HStack(spacing: 10) {
            // 图标 / 缩略图
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.orange.opacity(0.15))
                    .frame(width: 36, height: 36)
                
                if item.isImage {
                    if let img = thumbnail {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "photo")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.orange)
                    }
                } else if item.fileURL != nil {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.orange)
                } else {
                    Image(systemName: "text.quote")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.orange)
                }
            }
            .onAppear {
                if item.isImage, let url = item.fileURL {
                    RadialThumbnailCache.shared.loadThumbnailAsync(for: url.path) { img in
                        self.thumbnail = img
                    }
                }
            }
            
            // 文本信息
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                
                HStack(spacing: 6) {
                    Text("中转")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.orange.opacity(0.12))
                        .cornerRadius(3)
                    
                    Text(timeAgo(date: item.addedAt))
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                    
                    if let url = item.fileURL {
                        Text(url.lastPathComponent)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.6))
                            .lineLimit(1)
                    }
                }
            }
            
            Spacer()
            
            // 悬停常用操作栏
            if isHovered {
                HStack(spacing: 6) {
                    if item.isImage, let url = item.fileURL {
                        Button(action: {
                            ClipboardHistoryModalPanel.shared.dismissPanel()
                            ImageQuickLookPanel.shared.show(imagePath: url.path)
                        }) {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.primary)
                                .padding(5)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("快速大图预览")
                    }
                    
                    if let text = item.textContent {
                        Button(action: {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(text, forType: .string)
                            NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄墨宝！📋", type: .fun, autoDismissDelay: 2.0))
                        }) {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11))
                                .foregroundColor(.primary)
                                .padding(5)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("复制文本")
                    } else if let url = item.fileURL {
                        Button(action: {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }) {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                                .foregroundColor(.primary)
                                .padding(5)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("在访达中定位")
                    }
                    
                    Button(action: {
                        dropMgr.removeItem(id: item.id)
                    }) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.nearHoverRed)
                            .padding(5)
                            .background(Circle().fill(Color.red.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    .help("从中转站移除")
                }
            } else {
                Text(timeAgo(date: item.addedAt))
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.6))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isHovered ? Color.orange.opacity(0.1) : Color(NSColor.controlBackgroundColor).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isHovered ? Color.orange.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { h in onHover(h) }
        .onTapGesture {
            ClipboardHistoryModalPanel.shared.dismissPanel()
            if let url = item.fileURL {
                NSWorkspace.shared.open(url)
            } else if let text = item.textContent {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄墨宝！📋", type: .fun, autoDismissDelay: 2.0))
            }
        }
    }
    
    private func timeAgo(date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分钟前" }
        if diff < 86400 { return "\(Int(diff / 3600))小时前" }
        return "\(Int(diff / 86400))天前"
    }
}

// MARK: - 现代化剪贴板卡片行
struct ModalClipboardCardRow: View {
    let item: ClipboardHistoryItem
    let isHovered: Bool
    var onHover: (Bool) -> Void
    
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @State private var thumbnail: NSImage? = nil
    
    var body: some View {
        HStack(spacing: 10) {
            // 类型图标 / 缩略图
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(typeBgColor.opacity(0.15))
                    .frame(width: 36, height: 36)
                
                switch item.type {
                case .text:
                    Image(systemName: "text.quote")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.blue)
                case .image:
                    if let img = thumbnail {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 36, height: 36)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "photo.fill")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(.purple)
                    }
                case .file:
                    Image(systemName: "doc.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.green)
                }
            }
            .onAppear {
                if item.type == .image, let path = item.imageCachePath {
                    RadialThumbnailCache.shared.loadThumbnailAsync(for: path) { img in
                        self.thumbnail = img
                    }
                }
            }
            
            // 标题与副标题
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.orange)
                    }
                    
                    Text(item.previewTitle)
                        .font(.system(size: 12, weight: item.isPinned ? .bold : .medium))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                }
                
                HStack(spacing: 6) {
                    Text(itemTypeDesc)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundColor(typeBgColor)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(typeBgColor.opacity(0.12))
                        .cornerRadius(3)
                    
                    Text(timeAgo(date: item.timestamp))
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            // 悬停常用快捷操作按钮组
            if isHovered {
                HStack(spacing: 6) {
                    // 置顶按钮
                    Button(action: {
                        clipboardMgr.togglePin(id: item.id)
                    }) {
                        Image(systemName: item.isPinned ? "pin.slash.fill" : "pin.fill")
                            .font(.system(size: 11))
                            .foregroundColor(item.isPinned ? .orange : .secondary)
                            .padding(5)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help(item.isPinned ? "取消置顶" : "置顶到常驻")
                    
                    // 复制按钮
                    Button(action: {
                        clipboardMgr.copyItemToPasteboard(item)
                        NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄完毕！📋", type: .fun, autoDismissDelay: 2.0))
                    }) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundColor(.primary)
                            .padding(5)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("重新复制到剪贴板")
                    
                    // 预览图片或定位文件
                    if item.type == .image, let path = item.imageCachePath {
                        Button(action: {
                            ClipboardHistoryModalPanel.shared.dismissPanel()
                            ImageQuickLookPanel.shared.show(imagePath: path)
                        }) {
                            Image(systemName: "eye.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.primary)
                                .padding(5)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("查看大图")
                    } else if item.type == .file, let url = item.fileURL {
                        Button(action: {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }) {
                            Image(systemName: "folder")
                                .font(.system(size: 11))
                                .foregroundColor(.primary)
                                .padding(5)
                                .background(Circle().fill(Color.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("在访达中显示")
                    }
                    
                    // 删除按钮
                    Button(action: {
                        clipboardMgr.deleteItem(id: item.id)
                    }) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.nearHoverRed)
                            .padding(5)
                            .background(Circle().fill(Color.red.opacity(0.1)))
                    }
                    .buttonStyle(.plain)
                    .help("移除历史记录")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isHovered ? Color.nearPrimary.opacity(0.08) : Color(NSColor.controlBackgroundColor).opacity(0.35))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isHovered ? Color.nearPrimary.opacity(0.35) : (item.isPinned ? Color.orange.opacity(0.3) : Color.clear), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onHover { h in onHover(h) }
        .onTapGesture {
            ClipboardHistoryModalPanel.shared.dismissPanel()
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
    }
    
    private var typeBgColor: Color {
        switch item.type {
        case .text: return .blue
        case .image: return .purple
        case .file: return .green
        }
    }
    
    private var itemTypeDesc: String {
        switch item.type {
        case .text: return "文本"
        case .image: return "画卷"
        case .file: return "文书"
        }
    }
    
    private func timeAgo(date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分钟前" }
        if diff < 86400 { return "\(Int(diff / 3600))小时前" }
        return "\(Int(diff / 86400))天前"
    }
}
