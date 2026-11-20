import AppKit
import Carbon

/// 原生模拟粘贴工具：向当前激活的前台 App 派发 ⌘V 模拟按键事件
enum Paster {
    /// 向当前前台 App 模拟粘贴
    /// - Returns: 是否派发成功（若无辅助功能权限则返回 false）
    @discardableResult
    static func pasteToFrontmost() -> Bool {
        guard Permissions.isAccessibilityTrusted else { return false }
        
        let source = CGEventSource(stateID: .combinedSessionState)
        // Carbon kVK_ANSI_V = 9
        let vKeyCode: CGKeyCode = 9
        
        for keyDown in [true, false] {
            if let event = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: keyDown) {
                event.flags = .maskCommand
                event.post(tap: .cgSessionEventTap)
            }
        }
        return true
    }
}
