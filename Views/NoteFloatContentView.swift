import SwiftUI

/// 桌面灵动便签内部视图：精美和风磨砂纸色、交互式待办、置顶与便携工具栏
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
                // MARK: - 便签顶部工具栏（支持按住拖动窗口）
                HStack(spacing: 6) {
                    // 纸色色板按钮
                    Button(action: {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            showColorPicker.toggle()
                        }
                    }) {
                        Circle()
                            .fill(paper.strip(isDark))
                            .frame(width: 12, height: 12)
                            .overlay(Circle().stroke(Color.white.opacity(0.8), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("更换纸色")
                    
                    // 标题区
                    if isEditingTitle {
                        TextField("便签标题", text: Binding(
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
                            .foregroundColor(paper.ink(isDark).opacity(0.85))
                            .onTapGesture(count: 2) {
                                isEditingTitle = true
                            }
                    }
                    
                    Spacer()
                    
                    // 快速添加待办
                    Button(action: insertTodoItem) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 11))
                            .foregroundColor(paper.ink(isDark).opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    .help("插入待办项 (- [ ])")
                    
                    // 置顶切换
                    Button(action: {
                        togglePin(note: currentNote)
                    }) {
                        Image(systemName: currentNote.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10))
                            .foregroundColor(currentNote.isPinned ? Color.orange : paper.ink(isDark).opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .help(currentNote.isPinned ? "取消置顶" : "置顶于最前")
                    
                    // 新建下一张便签
                    Button(action: {
                        NoteFloatManager.shared.createAndFloat(color: NotePaper.next(after: currentNote.color))
                    }) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(paper.ink(isDark).opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .help("新建桌面便利贴")
                    
                    // 关闭/收纳
                    Button(action: {
                        NoteFloatManager.shared.close(noteID: noteID)
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(paper.ink(isDark).opacity(0.5))
                            .padding(2)
                    }
                    .buttonStyle(.plain)
                    .help("收起便利贴 (数据安全保留)")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(paper.strip(isDark).opacity(0.12))
                
                // 纸色快捷浮动选择器
                if showColorPicker {
                    HStack(spacing: 8) {
                        ForEach(0..<Note.colorCount, id: \.self) { idx in
                            let p = NotePaper.of(color: idx)
                            Circle()
                                .fill(p.strip(isDark))
                                .frame(width: 14, height: 14)
                                .overlay(
                                    Circle().stroke(currentNote.color == idx ? Color.white : Color.clear, lineWidth: 1.5)
                                )
                                .onTapGesture {
                                    store.setColor(idx, for: currentNote.id)
                                    withAnimation { showColorPicker = false }
                                }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.3))
                }
                
                Divider()
                    .opacity(0.2)
                
                // MARK: - 正文编辑区（含待办交互联动）
                ZStack(alignment: .topLeading) {
                    TextEditor(text: Binding(
                        get: { currentNote.body },
                        set: {
                            guard NoteStore.fitsBodyLimit($0) else { return }
                            var updated = currentNote
                            updated.body = $0
                            store.update(updated)
                        }
                    ))
                    .font(.system(size: 13, design: .default))
                    .lineSpacing(4)
                    .foregroundColor(paper.ink(isDark))
                    .modifier(ScrollContentBackgroundHiddenModifier())
                    .padding(8)
                    
                    if currentNote.body.isEmpty {
                        Text("点击随手记备忘…\n输入 - [ ] 即可创建待办清单")
                            .font(.system(size: 12))
                            .foregroundColor(paper.ink(isDark).opacity(0.35))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                
                // MARK: - 底部状态与待办统计
                HStack(spacing: 8) {
                    if currentNote.hasTodos {
                        let stats = currentNote.todoStats
                        HStack(spacing: 4) {
                            Image(systemName: stats.done == stats.total ? "checkmark.circle.fill" : "checklist")
                                .font(.system(size: 9))
                            Text("\(stats.done)/\(stats.total) 待办")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .foregroundColor(stats.done == stats.total ? Color.green : paper.ink(isDark).opacity(0.7))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.25))
                        .clipShape(Capsule())
                    } else {
                        Text(formatModifiedDate(currentNote.modifiedAt))
                            .font(.system(size: 9))
                            .foregroundColor(paper.ink(isDark).opacity(0.55))
                    }
                    
                    Spacer()
                    
                    Text("\(currentNote.body.count) 字")
                        .font(.system(size: 9))
                        .foregroundColor(paper.ink(isDark).opacity(0.45))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(paper.strip(isDark).opacity(0.06))
            }
            .background(
                ZStack {
                    VisualEffectView(material: .popover, blendingMode: .withinWindow)
                    paper.paper(isDark).opacity(0.92)
                }
            )
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(paper.strip(isDark).opacity(0.3), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.12), radius: 8, x: 0, y: 4)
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

/// 兼容 macOS 12 与 13+ 的背景透明修饰器
private struct ScrollContentBackgroundHiddenModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 13.0, *) {
            content.scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}
