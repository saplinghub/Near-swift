import AppKit
import SwiftUI

/// 全部便签窗口的宿主。
///
/// 和剪贴板浮层不同，这是一个**普通窗口**（要能打字、能成为 key、有标题栏）：
/// 便签是「留着看、接着改」的东西，用户会长时间开着它，不该像弹窗那样点外面就消失。
final class NotesWindowController: NSWindowController {
    static let shared = NotesWindowController()

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "便签"
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        window.isReleasedWhenClosed = false          // 关掉窗口不销毁，下次直接复用
        window.minSize = NSSize(width: 640, height: 400)
        window.center()
        // 便签常驻，但不抢所有空间的置顶：普通层级即可
        window.collectionBehavior = [.fullScreenAuxiliary]
        window.contentView = NSHostingView(rootView: NotesView())
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("不支持从 nib 加载") }

    /// 打开（已开着就前置）
    func show() {
        guard let window else { return }
        // 窗口常驻，切到普通 App 身份才能正常打字
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // 关闭时若没有别的普通窗口，退回菜单栏 App
        window.delegate = self
    }

    /// 关闭后回到 accessory（我们是菜单栏 App，不该长期占着 Dock）
    func windowWillClose(_ notification: Notification) {
        let others = NSApp.windows.filter {
            $0 !== window && $0.isVisible && !($0 is NSPanel)
        }
        if others.isEmpty {
            NSApp.setActivationPolicy(.accessory)
        }
        // 收起前把攒着的改动落盘
        NoteStore.shared.saveNow()
    }
}

extension NotesWindowController: NSWindowDelegate {}
