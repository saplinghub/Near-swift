import SwiftUI

/// 桌面灵动便签内部视图（便签 2.0 升级版）：
/// - 原生高对比度排版，彻底解决背景衬托下文字看不清的问题
/// - 原生 NSTextView 编辑器：待办回车自动续行、单击方框勾选、⌘T 快捷插入
/// - 本地状态缓冲与防抖落盘：彻底消灭打字吞字与输入法（拼音等）中断问题
/// - 8 色精美和风 / 现代高级纸色，深色/浅色模式完美适配
/// - 快捷顶栏：色盘切换、标题编辑、置顶图钉、挂到晾衣绳、贴边收纳、新建便签
/// - 底部精细化状态条：待办完成度胶囊、字数统计、修改时间
struct NoteFloatContentView: View {
    let noteID: UUID
    weak var panel: NoteFloatPanel?
    @ObservedObject var state: NoteFloatState
    
    @ObservedObject private var store = NoteStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var showColorPicker = false
    @State private var isEditingTitle = false
    
    // MARK: - 本地文本缓冲与防抖（防吞字核心机制）
    @State private var bodyText: String = ""
    @State private var isLoaded: Bool = false
    @State private var debounceTask: Task<Void, Never>?
    
    private var note: Note? {
        store.notes.first(where: { $0.id == noteID })
    }
    
    private var isDark: Bool {
        colorScheme == .dark
    }
    
    var body: some View {
        if let currentNote = note {
            let paper = NotePaper.of(color: currentNote.color)
            
            ZStack(alignment: .leading) {
                // MARK: - 正常完整展开形态
                VStack(spacing: 0) {
                    // MARK: - 顶部优雅工具栏
                    HStack(spacing: 5) {
                        // 纸色切换胶囊
                        Button(action: {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                showColorPicker.toggle()
                            }
                        }) {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(paper.strip(isDark))
                                    .frame(width: 10, height: 10)
                                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundColor(paper.ink(isDark).opacity(0.6))
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 3)
                            .background(paper.strip(isDark).opacity(0.15))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help("更换便签纸色 (快捷键 ⌘1~⌘8)")
                        
                        // 标题区
                        if isEditingTitle {
                            TextField("标题…", text: Binding(
                                get: { currentNote.title },
                                set: { var updated = currentNote; updated.title = $0; store.update(updated) }
                            ), onCommit: {
                                isEditingTitle = false
                            })
                            .textFieldStyle(PlainTextFieldStyle())
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(paper.ink(isDark))
                        } else {
                            Text(currentNote.displayTitle)
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                                .foregroundColor(paper.ink(isDark))
                                .onTapGesture(count: 2) {
                                    isEditingTitle = true
                                }
                                .help("双击编辑便签标题")
                        }
                        
                        Spacer()
                        
                        // 快捷添加待办
                        Button(action: insertTodoItem) {
                            Image(systemName: "checklist")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(paper.ink(isDark).opacity(0.75))
                                .padding(4)
                                .background(paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help("插入待办项 (- [ ]) 快捷键 ⌘T")
                        
                        // 挂到顶栏晾衣绳
                        Button(action: {
                            flushSave()
                            hangOnClothesline(note: currentNote)
                        }) {
                            Image(systemName: currentNote.isPegged ? "arrow.up.to.line.compact" : "hanger")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(currentNote.isPegged ? Color.orange : paper.ink(isDark).opacity(0.7))
                                .padding(4)
                                .background(currentNote.isPegged ? Color.orange.opacity(0.18) : paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help(currentNote.isPegged ? "已挂在顶栏晾衣绳（点击取下）" : "挂到屏幕顶栏晾衣绳")
                        
                        // 置顶切换（可靠置顶，永不沉底）
                        Button(action: {
                            togglePin(note: currentNote)
                        }) {
                            Image(systemName: currentNote.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(currentNote.isPinned ? Color.orange : paper.ink(isDark).opacity(0.7))
                                .padding(4)
                                .background(currentNote.isPinned ? Color.orange.opacity(0.18) : paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help(currentNote.isPinned ? "取消置顶 (快捷键 ⌘P)" : "置顶于桌面最前 (快捷键 ⌘P)")
                        
                        // 屏幕右侧 3D 立体侧歇贴边收纳
                        Button(action: {
                            panel?.toggleEdgeTuck()
                        }) {
                            Image(systemName: "sidebar.right")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(state.isTucked ? Color.orange : paper.ink(isDark).opacity(0.7))
                                .padding(4)
                                .background(state.isTucked ? Color.orange.opacity(0.18) : paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help(state.isTucked ? "取消贴边收纳，自由浮动 (快捷键 ⌘E)" : "贴靠屏幕右侧缩边收纳 (快捷键 ⌘E)")
                        
                        // 新建便利贴（自动轮换丰富彩色和纸）
                        Button(action: {
                            flushSave()
                            NoteFloatManager.shared.createAndFloat()
                        }) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(paper.ink(isDark).opacity(0.75))
                                .padding(4)
                                .background(paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help("新建桌面便利贴 (⌥⌘N)")
                        
                        // 关闭/收起便利贴
                        Button(action: {
                            flushSave()
                            NoteFloatManager.shared.close(noteID: noteID)
                        }) {
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(paper.ink(isDark).opacity(0.6))
                                .padding(4)
                                .background(paper.strip(isDark).opacity(0.1))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }
                        .buttonStyle(.plain)
                        .help("收起便利贴 (可在随行文书阁中随时唤醒)")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .background(paper.strip(isDark).opacity(0.12))
                    
                    // 纸色展开选择板
                    if showColorPicker {
                        HStack(spacing: 8) {
                            ForEach(0..<Note.colorCount, id: \.self) { idx in
                                let p = NotePaper.of(color: idx)
                                Circle()
                                    .fill(p.strip(isDark))
                                    .frame(width: 15, height: 15)
                                    .overlay(
                                        Circle()
                                            .stroke(currentNote.color == idx ? Color.white : Color.clear, lineWidth: 2)
                                            .shadow(color: .black.opacity(0.3), radius: 1)
                                    )
                                    .onTapGesture {
                                        store.setColor(idx, for: currentNote.id)
                                        withAnimation { showColorPicker = false }
                                    }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(paper.paper(isDark))
                        .overlay(
                            Rectangle()
                                .frame(height: 1)
                                .foregroundColor(paper.strip(isDark).opacity(0.2)),
                            alignment: .bottom
                        )
                    }
                    
                    Divider()
                        .opacity(0.15)
                    
                    // MARK: - 正文原生高效编辑器（绑定本地 bodyText，彻底杜绝输入法被反复中断导致的吞字问题）
                    NoteEditorView(
                        text: $bodyText,
                        paper: paper,
                        isDark: isDark
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onChange(of: bodyText) { newText in
                        guard isLoaded else { return }
                        scheduleDebounceSave(newText)
                    }
                    
                    Divider()
                        .opacity(0.15)
                    
                    // MARK: - 底部状态与待办统计条
                    HStack(spacing: 8) {
                        let stats = Note.todoStats(of: bodyText)
                        if stats.total > 0 {
                            let allDone = stats.done == stats.total
                            HStack(spacing: 4) {
                                Image(systemName: allDone ? "checkmark.circle.fill" : "checklist")
                                    .font(.system(size: 9))
                                Text("\(stats.done)/\(stats.total) 待办")
                                    .font(.system(size: 9, weight: .bold))
                            }
                            .foregroundColor(allDone ? Color.green : paper.ink(isDark).opacity(0.85))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(allDone ? Color.green.opacity(0.16) : paper.strip(isDark).opacity(0.15))
                            .clipShape(Capsule())
                        } else {
                            Text(formatModifiedDate(currentNote.modifiedAt))
                                .font(.system(size: 9))
                                .foregroundColor(paper.ink(isDark).opacity(0.6))
                        }
                        
                        Spacer()
                        
                        Text("\(bodyText.count) 字")
                            .font(.system(size: 9))
                            .foregroundColor(paper.ink(isDark).opacity(0.55))
                        
                        // 移至废纸篓
                        Button(action: {
                            flushSave()
                            store.delete(currentNote.id)
                            NoteFloatManager.shared.close(noteID: noteID)
                        }) {
                            Image(systemName: "trash")
                                .font(.system(size: 9))
                                .foregroundColor(paper.ink(isDark).opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .help("移至便签废纸篓")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(paper.strip(isDark).opacity(0.08))
                }
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .fill(paper.paper(isDark))
                )
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(paper.strip(isDark).opacity(0.35), lineWidth: 1)
                )
                .opacity(state.isTuckedCollapsed ? 0.0 : 1.0)
                
                // MARK: - 贴边缩边形态：3D 立体侧歇卡片预览 (Mac Stage Manager 风格)
                if state.isTuckedCollapsed {
                    tucked3DCard(currentNote: currentNote, paper: paper)
                }
            }
            .rotation3DEffect(
                .degrees(state.isTuckedCollapsed ? -15 : 0),
                axis: (x: 0, y: 1, z: -0.04),
                anchor: .trailing,
                perspective: 0.6
            )
            .scaleEffect(state.isTuckedCollapsed ? 0.94 : 1.0, anchor: .trailing)
            .shadow(
                color: Color.black.opacity(state.isTuckedCollapsed ? 0.28 : 0.18),
                radius: state.isTuckedCollapsed ? 12 : 10,
                x: state.isTuckedCollapsed ? -6 : 0,
                y: state.isTuckedCollapsed ? 6 : 5
            )
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: state.isTuckedCollapsed)
            .onHover { h in
                isHovered = h
            }
            .onAppear {
                if let n = note {
                    bodyText = n.body
                    isLoaded = true
                }
            }
            .onChange(of: store.notes) { _ in
                // 若外部修改了本条便签内容（且当前本窗口无未完成的输入防抖任务），同步外部最新正文
                if let n = note, debounceTask == nil, n.body != bodyText {
                    bodyText = n.body
                }
            }
            .onDisappear {
                flushSave()
            }
        } else {
            EmptyView()
        }
    }
    
    // MARK: - 防抖与落盘控制
    
    private func scheduleDebounceSave(_ text: String) {
        guard NoteStore.fitsBodyLimit(text) else { return }
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled else { return }
            debounceTask = nil
            guard var current = self.note else { return }
            if current.body != text {
                current.body = text
                store.update(current)
            }
        }
    }

    private func flushSave() {
        debounceTask?.cancel()
        debounceTask = nil
        guard var current = self.note else { return }
        if current.body != bodyText {
            current.body = bodyText
            store.update(current)
        }
    }
    
    private func togglePin(note: Note) {
        let nextPinned = !note.isPinned
        store.togglePin(note.id)
        panel?.updatePinLevel(isPinned: nextPinned)
    }
    
    private func hangOnClothesline(note: Note) {
        store.togglePeg(note.id)
        // 挂上晾衣绳时，自动唤起晾衣绳展开预览
        ClotheslineManager.shared.refreshAndPeek()
    }
    
    private func insertTodoItem() {
        if bodyText.isEmpty {
            bodyText = "- [ ] "
        } else if bodyText.hasSuffix("\n") {
            bodyText += "- [ ] "
        } else {
            bodyText += "\n- [ ] "
        }
        flushSave()
    }
    
    // MARK: - 3D 立体侧歇卡片预览（Stage Manager 风格贴边形态）
    
    private func tucked3DCard(currentNote: Note, paper: NotePaper) -> some View {
        HStack(spacing: 0) {
            // 左侧和纸书签折条
            VStack(spacing: 6) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.95))
                
                // 竖排显示纸色名
                Text(paper.name)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white.opacity(0.9))
            }
            .frame(width: 20)
            .frame(maxHeight: .infinity)
            .background(paper.strip(isDark))
            
            // 卡片预览正文区（在露出 76pt 区域内展示标题、片段与待办徽章）
            VStack(alignment: .leading, spacing: 5) {
                // 标题
                Text(currentNote.displayTitle)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(paper.ink(isDark))
                    .lineLimit(1)
                    .padding(.top, 10)
                
                // 摘要预览
                Text(currentNote.body.isEmpty ? "（空白）" : currentNote.body)
                    .font(.system(size: 9))
                    .foregroundColor(paper.ink(isDark).opacity(0.7))
                    .lineLimit(2)
                    .lineSpacing(2)
                
                Spacer()
                
                // 待办/字数胶囊
                let stats = Note.todoStats(of: currentNote.body)
                if stats.total > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: stats.done == stats.total ? "checkmark.circle.fill" : "checklist")
                            .font(.system(size: 8))
                        Text("\(stats.done)/\(stats.total)")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundColor(stats.done == stats.total ? Color.green : paper.ink(isDark))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(paper.strip(isDark).opacity(0.18))
                    .clipShape(Capsule())
                } else {
                    Text("\(currentNote.body.count) 字")
                        .font(.system(size: 8))
                        .foregroundColor(paper.ink(isDark).opacity(0.6))
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(paper.paper(isDark))
        }
        .frame(width: 76)
        .frame(maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(paper.strip(isDark).opacity(0.35), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            panel?.toggleEdgeTuck()
        }
    }

    private func formatModifiedDate(_ date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚编辑" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        if diff < 86400 { return "\(diff / 3600) 小时前" }
        return "\(diff / 86400) 天前"
    }
}
