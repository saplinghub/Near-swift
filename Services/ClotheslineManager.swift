import AppKit
import SwiftUI

/// 挂在晾衣绳上的项目（便签、中转站文件/图片、剪贴板置顶记录）
enum ClotheslineItem: Identifiable, Equatable {
    case note(Note)
    case dropItem(DropStationItem)
    case clipboard(ClipboardHistoryItem)

    var id: UUID {
        switch self {
        case .note(let n): return n.id
        case .dropItem(let d): return d.id
        case .clipboard(let c): return c.id
        }
    }

    static func == (lhs: ClotheslineItem, rhs: ClotheslineItem) -> Bool {
        lhs.id == rhs.id
    }
}

/// 晾衣绳渲染驱动模型（传递给 SwiftUI 视图）
final class ClotheslineModel: ObservableObject {
    @Published var hangs: [Hang] = []
    @Published var ropes: [[CGPoint]] = []
    @Published var hoveredID: UUID?

    struct Hang: Identifiable, Equatable {
        let id: UUID
        let item: ClotheslineItem
        var rect: CGRect
        var angle: Double
    }
}

/// 晾衣绳管理器（单例，运行在 MainActor）：
/// 1. 协调 Verlet 物理计算与 60 Hz 驱动
/// 2. 屏幕顶栏微风感应（多屏安全、高灵敏悬停滑入与精准防呆移出收纳）
/// 3. 管理便签与文件的挂载、取下、交互
@MainActor
final class ClotheslineManager: NSObject {
    static let shared = ClotheslineManager()

    let model = ClotheslineModel()
    private var panel: ClotheslinePanel?
    private var physicsTimer: Timer?
    private var lastTick: TimeInterval?
    private var carry: TimeInterval = 0

    // 左右两段物理绳索
    private var ropes: [ClotheslineRope] = []
    // 卡片绑定的绳索与质点下标 (id -> (ropeIndex, nodeIndex))
    private var nodeBindings: [UUID: (rope: Int, index: Int)] = [:]

    // 鼠标全局感应心跳状态机
    private var monitorTimer: Timer?
    private var enterTicks: Int = 0
    private var leaveTicks: Int = 0
    private var isExpanded = false

    override init() {
        super.init()
        setupNotificationObservers()
    }

    private func setupNotificationObservers() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.rebuildLayout()
            }
        }
    }

    // MARK: - 挂载项目获取（先分组、后排序，同类型紧密相连有序排列）

    var currentItems: [ClotheslineItem] {
        var items: [ClotheslineItem] = []
        // 1. 便签组（严格优先，按最近修改时间降序）：所有 peg 在顶栏晾衣绳的活跃便签
        let peggedNotes = NoteStore.shared.notes
            .filter { $0.isPegged && $0.isActive }
            .sorted { $0.modifiedAt > $1.modifiedAt }
        items.append(contentsOf: peggedNotes.map { ClotheslineItem.note($0) })

        // 2. 临时中转站组（按暂存时间降序）：用户拖拽暂存的文件、图片或文本
        let dropItems = DropStationManager.shared.items
            .sorted { $0.addedAt > $1.addedAt }
        items.append(contentsOf: dropItems.map { ClotheslineItem.dropItem($0) })

        // 3. 剪贴板收藏组（按时间降序）：剪贴板中被用户星标置顶的项目
        let pinnedClipboards = ClipboardManager.shared.history
            .filter { $0.isPinned }
            .sorted { $0.timestamp > $1.timestamp }
        items.append(contentsOf: pinnedClipboards.map { ClotheslineItem.clipboard($0) })

        return Array(items.prefix(ClotheslineLayout.maxCards))
    }

    // MARK: - 刷新与唤醒

    func refreshAndPeek() {
        rebuildLayout()
        updateMonitorState()
        if !currentItems.isEmpty {
            show()
        }
    }

    func toggle() {
        if isExpanded {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard !isExpanded else { return }
        ensurePanel()
        rebuildLayout()
        guard let screen = currentTargetScreen() else { return }
        isExpanded = true
        panel?.slideDown(on: screen)
        startTicking()
    }

    func hide() {
        guard isExpanded else { return }
        isExpanded = false
        panel?.slideUp()
        leaveTicks = 0
        enterTicks = 0
    }

    // MARK: - 物理布局与质点对齐

    func rebuildLayout() {
        guard let screen = currentTargetScreen() else { return }
        let items = currentItems
        let plan = ClotheslineLayout.plan(cardCount: items.count, width: screen.frame.width)

        // 重构两段物理绳索
        ropes = plan.ropes.map { r in
            ClotheslineRope(from: r.from, to: r.to)
        }

        nodeBindings.removeAll()
        var newHangs: [ClotheslineModel.Hang] = []

        for (index, item) in items.prefix(plan.cards.count).enumerated() {
            let rect = plan.cards[index]
            let ropeIdx = index.isMultiple(of: 2) ? 0 : 1
            if ropes.indices.contains(ropeIdx) {
                let midX = rect.midX
                let nodeIdx = ropes[ropeIdx].nearest(x: midX)
                nodeBindings[item.id] = (ropeIdx, nodeIdx)
                ropes[ropeIdx].setLoaded(nodeIdx, true)

                let angle = ropes[ropeIdx].angle(at: nodeIdx)
                newHangs.append(ClotheslineModel.Hang(id: item.id, item: item, rect: rect, angle: Double(angle)))
            }
        }

        model.hangs = newHangs
        model.ropes = ropes.map(\.points)
        startTicking()
    }

    // MARK: - 物理仿真驱动（静止时 0 CPU）

    private func startTicking() {
        guard physicsTimer == nil else { return }
        lastTick = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: ClotheslineRope.tick, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.stepPhysics()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.physicsTimer = timer
    }

    private func stopTicking() {
        physicsTimer?.invalidate()
        physicsTimer = nil
        lastTick = nil
        carry = 0
    }

    private func stepPhysics() {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = lastTick.map { now - $0 } ?? ClotheslineRope.tick
        lastTick = now
        let steps = ClotheslineRope.steps(for: elapsed, carry: &carry)
        guard steps > 0 else { return }

        var isMoving = false
        for _ in 0..<steps {
            for idx in ropes.indices {
                ropes[idx].step()
                if !ropes[idx].isAtRest { isMoving = true }
            }
        }

        // 更新模型坐标与角度
        for i in 0..<model.hangs.count {
            let id = model.hangs[i].id
            if let binding = nodeBindings[id], ropes.indices.contains(binding.rope) {
                let pt = ropes[binding.rope].point(binding.index)
                let angle = ropes[binding.rope].angle(at: binding.index)
                model.hangs[i].rect.origin.y = pt.y + ClotheslineLayout.hangDrop
                model.hangs[i].angle = Double(angle)
            }
        }
        model.ropes = ropes.map(\.points)

        if !isMoving {
            stopTicking()
        }
    }

    // MARK: - 取下与解挂

    func unpeg(item: ClotheslineItem) {
        switch item {
        case .note(let n):
            NoteStore.shared.setPegged(false, for: n.id)
        case .dropItem(let d):
            DropStationManager.shared.removeItem(id: d.id)
        case .clipboard(let c):
            ClipboardManager.shared.togglePin(id: c.id)
        }

        // 给绳索施加一个向上的释放回弹脉冲
        if let binding = nodeBindings[item.id], ropes.indices.contains(binding.rope) {
            ropes[binding.rope].setLoaded(binding.index, false)
            ropes[binding.rope].push(binding.index, dy: ClotheslineLayout.releaseImpulse.dy)
            startTicking()
        }

        rebuildLayout()
        updateMonitorState()

        if currentItems.isEmpty {
            hide()
        }
    }

    // MARK: - 顶栏微风悬停感应与离开高可靠检测（心跳状态机）

    func updateMonitorState() {
        if currentItems.isEmpty {
            stopMonitor()
            if isExpanded { hide() }
        } else {
            startMonitor()
        }
    }

    private func startMonitor() {
        guard monitorTimer == nil else { return }
        enterTicks = 0
        leaveTicks = 0
        // 每 0.12 秒心跳检测鼠标坐标，不受任何焦点或跨 App 遮挡影响，0 功耗可靠感应
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkMouseState()
            }
        }
    }

    private func stopMonitor() {
        monitorTimer?.invalidate()
        monitorTimer = nil
        enterTicks = 0
        leaveTicks = 0
    }

    private func checkMouseState() {
        guard !currentItems.isEmpty else {
            stopMonitor()
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = currentTargetScreen() else { return }
        let topStrip = CGRect(x: screen.frame.minX, y: screen.frame.maxY - 32, width: screen.frame.width, height: 32)

        if !isExpanded {
            if topStrip.contains(mouse) {
                enterTicks += 1
                // 停留满 2 次心跳（约 0.24 秒），轻盈滑下展开
                if enterTicks >= 2 {
                    show()
                    enterTicks = 0
                }
            } else {
                enterTicks = 0
            }
        } else {
            if isMouseOverPanelOrStrip(mouse: mouse, on: screen) {
                leaveTicks = 0
            } else {
                leaveTicks += 1
                // 离开面板与顶栏超过 3 次心跳（约 0.36 秒），平滑收缩隐藏
                if leaveTicks >= 3 {
                    hide()
                    leaveTicks = 0
                }
            }
        }
    }

    private func isMouseOverPanelOrStrip(mouse: NSPoint, on screen: NSScreen) -> Bool {
        let topStrip = CGRect(x: screen.frame.minX, y: screen.frame.maxY - 36, width: screen.frame.width, height: 36)
        if topStrip.contains(mouse) { return true }
        if let p = panel, p.frame.insetBy(dx: -5, dy: -10).contains(mouse) { return true }
        return false
    }

    /// 精准获取鼠标当前所在的屏幕（兼容外接显示器、多屏布局）
    private func currentTargetScreen() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func ensurePanel() {
        if panel == nil {
            panel = ClotheslinePanel()
        }
    }
}
