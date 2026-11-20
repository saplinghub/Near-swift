import SwiftUI

/// 桌面灵动便签内部视图（便签 2.0 升级版）：
/// - 原生高对比度排版，彻底解决背景衬托下文字看不清的问题
/// - 原生 NSTextView 编辑器：待办回车自动续行、单击方框勾选、⌘T 快捷插入
/// - 8 色精美和风 / 现代高级纸色，深色/浅色模式完美适配
/// - 快捷顶栏：色盘切换、标题编辑、置顶图钉、挂到晾衣绳、新建便签
/// - 底部精细化状态条：待办完成度胶囊、字数统计、修改时间
struct NoteFloatContentView: View {
    let noteID: UUID
    weak var panel: NoteFloatPanel?
    
    @ObservedObject private var store = NoteStore.shared
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var showColorPicker = false
    @State private var isEditingTitle = false
    
    private var note: Note? {
        store.notes.first(where: { $0.id == noteID })
    }
    
    private var isDark: Bool {
        colorScheme == .dark
    }
    
    var body: some View {
        if let currentNote = note {
            let paper = NotePaper.of(color: currentNote.color)
            
            VStack(spacing: 0) {
                // MARK: - 顶部优雅工具栏
                HStack(spacing: 6) {
                    // 纸色切换胶囊
                    Button(action: {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            showColorPicker.toggle()
                        }
                    }) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(paper.strip(isDark))
                                .frame(width: 10, height: 10)
                                .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                            Image(systemName: "chevron.down")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundColor(paper.ink(isDark).opacity(0.6))
                        }
                        .padding(.horizontal, 5)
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
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(paper.ink(isDark).opacity(0.75))
                            .padding(4)
                            .background(paper.strip(isDark).opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help("插入待办项 (- [ ]) 快捷键 ⌘T")
                    
                    // 挂到顶栏晾衣绳
                    Button(action: {
                        hangOnClothesline(note: currentNote)
                    }) {
                        Image(systemName: currentNote.isPegged ? "arrow.up.to.line.compact" : "hanger")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(currentNote.isPegged ? Color.orange : paper.ink(isDark).opacity(0.7))
                            .padding(4)
                            .background(paper.strip(isDark).opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help(currentNote.isPegged ? "已挂在顶栏晾衣绳（点击取下）" : "挂到屏幕顶栏晾衣绳")
                    
                    // 置顶切换
                    Button(action: {
                        togglePin(note: currentNote)
                    }) {
                        Image(systemName: currentNote.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(currentNote.isPinned ? Color.orange : paper.ink(isDark).opacity(0.7))
                            .padding(4)
                            .background(currentNote.isPinned ? Color.orange.opacity(0.18) : paper.strip(isDark).opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help(currentNote.isPinned ? "取消置顶" : "置顶于桌面最前")
                    
                    // 新建便利贴
                    Button(action: {
                        NoteFloatManager.shared.createAndFloat(color: NotePaper.next(after: currentNote.color))
                    }) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(paper.ink(isDark).opacity(0.75))
                            .padding(4)
                            .background(paper.strip(isDark).opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                    .help("新建桌面便利贴 (⌥⌘N)")
                    
                    // 关闭/收起便利贴
                    Button(action: {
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
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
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
                
                // MARK: - 正文原生高效编辑器（彻底杜绝文字模糊与对比度弱的问题）
                NoteEditorView(
                    text: Binding(
                        get: { currentNote.body },
                        set: {
                            guard NoteStore.fitsBodyLimit($0) else { return }
                            var updated = currentNote
                            updated.body = $0
                            store.update(updated)
                        }
                    ),
                    paper: paper,
                    isDark: isDark
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                Divider()
                    .opacity(0.15)
                
                // MARK: - 底部状态与待办统计条
                HStack(spacing: 8) {
                    if currentNote.hasTodos {
                        let stats = currentNote.todoStats
                        let allDone = stats.done == stats.total && stats.total > 0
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
                    
                    Text("\(currentNote.body.count) 字")
                        .font(.system(size: 9))
                        .foregroundColor(paper.ink(isDark).opacity(0.55))
                    
                    // 移至废纸篓
                    Button(action: {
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
                ZStack {
                    VisualEffectView(material: .hudWindow, blendingMode: .withinWindow)
                    paper.paper(isDark).opacity(isDark ? 0.94 : 0.96)
                }
            )
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(paper.strip(isDark).opacity(0.28), lineWidth: 1)
            )
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.15), radius: 10, x: 0, y: 5)
            .onHover { h in
                isHovered = h
            }
        } else {
            EmptyView()
        }
    }
    
    private func togglePin(note: Note) {
        store.togglePin(note.id)
        panel?.level = (!note.isPinned) ? .floating : .normal
    }
    
    private func hangOnClothesline(note: Note) {
        store.togglePeg(note.id)
        // 挂上晾衣绳时，自动唤起晾衣绳展开预览
        ClotheslineManager.shared.refreshAndPeek()
    }
    
    private func insertTodoItem() {
        guard var current = note else { return }
        if current.body.isEmpty {
            current.body = "- [ ] "
        } else if current.body.hasSuffix("\n") {
            current.body += "- [ ] "
        } else {
            current.body += "\n- [ ] "
        }
        store.update(current)
    }
    
    private func formatModifiedDate(_ date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚编辑" }
        if diff < 3600 { return "\(diff / 60) 分钟前" }
        if diff < 86400 { return "\(diff / 3600) 小时前" }
        return "\(diff / 86400) 天前"
    }
}
