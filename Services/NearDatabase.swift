import Foundation
import SQLite3

/// 统一原生 SQLite3 轻量数据库存储引擎（零第三方依赖，Apple 系统原生驱动）
/// 专用于中转站（DropStation）与剪贴板历史（Clipboard）的高性能、事务安全存储
final class NearDatabase {
    static let shared = NearDatabase()
    
    private var db: OpaquePointer?
    private let dbQueue = DispatchQueue(label: "com.near.database", qos: .userInitiated)
    
    private init() {
        openDatabase()
        createTables()
    }
    
    deinit {
        if db != nil {
            sqlite3_close(db)
        }
    }
    
    private func getDatabaseURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Near-Swift", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir.appendingPathComponent("near_data.sqlite3")
    }
    
    private func openDatabase() {
        let path = getDatabaseURL().path
        if sqlite3_open_v2(path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK {
            // 启用 WAL 模式提高读写并发与稳定性
            sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil)
            sqlite3_busy_timeout(db, 2000)
        } else {
            print("❌ [NearDatabase] 无法打开 SQLite 数据库: \(path)")
        }
    }
    
    private func createTables() {
        let createDropTable = """
        CREATE TABLE IF NOT EXISTS drop_items (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            file_url TEXT,
            text_content TEXT,
            is_image INTEGER DEFAULT 0,
            added_at REAL NOT NULL
        );
        """
        
        let createClipboardTable = """
        CREATE TABLE IF NOT EXISTS clipboard_items (
            id TEXT PRIMARY KEY,
            type TEXT NOT NULL,
            text_content TEXT,
            image_cache_path TEXT,
            file_url_string TEXT,
            preview_title TEXT NOT NULL,
            timestamp REAL NOT NULL,
            is_pinned INTEGER DEFAULT 0
        );
        """
        
        let createNotesTable = """
        CREATE TABLE IF NOT EXISTS notes (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            body TEXT NOT NULL,
            color INTEGER DEFAULT 0,
            is_pinned INTEGER DEFAULT 0,
            is_archived INTEGER DEFAULT 0,
            is_floating INTEGER DEFAULT 0,
            float_x REAL,
            float_y REAL,
            float_w REAL,
            float_h REAL,
            order_index REAL DEFAULT 0,
            created_at REAL NOT NULL,
            modified_at REAL NOT NULL,
            deleted_at REAL,
            is_pegged INTEGER DEFAULT 0
        );
        """
        
        dbQueue.sync {
            _ = sqlite3_exec(db, createDropTable, nil, nil, nil)
            _ = sqlite3_exec(db, createClipboardTable, nil, nil, nil)
            _ = sqlite3_exec(db, createNotesTable, nil, nil, nil)
            // 增量迁移字段（如果已有表，自动补齐字段）
            _ = sqlite3_exec(db, "ALTER TABLE notes ADD COLUMN is_pegged INTEGER DEFAULT 0;", nil, nil, nil)
        }
    }
    
    // MARK: - DropStation Operations
    
    func saveDropItem(_ item: DropStationItem) {
        let sql = """
        INSERT OR REPLACE INTO drop_items (id, title, file_url, text_content, is_image, added_at)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, item.title, -1, SQLITE_TRANSIENT)
                if let url = item.fileURL?.absoluteString {
                    sqlite3_bind_text(stmt, 3, url, -1, SQLITE_TRANSIENT)
                } else {
                    sqlite3_bind_null(stmt, 3)
                }
                if let text = item.textContent {
                    sqlite3_bind_text(stmt, 4, text, -1, SQLITE_TRANSIENT)
                } else {
                    sqlite3_bind_null(stmt, 4)
                }
                sqlite3_bind_int(stmt, 5, item.isImage ? 1 : 0)
                sqlite3_bind_double(stmt, 6, item.addedAt.timeIntervalSince1970)
                
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func loadDropItems() -> [DropStationItem] {
        let sql = "SELECT id, title, file_url, text_content, is_image, added_at FROM drop_items ORDER BY added_at DESC;"
        var items: [DropStationItem] = []
        
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let idStr = String(cString: sqlite3_column_text(stmt, 0))
                    let id = UUID(uuidString: idStr) ?? UUID()
                    let title = String(cString: sqlite3_column_text(stmt, 1))
                    
                    var fileURL: URL? = nil
                    if let urlPtr = sqlite3_column_text(stmt, 2) {
                        fileURL = URL(string: String(cString: urlPtr))
                    }
                    
                    var textContent: String? = nil
                    if let textPtr = sqlite3_column_text(stmt, 3) {
                        textContent = String(cString: textPtr)
                    }
                    
                    let isImage = sqlite3_column_int(stmt, 4) == 1
                    let addedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
                    
                    let item = DropStationItem(
                        id: id,
                        title: title,
                        fileURL: fileURL,
                        textContent: textContent,
                        isImage: isImage,
                        addedAt: addedAt
                    )
                    items.append(item)
                }
            }
            sqlite3_finalize(stmt)
        }
        return items
    }
    
    func deleteDropItem(id: UUID) {
        let sql = "DELETE FROM drop_items WHERE id = ?;"
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func clearDropItems() {
        let sql = "DELETE FROM drop_items;"
        dbQueue.sync {
            _ = sqlite3_exec(db, sql, nil, nil, nil)
        }
    }
    
    // MARK: - Clipboard Operations
    
    func saveClipboardItem(_ item: ClipboardHistoryItem) {
        let sql = """
        INSERT OR REPLACE INTO clipboard_items (id, type, text_content, image_cache_path, file_url_string, preview_title, timestamp, is_pinned)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, item.type.rawValue, -1, SQLITE_TRANSIENT)
                if let text = item.textContent {
                    sqlite3_bind_text(stmt, 3, text, -1, SQLITE_TRANSIENT)
                } else {
                    sqlite3_bind_null(stmt, 3)
                }
                if let path = item.imageCachePath {
                    sqlite3_bind_text(stmt, 4, path, -1, SQLITE_TRANSIENT)
                } else {
                    sqlite3_bind_null(stmt, 4)
                }
                if let fileUrl = item.fileURLString {
                    sqlite3_bind_text(stmt, 5, fileUrl, -1, SQLITE_TRANSIENT)
                } else {
                    sqlite3_bind_null(stmt, 5)
                }
                sqlite3_bind_text(stmt, 6, item.previewTitle, -1, SQLITE_TRANSIENT)
                sqlite3_bind_double(stmt, 7, item.timestamp.timeIntervalSince1970)
                sqlite3_bind_int(stmt, 8, item.isPinned ? 1 : 0)
                
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func loadClipboardItems() -> [ClipboardHistoryItem] {
        let sql = "SELECT id, type, text_content, image_cache_path, file_url_string, preview_title, timestamp, is_pinned FROM clipboard_items ORDER BY is_pinned DESC, timestamp DESC;"
        var items: [ClipboardHistoryItem] = []
        
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let idStr = String(cString: sqlite3_column_text(stmt, 0))
                    let id = UUID(uuidString: idStr) ?? UUID()
                    let typeStr = String(cString: sqlite3_column_text(stmt, 1))
                    let type = ClipboardItemType(rawValue: typeStr) ?? .text
                    
                    var textContent: String? = nil
                    if let textPtr = sqlite3_column_text(stmt, 2) {
                        textContent = String(cString: textPtr)
                    }
                    
                    var imageCachePath: String? = nil
                    if let imgPtr = sqlite3_column_text(stmt, 3) {
                        imageCachePath = String(cString: imgPtr)
                    }
                    
                    var fileURLString: String? = nil
                    if let filePtr = sqlite3_column_text(stmt, 4) {
                        fileURLString = String(cString: filePtr)
                    }
                    
                    let previewTitle = String(cString: sqlite3_column_text(stmt, 5))
                    let timestamp = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
                    let isPinned = sqlite3_column_int(stmt, 7) == 1
                    
                    let item = ClipboardHistoryItem(
                        id: id,
                        type: type,
                        textContent: textContent,
                        imageCachePath: imageCachePath,
                        fileURLString: fileURLString,
                        previewTitle: previewTitle,
                        timestamp: timestamp,
                        isPinned: isPinned
                    )
                    items.append(item)
                }
            }
            sqlite3_finalize(stmt)
        }
        return items
    }
    
    func deleteClipboardItem(id: UUID) {
        let sql = "DELETE FROM clipboard_items WHERE id = ?;"
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func updateClipboardPin(id: UUID, isPinned: Bool) {
        let sql = "UPDATE clipboard_items SET is_pinned = ? WHERE id = ?;"
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_int(stmt, 1, isPinned ? 1 : 0)
                sqlite3_bind_text(stmt, 2, id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func clearUnpinnedClipboard() {
        let sql = "DELETE FROM clipboard_items WHERE is_pinned = 0;"
        dbQueue.sync {
            _ = sqlite3_exec(db, sql, nil, nil, nil)
        }
    }
    
    // MARK: - Notes Operations
    
    func saveNote(_ note: Note) {
        let sql = """
        INSERT OR REPLACE INTO notes (
            id, title, body, color, is_pinned, is_archived, is_floating,
            float_x, float_y, float_w, float_h, order_index,
            created_at, modified_at, deleted_at, is_pegged
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, note.id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 2, note.title, -1, SQLITE_TRANSIENT)
                sqlite3_bind_text(stmt, 3, note.body, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int(stmt, 4, Int32(note.color))
                sqlite3_bind_int(stmt, 5, note.isPinned ? 1 : 0)
                sqlite3_bind_int(stmt, 6, note.isArchived ? 1 : 0)
                sqlite3_bind_int(stmt, 7, note.isFloating ? 1 : 0)
                
                if let x = note.floatFrameX { sqlite3_bind_double(stmt, 8, x) } else { sqlite3_bind_null(stmt, 8) }
                if let y = note.floatFrameY { sqlite3_bind_double(stmt, 9, y) } else { sqlite3_bind_null(stmt, 9) }
                if let w = note.floatFrameW { sqlite3_bind_double(stmt, 10, w) } else { sqlite3_bind_null(stmt, 10) }
                if let h = note.floatFrameH { sqlite3_bind_double(stmt, 11, h) } else { sqlite3_bind_null(stmt, 11) }
                
                sqlite3_bind_double(stmt, 12, note.order)
                sqlite3_bind_double(stmt, 13, note.createdAt.timeIntervalSince1970)
                sqlite3_bind_double(stmt, 14, note.modifiedAt.timeIntervalSince1970)
                
                if let del = note.deletedAt {
                    sqlite3_bind_double(stmt, 15, del.timeIntervalSince1970)
                } else {
                    sqlite3_bind_null(stmt, 15)
                }
                
                sqlite3_bind_int(stmt, 16, note.isPegged ? 1 : 0)
                
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func loadNotes() -> [Note] {
        let sql = """
        SELECT id, title, body, color, is_pinned, is_archived, is_floating,
               float_x, float_y, float_w, float_h, order_index,
               created_at, modified_at, deleted_at, is_pegged
        FROM notes;
        """
        var items: [Note] = []
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let idStr = String(cString: sqlite3_column_text(stmt, 0))
                    let id = UUID(uuidString: idStr) ?? UUID()
                    let title = String(cString: sqlite3_column_text(stmt, 1))
                    let body = String(cString: sqlite3_column_text(stmt, 2))
                    let color = Int(sqlite3_column_int(stmt, 3))
                    let isPinned = sqlite3_column_int(stmt, 4) == 1
                    let isArchived = sqlite3_column_int(stmt, 5) == 1
                    let isFloating = sqlite3_column_int(stmt, 6) == 1
                    
                    let floatX = sqlite3_column_type(stmt, 7) != SQLITE_NULL ? sqlite3_column_double(stmt, 7) : nil
                    let floatY = sqlite3_column_type(stmt, 8) != SQLITE_NULL ? sqlite3_column_double(stmt, 8) : nil
                    let floatW = sqlite3_column_type(stmt, 9) != SQLITE_NULL ? sqlite3_column_double(stmt, 9) : nil
                    let floatH = sqlite3_column_type(stmt, 10) != SQLITE_NULL ? sqlite3_column_double(stmt, 10) : nil
                    
                    let order = sqlite3_column_double(stmt, 11)
                    let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 12))
                    let modifiedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 13))
                    
                    var deletedAt: Date? = nil
                    if sqlite3_column_type(stmt, 14) != SQLITE_NULL {
                        deletedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 14))
                    }
                    
                    let isPegged = sqlite3_column_type(stmt, 15) != SQLITE_NULL ? (sqlite3_column_int(stmt, 15) == 1) : false
                    
                    let note = Note(
                        id: id,
                        title: title,
                        body: body,
                        color: color,
                        createdAt: createdAt,
                        modifiedAt: modifiedAt,
                        isArchived: isArchived,
                        isPinned: isPinned,
                        order: order,
                        deletedAt: deletedAt,
                        isFloating: isFloating,
                        floatFrameX: floatX,
                        floatFrameY: floatY,
                        floatFrameW: floatW,
                        floatFrameH: floatH,
                        isPegged: isPegged
                    )
                    items.append(note)
                }
            }
            sqlite3_finalize(stmt)
        }
        return items
    }
    
    func eraseNote(id: UUID) {
        let sql = "DELETE FROM notes WHERE id = ?;"
        dbQueue.sync {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }
    
    func emptyTrashNotes() {
        let sql = "DELETE FROM notes WHERE deleted_at IS NOT NULL;"
        dbQueue.sync {
            _ = sqlite3_exec(db, sql, nil, nil, nil)
        }
    }
}

// 辅助常量
private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
