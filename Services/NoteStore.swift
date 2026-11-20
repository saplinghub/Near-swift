import Foundation
import Combine

/// 便签仓库：全部便签（连归档的和「最近删除」里的）读进内存，改动都走这里。
///
/// 存储用 JSON 文件放在 Application Support 下，和剪贴板缓存同一个思路——
/// 参考项目用的是单独的 SQLite 库（`notes.sqlite3`），我们没有 SQLite 层，
/// 个人便签量级（通常 < 1000 条）JSON 完全够用，还省了并发和迁移的坑。
///
/// 几条不变式：
/// - **改动先写内存、再落盘**；写失败不丢，记在 `saveProblem` 里，下次改动或 `flush()` 再试。
/// - **改正文/标题是高频操作**：合并落盘（`saveDelay`），但连着改满 `maxSaveDelay` 必落一次，
///   免得一直改就一直不存。
/// - **删除是软删**（`deletedAt`），进「最近删除」留 `trashDays` 天，到期真删。
/// - **空白便签不越攒越多**：新建后没写字就关掉的，直接永久删掉。
@MainActor
final class NoteStore: ObservableObject {
    static let shared = NoteStore()

    /// 「最近删除」留几天
    static let trashDays = 30
    /// 停手多久后落盘
    private static let saveDelay: TimeInterval = 0.25
    /// 连着改也要在这个时间内落一次
    private static let maxSaveDelay: TimeInterval = 2.0
    /// 新建的空白便签要过这么久还没写字，才当成「没写过」丢掉
    private static let blankGrace: TimeInterval = 30

    /// 全部便签（含归档、含最近删除）
    @Published private(set) var notes: [Note] = []
    /// 落盘失败的原因（界面读它）
    @Published private(set) var saveProblem: String?

    /// 这次运行里新建、还没有任何内容的便签（id → 建的时刻）。用户点「+」后没写字就关掉的，落盘时丢掉。
    ///
    /// 两个坑：
    /// 1. **不能无条件删所有空便签**——刚点「+」那一刻它就是空的，会立刻被删掉，用户看到的是一闪而过的空窗；
    /// 2. **也不能一建就删**——点「+」会立刻触发一次落盘，那时它必然还是空的。
    /// 所以给一个宽限窗口：建了 `blankGrace` 之内不判它，过了还空着才算「没写过」。
    private var seedlings: [UUID: Date] = [:]

    private var saveTask: Task<Void, Never>?
    private var pendingSaveSince: Date?
    private var isDirty = false

    private init() {
        load()
        purgeExpired()
        // 第一次打开时放一条示例，免得空白一片不知道能干什么
        seedSampleIfNeeded()
    }

    // MARK: - 派生集合

    /// 没归档、没删的（列表默认显示的）
    var activeNotes: [Note] {
        notes.filter(\.isActive).sorted(by: NoteStore.order)
    }

    /// 归档的
    var archivedNotes: [Note] {
        notes.filter { $0.isArchived && $0.deletedAt == nil }.sorted(by: NoteStore.order)
    }

    /// 「最近删除」里还没到期的，最新的在前
    var deletedNotes: [Note] {
        notes.filter { $0.deletedAt != nil }
            .sorted { ($0.deletedAt ?? .distantPast) > ($1.deletedAt ?? .distantPast) }
    }

    /// 「最近删除」还能留几天
    static func daysLeft(for note: Note, now: Date = Date()) -> Int {
        guard let deletedAt = note.deletedAt else { return 0 }
        let expire = deletedAt.addingTimeInterval(Double(trashDays) * 86_400)
        return max(0, Int((expire.timeIntervalSince(now) / 86_400).rounded(.up)))
    }

    /// 排序：固定的在前，然后按 order（小的在前），同一位置按改于倒序
    private static func order(_ lhs: Note, _ rhs: Note) -> Bool {
        if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
        if lhs.order != rhs.order { return lhs.order < rhs.order }
        return lhs.modifiedAt > rhs.modifiedAt
    }

    // MARK: - 搜索

    /// 搜标题和正文（不分大小写；空关键词返回全部）
    func search(_ keyword: String) -> [Note] {
        let key = keyword.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return activeNotes }
        return activeNotes.filter {
            $0.title.localizedCaseInsensitiveContains(key)
                || $0.body.localizedCaseInsensitiveContains(key)
        }
    }

    // MARK: - 增删改

    private var lastCreatedColorIndex: Int = -1

    /// 新建一条并返回它（已写进内存，落盘走合并）
    /// - 若未指定纸色（nil），则在 8 种彩色和纸中自动轮换，带来丰富多彩的视觉体验
    @discardableResult
    func create(title: String = "", body: String = "", color: Int? = nil, forceNew: Bool = false) -> Note {
        // 如果没有传入内容，且非强制新建，且已有空白便签，就复用它
        if !forceNew && title.isEmpty && body.isEmpty, let blank = notes.first(where: { $0.isBlank && $0.isActive }) {
            return blank
        }
        let chosenColor: Int
        if let c = color {
            chosenColor = Note.clamped(color: c)
            lastCreatedColorIndex = chosenColor
        } else {
            lastCreatedColorIndex = (lastCreatedColorIndex + 1) % Note.colorCount
            chosenColor = lastCreatedColorIndex
        }
        let note = Note(
            title: title,
            body: body,
            color: chosenColor,
            order: nextOrder()
        )
        notes.insert(note, at: 0)
        seedlings[note.id] = Date()
        NearDatabase.shared.saveNote(note)
        markDirty()
        return note
    }

    /// 改某一条：只更新它，`modifiedAt` 跟着走
    func update(_ note: Note) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        var updated = note
        updated.title = Note.sanitized(title: note.title)
        updated.body = Note.sanitized(text: note.body)
        updated.color = Note.clamped(color: note.color)
        // 「改于」只在标题 / 正文 / 纸色变时更新，归档固定挪顺序不动它
        let old = notes[index]
        if old.title != updated.title || old.body != updated.body || old.color != updated.color {
            updated.modifiedAt = Date()
        } else {
            updated.modifiedAt = old.modifiedAt
        }
        notes[index] = updated
        // 写了字就不再是「刚建的空壳」，别再当成空白丢掉
        if !updated.isBlank { seedlings[updated.id] = nil }
        NearDatabase.shared.saveNote(updated)
        markDirty()
    }

    func togglePin(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    func toggleArchive(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isArchived.toggle()
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    func toggleFloating(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isFloating.toggle()
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    func togglePeg(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPegged.toggle()
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    func setPegged(_ isPegged: Bool, for id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPegged = isPegged
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    func updateFloatFrame(id: UUID, frame: NSRect) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].floatFrameX = frame.origin.x
        notes[index].floatFrameY = frame.origin.y
        notes[index].floatFrameW = frame.size.width
        notes[index].floatFrameH = frame.size.height
        NearDatabase.shared.saveNote(notes[index])
        markDirty()
    }

    func setColor(_ color: Int, for id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].color = Note.clamped(color: color)
        notes[index].modifiedAt = Date()
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    /// 软删：进「最近删除」
    func delete(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].deletedAt = Date()
        notes[index].isFloating = false
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    /// 从「最近删除」放回
    func restore(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].deletedAt = nil
        NearDatabase.shared.saveNote(notes[index])
        saveNow()
    }

    /// 永久删除
    func erase(_ id: UUID) {
        notes.removeAll { $0.id == id }
        NearDatabase.shared.eraseNote(id: id)
        saveNow()
    }

    /// 清空「最近删除」
    func emptyTrash() {
        notes.removeAll { $0.deletedAt != nil }
        NearDatabase.shared.emptyTrashNotes()
        saveNow()
    }

    /// 正文太长的检查（编辑器输入时用）：超了就不接受这一次输入
    static func fitsBodyLimit(_ body: String) -> Bool {
        body.utf8.count <= Note.maxBodyBytes
    }

    private func nextOrder() -> Double {
        (notes.map(\.order).max() ?? 0) + 1
    }

    // MARK: - 落盘

    private var dataFile: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Near/Notes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("notes.json")
    }

    private func load() {
        // 1. 优先从 SQLite 数据库加载
        let dbNotes = NearDatabase.shared.loadNotes()
        if !dbNotes.isEmpty {
            self.notes = dbNotes
            return
        }
        
        // 2. 数据库为空时，尝试从旧 JSON 迁移历史便签
        guard let data = try? Data(contentsOf: dataFile) else { return }
        do {
            notes = try JSONDecoder().decode([Note].self, from: data)
            for note in notes {
                NearDatabase.shared.saveNote(note)
            }
        } catch {
            LogManager.shared.append("[NOTES] 便签文件读取失败: \(error.localizedDescription)")
            notes = []
        }
    }

    private func seedSampleIfNeeded() {
        guard notes.isEmpty else { return }
        let sample = Note(
            title: "试试便签",
            body: """
                这是一条示例便签，可以直接改。

                几点用法：
                # 行首加 # 是标题，列表里只显示内容
                ☐ 改成 ☑ 就是完成
                点右上角的圆点换纸色
                """,
            color: 0
        )
        notes = [sample]
        saveNow()
    }

    /// 标记有改动，合并落盘
    private func markDirty() {
        isDirty = true
        if pendingSaveSince == nil { pendingSaveSince = Date() }
        // 连着改太久：立刻落一次
        if let since = pendingSaveSince, Date().timeIntervalSince(since) >= Self.maxSaveDelay {
            saveNow()
            return
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.saveDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.saveNow() }
        }
    }

    /// 立刻落盘（收起、退出、锁屏前调用）
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        pendingSaveSince = nil

        // 空白便签不越攒越多：只丢「这次运行里新建、过了宽限期还是空」的。
        // 老的空便签不动（那是用户自己留的）；写字的那一刻已经摘掉标记，不会被误删
        let now = Date()
        notes.removeAll { note in
            guard let born = seedlings[note.id], note.isBlank else { return false }
            return now.timeIntervalSince(born) > Self.blankGrace
        }
        seedlings = seedlings.filter { id, _ in notes.contains { $0.id == id } }

        guard isDirty || !FileManager.default.fileExists(atPath: dataFile.path) else { return }
        
        // 同步至 SQLite 数据库
        for note in notes {
            NearDatabase.shared.saveNote(note)
        }
        
        do {
            let data = try JSONEncoder().encode(notes)
            // 先写临时文件再替换：写到一半断电也不会把好数据毁了
            let temp = dataFile.deletingLastPathComponent()
                .appendingPathComponent("notes.json.tmp")
            try data.write(to: temp, options: .atomic)
            _ = try FileManager.default.replaceItemAt(dataFile, withItemAt: temp)
            isDirty = false
            saveProblem = nil
        } catch {
            // 写不成不丢：留在内存里，下次再试
            saveProblem = error.localizedDescription
            LogManager.shared.append("[NOTES] 便签保存失败: \(error.localizedDescription)")
        }
    }

    /// 到期真删「最近删除」里的
    private func purgeExpired(now: Date = Date()) {
        let expire = Double(Self.trashDays) * 86_400
        let before = notes.count
        notes.removeAll { note in
            guard let deletedAt = note.deletedAt else { return false }
            return now.timeIntervalSince(deletedAt) > expire
        }
        if notes.count != before {
            LogManager.shared.append("[NOTES] 清理到期便签 \(before - notes.count) 条")
            saveNow()
        }
    }
}
