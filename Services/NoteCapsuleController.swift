import AppKit
import SwiftUI

/// 便签胶囊：贴在桌宠旁边的一小条，悬停扇出最近几条便签，点一条直接打开。
///
/// 为什么不照搬参考项目贴屏幕边缘：
/// 我们的桌宠是**自由拖动**的桌面宠物，用户把它放在哪、那才是他视线的焦点。
/// 胶囊跟着桌宠走，比固定在屏幕边缘更「顺手」——这也是桌宠 App 的独特优势。
///
/// 交互（和桌宠现有的悬停唤出径向剪贴板同一套手感）：
/// - 平时：一条 8×28 的小胶囊，几道纸色条表示有便签
/// - 悬停：扇出最近 5 条便签的标题，点一条打开
/// - 点击胶囊本体：直接打开全部便签窗口
/// - 右键：小菜单（新建 / 全部便签 / 隐藏胶囊）
/// - 没有便签时完全不显示（不占视觉）
@MainActor
final class NoteCapsuleController {
    static let shared = NoteCapsuleController()

    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var petFrame: NSRect = .zero

    private init() {}

    /// 跟着桌宠走：桌宠移动 / 换边时由 PetWindow 调。
    /// 注意这里要走到 `show()`，不能只 reposition——面板第一次是懒创建的，
    /// 只调 reposition 的话它根本不会被建出来（踩过一次）
    func follow(_ petFrame: NSRect) {
        self.petFrame = petFrame
        guard !NoteStore.shared.activeNotes.isEmpty else { hide(); return }
        show()
    }

    /// 显示（贴边在左就放左边，在右就放右边）
    func show() {
        guard !NoteStore.shared.activeNotes.isEmpty else { return }
        guard !NoteCapsulePreferences.isHidden else { return }

        if panel == nil { build() }
        reposition()
        panel?.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
    }

    /// 鼠标离开胶囊区域一段时间后收起（扇出的标签也一样）
    func scheduleHide(after delay: TimeInterval = 1.2) {
        hideWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func cancelHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func reposition() {
        guard let window = panel, petFrame != .zero else { return }
        // 默认放桌宠左侧；桌宠靠屏幕左边就放右侧（避免出屏）
        let screen = NSScreen.screens.first { $0.frame.contains(CGPoint(x: petFrame.midX, y: petFrame.midY)) }
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let width = NoteCapsuleMetrics.panelWidth
        let height = NoteCapsuleMetrics.panelHeight
        let gap: CGFloat = 6

        var x = petFrame.minX - width - gap
        if x < visible.minX { x = petFrame.maxX + gap }
        // 垂直方向跟桌宠居中
        var y = petFrame.midY - height / 2
        y = max(visible.minY + 4, min(y, visible.maxY - height - 4))

        window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }

    private func build() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: NoteCapsuleMetrics.panelWidth,
                                height: NoteCapsuleMetrics.panelHeight),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // 不抢焦点：悬停只是看一眼，不该打断当前打字
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = false

        let host = NSHostingView(rootView: NoteCapsuleView(
            onOpenAll: { [weak self] in
                self?.hide()
                self?.statusBar()?.showNotes()
            },
            onOpen: { [weak self] id in
                self?.hide()
                NoteSelection.shared.focus(id)
                self?.statusBar()?.showNotes()
            },
            onEnter: { [weak self] in self?.cancelHide() },
            onExit: { [weak self] in self?.scheduleHide() }
        ))
        host.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = host
        self.panel = panel
    }

    private func statusBar() -> StatusBarManager? { StatusBarManager.shared }
}

/// 胶囊的尺寸（点）
enum NoteCapsuleMetrics {
    /// 收起时：一条窄胶囊
    static let pillWidth: CGFloat = 8
    static let pillHeight: CGFloat = 28
    /// 悬停时扇出：宽一点放标题
    static let panelWidth: CGFloat = 220
    static let panelHeight: CGFloat = 200
}

/// 胶囊的偏好（是否显示）
enum NoteCapsulePreferences {
    private static let key = "noteCapsuleHidden"
    static var isHidden: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// 跨窗口传「要打开哪一条」：胶囊点一条 → 全部便签窗口定位到它
@MainActor
final class NoteSelection {
    static let shared = NoteSelection()
    var pending: UUID?
    private init() {}

    func focus(_ id: UUID) { pending = id }
    /// 取一次就清掉
    func take() -> UUID? {
        let id = pending
        pending = nil
        return id
    }
}
