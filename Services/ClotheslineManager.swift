import AppKit
import SwiftUI

/// 挂在晾衣绳上的项目（便签或暂存文件）
enum ClotheslineItem: Identifiable, Equatable {
    case note(Note)
    case dropItem(DropStationItem)

    var id: UUID {
        switch self {
        case .note(let n): return n.id
        case .dropItem(let d): return d.id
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
/// 2. 菜单栏悬停感应（鼠标停留顶栏 0.3s 自动滑下，移开 0.4s 自动隐退）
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

    // 鼠标全局感应与防抖计时器
    private var mouseMonitor: Any?
    private var enterTimer: Timer?
    private var leaveTimer: Timer?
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

    // MARK: - 挂载项目获取

    var currentItems: [ClotheslineItem] {
        var items: [ClotheslineItem] = []
        // 1. 获取所有标记为 isPegged 的活跃便签
        let peggedNotes = NoteStore.shared.notes.filter { $0.isPegged && $0.isActive }
        items.append(contentsOf: peggedNotes.map { ClotheslineItem.note($0) })
        // 2. 获取临时中转站内的文件/文本项目
        let dropItems = DropStationManager.shared.items
        items.append(contentsOf: dropItems.map { ClotheslineItem.dropItem($0) })
        return Array(items.prefix(ClotheslineLayout.maxCards))
    }

    // MARK: - 刷新与唤醒

    func refreshAndPeek() {
        rebuildLayout()
        updateMonitorState()
        if !currentItems.isEmpty {
            show()
            // 自动停留 3 秒给用户看效果
            leaveTimer?.invalidate()
            leaveTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    if !self.isMouseOverPanelOrStrip() {
                        self.hide()
                    }
                }
            }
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
        isExpanded = true
        panel?.slideDown()
        startTicking()
    }

    func hide() {
        guard isExpanded else { return }
        isExpanded = false
        panel?.slideUp()
        leaveTimer?.invalidate()
        leaveTimer = nil
    }

    // MARK: - 物理布局与质点对齐

    func rebuildLayout() {
        guard let screen = NSScreen.main else { return }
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

    // MARK: - 物理仿真驱动（兼容 macOS 12+，静止时 0 CPU）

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

    // MARK: - 顶栏鼠标悬停感应 (仅有挂件时启用，0 功耗)

    func updateMonitorState() {
        if currentItems.isEmpty {
            stopMonitor()
        } else {
            startMonitor()
        }
    }

    private func startMonitor() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleMouseMoved()
            }
        }
    }

    private func stopMonitor() {
        if let m = mouseMonitor {
            NSEvent.removeMonitor(m)
            mouseMonitor = nil
        }
        enterTimer?.invalidate()
        enterTimer = nil
        leaveTimer?.invalidate()
        leaveTimer = nil
    }

    private func handleMouseMoved() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.main else { return }
        let strip = ClotheslineLayout.strip(screen: screen.frame, menuBar: NSStatusBar.system.thickness + 4)

        if strip.contains(mouse) {
            leaveTimer?.invalidate()
            leaveTimer = nil
            if !isExpanded && enterTimer == nil {
                enterTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.show()
                    }
                }
            }
        } else if isExpanded {
            enterTimer?.invalidate()
            enterTimer = nil
            if !isMouseOverPanelOrStrip() && leaveTimer == nil {
                leaveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.hide()
                    }
                }
            }
        } else {
            enterTimer?.invalidate()
            enterTimer = nil
        }
    }

    private func isMouseOverPanelOrStrip() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.main else { return false }
        let strip = ClotheslineLayout.strip(screen: screen.frame, menuBar: NSStatusBar.system.thickness + 4)
        if strip.contains(mouse) { return true }
        if let p = panel, p.frame.contains(mouse) { return true }
        return false
    }

    private func ensurePanel() {
        if panel == nil {
            panel = ClotheslinePanel()
        }
    }
}
