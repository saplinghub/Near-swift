import SwiftUI
import AppKit

/// 极速开发者调试与预览工具
/// 允许直接通过命令行参数启动特定视图的常驻调试窗口或生成离屏快照，无需屏幕录制权限，失焦不关闭
enum DevPreview {
    private static var previewWindow: NSWindow?
    
    /// 检查并响应命令行调试参数
    @MainActor
    static func checkCommandLineArgs(
        storageManager: StorageManager,
        countdownManager: CountdownManager,
        aiService: AIService,
        systemMonitor: SystemMonitor
    ) -> Bool {
        let args = CommandLine.arguments
        let weatherService = WeatherService()
        
        // 1. 离屏无头位图自检 (完全不需要系统录屏权限，0.05s 极速落盘并可在终端直接预览)
        if args.contains("--snapshot") || args.contains("--snapshot-main") {
            let targetView = ContentView()
                .environmentObject(storageManager)
                .environmentObject(countdownManager)
                .environmentObject(aiService)
                .environmentObject(systemMonitor)
                .environmentObject(weatherService)
                .frame(width: 372, height: 600)
            
            let outputPath = "/tmp/near-preview-main.png"
            if captureViewToPNG(view: targetView, size: CGSize(width: 372, height: 600), outputPath: outputPath) {
                print("📸 [DevPreview] 主界面离屏快照已生成：\(outputPath)")
            }
            exit(0)
        }
        
        if args.contains("--snapshot-settings") {
            let targetView = SettingsView(isPresented: .constant(true))
                .environmentObject(storageManager)
                .environmentObject(countdownManager)
                .environmentObject(aiService)
                .environmentObject(systemMonitor)
                .environmentObject(weatherService)
                .frame(width: 372, height: 600)
            
            let outputPath = "/tmp/near-preview-settings.png"
            if captureViewToPNG(view: targetView, size: CGSize(width: 372, height: 600), outputPath: outputPath) {
                print("📸 [DevPreview] 设置页离屏快照已生成：\(outputPath)")
            }
            exit(0)
        }
        
        // 4. 拖拽排序自动化逻辑测试与多卡片快照
        if args.contains("--test-drag") {
            print("🧪 [DevPreview] 开始自动化测试倒计时拖拽排序逻辑...")
            
            let now = Date()
            let eventA = CountdownEvent(name: "事件 A (首位)", startDate: now, targetDate: now.addingTimeInterval(86400 * 10), icon: .star, order: 0)
            let eventB = CountdownEvent(name: "事件 B (居中)", startDate: now, targetDate: now.addingTimeInterval(86400 * 5), icon: .code, order: 1)
            let eventC = CountdownEvent(name: "事件 C (末尾)", startDate: now, targetDate: now.addingTimeInterval(86400 * 1), icon: .leaf, order: 2)
            
            countdownManager.countdowns = [eventA, eventB, eventC]
            storageManager.countdowns = [eventA, eventB, eventC]
            countdownManager.reindexCountdowns()
            
            let beforeNames = countdownManager.activeCountdowns.map { $0.name }
            print("  - 拖拽前卡片顺序: \(beforeNames)")
            
            // 模拟拖动：将 eventA 移动到 eventC
            print("  - 触发拖动: 将 [\(eventA.name)] 移动到 [\(eventC.name)]")
            countdownManager.moveCountdown(sourceId: eventA.id, destinationId: eventC.id)
            
            let afterNames = countdownManager.activeCountdowns.map { $0.name }
            print("  - 拖拽后卡片顺序: \(afterNames)")
            print("  - 当前排序模式: \(storageManager.countdownSortMode.rawValue) (期望为 manual)")
            
            let isOrderSuccess = afterNames == ["事件 B (居中)", "事件 C (末尾)", "事件 A (首位)"]
            let isModeSuccess = storageManager.countdownSortMode == .manual
            
            if isOrderSuccess && isModeSuccess {
                print("✅ [DevPreview] 拖拽排序逻辑测试通过！")
            } else {
                print("❌ [DevPreview] 拖拽排序测试异常: order=\(isOrderSuccess), mode=\(isModeSuccess)")
            }
            
            // 生成带 3 个卡片的多卡片主界面高清快照
            let targetView = ContentView()
                .environmentObject(storageManager)
                .environmentObject(countdownManager)
                .environmentObject(aiService)
                .environmentObject(systemMonitor)
                .environmentObject(weatherService)
                .frame(width: 372, height: 600)
            
            let outputPath = "/tmp/near-preview-cards.png"
            if captureViewToPNG(view: targetView, size: CGSize(width: 372, height: 600), outputPath: outputPath) {
                print("📸 [DevPreview] 多卡片渲染快照已生成：\(outputPath)")
            }
            exit(0)
        }
        
        // 2. 独立调试窗口模式（失焦不关闭，带标题栏与关闭按钮）
        if args.contains("--preview") || args.contains("--preview-main") {
            showDebugWindow(
                title: "Near 主界面调试预览 (372×600)",
                size: CGSize(width: 372, height: 600)
            ) {
                ContentView()
                    .environmentObject(storageManager)
                    .environmentObject(countdownManager)
                    .environmentObject(aiService)
                    .environmentObject(systemMonitor)
                    .environmentObject(weatherService)
            }
            return true
        }
        
        // 3. 独立设置页调试窗口模式
        if args.contains("--preview-settings") {
            showDebugWindow(
                title: "Near 设置页调试预览 (372×600)",
                size: CGSize(width: 372, height: 600)
            ) {
                SettingsView(isPresented: .constant(true))
                    .environmentObject(storageManager)
                    .environmentObject(countdownManager)
                    .environmentObject(aiService)
                    .environmentObject(systemMonitor)
                    .environmentObject(weatherService)
            }
            return true
        }
        
        return false
    }
    
    // MARK: - 离屏内存位图渲染 (Offscreen Rendering)
    @MainActor
    static func captureViewToPNG<V: View>(view: V, size: CGSize, outputPath: String) -> Bool {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: size)
        
        // 强制布局
        hosting.layoutSubtreeIfNeeded()
        
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else {
            return false
        }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        
        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            return false
        }
        
        do {
            try pngData.write(to: URL(fileURLWithPath: outputPath))
            return true
        } catch {
            print("Failed to save image: \(error)")
            return false
        }
    }
    
    // MARK: - 独立调试窗口
    @MainActor
    private static func showDebugWindow<V: View>(title: String, size: CGSize, @ViewBuilder content: () -> V) {
        NSApp.setActivationPolicy(.regular)
        
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = title
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: content())
        
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        self.previewWindow = window
        
        // 点击红叉直接退出进程
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            exit(0)
        }
    }
}
