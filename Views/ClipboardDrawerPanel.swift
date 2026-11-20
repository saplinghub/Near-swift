import AppKit
import SwiftUI

/// 灵动文书抽屉状态模型：统管搜索、分类、选中与键盘指令，彻底解决状态错乱与键盘快捷冲突
class ClipboardDrawerViewModel: ObservableObject {
    static let shared = ClipboardDrawerViewModel()
    
    @Published var selectedTab: DrawerTab = .all
    @Published var searchQuery: String = ""
    @Published var selectedItemId: String? = nil
    @Published var previewItem: DrawerItem? = nil
    
    func getFilteredItems(clipboardHistory: [ClipboardHistoryItem], dropItems: [DropStationItem]) -> [DrawerItem] {
        var items: [DrawerItem] = []
        switch selectedTab {
        case .all:
            for d in dropItems { items.append(.drop(d)) }
            for c in clipboardHistory { items.append(.clipboard(c)) }
        case .shelf:
            for d in dropItems { items.append(.drop(d)) }
        case .pinned:
            for c in clipboardHistory where c.isPinned { items.append(.clipboard(c)) }
        }
        
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            items = items.filter { item in
                item.title.localizedCaseInsensitiveContains(query) ||
                (item.textContent?.localizedCaseInsensitiveContains(query) ?? false)
            }
        }
        
        return items.sorted { a, b in
            if a.isPinned != b.isPinned {
                return a.isPinned && !b.isPinned
            }
            return a.timestamp > b.timestamp
        }
    }
    
    func ensureValidSelection(items: [DrawerItem]) {
        if let currentId = selectedItemId, items.contains(where: { $0.id == currentId }) {
            return
        }
        selectedItemId = items.first?.id
    }
    
    func selectNext(items: [DrawerItem]) {
        guard !items.isEmpty else { return }
        guard let currentId = selectedItemId, let idx = items.firstIndex(where: { $0.id == currentId }) else {
            selectedItemId = items.first?.id
            return
        }
        if idx + 1 < items.count {
            selectedItemId = items[idx + 1].id
        }
    }
    
    func selectPrevious(items: [DrawerItem]) {
        guard !items.isEmpty else { return }
        guard let currentId = selectedItemId, let idx = items.firstIndex(where: { $0.id == currentId }) else {
            selectedItemId = items.first?.id
            return
        }
        if idx > 0 {
            selectedItemId = items[idx - 1].id
        }
    }
    
    func cycleTab() {
        switch selectedTab {
        case .all: selectedTab = .shelf
        case .shelf: selectedTab = .pinned
        case .pinned: selectedTab = .all
        }
    }
    
    func pasteSelected(items: [DrawerItem]) {
        guard let currentId = selectedItemId, let item = items.first(where: { $0.id == currentId }) else {
            return
        }
        executePaste(item: item)
    }
    
    func pasteDigit(_ index: Int, items: [DrawerItem]) {
        guard index >= 0 && index < items.count else { return }
        executePaste(item: items[index])
    }
    
    func deleteSelected(items: [DrawerItem]) {
        guard let currentId = selectedItemId, let idx = items.firstIndex(where: { $0.id == currentId }) else {
            return
        }
        let item = items[idx]
        if items.count > 1 {
            if idx + 1 < items.count {
                selectedItemId = items[idx + 1].id
            } else {
                selectedItemId = items[idx - 1].id
            }
        } else {
            selectedItemId = nil
        }
        deleteItem(item: item)
    }
    
    func togglePinSelected(items: [DrawerItem]) {
        guard let currentId = selectedItemId, let item = items.first(where: { $0.id == currentId }) else {
            return
        }
        if case .clipboard(let c) = item {
            ClipboardManager.shared.togglePin(id: c.id)
        }
    }
    
    func togglePreviewSelected(items: [DrawerItem]) {
        if previewItem != nil {
            previewItem = nil
        } else {
            guard let currentId = selectedItemId, let item = items.first(where: { $0.id == currentId }) else {
                return
            }
            previewItem = item
        }
    }
    
    func executePaste(item: DrawerItem) {
        // 1. 复制内容到系统剪贴板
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
        
        // 3. 延时 120ms 等待原工作窗口重获焦点后执行模拟粘贴
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            Paster.pasteToFrontmost()
        }
    }
    
    func deleteItem(item: DrawerItem) {
        switch item {
        case .drop(let d):
            DropStationManager.shared.removeItem(id: d.id)
        case .clipboard(let c):
            ClipboardManager.shared.deleteItem(id: c.id)
        }
    }
}

/// 统一条目分类标签
enum DrawerTab: String, CaseIterable {
    case all = "全部"
    case shelf = "中转暂存"
    case pinned = "常用置顶"
}

/// 统一条目统一视图模型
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

/// 灵动文书抽屉面板（全新 2.0 原生架构）
class ClipboardDrawerPanel: NSPanel {
    static let shared = ClipboardDrawerPanel()
    
    private var localMonitor: Any?
    private var globalMonitor: Any?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 490),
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
        let w: CGFloat = 380
        let h: CGFloat = 490
        
        var targetX = petFrame.midX - w / 2
        var targetY = petFrame.maxY + 15
        
        if targetY + h > screen.maxY - 10 {
            targetY = petFrame.minY - h - 15
        }
        if targetX < screen.minX + 10 { targetX = screen.minX + 10 }
        if targetX + w > screen.maxX - 10 { targetX = screen.maxX - w - 10 }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: w, height: h), display: true)
        self.makeKeyAndOrderFront(nil)
        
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
        ClipboardDrawerViewModel.shared.previewItem = nil
    }
    
    private func setupMonitors() {
        removeMonitors()
        
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            return self.handleKeyDown(event)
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
    
    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        let vm = ClipboardDrawerViewModel.shared
        let items = vm.getFilteredItems(
            clipboardHistory: ClipboardManager.shared.history,
            dropItems: DropStationManager.shared.items
        )
        
        // 1. ESC
        if event.keyCode == 53 {
            if vm.previewItem != nil {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    vm.previewItem = nil
                }
                return nil
            }
            if !vm.searchQuery.isEmpty {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    vm.searchQuery = ""
                }
                return nil
            }
            dismissDrawer()
            return nil
        }
        
        // 2. Up Arrow (keyCode 126)
        if event.keyCode == 126 {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                vm.selectPrevious(items: items)
            }
            return nil
        }
        
        // 3. Down Arrow (keyCode 125)
        if event.keyCode == 125 {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                vm.selectNext(items: items)
            }
            return nil
        }
        
        // 4. Return / Keypad Enter (keyCode 36, 76)
        if event.keyCode == 36 || event.keyCode == 76 {
            vm.pasteSelected(items: items)
            return nil
        }
        
        // 5. Tab (keyCode 48) - 循环切换分类
        if event.keyCode == 48 {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                vm.cycleTab()
            }
            return nil
        }
        
        // 6. Command 组合键
        if event.modifierFlags.contains(.command) {
            // ⌘1 ~ ⌘9
            let digitKeyCodes: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
            if let digitIdx = digitKeyCodes.firstIndex(of: event.keyCode) {
                vm.pasteDigit(digitIdx, items: items)
                return nil
            }
            // ⌘⌫ (Delete)
            if event.keyCode == 51 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    vm.deleteSelected(items: items)
                }
                return nil
            }
            // ⌘P (Pin)
            if event.keyCode == 35 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    vm.togglePinSelected(items: items)
                }
                return nil
            }
            // ⌘Y (Quick Preview)
            if event.keyCode == 16 {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    vm.togglePreviewSelected(items: items)
                }
                return nil
            }
        }
        
        // 7. Space (keyCode 49) - 当且仅当搜索栏为空时作为预览快捷键；若正在打字则正常输入空格
        if event.keyCode == 49 && vm.searchQuery.isEmpty {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                vm.togglePreviewSelected(items: items)
            }
            return nil
        }
        
        // 其余字符（文字、拼音输入法、数字等）畅通流向 TextField 搜索框
        return event
    }
}

/// 抽屉内部主视图
struct ClipboardDrawerContentView: View {
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    @ObservedObject var vm = ClipboardDrawerViewModel.shared
    
    @FocusState private var isSearchFocused: Bool
    
    var currentItems: [DrawerItem] {
        vm.getFilteredItems(clipboardHistory: clipboardMgr.history, dropItems: dropMgr.items)
    }
    
    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                // MARK: - 顶部搜索栏与操作胶囊
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.nearPrimary)
                        
                        TextField("搜索文书 (回车粘贴 · ↑↓穿梭 · ⌘1~9直选)", text: $vm.searchQuery)
                            .textFieldStyle(PlainTextFieldStyle())
                            .font(.system(size: 13))
                            .focused($isSearchFocused)
                        
                        if !vm.searchQuery.isEmpty {
                            Button(action: {
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                    vm.searchQuery = ""
                                }
                            }) {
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
                    .background(Color.white.opacity(0.85))
                    .cornerRadius(10)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color.nearPrimary.opacity(0.2), lineWidth: 1)
                    )
                    
                    // 分类标签栏
                    HStack(spacing: 6) {
                        ForEach(DrawerTab.allCases, id: \.self) { tab in
                            let isSelected = vm.selectedTab == tab
                            Button(action: {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    vm.selectedTab = tab
                                }
                            }) {
                                HStack(spacing: 4) {
                                    Text(tab.rawValue)
                                        .font(.system(size: 11, weight: isSelected ? .bold : .medium))
                                    
                                    let badgeCount = countForTab(tab)
                                    if badgeCount > 0 {
                                        Text("\(badgeCount)")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(isSelected ? Color.white.opacity(0.3) : Color.secondary.opacity(0.15))
                                            .clipShape(Capsule())
                                    }
                                }
                                .foregroundColor(isSelected ? .white : .nearTextSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? Color.nearPrimary : Color.clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                        
                        Spacer()
                        
                        Button(action: {
                            ClipboardDrawerPanel.shared.dismissDrawer()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                NoteFloatManager.shared.createAndFloat()
                            }
                        }) {
                            HStack(spacing: 3) {
                                Image(systemName: "plus")
                                Text("新建便签")
                            }
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.nearPrimary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.nearPrimary.opacity(0.12))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("新建桌面灵动便利贴")
                        
                        Text("Tab 切换")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.6))
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.45))
                
                Divider()
                
                // MARK: - 内容列表
                let items = currentItems
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tray")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary.opacity(0.35))
                        Text(vm.searchQuery.isEmpty ? "暂无文书记录\n拖入文件或复制文本即可存入" : "未找到匹配条目")
                            .multilineTextAlignment(.center)
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                    let isSelected = vm.selectedItemId == item.id
                                    DrawerItemRow(
                                        item: item,
                                        index: index,
                                        isSelected: isSelected,
                                        onSelect: {
                                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                                vm.selectedItemId = item.id
                                            }
                                        },
                                        onDoubleClick: {
                                            vm.executePaste(item: item)
                                        },
                                        onPaste: {
                                            vm.executePaste(item: item)
                                        },
                                        onTogglePin: {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                                if case .clipboard(let c) = item {
                                                    clipboardMgr.togglePin(id: c.id)
                                                }
                                            }
                                        },
                                        onDelete: {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                                vm.deleteItem(item: item)
                                                vm.ensureValidSelection(items: currentItems)
                                            }
                                        },
                                        onPreview: {
                                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                                vm.previewItem = item
                                            }
                                        }
                                    )
                                    .id(item.id)
                                }
                            }
                            .padding(10)
                        }
                        .onChange(of: vm.selectedItemId) { newId in
                            if let newId = newId {
                                proxy.scrollTo(newId, anchor: .center)
                            }
                        }
                    }
                }
                
                Divider()
                
                // MARK: - 底部快捷提示栏
                HStack(spacing: 12) {
                    Label("↩ 贴至当前", systemImage: "return")
                    Label("⌘1~9 直达", systemImage: "command")
                    Label("Space 预览", systemImage: "space")
                    Label("⌘⌫ 删除", systemImage: "delete.left")
                    Spacer()
                    Text("\(items.count) 卷")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color.white.opacity(0.4))
            }
            .frame(width: 380, height: 490)
            .background(
                ZStack {
                    VisualEffectView(material: .popover, blendingMode: .withinWindow)
                    Color.white.opacity(0.68)
                }
            )
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.7), lineWidth: 1)
            )
            .onAppear {
                isSearchFocused = true
                vm.ensureValidSelection(items: currentItems)
            }
            .onChange(of: vm.searchQuery) { _ in
                vm.ensureValidSelection(items: currentItems)
            }
            .onChange(of: vm.selectedTab) { _ in
                vm.ensureValidSelection(items: currentItems)
            }
            
            // MARK: - 原生快速预览浮层
            if let previewItem = vm.previewItem {
                DrawerPreviewOverlay(item: previewItem) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        vm.previewItem = nil
                    }
                }
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.95)),
                    removal: .opacity
                ))
            }
        }
    }
    
    private func countForTab(_ tab: DrawerTab) -> Int {
        switch tab {
        case .all:
            return dropMgr.items.count + clipboardMgr.history.count
        case .shelf:
            return dropMgr.items.count
        case .pinned:
            return clipboardMgr.history.filter(\.isPinned).count
        }
    }
}

/// 抽屉条目单行视图
struct DrawerItemRow: View {
    let item: DrawerItem
    let index: Int
    let isSelected: Bool
    var onSelect: () -> Void
    var onDoubleClick: () -> Void
    var onPaste: () -> Void
    var onTogglePin: () -> Void
    var onDelete: () -> Void
    var onPreview: () -> Void
    
    @State private var isHovered = false
    
    var body: some View {
        HStack(spacing: 10) {
            // 序号快捷角标 / 类型图标
            ZStack {
                Circle()
                    .fill(item.isImage ? Color.purple.opacity(0.14) : (item.fileURL != nil ? Color.orange.opacity(0.14) : Color.blue.opacity(0.12)))
                    .frame(width: 28, height: 28)
                
                if index < 9 && !isHovered && !isSelected {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                } else {
                    Image(systemName: item.isImage ? "photo" : (item.fileURL != nil ? "doc.fill" : "text.quote"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(item.isImage ? .purple : (item.fileURL != nil ? .orange : .blue))
                }
            }
            
            // 内容详情
            VStack(alignment: .leading, spacing: 3) {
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
            
            // 悬停 / 选中快捷操作条
            if isHovered || isSelected {
                HStack(spacing: 6) {
                    // 快速预览
                    Button(action: onPreview) {
                        Image(systemName: "eye")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .help("快速预览 (Space)")
                    
                    // 一键转桌面便签
                    Button(action: {
                        let content = item.textContent ?? item.title
                        ClipboardDrawerPanel.shared.dismissDrawer()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            NoteFloatManager.shared.createAndFloat(title: item.title, body: content)
                        }
                    }) {
                        Image(systemName: "note.text.badge.plus")
                            .font(.system(size: 11))
                            .foregroundColor(.orange)
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .help("一键转为桌面便利贴")
                    
                    // 置顶切换（仅剪贴板条目）
                    if case .clipboard = item {
                        Button(action: onTogglePin) {
                            Image(systemName: item.isPinned ? "pin.slash.fill" : "pin")
                                .font(.system(size: 11))
                                .foregroundColor(item.isPinned ? .orange : .secondary)
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                        .help(item.isPinned ? "取消置顶" : "置顶文书")
                    }
                    
                    // 删除
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.red.opacity(0.75))
                            .padding(3)
                    }
                    .buttonStyle(.plain)
                    .help("删除此项 (⌘⌫)")
                    
                    // 直接粘贴
                    Button(action: onPaste) {
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.nearPrimary)
                    }
                    .buttonStyle(.plain)
                    .help("回车立即贴入前台 (↩)")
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
                .fill(isSelected ? Color.nearPrimary.opacity(0.12) : (isHovered ? Color.white.opacity(0.85) : Color.white.opacity(0.5)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.nearPrimary : Color.clear, lineWidth: 1.5)
        )
        .contentShape(Rectangle())
        .onHover { h in
            isHovered = h
        }
        .onTapGesture(count: 2) {
            onDoubleClick()
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .onDrag {
            if let url = item.fileURL {
                return NSItemProvider(object: url as NSURL)
            } else if let path = item.imagePath {
                return NSItemProvider(contentsOf: URL(fileURLWithPath: path)) ?? NSItemProvider()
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

/// 抽屉内嵌原生快速预览遮罩浮层
struct DrawerPreviewOverlay: View {
    let item: DrawerItem
    var onClose: () -> Void
    
    var body: some View {
        ZStack {
            Color.black.opacity(0.3)
                .edgesIgnoringSafeArea(.all)
                .onTapGesture {
                    onClose()
                }
            
            VStack(spacing: 12) {
                // Header
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: item.isImage ? "photo" : (item.fileURL != nil ? "doc.text.fill" : "text.alignleft"))
                            .foregroundColor(.nearPrimary)
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                
                Divider()
                
                // Body
                if item.isImage, let path = item.imagePath, let nsImg = NSImage(contentsOfFile: path) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxHeight: 220)
                        .cornerRadius(8)
                } else if let text = item.textContent {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 220)
                    .background(Color.white.opacity(0.5))
                    .cornerRadius(8)
                } else if let url = item.fileURL {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 40))
                            .foregroundColor(.orange)
                        Text(url.path)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                        
                        Button("在访达中显示") {
                            NSWorkspace.shared.activateFileViewerSelecting([url])
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding()
                }
                
                // Footer
                HStack {
                    Button("立即贴入前台 (↩)") {
                        ClipboardDrawerViewModel.shared.executePaste(item: item)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    
                    Spacer()
                    
                    Text("ESC 退出预览")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
            .frame(width: 320)
            .background(
                ZStack {
                    VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                    Color.white.opacity(0.85)
                }
            )
            .cornerRadius(14)
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
        }
    }
}
