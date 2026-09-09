import AppKit
import SwiftUI

/// 统一展开的条目联合结构体
enum ArcUnifiedItem: Identifiable {
    case drop(DropStationItem)
    case clipboard(ClipboardHistoryItem)
    
    var id: UUID {
        switch self {
        case .drop(let item): return item.id
        case .clipboard(let item): return item.id
        }
    }
    
    var isImage: Bool {
        switch self {
        case .drop(let item): return item.isImage
        case .clipboard(let item): return item.type == .image
        }
    }
    
    var imagePath: String? {
        switch self {
        case .drop(let item): return item.fileURL?.path
        case .clipboard(let item): return item.imageCachePath
        }
    }
    
    var fileURL: URL? {
        switch self {
        case .drop(let item): return item.fileURL
        case .clipboard(let item): return item.fileURL
        }
    }
    
    var textContent: String? {
        switch self {
        case .drop(let item): return item.textContent
        case .clipboard(let item): return item.textContent
        }
    }
    
    var title: String {
        switch self {
        case .drop(let item): return item.title
        case .clipboard(let item): return item.previewTitle
        }
    }
}

/// 仿 macOS Dock 扇形 / 弧面灵动展开的剪贴板与中转暂存面板
class RadialClipboardPanel: NSPanel {
    static let shared = RadialClipboardPanel()
    
    private var dismissWorkItem: DispatchWorkItem?
    
    private init() {
        // 面板大小足够容纳以桌宠为圆心半径约 120~130pt 的扇形展开
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 340),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.ignoresMouseEvents = false
    }
    
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    
    func showNearPet(petFrame: NSRect, isDockedLeft: Bool, isDockedRight: Bool) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize: CGFloat = 340
        
        // 计算面板居中覆盖在桌宠周围，以桌宠中心为原点做极坐标扇面发散
        let targetX = petFrame.midX - panelSize / 2
        let targetY = petFrame.midY - panelSize / 2
        
        // 判断开阔方向：若靠右则向左半球扇形展开；若靠左则向右半球展开；在中央则向上半球展开
        let expandDirection: ArcDirection
        if isDockedRight || petFrame.midX > screen.midX + 150 {
            expandDirection = .left
        } else if isDockedLeft || petFrame.midX < screen.midX - 150 {
            expandDirection = .right
        } else {
            expandDirection = .top
        }
        
        let rootView = ArcFanContentView(expandDirection: expandDirection)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: panelSize, height: panelSize), display: true)
        self.orderFrontRegardless()
    }
    
    func scheduleDismiss(delay: TimeInterval = 0.5) {
        dismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.orderOut(nil)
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
        self.orderOut(nil)
    }
}

enum ArcDirection {
    case left, right, top
}

/// 弧形扇面容器视图
struct ArcFanContentView: View {
    let expandDirection: ArcDirection
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    @State private var isExpanded: Bool = false
    @State private var hoveredItemId: UUID? = nil
    
    // 获取最近前 6 项展示
    private var unifiedItems: [ArcUnifiedItem] {
        var list: [ArcUnifiedItem] = []
        for d in dropMgr.items {
            list.append(.drop(d))
        }
        for c in clipboardMgr.history {
            if list.count >= 6 { break }
            list.append(.clipboard(c))
        }
        return Array(list.prefix(6))
    }
    
    var body: some View {
        ZStack {
            let items = unifiedItems
            let count = items.count
            
            if count > 0 {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let coord = calculateArcOffset(index: index, total: count, direction: expandDirection)
                    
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
                        }
                    )
                    // 弹簧物理位移：未展开时在圆心，展开后弹射到扇面弧线位置
                    .offset(x: isExpanded ? coord.x : 0, y: isExpanded ? coord.y : 0)
                    .scaleEffect(isExpanded ? (hoveredItemId == item.id ? 1.18 : 1.0) : 0.1)
                    .opacity(isExpanded ? 1.0 : 0.0)
                    .animation(
                        .spring(response: 0.38, dampingFraction: 0.66)
                        .delay(Double(index) * 0.04),
                        value: isExpanded
                    )
                    .animation(.spring(response: 0.2, dampingFraction: 0.7), value: hoveredItemId)
                }
            } else {
                // 空状态气泡
                Text("暂无文书")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .offset(y: -45)
                    .opacity(isExpanded ? 1.0 : 0.0)
            }
        }
        .frame(width: 340, height: 340)
        .contentShape(Rectangle())
        .onAppear {
            withAnimation {
                isExpanded = true
            }
        }
        .onHover { h in
            if h {
                RadialClipboardPanel.shared.cancelDismiss()
            } else {
                RadialClipboardPanel.shared.scheduleDismiss(delay: 0.4)
            }
        }
    }
    
    /// 计算扇面极坐标偏移
    private func calculateArcOffset(index: Int, total: Int, direction: ArcDirection) -> CGPoint {
        let radius: CGFloat = 115.0 // 扇面半径
        
        let startAngle: Double
        let endAngle: Double
        
        switch direction {
        case .left:
            // 向左侧半圆喷涌展开 (从 110度 到 250度)
            startAngle = 115.0 * .pi / 180.0
            endAngle = 245.0 * .pi / 180.0
        case .right:
            // 向右侧半圆喷涌展开 (从 -65度 到 65度)
            startAngle = -65.0 * .pi / 180.0
            endAngle = 65.0 * .pi / 180.0
        case .top:
            // 向上半圆喷涌展开 (从 30度 到 150度)
            startAngle = 35.0 * .pi / 180.0
            endAngle = 145.0 * .pi / 180.0
        }
        
        let angle: Double
        if total == 1 {
            angle = (startAngle + endAngle) / 2.0
        } else {
            let step = (endAngle - startAngle) / Double(total - 1)
            angle = startAngle + step * Double(index)
        }
        
        // macOS 坐标系 Y 轴向上，cos 为 X 偏移，sin 为 Y 偏移
        let x = CGFloat(cos(angle)) * radius
        let y = CGFloat(sin(angle)) * radius
        
        return CGPoint(x: x, y: y)
    }
}

/// 扇面圆形独立卡片组件（带阴影、外边框与悬浮小标题）
struct ArcItemBubble: View {
    let item: ArcUnifiedItem
    let isHovered: Bool
    var onHoverChange: (Bool) -> Void
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 44, height: 44)
                    .shadow(color: .black.opacity(isHovered ? 0.35 : 0.18), radius: isHovered ? 8 : 4, y: 2)
                    .overlay(
                        Circle()
                            .stroke(isHovered ? Color.nearPrimary : Color.white.opacity(0.4), lineWidth: isHovered ? 1.8 : 1)
                    )
                
                // 内部图标或缩略图
                if item.isImage, let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 38, height: 38)
                        .clipShape(Circle())
                } else if item.fileURL != nil {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.orange)
                } else {
                    Image(systemName: "text.quote")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.blue)
                }
            }
            
            // 悬停时在气泡下方浮现极简磨砂小标题
            if isHovered {
                Text(item.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .foregroundColor(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.black.opacity(0.75))
                    )
                    .shadow(radius: 2)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .onHover { h in
            onHoverChange(h)
        }
        // 严格遵循左键单击统一规范
        .onTapGesture {
            handleLeftClick()
        }
        // 严格遵循右键单击操作规范
        .contextMenu {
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
        // 支持向外拖拽
        .onDrag {
            provideDragItem()
        }
    }
    
    private func handleLeftClick() {
        RadialClipboardPanel.shared.dismissImmediately()
        
        if item.isImage, let path = item.imagePath {
            // 图片：弹出大图毛玻璃快速预览
            ImageQuickLookPanel.shared.show(imagePath: path)
        } else if let url = item.fileURL {
            // 文件：直接打开
            NSWorkspace.shared.open(url)
        } else if let text = item.textContent {
            // 文本：复制到剪贴板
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
}
