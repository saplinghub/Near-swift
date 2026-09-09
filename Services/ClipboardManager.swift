import Foundation
import AppKit
import Combine

/// 剪贴板条目类型
enum ClipboardItemType: String, Codable {
    case text
    case image
    case file
}

/// 剪贴板历史记录项
struct ClipboardHistoryItem: Identifiable, Codable {
    let id: UUID
    let type: ClipboardItemType
    let textContent: String?
    let imageCachePath: String?
    let fileURLString: String?
    let previewTitle: String
    let timestamp: Date
    var isPinned: Bool
    
    var fileURL: URL? {
        guard let s = fileURLString else { return nil }
        return URL(string: s)
    }
    
    init(
        id: UUID = UUID(),
        type: ClipboardItemType,
        textContent: String? = nil,
        imageCachePath: String? = nil,
        fileURLString: String? = nil,
        previewTitle: String,
        timestamp: Date = Date(),
        isPinned: Bool = false
    ) {
        self.id = id
        self.type = type
        self.textContent = textContent
        self.imageCachePath = imageCachePath
        self.fileURLString = fileURLString
        self.previewTitle = previewTitle
        self.timestamp = timestamp
        self.isPinned = isPinned
    }
}

/// 剪贴板历史与缓存管理器
class ClipboardManager: ObservableObject {
    static let shared = ClipboardManager()
    
    @Published var history: [ClipboardHistoryItem] = []
    
    private let pasteboard = NSPasteboard.general
    private var lastChangeCount: Int = 0
    private var pollTimer: Timer?
    private let fileManager = FileManager.default
    
    private var cacheDir: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Near/ClipboardCache")
        if !fileManager.fileExists(atPath: dir.path) {
            try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }
    
    private var dataFile: URL {
        cacheDir.appendingPathComponent("clipboard_history.json")
    }
    
    private init() {
        self.lastChangeCount = pasteboard.changeCount
        loadHistory()
        startMonitoring()
    }
    
    deinit {
        pollTimer?.invalidate()
    }
    
    func startMonitoring() {
        guard pollTimer == nil else { return }
        // 每 0.8s 检查一次剪贴板变动，耗电和 CPU 极低
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            self?.checkForChanges()
        }
    }
    
    func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
    
    private func checkForChanges() {
        let currentCount = pasteboard.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount
        
        // 1. 检查是否有复制的文件 URL
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            for url in urls {
                // 去重
                if let first = history.first, first.type == .file, first.fileURLString == url.absoluteString {
                    continue
                }
                let item = ClipboardHistoryItem(
                    type: .file,
                    fileURLString: url.absoluteString,
                    previewTitle: url.lastPathComponent
                )
                appendItem(item)
            }
            return
        }
        
        // 2. 检查是否有图片（截图或复制图像）
        if let image = NSImage(pasteboard: pasteboard) {
            saveImageItem(image: image)
            return
        }
        
        // 3. 检查是否有文本
        if let string = pasteboard.string(forType: .string) {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            
            // 去重判断
            if let first = history.first, first.type == .text, first.textContent == trimmed {
                return
            }
            
            let preview = trimmed.count > 30 ? String(trimmed.prefix(30)).replacingOccurrences(of: "\n", with: " ") + "..." : trimmed
            let item = ClipboardHistoryItem(
                type: .text,
                textContent: trimmed,
                previewTitle: preview
            )
            appendItem(item)
        }
    }
    
    private func saveImageItem(image: NSImage) {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        
        let filename = "img_\(UUID().uuidString).png"
        let fileURL = cacheDir.appendingPathComponent(filename)
        
        do {
            try png.write(to: fileURL)
            let item = ClipboardHistoryItem(
                type: .image,
                imageCachePath: fileURL.path,
                previewTitle: "图像 (\(Int(image.size.width))×\(Int(image.size.height)))"
            )
            appendItem(item)
        } catch {
            LogManager.shared.append("[CLIPBOARD] Failed to cache image: \(error.localizedDescription)")
        }
    }
    
    private func appendItem(_ item: ClipboardHistoryItem) {
        DispatchQueue.main.async {
            self.history.insert(item, at: 0)
            // 限制最大历史记录数量为 50 条，防止无限膨胀
            if self.history.count > 50 {
                let toRemove = self.history.suffix(from: 50)
                for old in toRemove where !old.isPinned {
                    if let path = old.imageCachePath {
                        try? self.fileManager.removeItem(atPath: path)
                    }
                }
                let topIDs = Set(self.history.prefix(50).map { $0.id })
                self.history = self.history.filter { $0.isPinned || topIDs.contains($0.id) }
            }
            self.saveHistory()
        }
    }
    
    func deleteItem(id: UUID) {
        if let index = history.firstIndex(where: { $0.id == id }) {
            let item = history[index]
            if let path = item.imageCachePath {
                try? fileManager.removeItem(atPath: path)
            }
            history.remove(at: index)
            saveHistory()
        }
    }
    
    func togglePin(id: UUID) {
        if let index = history.firstIndex(where: { $0.id == id }) {
            history[index].isPinned.toggle()
            saveHistory()
        }
    }
    
    func copyItemToPasteboard(_ item: ClipboardHistoryItem) {
        pasteboard.clearContents()
        switch item.type {
        case .text:
            if let text = item.textContent {
                pasteboard.setString(text, forType: .string)
            }
        case .image:
            if let path = item.imageCachePath, let img = NSImage(contentsOfFile: path) {
                pasteboard.writeObjects([img])
            }
        case .file:
            if let url = item.fileURL {
                pasteboard.writeObjects([url as NSURL])
            }
        }
        self.lastChangeCount = pasteboard.changeCount
    }
    
    func clearUnpinnedHistory() {
        let toRemove = history.filter { !$0.isPinned }
        for item in toRemove {
            if let path = item.imageCachePath {
                try? fileManager.removeItem(atPath: path)
            }
        }
        history.removeAll { !$0.isPinned }
        saveHistory()
        NotificationManager.shared.post(NearNotification(
            message: "已为陛下清理未置顶的历史剪贴记录！",
            type: .system,
            autoDismissDelay: 3.0
        ))
    }
    
    /// 计算剪贴板图片缓存占用大小
    func getCacheSizeString() -> String {
        guard let files = try? fileManager.contentsOfDirectory(at: cacheDir, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 KB"
        }
        var totalBytes: Int64 = 0
        for file in files {
            if let attrs = try? fileManager.attributesOfItem(atPath: file.path),
               let size = attrs[.size] as? Int64 {
                totalBytes += size
            }
        }
        if totalBytes < 1024 {
            return "\(totalBytes) B"
        } else if totalBytes < 1024 * 1024 {
            return String(format: "%.1f KB", Double(totalBytes) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(totalBytes) / (1024.0 * 1024.0))
        }
    }
    
    private func saveHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: dataFile)
    }
    
    private func loadHistory() {
        guard let data = try? Data(contentsOf: dataFile),
              let loaded = try? JSONDecoder().decode([ClipboardHistoryItem].self, from: data) else { return }
        
        // 校验图片文件是否存在
        self.history = loaded.filter { item in
            if item.type == .image {
                if let path = item.imageCachePath {
                    return fileManager.fileExists(atPath: path)
                }
                return false
            }
            return true
        }
    }
}
