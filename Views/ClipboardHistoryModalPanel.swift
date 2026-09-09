import AppKit
import SwiftUI

/// 完整矩形剪贴板与中转站管理窗口（类似 Dock 栏点击展开后的完整网格弹窗）
class ClipboardHistoryModalPanel: NSPanel {
    static let shared = ClipboardHistoryModalPanel()
    
    private var localMonitor: Any?
    private var globalMonitor: Any?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 480),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        let hostingView = NSHostingView(rootView: ClipboardHistoryModalView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    func showNearPet(petFrame: NSRect) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 380
        let h: CGFloat = 480
        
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
            if event.type == .keyDown && event.keyCode == 53 { // ESC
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

/// 完整矩形视图
struct ClipboardHistoryModalView: View {
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    @State private var searchText: String = ""
    
    var filteredDrop: [DropStationItem] {
        if searchText.isEmpty { return dropMgr.items }
        return dropMgr.items.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }
    
    var filteredClipboard: [ClipboardHistoryItem] {
        if searchText.isEmpty { return clipboardMgr.history }
        return clipboardMgr.history.filter {
            $0.previewTitle.localizedCaseInsensitiveContains(searchText) ||
            ($0.textContent?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // 顶部搜索栏与标题
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                    .font(.system(size: 13))
                
                TextField("搜索剪贴历史与文书...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                
                if !searchText.isEmpty {
                    Button(action: { searchText = "" }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                            .font(.system(size: 12))
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
                
                Button(action: {
                    ClipboardHistoryModalPanel.shared.dismissPanel()
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.gray.opacity(0.6))
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
            }
            .padding(12)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
            
            Divider()
            
            // 列表内容
            ScrollView {
                LazyVStack(spacing: 6) {
                    if !filteredDrop.isEmpty {
                        HStack {
                            Text("临时中转 (\(filteredDrop.count))")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.orange)
                            Spacer()
                            Button("清空中转") {
                                dropMgr.clearAll()
                            }
                            .font(.system(size: 10))
                            .buttonStyle(.plain)
                            .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        
                        ForEach(filteredDrop) { item in
                            ModalDropItemRow(item: item)
                        }
                        
                        Divider().padding(.vertical, 4)
                    }
                    
                    HStack {
                        Text("剪贴板历史 (\(filteredClipboard.count))")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.nearPrimary)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
                    
                    if filteredClipboard.isEmpty && filteredDrop.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.system(size: 28))
                                .foregroundColor(.secondary.opacity(0.4))
                            Text("未找到相关文书记录")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                    } else {
                        ForEach(filteredClipboard) { item in
                            ModalClipboardItemRow(item: item)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 380, height: 480)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.2), radius: 14, y: 6)
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
            }
        )
    }
}

struct ModalDropItemRow: View {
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
            
            Spacer()
            
            Button(action: {
                dropMgr.removeItem(id: item.id)
            }) {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
        .onTapGesture {
            ClipboardHistoryModalPanel.shared.dismissPanel()
            if let url = item.fileURL {
                NSWorkspace.shared.open(url)
            } else if let text = item.textContent {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄墨宝！", type: .fun, autoDismissDelay: 2.0))
            }
        }
    }
}

struct ModalClipboardItemRow: View {
    let item: ClipboardHistoryItem
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    
    var body: some View {
        HStack(spacing: 8) {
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
                        Image(systemName: "photo").foregroundColor(.purple)
                    }
                case .file:
                    Image(systemName: "doc.text").foregroundColor(.green)
                }
            }
            .frame(width: 22, height: 22)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(item.previewTitle)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                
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
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor).opacity(0.5)))
        .contentShape(Rectangle())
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
    
    private func timeAgo(date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(Int(diff / 60))分钟前" }
        if diff < 86400 { return "\(Int(diff / 3600))小时前" }
        return "\(Int(diff / 86400))天前"
    }
}
