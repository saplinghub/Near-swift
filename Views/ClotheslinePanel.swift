import AppKit
import SwiftUI

/// 顶栏晾衣绳全宽面板（NSPanel）：
/// 零激活、不抢键盘焦点、平滑滑出/缩回顶栏
final class ClotheslinePanel: NSPanel {
    private var isSlidDown = false

    init() {
        let screen = NSScreen.main ?? NSScreen.screens.first!
        let height = ClotheslineLayout.panelHeight(width: screen.frame.width)
        let top = ClotheslineLayout.top(
            screen: screen.frame,
            visible: screen.visibleFrame,
            menuBar: NSStatusBar.system.thickness
        )
        let rect = NSRect(x: screen.frame.minX, y: top - height, width: screen.frame.width, height: height)

        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        self.isMovable = false
        self.ignoresMouseEvents = false

        let view = ClotheslineView(model: ClotheslineManager.shared.model)
        let hosting = NSHostingView(rootView: view)
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hosting
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func slideDown() {
        guard let screen = NSScreen.main else { return }
        let height = ClotheslineLayout.panelHeight(width: screen.frame.width)
        let top = ClotheslineLayout.top(
            screen: screen.frame,
            visible: screen.visibleFrame,
            menuBar: NSStatusBar.system.thickness
        )

        // 目标展开位置
        let targetFrame = NSRect(x: screen.frame.minX, y: top - height, width: screen.frame.width, height: height)
        // 缩进顶栏后的隐藏起始位置
        let hiddenFrame = NSRect(x: screen.frame.minX, y: top - 20, width: screen.frame.width, height: height)

        if !isSlidDown {
            self.setFrame(hiddenFrame, display: true)
            self.alphaValue = 0.0
            self.orderFront(nil)

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.28
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.animator().setFrame(targetFrame, display: true)
                self.animator().alphaValue = 1.0
            }
            isSlidDown = true
        }
    }

    func slideUp() {
        guard isSlidDown, let screen = NSScreen.main else { return }
        let height = ClotheslineLayout.panelHeight(width: screen.frame.width)
        let top = ClotheslineLayout.top(
            screen: screen.frame,
            visible: screen.visibleFrame,
            menuBar: NSStatusBar.system.thickness
        )
        let hiddenFrame = NSRect(x: screen.frame.minX, y: top - 20, width: screen.frame.width, height: height)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            self.animator().setFrame(hiddenFrame, display: true)
            self.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            self?.orderOut(nil)
            self?.isSlidDown = false
        })
    }
}
