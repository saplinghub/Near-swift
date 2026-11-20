import Foundation
import AppKit
import Combine

/// 暂存中转项模型
struct DropStationItem: Identifiable, Codable {
    let id: UUID
    let title: String
    let fileURL: URL?
    let textContent: String?
    let isImage: Bool
    let addedAt: Date
    
    init(id: UUID = UUID(), title: String, fileURL: URL? = nil, textContent: String? = nil, isImage: Bool = false, addedAt: Date = Date()) {
        self.id = id
        self.title = title
        self.fileURL = fileURL
        self.textContent = textContent
        self.isImage = isImage
        self.addedAt = addedAt
    }
}

/// 全局临时中转站管理器（采用 SQLite3 持久化，永不丢失文件与中转文书）
class DropStationManager: ObservableObject {
    static let shared = DropStationManager()
    
    @Published var items: [DropStationItem] = []
    
    private init() {
        // 从 SQLite 数据库恢复中转站记录
        self.items = NearDatabase.shared.loadDropItems()
    }
    
    /// 暂存文件列表
    func storeFiles(urls: [URL]) {
        for url in urls {
            // 若之前已存在同一路径，先移除旧项
            if let existing = items.first(where: { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }) {
                NearDatabase.shared.deleteDropItem(id: existing.id)
            }
            items.removeAll { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }
            
            let isImg = ["png", "jpg", "jpeg", "gif", "webp", "tiff", "heic"].contains(url.pathExtension.lowercased())
            let item = DropStationItem(
                title: url.lastPathComponent,
                fileURL: url,
                isImage: isImg,
                addedAt: Date()
            )
            NearDatabase.shared.saveDropItem(item)
            items.insert(item, at: 0)
        }
        
        let count = urls.count
        NotificationManager.shared.post(NearNotification(
            message: count == 1 ? "奴才已替陛下接下文书「\(urls[0].lastPathComponent)」！随时听候取用~" : "奴才已接下 \(count) 卷奏折画卷，随时听候御取！",
            type: .system,
            autoDismissDelay: 4.0
        ))
        
        // 自动同步晾在顶栏晾衣绳上
        Task { @MainActor in
            ClotheslineManager.shared.refreshAndPeek()
        }
    }
    
    /// 暂存文本
    func storeText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        
        // 若之前已有相同文本，移除旧项
        if let existing = items.first(where: { $0.textContent == trimmed }) {
            NearDatabase.shared.deleteDropItem(id: existing.id)
        }
        items.removeAll { $0.textContent == trimmed }
        
        let preview = trimmed.count > 20 ? String(trimmed.prefix(20)) + "..." : trimmed
        let item = DropStationItem(
            title: preview,
            textContent: trimmed,
            isImage: false,
            addedAt: Date()
        )
        NearDatabase.shared.saveDropItem(item)
        items.insert(item, at: 0)
        
        NotificationManager.shared.post(NearNotification(
            message: "奴才已手抄墨宝「\(preview)」，随时听凭传阅~",
            type: .system,
            autoDismissDelay: 4.0
        ))
        
        // 自动同步晾在顶栏晾衣绳上
        Task { @MainActor in
            ClotheslineManager.shared.refreshAndPeek()
        }
    }
    
    /// 移除中转项
    func removeItem(id: UUID) {
        NearDatabase.shared.deleteDropItem(id: id)
        items.removeAll { $0.id == id }
        Task { @MainActor in
            ClotheslineManager.shared.rebuildLayout()
            ClotheslineManager.shared.updateMonitorState()
        }
    }
    
    /// 清空中转站
    func clearAll() {
        NearDatabase.shared.clearDropItems()
        items.removeAll()
        NotificationManager.shared.post(NearNotification(
            message: "启奏陛下，中转文卷已悉数清空销毁！",
            type: .system,
            autoDismissDelay: 3.0
        ))
        Task { @MainActor in
            ClotheslineManager.shared.rebuildLayout()
            ClotheslineManager.shared.updateMonitorState()
        }
    }
}
