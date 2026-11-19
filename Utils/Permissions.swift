import AppKit
import ApplicationServices

/// 系统授权：这一页要把「功能为什么不动」讲清楚，而不是让用户自己去系统设置里翻。
///
/// 现在的实际情况：Near 只用到「辅助功能」一项（`UserIntentMonitor` 的 `CGEventTap`、
/// 操作频率统计），但授权提示原来埋在 设置 › 桌宠 › 操作感知 那个开关下面，
/// 用户在别处发现功能失灵时根本找不到。所以这里做成统一模型，页面置顶显示。
///
/// 以后加屏幕录制（截图）、日历（日程提醒）时，往 `Kind` 里补一项就行：
/// 每项自带「叫什么」「用来做什么」「查授权」「跳转到系统设置哪一页」。
enum Permissions {
    /// 一个授权项
    enum Kind: String, CaseIterable, Identifiable {
        /// 辅助功能：模拟按键（粘贴回原 App）、读 AX 选中文本、全局事件监听
        case accessibility

        var id: String { rawValue }

        /// 名称
        var title: String {
            switch self {
            case .accessibility: return "辅助功能"
            }
        }

        /// 用来做什么 —— 这一句必须有，否则用户不知道为什么要给
        var detail: String {
            switch self {
            case .accessibility:
                return "统计操作频率、感知应用切换，让桌宠的互动更贴合你在做的事"
            }
        }

        var symbol: String {
            switch self {
            case .accessibility: return "hand.raised.fill"
            }
        }

        /// 系统设置 › 隐私与安全性 里对应那一页的锚点
        private var anchor: String {
            switch self {
            case .accessibility: return "Privacy_Accessibility"
            }
        }

        /// 这台 Mac 给没给（不弹框）
        var isGranted: Bool {
            switch self {
            case .accessibility: return Permissions.isAccessibilityTrusted
            }
        }

        /// 打开系统设置里对应那一页
        func openSettings() {
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
            NSWorkspace.shared.open(url)
        }
    }

    /// 辅助功能授权状态（只查、不弹框）
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// 申请辅助功能授权：**会弹系统的授权框**（只在用户主动点按钮时调）
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
}

/// 运行位置检查：App 如果还在 DMG / 下载目录里跑，很多行为会莫名其妙（开机自启不生效、
/// 辅助功能授权重启即失效、更新装不上）。这是参考项目明确记过的一条坑，
/// 用一句话提示比让用户自己猜强得多。
enum AppLocation {
    /// 从磁盘映像、下载目录、临时目录里直接运行
    static var isTransient: Bool {
        let path = Bundle.main.bundlePath
        return path.hasPrefix("/Volumes/")
            || path.hasPrefix("/tmp/")
            || path.hasPrefix("/private/tmp/")
            || path.hasPrefix("/private/var/folders/")
            || path.contains("/Downloads/")
            || path.contains("/AppTranslocation/")
    }

    /// 当前所在的目录（提示里显示）
    static var current: String {
        Bundle.main.bundlePath
    }
}
