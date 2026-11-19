import AppKit
import SwiftUI

/// 倒计时到点的全屏提醒：盖住所有屏幕，按住 Esc 才能退出。
///
/// 为什么要这个：`NotificationManager` 的提示是刘海 / 气泡级别的，用户戴耳机、切到别的 App、
/// 或者干脆离开了座位，那一条就过去了。有一种到点是**必须让你知道**的（会议、截止时间），
/// 这时就该像参考项目那样整屏拦一下——顺便挡住键盘鼠标，避免用户正打字时误操作到别的窗口。
///
/// 注意：
/// - 不抢 App 激活（`nonactivatingPanel`），用户原来在哪个 App 还在哪个 App；
/// - 拦截只在面板存在期间生效，Esc 立刻撤掉；
/// - 不是「锁屏」：用户随时可按 Esc 走开，不做任何数据操作、不阻断退出。
final class DueScreenPanel: NSPanel {
    /// 当前展示中的面板（同一时刻只留一个，新的顶掉旧的）
    private static var current: DueScreenPanel?
    /// 本地键盘监听（不需要任何授权）
    private static var keyMonitor: Any?
    /// 弹面板之前在前台的那个 App：关掉后把焦点还给它
    private static var previousApp: NSRunningApplication?

    private let onDismiss: (() -> Void)?

    /// 弹出全屏提醒
    static func present(title: String, detail: String?, onDismiss: (() -> Void)? = nil) {
        current?.close()
        let panel = DueScreenPanel(title: title, detail: detail, onDismiss: onDismiss)
        current = panel

        // 记住弹之前谁在前台：面板要抢 key window 才收得到 Esc，
        // 但关掉之后必须把焦点还回去，不能让用户回不到原来的 App
        previousApp = NSWorkspace.shared.frontmostApplication

        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        // 让面板所在的 App 能收键盘（accessory App 平时不激活）
        NSApp.activate(ignoringOtherApps: true)
        installKeyMonitor()
    }

    /// 关掉（按 Esc 或点按钮）
    static func dismissCurrent() {
        current?.finish()
    }

    private init(title: String, detail: String?, onDismiss: (() -> Void)?) {
        self.onDismiss = onDismiss
        // 盖住所有屏幕：取全部屏幕的并集
        let union = NSScreen.screens.reduce(NSRect.zero) { $0.union($1.frame) }
        super.init(
            contentRect: union,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .screenSaver          // 压在普通窗口、全屏 App 之上
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        isMovableByWindowBackground = false

        contentView = NSHostingView(
            rootView: DueScreenView(title: title, detail: detail) { [weak self] in
                self?.finish()
            }
        )
    }

    /// 必须是 key window 才收得到键盘事件（默认的 borderless window 不能当 key）
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// 收面板 + 撤监听（幂等）
    private func finish() {
        DueScreenPanel.removeKeyMonitor()
        orderOut(nil)
        close()
        if DueScreenPanel.current === self { DueScreenPanel.current = nil }
        // 把焦点还给弹面板之前的那个 App（不抢走用户的工作现场）
        DueScreenPanel.previousApp?.activate()
        DueScreenPanel.previousApp = nil
        onDismiss?()
    }

    /// 退出前撤掉监听并收面板
    static func teardown() {
        removeKeyMonitor()
        current?.orderOut(nil)
        current?.close()
        current = nil
    }

    // MARK: - Esc

    /// 本地键盘监听：面板是 key window 时，`NSEvent.addLocalMonitorForEvents` 就能拿到按键，
    /// **不需要辅助功能 / 输入监控授权**。
    ///
    /// 之前用的是 `CGEvent.tapCreate`（全局事件拦截），那个必须「辅助功能」授权，
    /// 没授权时静默返回 nil，于是 Esc 完全不起作用、用户只能拿鼠标点。这个坑换掉了。
    ///
    /// 只吞 Esc，别的按键照常传给原来的 App。
    private static func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // 53 = Esc
            if event.keyCode == 53 {
                DueScreenPanel.dismissCurrent()
                return nil   // 吞掉
            }
            return event
        }
    }

    private static func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
    }
}

/// 全屏提醒的界面
private struct DueScreenView: View {
    let title: String
    let detail: String?
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            // 半透明黑底：能看出屏幕还在、但一眼知道被打断了
            Color.black.opacity(0.72)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                Image(systemName: "alarm.waves.left.and.right.fill")
                    .font(.system(size: 56, weight: .light))
                    .foregroundColor(.nearPrimary)

                Text(title)
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)

                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 15))
                        .foregroundColor(.white.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                }

                Button(action: onDismiss) {
                    HStack(spacing: 6) {
                        Text("知道了")
                        Text("Esc")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.18))
                            .cornerRadius(4)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .frame(height: 42)
                    .background(Color.nearPrimary)
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            .padding(48)
        }
        .preferredColorScheme(.dark)
    }
}
