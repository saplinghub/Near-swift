import SwiftUI

/// 全部便签窗口：左边列表（标题 + 摘要），右边编辑（标题 + 正文 + 纸色）。
///
/// 第一期只做「能记能看」：纯文本正文、8 种纸色、搜索、归档、固定、最近删除。
/// 任务方框、Markdown、行内图片在后续批次（见 `docs/notes-port-plan.md`）。
struct NotesView: View {
    @ObservedObject private var store = NoteStore.shared
    @State private var selectedID: UUID?
    @State private var keyword = ""
    @State private var scope: Scope = .active
    /// 正在编辑的草稿（选中项的可编辑副本）
    @State private var draft = NoteDraft.empty
    @State private var commitDebounceTask: Task<Void, Never>? = nil

    enum Scope: String, CaseIterable, Identifiable {
        case active = "全部"
        case archived = "已归档"
        case trash = "最近删除"
        var id: String { rawValue }
    }

    private var list: [Note] {
        switch scope {
        case .active: return store.search(keyword)
        case .archived: return store.archivedNotes
        case .trash: return store.deletedNotes
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            editor
        }
        .frame(minWidth: 720, minHeight: 460)
        .background(Color.nearBackgroundStart)
        .onAppear { selectFirstIfNeeded() }
        .onChange(of: scope) { _ in
            selectedID = nil
            draft = NoteDraft.empty
            selectFirstIfNeeded()
        }
        .onChange(of: store.notes) { _ in
            syncWithStore()
        }
    }

    // MARK: - 左：列表

    private var sidebar: some View {
        VStack(spacing: 0) {
            // 搜索 + 新建
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundColor(.nearTextSecondary)
                    TextField("搜索便签", text: $keyword)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Color.white)
                .cornerRadius(7)

                Button {
                    createNote()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.nearPrimary)
                        .cornerRadius(7)
                }
                .buttonStyle(.plain)
                .help("新建便签")
            }
            .padding(10)

            // 分区
            Picker("", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            Divider()

            if list.isEmpty {
                VStack(spacing: 6) {
                    Spacer()
                    Image(systemName: scope == .trash ? "trash" : "note.text")
                        .font(.system(size: 22))
                        .foregroundColor(.nearTextLight)
                    Text(emptyHint)
                        .font(.system(size: 11))
                        .foregroundColor(.nearTextSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(list) { note in
                            row(note)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }

            if scope == .trash, !list.isEmpty {
                Divider()
                Button("清空最近删除") {
                    store.emptyTrash()
                    selectedID = nil
                    draft = NoteDraft.empty
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundColor(.nearHoverRed)
                .padding(.vertical, 8)
            }
        }
        .frame(width: 260)
        .background(Color.nearBackgroundEnd)
    }

    private var emptyHint: String {
        switch scope {
        case .active: return keyword.isEmpty ? "还没有便签，点 + 新建" : "没找到匹配的便签"
        case .archived: return "没有归档的便签"
        case .trash: return "最近删除是空的"
        }
    }

    private func row(_ note: Note) -> some View {
        let isSelected = note.id == selectedID
        let paper = NotePaper.of(note)
        return Button {
            select(note)
        } label: {
            HStack(spacing: 8) {
                // 纸色圆点
                Circle()
                    .fill(paper.strip(false))
                    .frame(width: 8, height: 8)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        if note.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 8))
                                .foregroundColor(.nearPrimary)
                        }
                        if note.isFloating {
                            Image(systemName: "macwindow")
                                .font(.system(size: 8))
                                .foregroundColor(.orange)
                        }
                        Text(note.displayTitle)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.nearTextPrimary)
                            .lineLimit(1)
                    }
                    let preview = scope == .trash
                        ? "还剩 \(NoteStore.daysLeft(for: note)) 天"
                        : note.preview
                    if !preview.isEmpty {
                        Text(preview)
                            .font(.system(size: 10))
                            .foregroundColor(.nearTextSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(isSelected ? Color.nearPrimary.opacity(0.12) : Color.clear)
            .cornerRadius(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if scope == .trash {
                Button("放回") { store.restore(note.id); selectFirstIfNeeded() }
                Button("永久删除", role: .destructive) { store.erase(note.id); selectFirstIfNeeded() }
            } else {
                Button(note.isFloating ? "收起桌面便利贴" : "在桌面上浮动显示") {
                    if note.isFloating {
                        NoteFloatManager.shared.close(noteID: note.id)
                    } else {
                        NoteFloatManager.shared.open(noteID: note.id)
                    }
                }
                Button(note.isPinned ? "取消固定" : "固定") { store.togglePin(note.id) }
                Button(note.isArchived ? "取消归档" : "归档") {
                    store.toggleArchive(note.id)
                    if selectedID == note.id {
                        selectedID = nil
                        draft = NoteDraft.empty
                        selectFirstIfNeeded()
                    }
                }
                Divider()
                Button("删除", role: .destructive) {
                    store.delete(note.id)
                    if selectedID == note.id {
                        selectedID = nil
                        draft = NoteDraft.empty
                        selectFirstIfNeeded()
                    }
                }
            }
        }
    }

    // MARK: - 右：编辑

    @ViewBuilder
    private var editor: some View {
        if scope == .trash {
            trashDetail
        } else if draft.id == nil {
            VStack(spacing: 8) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 26))
                    .foregroundColor(.nearTextLight)
                Text("选一条便签，或者点左上角 + 新建")
                    .font(.system(size: 12))
                    .foregroundColor(.nearTextSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            activeEditor
        }
    }

    private var activeEditor: some View {
        let paper = NotePaper.of(color: draft.color)
        return VStack(spacing: 0) {
            // 工具栏
            HStack(spacing: 8) {
                Text(paper.name)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.nearTextSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(paper.strip(false).opacity(0.18))
                    .cornerRadius(5)

                Spacer()
                
                if let id = draft.id {
                    let isFloat = store.notes.first(where: { $0.id == id })?.isFloating ?? false
                    let isPegged = store.notes.first(where: { $0.id == id })?.isPegged ?? false
                    
                    // 挂到顶栏晾衣绳
                    Button(action: {
                        store.togglePeg(id)
                        ClotheslineManager.shared.refreshAndPeek()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: isPegged ? "arrow.up.to.line.compact" : "hanger")
                            Text(isPegged ? "已挂在顶栏" : "挂在晾衣绳")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(isPegged ? .orange : .nearTextSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.8))
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(isPegged ? "已挂在顶栏晾衣绳（点击取下）" : "挂到屏幕顶栏晾衣绳 (⌥L)")

                    // 浮在桌面
                    Button(action: {
                        if isFloat {
                            NoteFloatManager.shared.close(noteID: id)
                        } else {
                            NoteFloatManager.shared.open(noteID: id)
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: isFloat ? "macwindow.badge.plus" : "macwindow")
                            Text(isFloat ? "收起浮动" : "浮在桌面")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(isFloat ? .orange : .nearTextSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.8))
                        .cornerRadius(5)
                    }
                    .buttonStyle(.plain)
                    .help(isFloat ? "收起桌面独立便利贴" : "在桌面上作为独立便利贴展开")
                }

                // 纸色切换圆点
                HStack(spacing: 5) {
                    ForEach(0..<Note.colorCount, id: \.self) { index in
                        let p = NotePaper.of(color: index)
                        Circle()
                            .fill(p.strip(false))
                            .frame(width: 12, height: 12)
                            .overlay(
                                Circle().stroke(
                                    draft.color == index ? Color.nearTextPrimary : Color.clear,
                                    lineWidth: 1.5)
                            )
                            .onTapGesture {
                                commitImmediately()
                                draft.color = index
                                commitImmediately()
                            }
                            .help(p.name)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            // 标题
            TextField("标题（留空就用正文第一行）", text: $draft.title)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(paper.ink(false))
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .onChange(of: draft.title) { _ in queueCommit() }

            // 正文：使用定制的原生无底色、高对比度 NoteEditorView（彻底根除 TextEditor 黑框）
            NoteEditorView(
                text: $draft.body,
                paper: paper,
                isDark: false,
                placeholder: "输入便签正文…\n支持 Markdown 快捷键 (⌘B 粗体 / ⌘I 斜体 / ⌘T 待办清单)"
            )
            .background(paper.paper(false))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .onChange(of: draft.body) { _ in queueCommit() }

            Divider()

            HStack(spacing: 10) {
                Text(modifiedHint)
                    .font(.system(size: 10))
                    .foregroundColor(.nearTextSecondary)
                Spacer()
                // Markdown 快捷提示徽章
                Text("⌘B 粗体  ⌘I 斜体  ⌘U 删除线  ⌘T 待办")
                    .font(.system(size: 9))
                    .foregroundColor(paper.ink(false).opacity(0.45))
                Spacer()
                Text("\(draft.body.count) 字")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.nearTextSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
        }
        .background(paper.paper(false))
    }

    private var modifiedHint: String {
        let f = DateFormatter()
        f.dateFormat = "M月d日 HH:mm"
        return "改于 \(f.string(from: draft.modifiedAt))"
    }

    private var trashDetail: some View {
        Group {
            if let note = list.first(where: { $0.id == selectedID }) {
                let paper = NotePaper.of(note)
                VStack(spacing: 0) {
                    HStack {
                        Text("最近删除，还剩 \(NoteStore.daysLeft(for: note)) 天")
                            .font(.system(size: 11))
                            .foregroundColor(.nearHoverRed)
                        Spacer()
                        Button("放回") { store.restore(note.id); selectFirstIfNeeded() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.nearPrimary)
                        Button("永久删除") { store.erase(note.id); selectFirstIfNeeded() }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.nearHoverRed)
                    }
                    .padding(12)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(note.displayTitle)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(paper.ink(false))
                            Text(note.body)
                                .font(.system(size: 13))
                                .foregroundColor(paper.ink(false).opacity(0.85))
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
                .background(paper.paper(false).opacity(0.6))
            } else {
                Text("选一条看看")
                    .font(.system(size: 12))
                    .foregroundColor(.nearTextSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - 行为与跨窗口数据同步

    /// 与 store 同步当前选中状态：
    /// 无论便签是在大窗口中被操作，还是在外部浮窗中被删除/修改，均能实时响应与清空
    private func syncWithStore() {
        guard let currentID = selectedID else {
            selectFirstIfNeeded()
            return
        }
        
        // 1. 检查当前选中的便签是否依然在当前的分区列表 (list) 中
        if let matchingNote = list.first(where: { $0.id == currentID }) {
            // 关键体验防抖防刷：若 matchingNote 的标题与正文和当前草稿一致（说明是本窗口键入的），
            // 绝不重写 draft，杜绝重写 textStorage 导致的退格删除与划选打断问题！
            if matchingNote.id == draft.id && matchingNote.body == draft.body && matchingNote.title == draft.title {
                if matchingNote.color != draft.color || matchingNote.isPinned != draft.isPinned {
                    draft.color = matchingNote.color
                    draft.isPinned = matchingNote.isPinned
                }
                return
            }

            // 如果便签在外部（如浮窗中）被修改，同步外部最新纸色或内容
            if matchingNote.modifiedAt > draft.modifiedAt {
                draft = NoteDraft(matchingNote)
            } else if matchingNote.color != draft.color || matchingNote.isPinned != draft.isPinned {
                draft.color = matchingNote.color
                draft.isPinned = matchingNote.isPinned
            }
        } else {
            // 2. 当前选中的便签已在外部被删除或移出当前分区：
            // 立即切换至列表中下一条可用便签；若列表为空则彻底清空右侧编辑区！
            if let first = list.first {
                select(first)
            } else {
                selectedID = nil
                draft = NoteDraft.empty
            }
        }
    }

    private func selectFirstIfNeeded() {
        guard scope != .trash else {
            if let first = list.first, selectedID == nil {
                selectedID = first.id
            }
            return
        }
        if let first = list.first {
            select(first)
        } else {
            selectedID = nil
            draft = NoteDraft.empty
        }
    }

    private func select(_ note: Note) {
        commitImmediately()
        selectedID = note.id
        draft = NoteDraft(note)
    }

    /// 新建一条：复用的空便签也走同一套
    private func createNote() {
        commitImmediately()
        let note = store.create()
        scope = .active
        keyword = ""
        select(note)
    }

    /// 防抖提交（300ms 缓冲，确保连续删除或高速键入时零卡顿）
    private func queueCommit() {
        commitDebounceTask?.cancel()
        commitDebounceTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 300_000_000)
            if !Task.isCancelled {
                commit()
            }
        }
    }

    /// 立即落盘提交（切换便签或修改纸色时调用）
    private func commitImmediately() {
        commitDebounceTask?.cancel()
        commitDebounceTask = nil
        commit()
    }

    /// 把草稿写回仓库（正文太长就不接受这次输入）
    private func commit() {
        guard let id = draft.id else { return }
        guard NoteStore.fitsBodyLimit(draft.body) else { return }
        let note = Note(
            id: id,
            title: draft.title,
            body: draft.body,
            color: draft.color,
            createdAt: draft.createdAt,
            modifiedAt: Date(),
            isArchived: draft.isArchived,
            isPinned: draft.isPinned,
            order: draft.order
        )
        store.update(note)
    }
}

/// 编辑中的草稿：和 Note 分开，避免每次输入都改仓库对象（也便于以后接撤销栈）
struct NoteDraft {
    var id: UUID?
    var title: String
    var body: String
    var color: Int
    var createdAt: Date
    var modifiedAt: Date
    var isArchived: Bool
    var isPinned: Bool
    var order: Double

    static let empty = NoteDraft(
        id: nil, title: "", body: "", color: 0,
        createdAt: Date(), modifiedAt: Date(),
        isArchived: false, isPinned: false, order: 0)

    init(_ note: Note) {
        id = note.id
        title = note.title
        body = note.body
        color = note.color
        createdAt = note.createdAt
        modifiedAt = note.modifiedAt
        isArchived = note.isArchived
        isPinned = note.isPinned
        order = note.order
    }

    init(id: UUID?, title: String, body: String, color: Int, createdAt: Date,
         modifiedAt: Date, isArchived: Bool, isPinned: Bool, order: Double) {
        self.id = id
        self.title = title
        self.body = body
        self.color = color
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.isArchived = isArchived
        self.isPinned = isPinned
        self.order = order
    }
}
