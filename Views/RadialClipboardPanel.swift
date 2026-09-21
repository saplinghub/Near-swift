import AppKit
import SwiftUI

/// 缩略图极速缓存中心（解决动画展开时主线程被大图读取阻塞的问题）
class RadialThumbnailCache {
    static let shared = RadialThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()
    
    private init() {
        cache.countLimit = 30
    }
    
    func getThumbnail(for path: String) -> NSImage? {
        return cache.object(forKey: path as NSString)
    }
    
    func loadThumbnailAsync(for path: String, completion: @escaping (NSImage?) -> Void) {
        if let cached = cache.object(forKey: path as NSString) {
            completion(cached)
            return
        }
        
        DispatchQueue.global(qos: .userInteractive).async { [weak self] in
            guard let self = self else { return }
            let url = URL(fileURLWithPath: path)
            // 使用 ImageSource 进行下采样生成微型缩略图（80x80），极低内存且不读原图全部像素
            guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            
            let options: [CFString: Any] = [
                kCGImageSourceThumbnailMaxPixelSize: 90,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            
            if let cgThumb = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) {
                let thumbImage = NSImage(cgImage: cgThumb, size: NSSize(width: 44, height: 44))
                self.cache.setObject(thumbImage, forKey: path as NSString)
                DispatchQueue.main.async {
                    completion(thumbImage)
                }
            } else {
                // 兜底直接读取
                if let full = NSImage(contentsOfFile: path) {
                    let small = NSImage(size: NSSize(width: 44, height: 44))
                    small.lockFocus()
                    full.draw(in: NSRect(x: 0, y: 0, width: 44, height: 44), from: .zero, operation: .copy, fraction: 1.0)
                    small.unlockFocus()
                    self.cache.setObject(small, forKey: path as NSString)
                    DispatchQueue.main.async { completion(small) }
                } else {
                    DispatchQueue.main.async { completion(nil) }
                }
            }
        }
    }
}

/// 统一展开的条目联合结构体
enum ArcUnifiedItem: Identifiable {
    case drop(DropStationItem)
    case clipboard(ClipboardHistoryItem)
    case moreButton // 仿 Dock 栏最后的展开更多按钮
    
    var id: String {
        switch self {
        case .drop(let item): return "drop_\(item.id.uuidString)"
        case .clipboard(let item): return "clip_\(item.id.uuidString)"
        case .moreButton: return "action_more"
        }
    }
    
    var isImage: Bool {
        switch self {
        case .drop(let item): return item.isImage
        case .clipboard(let item): return item.type == .image
        case .moreButton: return false
        }
    }
    
    var imagePath: String? {
        switch self {
        case .drop(let item): return item.fileURL?.path
        case .clipboard(let item): return item.imageCachePath
        case .moreButton: return nil
        }
    }
    
    var fileURL: URL? {
        switch self {
        case .drop(let item): return item.fileURL
        case .clipboard(let item): return item.fileURL
        case .moreButton: return nil
        }
    }
    
    var textContent: String? {
        switch self {
        case .drop(let item): return item.textContent
        case .clipboard(let item): return item.textContent
        case .moreButton: return nil
        }
    }
    
    var title: String {
        switch self {
        case .drop(let item): return item.title
        case .clipboard(let item): return item.previewTitle
        case .moreButton: return "展开全部文书"
        }
    }
    
    var timestamp: Date {
        switch self {
        case .drop(let item): return item.addedAt
        case .clipboard(let item): return item.timestamp
        case .moreButton: return Date.distantPast
        }
    }
}

enum ArcDirection {
    case left, right, top
}

/// 扇面状态控制器（供常驻视图绑定，彻底杜绝反复重建 NSHostingView 导致的卡顿）
class RadialStateController: ObservableObject {
    static let shared = RadialStateController()
    
    @Published var isExpanded: Bool = false
    @Published var expandDirection: ArcDirection = .top
    @Published var petOriginFrame: NSRect = .zero
    
    private init() {}
}

/// 仿 macOS Dock 扇形 / 弧面灵动展开的剪贴板与中转暂存面板
class RadialClipboardPanel: NSPanel {
    static let shared = RadialClipboardPanel()
    
    private var dismissWorkItem: DispatchWorkItem?
    private var hostingView: NSHostingView<ArcFanContentView>?
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 340),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        // 关键设置：置于桌宠窗口之下（.floating - 1），绝不挡住桌宠本身的鼠标拖拽！
        self.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)) - 1)
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.ignoresMouseEvents = false
        
        // 预载常驻 NSHostingView，避免悬停时冷启动重新创建
        let rootView = ArcFanContentView(onShowMore: { [weak self] in
            guard let self = self else { return }
            self.dismissImmediately()
            ClipboardHistoryModalPanel.shared.showNearPet(petFrame: RadialStateController.shared.petOriginFrame)
        })
        let host = NSHostingView(rootView: rootView)
        host.layer?.backgroundColor = NSColor.clear.cgColor
        self.hostingView = host
        self.contentView = host
    }
    
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    
    func showNearPet(petFrame: NSRect, isDockedLeft: Bool, isDockedRight: Bool) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        
        RadialStateController.shared.petOriginFrame = petFrame
        
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize: CGFloat = 340
        
        // 计算面板居中覆盖在桌宠周围
        let targetX = petFrame.midX - panelSize / 2
        let targetY = petFrame.midY - panelSize / 2
        
        let direction: ArcDirection
        if isDockedRight || petFrame.midX > screen.midX + 150 {
            direction = .left
        } else if isDockedLeft || petFrame.midX < screen.midX - 150 {
            direction = .right
        } else {
            direction = .top
        }
        
        RadialStateController.shared.expandDirection = direction
        RadialStateController.shared.isExpanded = false
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: panelSize, height: panelSize), display: true)
        self.orderFrontRegardless()
        
        // 关键平滑优化：窗口呈现后延迟一帧（15ms）启动弹性展开动画，避免 CoreAnimation 丢首帧
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) {
                RadialStateController.shared.isExpanded = true
            }
        }
    }
    
    func scheduleDismiss(delay: TimeInterval = 0.5) {
        dismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                RadialStateController.shared.isExpanded = false
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.orderOut(nil)
            }
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
    
    func cancelDismiss() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
    }
    
    func dismissImmediately() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        RadialStateController.shared.isExpanded = false
        self.orderOut(nil)
    }
}

/// 弧形扇面容器视图
struct ArcFanContentView: View {
    var onShowMore: () -> Void
    @ObservedObject var state = RadialStateController.shared
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    @State private var hoveredItemId: String? = nil
    
    // 获取最近前 4 项按操作时间倒序展示（最新操作在最前面），最后追加一个“展开更多”按钮
    private var unifiedItems: [ArcUnifiedItem] {
        var allItems: [ArcUnifiedItem] = []
        for d in dropMgr.items {
            allItems.append(.drop(d))
        }
        for c in clipboardMgr.history {
            allItems.append(.clipboard(c))
        }
        // 按用户操作发生时间倒序排列（最新添加/剪贴/中转排在最前面）
        allItems.sort { $0.timestamp > $1.timestamp }
        
        let topList = Array(allItems.prefix(4))
        var result = topList
        result.append(.moreButton)
        return result
    }
    
    var body: some View {
        ZStack {
            let items = unifiedItems
            let count = items.count
            
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                let coord = calculateArcOffset(index: index, total: count, direction: state.expandDirection)
                
                ArcItemBubble(
                    item: item,
                    isHovered: hoveredItemId == item.id,
                    onHoverChange: { h in
                        if h {
                            hoveredItemId = item.id
                            RadialClipboardPanel.shared.cancelDismiss()
                        } else if hoveredItemId == item.id {
                            hoveredItemId = nil
                        }
                    },
                    onTriggerMore: onShowMore
                )
                .offset(x: state.isExpanded ? coord.x : 0, y: state.isExpanded ? coord.y : 0)
                .scaleEffect(state.isExpanded ? (hoveredItemId == item.id ? 1.15 : 1.0) : 0.05)
                .opacity(state.isExpanded ? 1.0 : 0.0)
                .animation(
                    .spring(response: 0.35, dampingFraction: 0.72)
                    .delay(Double(index) * 0.03),
                    value: state.isExpanded
                )
                .animation(.easeOut(duration: 0.15), value: hoveredItemId)
            }
        }
        .frame(width: 340, height: 340)
        .contentShape(Rectangle())
        .onHover { h in
            if h {
                RadialClipboardPanel.shared.cancelDismiss()
            } else {
                RadialClipboardPanel.shared.scheduleDismiss(delay: 0.35)
            }
        }
    }
    
    /// 计算扇面极坐标偏移：加入最大间距限制（解决少量项中间过空旷问题）
    /// 规则：保证最顶部是最新项（index=0），最底部是“展开更多”按钮（index=count-1）
    /// 注意：在 SwiftUI / macOS 中，offset(y:) 的正方向是向下（Screen Down），负方向是向上（Screen Up）！
    private func calculateArcOffset(index: Int, total: Int, direction: ArcDirection) -> CGPoint {
        let radius: CGFloat = 110.0 // 扇面半径
        
        // 每个条目之间的理想角跨度（约 26 度，避免相隔太远空荡）
        let angleStepMax: Double = 26.0 * .pi / 180.0
        let totalSpan = min(angleStepMax * Double(max(1, total - 1)), 130.0 * .pi / 180.0)
        
        // t 归一化进度：从 -1.0 (最顶端/起始端) 到 +1.0 (最底端/末尾端)
        let t: Double = total > 1 ? (-1.0 + 2.0 * Double(index) / Double(total - 1)) : 0.0
        let halfSpan = totalSpan / 2.0
        let theta = t * halfSpan // 当 index=0 时 theta < 0；当 index=last 时 theta > 0
        
        let x: CGFloat
        let y: CGFloat
        
        switch direction {
        case .left:
            // 向左展开：x 为负数（在桌宠左侧）；
            // index=0 时 theta < 0 -> sin(theta) < 0 -> SwiftUI offset y < 0（视觉在上方）；
            // index=last 时 theta > 0 -> sin(theta) > 0 -> SwiftUI offset y > 0（视觉在下方，即“更多”按钮在最底）
            x = CGFloat(-cos(theta)) * radius
            y = CGFloat(sin(theta)) * radius
            
        case .right:
            // 向右展开：x 为正数（在桌宠右侧）；
            // index=0 时 theta < 0 -> sin(theta) < 0 -> SwiftUI offset y < 0（视觉在上方）；
            // index=last 时 theta > 0 -> sin(theta) > 0 -> SwiftUI offset y > 0（视觉在下方）
            x = CGFloat(cos(theta)) * radius
            y = CGFloat(sin(theta)) * radius
            
        case .top:
            // 向上展开：y 为负数（在桌宠上方）；
            // 从左到右依次排列：index=0 在左侧 (sin < 0)，index=last 在右侧 (sin > 0)
            x = CGFloat(sin(theta)) * radius
            y = CGFloat(-cos(theta)) * radius
        }
        
        return CGPoint(x: x, y: y)
    }
}

/// 扇面圆形独立卡片组件
struct ArcItemBubble: View {
    let item: ArcUnifiedItem
    let isHovered: Bool
    var onHoverChange: (Bool) -> Void
    var onTriggerMore: () -> Void
    
    @State private var loadedThumbnail: NSImage? = nil
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(Color(NSColor.windowBackgroundColor).opacity(0.92))
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(isHovered ? 0.28 : 0.12), radius: isHovered ? 6 : 3, y: 1.5)
                    .overlay(
                        Circle()
                            .stroke(isHovered ? Color.nearPrimary : Color.white.opacity(0.4), lineWidth: isHovered ? 1.8 : 1)
                    )
                
                switch item {
                case .moreButton:
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.nearPrimary)
                case .drop:
                    if item.isImage {
                        if let img = loadedThumbnail {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 38, height: 38)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.purple)
                        }
                    } else if item.fileURL != nil {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.orange)
                    } else {
                        Image(systemName: "text.quote")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.orange)
                    }
                case .clipboard:
                    if item.isImage {
                        if let img = loadedThumbnail {
                            Image(nsImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 38, height: 38)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "photo")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(.purple)
                        }
                    } else if item.fileURL != nil {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.green)
                    } else {
                        Image(systemName: "text.quote")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(.blue)
                    }
                }
            }
            .overlay(
                // 右下角类型专属角标（中转为橙色托盘，剪贴为蓝色剪贴板）
                badgeOverlay
            )
            .onAppear {
                loadThumbnailIfNeeded()
            }
            
            if isHovered {
                Text(item.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.8))
                    )
                    .shadow(radius: 2)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { h in
            onHoverChange(h)
        }
        .onTapGesture {
            handleLeftClick()
        }
        .contextMenu {
            if case .moreButton = item {
                Button("展开全部文书") {
                    onTriggerMore()
                }
            } else {
                Button("复制到剪贴板") {
                    copyToClipboard()
                }
                if item.isImage, let path = item.imagePath {
                    Button("全屏大图预览") {
                        RadialClipboardPanel.shared.dismissImmediately()
                        ImageQuickLookPanel.shared.show(imagePath: path)
                    }
                }
                if let url = item.fileURL {
                    Button("在访达中显示") {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
                Divider()
                Button("移除此项", role: .destructive) {
                    removeItem()
                }
            }
        }
        .onDrag {
            provideDragItem()
        }
    }
    
    private func handleLeftClick() {
        if case .moreButton = item {
            onTriggerMore()
            return
        }
        
        RadialClipboardPanel.shared.dismissImmediately()
        
        if item.isImage, let path = item.imagePath {
            ImageQuickLookPanel.shared.show(imagePath: path)
        } else if let url = item.fileURL {
            NSWorkspace.shared.open(url)
        } else if let text = item.textContent {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            NotificationManager.shared.post(NearNotification(
                message: "已为陛下誊抄墨宝！📋",
                type: .fun,
                autoDismissDelay: 2.0
            ))
        }
    }
    
    private func copyToClipboard() {
        NSPasteboard.general.clearContents()
        if item.isImage, let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
            NSPasteboard.general.writeObjects([img])
            NotificationManager.shared.post(NearNotification(message: "已为陛下复制画卷！🖼️", type: .fun, autoDismissDelay: 2.0))
        } else if let url = item.fileURL {
            NSPasteboard.general.writeObjects([url as NSURL])
            NotificationManager.shared.post(NearNotification(message: "已为陛下复制文卷！📂", type: .fun, autoDismissDelay: 2.0))
        } else if let text = item.textContent {
            NSPasteboard.general.setString(text, forType: .string)
            NotificationManager.shared.post(NearNotification(message: "已为陛下誊抄墨宝！📋", type: .fun, autoDismissDelay: 2.0))
        }
    }
    
    private func removeItem() {
        switch item {
        case .drop(let d):
            DropStationManager.shared.removeItem(id: d.id)
        case .clipboard(let c):
            ClipboardManager.shared.deleteItem(id: c.id)
        case .moreButton:
            break
        }
    }
    
    private func provideDragItem() -> NSItemProvider {
        if let url = item.fileURL {
            return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        } else if item.isImage, let path = item.imagePath {
            let url = URL(fileURLWithPath: path)
            return NSItemProvider(contentsOf: url) ?? NSItemProvider(object: url as NSURL)
        } else if let text = item.textContent {
            return NSItemProvider(object: text as NSString)
        }
        return NSItemProvider()
    }
    
    private func loadThumbnailIfNeeded() {
        guard item.isImage, let path = item.imagePath else { return }
        RadialThumbnailCache.shared.loadThumbnailAsync(for: path) { img in
            self.loadedThumbnail = img
        }
    }
    
    @ViewBuilder
    private var badgeOverlay: some View {
        switch item {
        case .moreButton:
            EmptyView()
        case .drop:
            // 橙色托盘角标，醒目标识“中转”
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 14, height: 14)
                        Image(systemName: "tray.and.arrow.down.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .offset(x: 2, y: 2)
                    .shadow(radius: 1)
                }
            }
        case .clipboard:
            // 蓝色剪贴板角标
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    ZStack {
                        Circle()
                            .fill(Color.blue)
                            .frame(width: 14, height: 14)
                        Image(systemName: "doc.on.clipboard.fill")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundColor(.white)
                    }
                    .offset(x: 2, y: 2)
                    .shadow(radius: 1)
                }
            }
        }
    }
}
