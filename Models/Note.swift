import Foundation

/// 便签：留着看、接着改的东西（备忘、待办、草稿）。
///
/// 和「倒计时」是两种东西：倒计时是「到点提醒我」，便签是「这事我得记着」。
/// 两者各存各的，不合并——顺手互转以后再说。
///
/// 这是第一期（能记能看）的精简模型。参考项目的 24,785 行里，模型层只占 1,899 行，
/// 但那 1,899 行里有大量为同步准备的东西（版本钟、墓碑、状态时刻）。
/// 我们先不做同步，所以这里只保留真正要用的字段——**字段可加不可改语义**，
/// 以后要做同步时补 clock / stateChangedAt 这些，旧数据读得回来。
struct Note: Identifiable, Codable, Equatable {
    /// 纸色有几种（`NotePaper.all` 的下标）
    static let colorCount = 8
    /// 拿正文第一行当标题时最多几个字
    static let titleLength = 60
    /// 列表里摘要最多几个字
    static let previewLength = 120
    /// 正文上限（UTF-8 字节）。会超的那一次输入不进，免得一条便签把备份撑爆
    static let maxBodyBytes = 1 << 20
    /// 自己起的标题上限（字数 + 字节双限：一个字后面挂一长串组合符号时按字数拦不住）
    static let maxTitleLength = 200
    static let maxTitleBytes = 1024

    let id: UUID
    /// 自己起的标题；空 = 用正文第一行（见 `displayTitle`）
    var title: String
    var body: String
    /// `NotePaper.all` 的下标
    var color: Int
    var createdAt: Date
    /// 给人看的「改于」：只在标题 / 正文 / 纸色变时更新（归档、固定不算）
    var modifiedAt: Date
    var isArchived: Bool
    var isPinned: Bool
    /// 排序值，小的在前
    var order: Double
    /// 非空 = 在「最近删除」里（什么时候删的）
    var deletedAt: Date?
    /// 是否作为独立便签贴浮在桌面上
    var isFloating: Bool
    var floatFrameX: Double?
    var floatFrameY: Double?
    var floatFrameW: Double?
    var floatFrameH: Double?
    /// 是否晾在顶栏晾衣绳上
    var isPegged: Bool

    init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        color: Int = 0,
        createdAt: Date = Date(),
        modifiedAt: Date? = nil,
        isArchived: Bool = false,
        isPinned: Bool = false,
        order: Double = 0,
        deletedAt: Date? = nil,
        isFloating: Bool = false,
        floatFrameX: Double? = nil,
        floatFrameY: Double? = nil,
        floatFrameW: Double? = nil,
        floatFrameH: Double? = nil,
        isPegged: Bool = false
    ) {
        self.id = id
        self.title = Note.sanitized(title: title)
        self.body = Note.sanitized(text: body)
        self.color = Note.clamped(color: color)
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt ?? createdAt
        self.isArchived = isArchived
        self.isPinned = isPinned
        self.order = order
        self.deletedAt = deletedAt
        self.isFloating = isFloating
        self.floatFrameX = floatFrameX
        self.floatFrameY = floatFrameY
        self.floatFrameW = floatFrameW
        self.floatFrameH = floatFrameH
        self.isPegged = isPegged
    }

    /// 没归档、没删：列表里列出的、能打开的
    var isActive: Bool { !isArchived && deletedAt == nil }

    /// 空白便签（标题正文都空）：不往盘里越攒越多
    var isBlank: Bool {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 收拾

    /// 去掉 NUL（U+0000）：存 JSON 时它会截断后面的内容
    static func sanitized(text raw: String) -> String {
        guard raw.utf8.contains(0) else { return raw }
        return String(String.UnicodeScalarView(raw.unicodeScalars.filter { $0 != "\0" }))
    }

    /// 自己起的标题：去掉 NUL，再截到上限（字数、字节哪个先到算哪个）
    static func sanitized(title raw: String) -> String {
        let clean = sanitized(text: raw)
        var (count, bytes) = (0, 0)
        var end = clean.startIndex
        while end < clean.endIndex, count < maxTitleLength {
            let next = clean.index(after: end)
            bytes += clean[end..<next].utf8.count
            guard bytes <= maxTitleBytes else { break }
            (count, end) = (count + 1, next)
        }
        return end == clean.endIndex ? clean : String(clean[..<end])
    }

    /// 纸色夹进合法范围
    static func clamped(color raw: Int) -> Int {
        min(max(raw, 0), colorCount - 1)
    }

    // MARK: - 显示

    /// 显示用的标题：自己起的；没起就用正文第一个有内容的行，
    /// 去掉行首的 `#`、任务符号（☐ ☑ `- [ ]` `- [x]`），超过 `titleLength` 截断加「…」。
    /// 都没有就是「未命名便签」。
    ///
    /// 这一手很值：便签常常是不写标题直接开始写的，列表里得有个能认的字。
    var displayTitle: String {
        let own = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !own.isEmpty { return own }

        for raw in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = Note.cleanLine(String(raw))
            if !line.isEmpty { return Note.clipped(line, to: Note.titleLength) }
        }
        return "未命名便签"
    }

    /// 列表里标题下面那一行摘要：其余有内容的行拼成一行，超过 `previewLength` 截断。
    /// 标题取自正文第一行时，摘要从第二行开始（不重复标题）。
    var preview: String {
        let hasOwnTitle = !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        var lines = body.split(separator: "\n", omittingEmptySubsequences: false)
            .map { Note.cleanLine(String($0)) }
            .filter { !$0.isEmpty }
        if !hasOwnTitle, !lines.isEmpty {
            lines.removeFirst()   // 第一行已经是标题了
        }
        return Note.clipped(lines.joined(separator: " "), to: Note.previewLength)
    }

    /// 去掉一行两头的空白、行首的标题标记和任务符号。
    ///
    /// Markdown 的标记（`**` 之类）第一期先不处理——第一期只做纯文本 + 任务方框，
    /// 等编辑器那期接上 `NoteMarkdown` 的扫描器再统一剥。
    private static func cleanLine(_ raw: String) -> String {
        var line = raw.drop(while: \.isWhitespace)
        // 一到六个 # 后面跟空白才算标题（「#标签」不算）
        let hashes = line.prefix { $0 == "#" }.count
        if (1...6).contains(hashes), line.dropFirst(hashes).first?.isWhitespace ?? true {
            line = line.dropFirst(hashes).drop(while: \.isWhitespace)
        }
        // 任务方框：☐ ☑ 和贴进来没转成方框的「- [ ] 」「- [x] 」
        if let first = line.first, first == "☐" || first == "☑" || first == "□" || first == "✓" {
            line = line.dropFirst().drop(while: \.isWhitespace)
        } else if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
            line = line.dropFirst(6).drop(while: \.isWhitespace)
        }
        return String(line).trimmingCharacters(in: .whitespaces)
    }

    private static func clipped(_ text: String, to length: Int) -> String {
        text.count > length ? text.prefix(length) + "…" : text
    }
    
    // MARK: - 待办清单统计
    
    /// 静态计算文本中的待办完成统计
    static func todoStats(of text: String) -> (done: Int, total: Int) {
        var done = 0
        var total = 0
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") || trimmed.hasPrefix("☑ ") || trimmed.hasPrefix("✓ ") {
                done += 1
                total += 1
            } else if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("☐ ") || trimmed.hasPrefix("□ ") {
                total += 1
            }
        }
        return (done, total)
    }

    /// 统计便签中的待办完成数量
    var todoStats: (done: Int, total: Int) {
        Self.todoStats(of: body)
    }
    
    var hasTodos: Bool {
        todoStats.total > 0
    }
}
