import AppKit
import SwiftUI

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
}

/// 仿 macOS Dock 扇形 / 弧面灵动展开的剪贴板与中转暂存面板
class RadialClipboardPanel: NSPanel {
    static let shared = RadialClipboardPanel()
    
    private var dismissWorkItem: DispatchWorkItem?
    private var petOriginFrame: NSRect = .zero
    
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
    }
    
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    
    func showNearPet(petFrame: NSRect, isDockedLeft: Bool, isDockedRight: Bool) {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        self.petOriginFrame = petFrame
        
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelSize: CGFloat = 340
        
        // 计算面板居中覆盖在桌宠周围
        let targetX = petFrame.midX - panelSize / 2
        let targetY = petFrame.midY - panelSize / 2
        
        let expandDirection: ArcDirection
        if isDockedRight || petFrame.midX > screen.midX + 150 {
            expandDirection = .left
        } else if isDockedLeft || petFrame.midX < screen.midX - 150 {
            expandDirection = .right
        } else {
            expandDirection = .top
        }
        
        let rootView = ArcFanContentView(expandDirection: expandDirection, onShowMore: { [weak self] in
            guard let self = self else { return }
            self.dismissImmediately()
            ClipboardHistoryModalPanel.shared.showNearPet(petFrame: self.petOriginFrame)
        })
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
    var onShowMore: () -> Void
    
    @ObservedObject var clipboardMgr = ClipboardManager.shared
    @ObservedObject var dropMgr = DropStationManager.shared
    
    @State private var isExpanded: Bool = false
    @State private var hoveredItemId: String? = nil
    
    // 获取最近前 4~5 项展示，最后追加一个“展开更多”按钮
    private var unifiedItems: [ArcUnifiedItem] {
        var list: [ArcUnifiedItem] = []
        for d in dropMgr.items {
            list.append(.drop(d))
        }
        for c in clipboardMgr.history {
            if list.count >= 4 { break }
            list.append(.clipboard(c))
        }
        // 如果总数较多或者哪怕只有少量，也可以带上展开全部入口
        let topList = Array(list.prefix(4))
        var result = topList
        result.append(.moreButton)
        return result
    }
    
    var body: some View {
        ZStack {
            let items = unifiedItems
            let count = items.count
            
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
                    },
                    onTriggerMore: onShowMore
                )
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
    
    /// 计算扇面极坐标偏移：加入最大间距限制（解决少量项中间过空旷问题）
    private func calculateArcOffset(index: Int, total: Int, direction: ArcDirection) -> CGPoint {
        let radius: CGFloat = 110.0 // 扇面半径
        
        // 每个条目之间的理想角跨度（约 26 度，避免相隔太远空荡）
        let angleStepMax: Double = 26.0 * .pi / 180.0
        
        let centerAngle: Double
        switch direction {
        case .left:
            centerAngle = 180.0 * .pi / 180.0 // 向正左方
        case .right:
            centerAngle = 0.0 // 向正右方
        case .top:
            centerAngle = 90.0 * .pi / 180.0 // 向正上方
        }
        
        let totalSpan = min(angleStepMax * Double(max(1, total - 1)), 130.0 * .pi / 180.0)
        let startAngle = centerAngle - totalSpan / 2.0
        let step = total > 1 ? (totalSpan / Double(total - 1)) : 0.0
        let angle = startAngle + step * Double(index)
        
        let x = CGFloat(cos(angle)) * radius
        let y = CGFloat(sin(angle)) * radius
        
        return CGPoint(x: x, y: y)
    }
}

/// 扇面圆形独立卡片组件
struct ArcItemBubble: View {
    let item: ArcUnifiedItem
    let isHovered: Bool
    var onHoverChange: (Bool) -> Void
    var onTriggerMore: () -> Void
    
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
                
                switch item {
                case .moreButton:
                    Image(systemName: "ellipsis")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.nearPrimary)
                case .drop:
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
                            .foregroundColor(.orange)
                    }
                case .clipboard:
                    if item.isImage, let path = item.imagePath, let img = NSImage(contentsOfFile: path) {
                        Image(nsImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 38, height: 38)
                            .clipShape(Circle())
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
}
