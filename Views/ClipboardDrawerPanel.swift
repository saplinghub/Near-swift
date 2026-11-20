import AppKit
import SwiftUI
import QuickLook
import Quartz

/// 灵动文书抽屉面板（全新 2.0）：双击桌宠或热键即时唤出，支持纯键盘极速流、回车直接粘贴、空格 QuickLook 与 1~9 直达
class ClipboardDrawerPanel: NSPanel {
    static let shared = ClipboardDrawerPanel()
    
    private var localMonitor: Any?
    private var globalMonitor: Any?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 480),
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
        
        let hostingView = NSHostingView(rootView: ClipboardDrawerContentView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    func showNearPet(petFrame: NSRect) {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let w: CGFloat = 360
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
    
    func toggleNearPet(petFrame: NSRect) {
        if isVisible {
            dismissDrawer()
        } else {
            showNearPet(petFrame: petFrame)
        }
    }
    
    func dismissDrawer() {
        removeMonitors()
        self.orderOut(nil)
    }
    
    private func setupMonitors() {
        removeMonitors()
        
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            if event.keyCode == 53 { // ESC
                self.dismissDrawer()
                return nil
            }
            return event
        }
        
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            let loc = NSEvent.mouseLocation
            if !self.frame.contains(loc) {
                DispatchQueue.main.async {
                    self.dismissDrawer()
                }
            }
        }
    }
    
    private func removeMonitors() {
        if let l = localMonitor { NSEvent.removeMonitor(l); localMonitor = nil }
        if let g = globalMonitor { NSEvent.removeMonitor(g); globalMonitor = nil }
    }
}

/// 统一条目模型
enum DrawerItem: Identifiable {
    case drop(DropStationItem)
    case clipboard(ClipboardHistoryItem)
    
    var id: String {
        switch self {
        case .drop(let item): return "drop_\(item.id.uuidString)"
        case .clipboard(let item): return "clip_\(item.id.uuidString)"
        }
    }
    
    var title: String {
        switch self {
        case .drop(let item): return item.title
        case .clipboard(let item): return item.previewTitle
        }
    }
    
    var textContent: String? {
        switch self {
        case .drop(let item): return item.textContent
        case .clipboard(let item): return item.textContent
        }
    }
    
    var fileURL: URL? {
        switch self {
        case .drop(let item): return item.fileURL
        case .clipboard(let item): return item.fileURL
        }
    }
    
    var imagePath: String? {
        switch self {
        case .drop(let item): return item.fileURL?.path
        case .clipboard(let item): return item.imageCachePath
        }
    }
    
    var isImage: Bool {
        switch self {
        case .drop(let item): return item.isImage
        case .clipboard(let item): return item.type == .image
        }
    }
    
    var isPinned: Bool {
        switch self {
        case .drop: return false
        case .clipboard(let item): return item.isPinned
        }
    }
    
    var timestamp: Date {
        switch self {
        case .drop(let item): return item.addedAt
        case .clipboard(let item): return item.timestamp
        }
    }
}

enum DrawerTab: String, CaseIterable {
    case all = "全部"
    case shelf = "中转暂存"
    case pinned = "常用置顶"
}

/// 抽屉内部主视图
struct ClipboardDrawerContentView: View {
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    @State private var selectedTab: DrawerTab = .all
    @State private var searchQuery: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool
    
    var filteredItems: [DrawerItem] {
        var items: [DrawerItem] = []
        
        switch selectedTab {
        case .all:
            for d in dropMgr.items { items.append(.drop(d)) }
            for c in clipboardMgr.history { items.append(.clipboard(c)) }
        case .shelf:
            for d in dropMgr.items { items.append(.drop(d)) }
        case .pinned:
            for c in clipboardMgr.history where c.isPinned { items.append(.clipboard(c)) }
        }
        
        if !searchQuery.isEmpty {
            items = items.filter { item in
                item.title.localizedCaseInsensitiveContains(searchQuery) ||
                (item.textContent?.localizedCaseInsensitiveContains(searchQuery) ?? false)
            }
        }
        
        // 置顶在前，然后按时间倒序
        return items.sorted { a, b in
            if a.isPinned != b.isPinned {
                return a.isPinned && !b.isPinned
            }
            return a.timestamp > b.timestamp
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // MARK: - 顶部搜索栏与操作胶囊
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.nearPrimary)
                    
                    TextField("搜索文书 (回车粘贴 · 空格预览)", text: $searchQuery)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 13))
                        .focused($isSearchFocused)
                    
                    if !searchQuery.isEmpty {
                        Button(action: { searchQuery = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    
                    Button(action: {
                        ClipboardDrawerPanel.shared.dismissDrawer()
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.secondary)
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.75))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.nearPrimary.opacity(0.18), lineWidth: 1)
                )
                
                // 分类切换
                HStack(spacing: 6) {
                    ForEach(DrawerTab.allCases, id: \.self) { tab in
                        Button(action: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                selectedTab = tab
                                selectedIndex = 0
                            }
                        }) {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: selectedTab == tab ? .bold : .medium))
                                .foregroundColor(selectedTab == tab ? .white : .nearTextSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 4)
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
            .padding(12)
            .background(Color.white.opacity(0.5))
            
            Divider()
            
            // MARK: - 内容列表
            let items = filteredItems
            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.4))
                    Text(searchQuery.isEmpty ? "暂无文书记录" : "未找到匹配条目")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                DrawerItemRow(
                                    item: item,
                                    index: index,
                                    isSelected: selectedIndex == index,
                                    onSelect: {
                                        selectedIndex = index
                                    },
                                    onPaste: {
                                        executePaste(item: item)
                                    },
                                    onTogglePin: {
                                        if case .clipboard(let c) = item {
                                            clipboardMgr.togglePin(id: c.id)
                                        }
                                    },
                                    onDelete: {
                                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                            deleteItem(item: item)
                                        }
                                    }
                                )
                                .id(index)
                            }
                        }
                        .padding(10)
                    }
                    .onChange(of: selectedIndex) { newIndex in
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }
            }
            
            Divider()
            
            // MARK: - 底部快捷提示栏
            HStack(spacing: 12) {
                Label("↩ 粘贴到前台", systemImage: "return")
                Label("Space 预览", systemImage: "space")
                Label("1~9 直选", systemImage: "number")
                Spacer()
                Text("\(items.count) 条")
                    .foregroundColor(.secondary)
            }
            .font(.system(size: 10))
            .foregroundColor(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Color.white.opacity(0.4))
        }
        .frame(width: 360, height: 480)
        .background(
            ZStack {
                VisualEffectView(material: .popover, blendingMode: .withinWindow)
                Color.white.opacity(0.65)
            }
        )
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.7), lineWidth: 1)
        )
        .onAppear {
            isSearchFocused = true
        }
        // 键盘快捷监听
        .background(
            keyboardShortcutHandlers
        )
    }
    
    // MARK: - 纯键盘流处理器
    @ViewBuilder
    private var keyboardShortcutHandlers: some View {
        Group {
            Button(action: selectPrevious) { EmptyView() }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button(action: selectNext) { EmptyView() }
                .keyboardShortcut(.downArrow, modifiers: [])
            Button(action: pasteSelected) { EmptyView() }
                .keyboardShortcut(.return, modifiers: [])
            Button(action: quickLookSelected) { EmptyView() }
                .keyboardShortcut(.space, modifiers: [])
            Button(action: deleteSelected) { EmptyView() }
                .keyboardShortcut(.delete, modifiers: [.command])
            Button(action: deleteSelected) { EmptyView() }
                .keyboardShortcut(.delete, modifiers: [])
            
            // 1~9 快捷直贴
            ForEach(1...9, id: \.self) { digit in
                Button(action: {
                    pasteDigit(digit - 1)
                }) { EmptyView() }
                .keyboardShortcut(KeyEquivalent(Character("\(digit)")), modifiers: [])
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
    }
    
    private func selectNext() {
        let count = filteredItems.count
        guard count > 0 else { return }
        selectedIndex = min(selectedIndex + 1, count - 1)
    }
    
    private func selectPrevious() {
        let count = filteredItems.count
        guard count > 0 else { return }
        selectedIndex = max(selectedIndex - 1, 0)
    }
    
    private func pasteSelected() {
        let items = filteredItems
        guard selectedIndex >= 0 && selectedIndex < items.count else { return }
        executePaste(item: items[selectedIndex])
    }
    
    private func pasteDigit(_ index: Int) {
        let items = filteredItems
        guard index >= 0 && index < items.count else { return }
        executePaste(item: items[index])
    }
    
    private func deleteSelected() {
        let items = filteredItems
        guard selectedIndex >= 0 && selectedIndex < items.count else { return }
        deleteItem(item: items[selectedIndex])
    }
    
    private func quickLookSelected() {
        let items = filteredItems
        guard selectedIndex >= 0 && selectedIndex < items.count else { return }
        let item = items[selectedIndex]
        if let url = item.fileURL {
            NSWorkspace.shared.open(url)
        } else if let path = item.imagePath {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        }
    }
    
    private func executePaste(item: DrawerItem) {
        // 1. 复制到剪贴板
        NSPasteboard.general.clearContents()
        if let url = item.fileURL {
            NSPasteboard.general.writeObjects([url as NSURL])
        } else if let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
            NSPasteboard.general.writeObjects([img])
        } else if let text = item.textContent {
            NSPasteboard.general.setString(text, forType: .string)
        }
        
        // 2. 隐藏抽屉
        ClipboardDrawerPanel.shared.dismissDrawer()
        
        // 3. 向前台模拟 ⌘V 直接粘贴
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            Paster.pasteToFrontmost()
        }
    }
    
    private func deleteItem(item: DrawerItem) {
        switch item {
        case .drop(let d):
            dropMgr.removeItem(id: d.id)
        case .clipboard(let c):
            clipboardMgr.deleteItem(id: c.id)
        }
    }
}

/// 抽屉条目单行
struct DrawerItemRow: View {
    let item: DrawerItem
    let index: Int
    let isSelected: Bool
    var onSelect: () -> Void
    var onPaste: () -> Void
    var onTogglePin: () -> Void
    var onDelete: () -> Void
    
    @State private var isHovered = false
    
    var body: some View {
        HStack(spacing: 10) {
            // 序号或图标
            ZStack {
                Circle()
                    .fill(item.isImage ? Color.purple.opacity(0.12) : (item.fileURL != nil ? Color.orange.opacity(0.12) : Color.blue.opacity(0.12)))
                    .frame(width: 26, height: 26)
                
                if index < 9 && !isHovered && !isSelected {
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                } else {
                    Image(systemName: item.isImage ? "photo" : (item.fileURL != nil ? "doc.fill" : "text.quote"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(item.isImage ? .purple : (item.fileURL != nil ? .orange : .blue))
                }
            }
            
            // 内容详情
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .foregroundColor(.nearTextPrimary)
                    
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(.nearPrimary)
                    }
                    
                    if case .drop = item {
                        Text("中转")
                            .font(.system(size: 8, weight: .bold))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.15))
                            .foregroundColor(.orange)
                            .cornerRadius(3)
                    }
                }
                
                if let text = item.textContent, !text.isEmpty {
                    Text(text.replacingOccurrences(of: "\n", with: " "))
                        .font(.system(size: 10))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer(minLength: 4)
            
            // 悬停操作
            if isHovered || isSelected {
                HStack(spacing: 6) {
                    if case .clipboard = item {
                        Button(action: onTogglePin) {
                            Image(systemName: item.isPinned ? "pin.slash.fill" : "pin")
                                .font(.system(size: 11))
                                .foregroundColor(item.isPinned ? .orange : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.red.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(timeString(from: item.timestamp))
                    .font(.system(size: 9))
                    .foregroundColor(.secondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isSelected ? Color.nearPrimary.opacity(0.12) : (isHovered ? Color.white.opacity(0.8) : Color.white.opacity(0.5)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.nearPrimary : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { h in
            isHovered = h
        }
        .onTapGesture {
            onSelect()
            onPaste()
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
        if diff < 3600 { return "\(diff / 60)m" }
        if diff < 86400 { return "\(diff / 3600)h" }
        return "\(diff / 86400)d"
    }
}
