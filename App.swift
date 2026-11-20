import SwiftUI

@main
struct NearCountdownApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusBarManager: StatusBarManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        CrashHandler.setup()
        Logger.shared.log("=== App Launching ===")
        Logger.shared.log("Log path: \(Logger.shared.getLogPath())")
        
        NSApp.setActivationPolicy(.accessory)

        Logger.shared.log("Initializing storage and managers...")
        let storageManager = StorageManager()
        let countdownManager = CountdownManager(storageManager: storageManager) 
        let aiService = AIService(storageManager: storageManager)
        let systemMonitor = SystemMonitor()

        Logger.shared.log("Setting up StatusBarManager...")
        statusBarManager = StatusBarManager(
            countdownManager: countdownManager,
            aiService: aiService,
            storageManager: storageManager,
            systemMonitor: systemMonitor
        )

        // 开发者极速调试与离屏自检
        _ = DevPreview.checkCommandLineArgs(
            storageManager: storageManager,
            countdownManager: countdownManager,
            aiService: aiService,
            systemMonitor: systemMonitor
        )

        // 启动桌宠
        Logger.shared.log("Enabling/Disabling pet based on settings...")
        PetManager.shared.loadStoredSkin()
        PetManager.shared.model.isEnabled = storageManager.isPetEnabled
        if storageManager.isPetEnabled {
            Logger.shared.log("Showing Pet...")
            PetManager.shared.showPet()
        }

        // 启动拖拽摇晃鼠标召唤百宝托盘检测
        MouseShakeDetector.shared.start(storageManager: storageManager)

        // 调试：带 --open-notes 启动时直接打开便签窗口（自动化验证用）
        if NoteFeature.isEnabled, CommandLine.arguments.contains("--open-notes") {
            NotesWindowController.shared.show()
        }

        // 便签仓库启动时就初始化：一是让示例便签和数据尽早落盘，
        // 二是「最近删除」的到期清理要在开机时跑一次（不是等到用户点开才清），
        // 三是恢复用户上次置于桌面上的灵动便利贴
        if NoteFeature.isEnabled {
            _ = NoteStore.shared
            NoteFloatManager.shared.restoreFloatingNotes()
            ClotheslineManager.shared.updateMonitorState()
        }

        Logger.shared.log("=== App Launch Completed ===")
    }

    func applicationWillTerminate(_ notification: Notification) {
        // 全屏提醒若还开着，它的 Esc 拦截是全局的：不撤掉会让整个系统的 Esc 失效
        DueScreenPanel.teardown()
    }
}