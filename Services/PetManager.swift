import Foundation
import AppKit
import SwiftUI
import Combine

class PetManager: NSObject, ObservableObject, NSWindowDelegate {
    static let shared = PetManager()
    
    @Published var model = PetModel()
    private(set) var petBundle: PetBundle? = nil
    /// 雪碧图皮肤时的帧驱动器
    private var director: PetDirector?
    private var petWindow: PetWindow?
    private var bubbleWindow: BubbleWindow?
    private var checkTimer: Timer?
    private var walkTimer: Timer?
    private var messageTimer: Timer?
    private var monitor: SystemMonitor?
    private var intentMonitor: UserIntentMonitor?
    private var dragEndGlobalMonitor: Any?
    private var dragEndLocalMonitor: Any?
    
    // 鼠标全局注视监听 (V2 契约)
    private var mouseMonitor: Any?
    private var lastMouseMoveTime: TimeInterval = 0
    
    // 操作意图追踪
    private var lastIntentAppName: String = ""
    private var lastIntentTime: Date = .distantPast
    
    // 系统感知：负载稳定性追踪
    private var pendingLevel: PetModel.LoadLevel = .low
    private var lastNotifiedLevel: PetModel.LoadLevel = .low
    private var levelStableStartTime: Date = .distantPast
    
    // 健康助手状态
    private var lastWaterReminderTime: Date = .distantPast
    private var lastStandReminderTime: Date = .distantPast
    private var isDailySummaryShown: Bool = false
    
    // 天气感知状态
    private var lastWeatherPromptDate: String = "" // YYYY-MM-DD
    private var lastWeatherAckTime: Date = .distantPast
    private var isWeatherAckedToday: Bool = false
    private var lastWeatherConditions: (temp: Int, text: String)? = nil
    
    // 通知计时器：用于频率控制
    private var lastNotificationTimes: [String: Date] = [:]
    private var lastDeepCheckTime: Date = .distantPast
    
    // 【新增】分层调度时间戳
    private var lastWeatherCheckTime: Date = .distantPast
    private var lastHealthCheckTime: Date = .distantPast
    private var lastIntentCheckTime: Date = .distantPast
    
    // 通知等级定义
    enum NotificationLevel: Int {
        case critical = 1 // 健康提醒、气象灾害
        case important = 2 // 每日天气、固定日程
        case normal = 3 // 自由交互、系统负载
    }
    
    enum NotificationType: String {
        case health, interaction, fun, system, weather, power
    }
    
    private var powerCancellables = Set<AnyCancellable>()
    private var notificationCancellable: AnyCancellable?

    /// 旧 Lottie 时代的动画状态刷新入口。纯雪碧图时代统一由 PetDirector 驱动，
    /// 这里保留为对 director 的 reconcile 转发，供既有事件调用点使用。
    private func refreshAnimationState(reason: String) {
        director?.reconcile(reason: reason)
    }

    override private init() {
        super.init()
        setupPowerObservation()
        setupNotificationObservation()
    }
    
    private func setupNotificationObservation() {
        NotificationManager.shared.$currentNotification
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                if let notification = notification {
                    self?.displayNotification(notification)
                } else {
                    self?.model.isMessageVisible = false
                }
            }
            .store(in: &powerCancellables)
    }
    
    private func displayNotification(_ notification: NearNotification) {
        // 1. 设置动作按钮
        self.model.actions = notification.actions.map { action in
            PetAction(id: action.id, title: action.title, color: action.color) {
                NotificationManager.shared.triggerAction(action.id)
            }
        }
        
        // 2. 映射通知类型
        let msgType: PetMessageType
        switch notification.type {
        case .system: msgType = .system
        case .health: msgType = .health
        case .power: msgType = .power
        case .fun: msgType = .fun
        case .weather: msgType = .weather
        case .countdown: msgType = .health // 倒计时暂时映射至健康提醒风格
        }
        
        // 3. 显示消息
        saySomething(text: notification.message, type: msgType, isFromManager: true)
    }
    
    private func setupPowerObservation() {
        PowerStateManager.shared.$isIdle
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isIdle in
                self?.model.isIdle = isIdle
                if isIdle {
                    self?.enterIdleMode()
                } else {
                    self?.handleIdleExit()
                }
            }
            .store(in: &powerCancellables)
            
        // 监听开启/关闭状态
        model.$isEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isEnabled in
                if isEnabled {
                    self?.showPet()
                } else {
                    self?.hidePet()
                }
            }
            .store(in: &powerCancellables)
            
        // 【新增】监听消息可见性，主动更新气泡位置与宠物动画状态
        model.$isMessageVisible
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isVisible in
                // 消息可见性变化后统一解析动画状态，避免覆盖 walking/dragging 等动画。
                self?.refreshAnimationState(reason: "messageVisibleChanged")

                // 气泡更新：立即更新，使用手动计算的高度
                if let petFrame = self?.petWindow?.frame {
                    self?.bubbleWindow?.updateSizeAndPosition(relativeTo: petFrame)
                }
            }
            .store(in: &powerCancellables)
    }
    
    private func enterIdleMode() {
        LogManager.shared.append("[PET] Entering Idle Mode: Suspending timers and animations")
        invalidateAllTimers()
        director?.suspend()
        monitor?.stopMonitoring()
        withAnimation { model.isMessageVisible = false }
        model.isDragging = false
        model.state = .idle
        refreshAnimationState(reason: "enterIdleMode")
    }

    /// 统一清理所有 Timer，防止资源泄漏
    private func invalidateAllTimers() {
        checkTimer?.invalidate()
        checkTimer = nil
        walkTimer?.invalidate()
        walkTimer = nil
        messageTimer?.invalidate()
        messageTimer = nil
        if let monitor = dragEndGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            dragEndGlobalMonitor = nil
        }
        if let monitor = dragEndLocalMonitor {
            NSEvent.removeMonitor(monitor)
            dragEndLocalMonitor = nil
        }
    }
    
    private func handleIdleExit() {
        LogManager.shared.append("[PET] Detected Idle Exit: Restoring activities")
        monitor?.startMonitoring()
        director?.resume()
        startMonitoring()
        refreshAnimationState(reason: "idleExit")

        // 延迟 1-3s 触发拟人化唤醒
        let delay = Double.random(in: 1.0...3.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            let quotes = [
                "陛下驾临，奴才迎驾来迟，万望恕罪！🙇",
                "陛下御前，奴才时刻恭候差遣！",
                "伏维陛下圣躬安！奴才随侍在侧。",
                "奴才精神抖擞，继续贴身伺候陛下！",
                "启奏陛下，奴才已调息完毕，听凭吩咐！"
            ]
            let notification = NearNotification(
                message: quotes.randomElement() ?? "奴才随时恭候陛下差遣！",
                type: .power,
                autoDismissDelay: 5.0
            )
            NotificationManager.shared.post(notification)
        }
    }
    
    func showPet() {
        guard petWindow == nil else { return }
        
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let initialRect = NSRect(x: screenFrame.midX - 30, y: screenFrame.midY - 30, width: 60, height: 60)
        
        // 依据当前皮肤 id 解析形象（社区雪碧图）
        self.petBundle = PetLibrary.resolveBundle(petID: model.petSkinID)
        model.semantic = .idle
        model.atlasRow = 0
        model.lastWalkTime = Date() // 启动时初始化漫步时间戳，进入初始绝对静默期
        // 同步用户持久化设置
        let ud = UserDefaults.standard
        model.isEnabled = ud.object(forKey: "isPetEnabled") as? Bool ?? true
        model.isSelfAwarenessEnabled = ud.object(forKey: "isPetSelfAwarenessEnabled") as? Bool ?? true
        model.isSystemAwarenessEnabled = ud.object(forKey: "isSystemAwarenessEnabled") as? Bool ?? true
        model.isIntentAwarenessEnabled = ud.object(forKey: "isPetIntentAwarenessEnabled") as? Bool ?? true
        model.isHealthReminderEnabled = ud.object(forKey: "isHealthReminderEnabled") as? Bool ?? true
        
        // 启动时初始化健康提醒时间戳，避免一开机就瞬间触发提醒
        self.lastWaterReminderTime = Date()
        self.lastStandReminderTime = Date()

        let petWindow = PetWindow(contentRect: initialRect, model: model, bundle: petBundle)
        petWindow.delegate = self
        
        // 创建并绑定气泡窗口
        let bubbleWindow = BubbleWindow(model: model)
        petWindow.addChildWindow(bubbleWindow, ordered: .above)
        
        petWindow.makeKeyAndOrderFront(nil)
        self.petWindow = petWindow
        self.bubbleWindow = bubbleWindow
        // 便签胶囊贴在桌宠旁边（NoteFeature.isEnabled 关着时什么都不做）
        if NoteFeature.isEnabled {
            let initialFrame = petWindow.frame
            Task { @MainActor in NoteCapsuleController.shared.follow(initialFrame) }
        }
        
        self.monitor = SystemMonitor() // 初始化监控
        self.intentMonitor = UserIntentMonitor.shared
        
        // 雪碧图皮肤：由 director 驱动帧
        let director = PetDirector(model: model)
        director.supportsLookDirections = (self.petBundle?.atlas?.rows ?? 0) >= 11
        self.director = director
        director.attachAtlas()
        director.interrupt(.idle, reason: "showPet")
        
        // 若当前形象支持 V2 16 方向注视，启动鼠标全局轻量跟踪
        if director.supportsLookDirections {
            startMouseTracking()
        }
        
        // 启动本地命令通道（供 PI Hook / 脚本调用）
        startCommandServer()
        
        // 启动时同步持久化设置
        // 静态模式优化：仅在非闲置时启动高频监控（逻辑已在 startMonitoring 中处理）
        
        startMonitoring()
    }

    /// 启动宠物命令通道：接收外部 JSON 命令（如 PI Hook 报告成功/失败）。
    private func startCommandServer() {
        PetCommandServer.shared.onCommand = { [weak self] command in
            guard let self = self else { return }
            guard self.petWindow != nil else { return } // 宠物未显示则忽略

            // 1) 表达性动作到达时，若正在随机散步先停下，避免画面/动作打架
            if command.semantic != .idle && self.model.state == .walking {
                self.stopWalking()
            }

            // 2) 先播动作（给足展示时长）；3) 台词仅作为气泡文字，不打断动作
            switch command.semantic {
            case .idle:
                self.director?.returnToAmbient(reason: "remote")
                if let msg = command.message, !msg.isEmpty {
                    self.saySomething(text: msg, type: self.petMessageType(for: .idle), preserveAction: true)
                }
            case .working, .waiting, .review:
                // 持续性状态：动作循环展示，直到下一条命令/事件改变
                self.director?.interrupt(command.semantic, reason: "remote")
                let msg = command.message?.nilIfEmpty ?? self.petLine(for: command.semantic)
                if let msg = msg {
                    self.saySomething(text: msg, type: self.petMessageType(for: command.semantic), preserveAction: true)
                }
            case .success, .failure:
                // 一次性表达动作：播放完整一遍（约 2.5s），台词并行显示
                self.director?.interrupt(command.semantic, reason: "remote", ttl: 3.0)
                let msg = command.message?.nilIfEmpty ?? self.petLine(for: command.semantic)
                if let msg = msg {
                    self.saySomething(text: msg, type: self.petMessageType(for: command.semantic), preserveAction: true)
                }
            case .speaking:
                self.director?.interrupt(.speaking, reason: "remote", ttl: 3.0)
                if let msg = command.message, !msg.isEmpty {
                    self.saySomething(text: msg, type: .fun, preserveAction: true)
                }
            case .lookAround:
                self.director?.interrupt(.lookAround, reason: "remote", ttl: 2.0)
                let msg = command.message?.nilIfEmpty ?? self.petLine(for: .lookAround)
                if let msg = msg {
                    self.saySomething(text: msg, type: self.petMessageType(for: .lookAround), preserveAction: true)
                }
            default:
                // 闲置/贴边/低电量/行走/拖拽等：仅当有台词时说话
                if let msg = command.message, !msg.isEmpty {
                    self.saySomething(text: msg, type: self.petMessageType(for: command.semantic))
                } else {
                    self.director?.returnToAmbient(reason: "remote")
                }
            }
        }
        PetCommandServer.shared.start()
    }

    /// 远程命令未带文案时，按语义生成拟人化台词
    private func petLine(for semantic: PetAnimSemantic) -> String? {
        switch semantic {
        case .working:
            return ["奴才这就去办，陛下稍候~", "奴才领旨！这就麻溜儿当差", "当差中……定不负陛下重托！"].randomElement()
        case .success:
            return ["成了成了！奴才给陛下道喜贺功~🎉", "大功告成！陛下圣明，万事亨通！", "启奏陛下，差事已妥善办妥！"].randomElement()
        case .failure:
            return ["奴才办差不力，出了岔子……请陛下责罚，容奴才戴罪立功！", "奴才大意了……陛下容奴才重新处置", "这次有负圣意，奴才绝不气馁，立刻重试！"].randomElement()
        case .waiting:
            return ["奴才在侧肃立，陛下慢慢斟酌~"].randomElement()
        case .review:
            return ["让奴才为陛下先行审阅……字字珠玑，甚有玄机！"].randomElement()
        case .speaking:
            return ["奴才在，陛下有何圣意垂询？"].randomElement()
        case .idle:
            return ["奴才垂手侍立，听候传唤。"].randomElement()
        case .lookAround:
            return ["奴才四下查探，未见异样，御前安全！", "奴才环顾一圈，四海承平，陛下可有新旨？", "四下巡视完毕，一切太平安泰~"].randomElement()
        default:
            return nil
        }
    }

    /// 语义 → 气泡文案风格（供远程命令附带台词时使用）
    private func petMessageType(for semantic: PetAnimSemantic) -> PetMessageType {
        switch semantic {
        case .success: return .fun
        case .failure: return .system
        case .working, .waiting, .review: return .system
        case .speaking, .idle, .docked, .lowPower, .walking, .dragging, .lookAround: return .fun
        }
    }

    // MARK: - V2 鼠标全局注视追踪

    private func startMouseTracking() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            guard let self = self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.lastMouseMoveTime >= 0.03 else { return }
            self.lastMouseMoveTime = now

            guard let window = self.petWindow, let director = self.director, director.supportsLookDirections else { return }
            let mouseLocation = NSEvent.mouseLocation
            director.lookAtPoint(mouseLocation, petFrame: window.frame)
        }
    }

    private func stopMouseTracking() {
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
    }

    /// 切换宠物皮肤（外部/设置页调用）。返回是否成功。
    @discardableResult
    func setSkin(id: String) -> Bool {
        UserDefaults.standard.set(id, forKey: "petSkinID")
        guard petWindow == nil else {
            // 运行中切换：先隐藏再以新皮肤重建
            hidePet()
            model.petSkinID = id
            if model.isEnabled { showPet() }
            return true
        }
        model.petSkinID = id
        return true
    }

    /// 启动时恢复上次皮肤
    func loadStoredSkin() {
        let stored = UserDefaults.standard.string(forKey: "petSkinID") ?? "starcorn"
        model.petSkinID = stored
    }
    

    private func startMonitoring() {
        // 大幅降低常驻频率：仅 1.0s 用于基础状态检查
        resetTimer(interval: 1.0)
    }
    
    // 暴露此方法，让 Window 在移动时主动通知
    func handleWindowMoved() {
        // 若正在程序自动漫步中，仅同步气泡位置，绝不能误判为用户拖拽
        if model.state == .walking {
            if let petFrame = petWindow?.frame {
                bubbleWindow?.updateSizeAndPosition(relativeTo: petFrame)
            }
            return
        }

        // 只有鼠标真正按下拖动时，才进入拖拽逻辑
        guard NSEvent.pressedMouseButtons != 0 else {
            if model.isDragging {
                finishDragging()
            }
            return
        }

        // 拖拽中激活动画与事件驱动的抬起监听
        if !model.isDragging {
            model.isDragging = true
            director?.interrupt(.dragging, reason: "draggingStarted")
            refreshAnimationState(reason: "draggingStarted")

            if dragEndGlobalMonitor == nil {
                dragEndGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
                    self?.finishDragging()
                }
            }
            if dragEndLocalMonitor == nil {
                dragEndLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] event in
                    self?.finishDragging()
                    return event
                }
            }
        }

        // 由于使用了 addChildWindow，位移同步由系统处理
        handleDocking(isDragging: true)
    }
    
    func finishDragging() {
        guard model.isDragging else { return }
        model.isDragging = false

        if let monitor = dragEndGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            dragEndGlobalMonitor = nil
        }
        if let monitor = dragEndLocalMonitor {
            NSEvent.removeMonitor(monitor)
            dragEndLocalMonitor = nil
        }

        director?.reconcile(reason: "draggingFinished")
        refreshAnimationState(reason: "draggingFinished")

        handleDocking(isDragging: false)
        // 停止拖拽后，强制校验一次气泡位置
        if let petFrame = petWindow?.frame {
            bubbleWindow?.updateSizeAndPosition(relativeTo: petFrame)
        }
    }

    private func resetTimer(interval: TimeInterval) {
        checkTimer?.invalidate()
        checkTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.updateState()
        }
    }
    
    private func updateState() {
        let now = Date()
        
        // 1. 实时级 (1.0s): 自我意识感知（随机散步逻辑）
        handleSelfAwareness() 
        
        // 2. 动态级 (30.0s): 系统负载检查
        if now.timeIntervalSince(lastDeepCheckTime) >= 30.0 {
            updateSystemAwareness() 
            lastDeepCheckTime = now
        }
        
        // 3. 意图级 (60.0s): 用户意图、应用切换感知
        if now.timeIntervalSince(lastIntentCheckTime) >= 60.0 {
            updateIntentAwareness()
            lastIntentCheckTime = now
        }
        
        // 4. 业务级 - 健康提醒 (600.0s / 10min)
        if now.timeIntervalSince(lastHealthCheckTime) >= 600.0 {
            updateHealthReminders()
            lastHealthCheckTime = now
        }
        
        // 5. 业务级 - 天气感知 (1800.0s / 30min)
        if now.timeIntervalSince(lastWeatherCheckTime) >= 1800.0 {
            updateWeatherInsights()
            lastWeatherCheckTime = now
        }
    }
    
    private func updateSystemAwareness() {
        guard model.isSystemAwarenessEnabled, let monitor = monitor else { return }
        
        let cpu = monitor.cpuUsage * 100.0
        let currentLevel: PetModel.LoadLevel
        
        // 1. 负载分级与 UI 颜色同步
        if cpu < 15.0 { currentLevel = .low }
        else if cpu < 50.0 { currentLevel = .medium }
        else { currentLevel = .high }
        
        if model.cpuLoadLevel != currentLevel {
            DispatchQueue.main.async {
                withAnimation { self.model.cpuLoadLevel = currentLevel }
            }
        }


        // 2. 拟人化气泡逻辑：稳定性过滤
        let now = Date()
        
        // 如果等级发生变化，开始计时
        if currentLevel != pendingLevel {
            pendingLevel = currentLevel
            levelStableStartTime = now
        }
        
        // 判定条件：
        // a. 等级稳定超过 4 秒 (避开瞬时波峰)
        // b. 该等级尚未提醒过 (记忆功能)
        // c. 距离上次任意提醒至少 5 秒 (最小间隔)
        if currentLevel != lastNotifiedLevel && 
           now.timeIntervalSince(levelStableStartTime) >= 4.0 &&
           now.timeIntervalSince(model.lastSystemQuoteTime) >= 5.0 {
            
            let quotes: [String]
            switch currentLevel {
            case .low:
                quotes = [
                    "启奏陛下：机件温凉，运转平稳清爽~❄️",
                    "风定火歇，电脑已复清凉，奴才给陛下请安！",
                    "机身冷爽宜人，运转顺畅无碍！"
                ]
            case .medium:
                quotes = [
                    "陛下勤理万机，机体微温，正显劳绩！🔥",
                    "负荷稍增，机身微热，奴才为陛下摇扇解乏~",
                    "算力奔涌，奴才伴驾在侧，共襄盛举！"
                ]
            case .high:
                quotes = [
                    "陛下留神！运算过巨、机体灼热，奴才请陛下注意机件散热！⚠️",
                    "算力轰鸣如雷！机身滚烫，莫伤了龙爪，陛下稍息片刻？",
                    "启奏陛下：负荷极重、热浪滚滚，请垂怜爱机莫使过载！"
                ]
            }
            
            let notification = NearNotification(
                message: quotes.randomElement()!,
                type: .system,
                autoDismissDelay: 5.0
            )
            NotificationManager.shared.post(notification)
            lastNotifiedLevel = currentLevel
            model.lastSystemQuoteTime = now
        }

        // 【新增】高负载 → “忙碌/原地跑”动作（starcorn 行7 running / 忙碌）
        // 复用上面的稳定性窗口：稳定 4s 后进入忙碌动画，负载回落回闲置。
        // 仅在空闲/忙碌循环态切换，不打断拖拽/说话/行走/贴边等更高优先级状态。
        let isHighStable = currentLevel == .high &&
            now.timeIntervalSince(levelStableStartTime) >= 4.0 &&
            !model.isDragging && !model.isMessageVisible &&
            model.state != .walking && !model.isDocked
        let isWorking = model.semantic == .working
        if isHighStable && !isWorking {
            director?.interrupt(.working, reason: "cpuHighStable")
        } else if currentLevel != .high && isWorking {
            director?.returnToAmbient(reason: "cpuLoadDown")
        }
    }
    
    // MARK: - 用户意图感知互动 (User Intent Awareness)
    private func updateIntentAwareness() {
        guard model.isIntentAwarenessEnabled, let intent = intentMonitor else { return }
        let now = Date()

        // 结算并重置输入频率（先获取值，再重置）
        let frequency = intent.flushInputFrequency()

        // 互动 CD：2 分钟（防止频繁打扰）
        guard now.timeIntervalSince(lastIntentTime) > 120.0 else { return }

        // 1. 简单场景：应用切换感知
        if intent.activeApp != lastIntentAppName {
            let app = intent.activeApp.lowercased()
            lastIntentAppName = intent.activeApp

            var quote: String? = nil

            // 常用代码编辑器与 IDE（包含 VS Code、Cursor、Zed、Xcode、JetBrains全家桶、主流轻量编辑器）
            let devEditors = [
                "xcode", "vscode", "code", "cursor", "windsurf", "vscodium",
                "zed", "idea", "intellij", "pycharm", "webstorm", "goland", "clion", "rider", "android studio",
                "coteditor", "sublime", "textmate", "neovim", "macvim", "emacs"
            ]
            // 终端与命令行工具
            let terminals = [
                "iterm", "terminal", "warp", "alacritty", "kitty", "ghostty", "tmux"
            ]
            // 数据库与接口调试工具
            let dataTools = [
                "apipost", "postman", "dbeaver", "navicat", "dbx", "tableplus"
            ]
            // 浏览器
            let browsers = [
                "safari", "chrome", "edge", "firefox", "arc", "brave"
            ]

            if devEditors.contains(where: { app.contains($0) }) {
                quote = [
                    "陛下驾临御书房开工，奴才磨墨伺候~✍️",
                    "陛下御笔亲裁，天下文章尽入彀中！",
                    "键盘声如金石齐鸣，陛下当真神思敏捷！",
                    "奴才虽不谙妙法，但知陛下出手定是惊世之作！",
                    "奴才给陛下奉茶，愿陛下圣思泉涌、百码无忧~🍵"
                ].randomElement()
            } else if terminals.contains(where: { app.contains($0) }) {
                quote = [
                    "终端号令如山，天下机务皆听陛下调遣！💻",
                    "命令行如行军布阵，陛下指麾若定！",
                    "御笔一落符节现，奴才敬候佳音！"
                ].randomElement()
            } else if dataTools.contains(where: { app.contains($0) }) {
                quote = [
                    "陛下正在校阅库藏经纬，奴才肃立候旨~📊",
                    "条理井然，不爽毫厘，陛下之治精细入微！"
                ].randomElement()
            } else if browsers.contains(where: { app.contains($0) }) {
                quote = [
                    "陛下在体察四方讯息么？奴才侍奉在侧~🌐",
                    "览天下万卷，知寰宇风物，陛下劳心了~",
                    "览卷虽惬意，陛下亦要偶尔眨眨眼润润目哦~"
                ].randomElement()
            } else if app.contains("bilibili") || app.contains("youtube") {
                quote = [
                    "陛下且宽坐片刻，松乏松乏心神，奴才伴驾~🍵",
                    "张弛有度乃帝王之道，看会儿影戏换换脑筋挺好！",
                    "这戏文好生热闹！陛下可觉开怀？"
                ].randomElement()
            } else if app.contains("finder") {
                quote = [
                    "陛下在清点御库宝卷吗？奴才帮陛下掌灯！📂",
                    "案牍虽丰，经陛下经手皆井井有条！"
                ].randomElement()
            }

            if let q = quote {
                NotificationManager.shared.post(NearNotification(message: q, type: .fun))
                lastIntentTime = now
                return
            }
        }

        // 2. 复杂场景：活跃度与停留时间感知
        if frequency > 100 { // 高频输入（奋笔疾书）
            NotificationManager.shared.post(NearNotification(message: [
                "陛下运笔如风，文思若崩云倾注，奴才佩服！✍️",
                "陛下十指翻飞有如神助，键盘都快被敲出火星啦！",
                "御指生风！奴才只觉满目皆是英姿飒爽！"
            ].randomElement()!, type: .fun))
            lastIntentTime = now
        } else if frequency == 0 && now.timeIntervalSince(lastIntentTime) > 600.0 { // 长时间发呆
             let stayQuote = [
                "陛下凝神沉思，可是在运筹帷幄、推演经纶大计？",
                "奴才静侍在侧，陛下若有差遣，奴才随叫随到~",
                "看陛下深思良久，奴才给陛下请安，不妨饮口清泉？🍵"
             ].randomElement()!
             NotificationManager.shared.post(NearNotification(message: stayQuote, type: .fun))
             lastIntentTime = now
        }
    }
    
    // MARK: - 健康助手集成

    private func updateHealthReminders() {
        guard model.isHealthReminderEnabled else { return } // 开关检查
        let now = Date()
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)

        // 自适应人体工学脉冲结算：检查是否离开工位归来
        let justReturned = HealthManager.shared.updateAdaptiveDeskTime(stepSeconds: 60.0)
        if justReturned {
            // 顺延站立与喝水提醒，并进言体贴问候
            lastStandReminderTime = now
            NotificationManager.shared.post(NearNotification(
                message: "陛下活动归来，圣容焕发！奴才继续御前侍奉~ 🍵",
                type: .health,
                autoDismissDelay: 4.0
            ))
            return
        }

        // 1. 每日总结触发 (17:30 左右)
        if hour == 17 && minute >= 30 && minute <= 35 {
            if !isDailySummaryShown {
                let summary = HealthManager.shared.generateDailySummary()
                let notification = NearNotification(
                    message: summary,
                    type: .health,
                    autoDismissDelay: 15.0
                )
                NotificationManager.shared.post(notification)
                isDailySummaryShown = true
            }
        } else if hour == 0 {
            // 凌晨重置总结标记与天气标记
            isDailySummaryShown = false
        }

        // 错峰进言防护：如果陛下此刻正处键盘高频输入爆发期（frequency > 80），智能顺延提醒 3 分钟，不打断思路
        if let intent = intentMonitor, intent.flushInputFrequency() > 80 {
            return
        }

        // 2. 定时健康提醒：喝水（每 60 分钟）
        let waterInterval: TimeInterval = 3600 // 1 小时
        if now.timeIntervalSince(lastWaterReminderTime) > waterInterval {
            showWaterReminder()
            lastWaterReminderTime = now
        }

        // 3. 自适应站立提醒：真实连续伏案满 45 分钟（2700s）才提醒，离席离开自动不累计
        let continuousDesk = HealthManager.shared.continuousDeskSeconds
        let standInterval: TimeInterval = 2700 // 45 分钟
        if (continuousDesk >= standInterval || now.timeIntervalSince(lastStandReminderTime) > standInterval * 1.5) {
            showStandReminder()
            lastStandReminderTime = now
            HealthManager.shared.resetContinuousDeskTime()
        }
    }

    private func showWaterReminder() {
        let notification = NearNotification(
            message: "伏维陛下日理万机，饮口温汤润润嗓可好？🍵",
            type: .health,
            actions: [
                NearNotificationAction(id: "water_done", title: "已饮下", color: .blue) {
                    HealthManager.shared.recordActivity(type: "water")
                    NotificationManager.shared.post(NearNotification(message: "陛下圣躬康健，奴才不胜欣喜！🍵", type: .health, autoDismissDelay: 4.0))
                },
                NearNotificationAction(id: "water_later", title: "稍后进", color: .gray) {
                    NotificationManager.shared.post(NearNotification(message: "奴才将温汤备着，陛下得闲切记饮用呀~", type: .health, autoDismissDelay: 4.0))
                }
            ],
            autoDismissDelay: 12.0
        )
        NotificationManager.shared.post(notification)
    }

    private func showStandReminder() {
        let notification = NearNotification(
            message: "陛下批阅奏章辛苦，微步踱行几步、舒活舒活筋骨吧~ 🚶",
            type: .health,
            actions: [
                NearNotificationAction(id: "stand_done", title: "已微步", color: .green) {
                    HealthManager.shared.recordActivity(type: "stand")
                    NotificationManager.shared.post(NearNotification(message: "陛下龙骧虎步，精神焕发！☀️", type: .health, autoDismissDelay: 4.0))
                },
                NearNotificationAction(id: "stand_later", title: "朕批阅完", color: .gray) {
                    NotificationManager.shared.post(NearNotification(message: "陛下万勿操劳过甚，奴才随时候旨~", type: .health, autoDismissDelay: 4.0))
                }
            ],
            autoDismissDelay: 12.0
        )
        NotificationManager.shared.post(notification)
    }

    /// 调试接口：手动触发健康提醒测试
    func triggerTestReminder(type: String) {
        if type == "water" {
            showWaterReminder()
        } else if type == "stand" {
            showStandReminder()
        }
    }
    
    // MARK: - 天气感知交互
    
    private func updateWeatherInsights() {
        guard let weather = WeatherService.shared.weather?.current else { return }
        let now = Date()
        let todayStr = SharedUtils.dateFormatter(format: "yyyy-MM-dd").string(from: now)
        
        // 1. 每日首次使用电脑时的天气提醒 (带按钮)
        let isNewDay = lastWeatherPromptDate != todayStr
        let cooldown: TimeInterval = 1800 // 30分钟重新提醒
        
        if isNewDay || (!isWeatherAckedToday && now.timeIntervalSince(lastWeatherAckTime) > cooldown) {
            if isNewDay { isWeatherAckedToday = false }
            
            let greeting = getTimeAwareGreeting()
            var advice = "记得添衣或是带伞哦~" // 兜底
            
            // 使用生活指数提供更人性化的建议
            if let weatherData = WeatherService.shared.weather {
                let indices = weatherData.indices
                // type 1: 穿衣, 3: 紫外线, 8: 舒适度
                if let cloth = indices.first(where: { $0.type == "1" }) {
                    advice = cloth.text.replacingOccurrences(of: "建议", with: "听说今日")
                } else if let comf = indices.first(where: { $0.type == "8" }) {
                    advice = "外面\(comf.category)，\(comf.text)"
                }
            }
            
            let info = "\(greeting)！今天天气「\(weather.text)」，\(advice) ☁️"
            let notification = NearNotification(
                message: info,
                type: .weather,
                actions: [
                    NearNotificationAction(id: "weather_ack", title: "朕已阅", color: .nearPrimary) {
                        self.isWeatherAckedToday = true
                        NotificationManager.shared.post(NearNotification(message: "奴才遵旨，愿陛下今日顺遂安康！", type: .weather, autoDismissDelay: 3.0))
                    }
                ],
                autoDismissDelay: 15.0
            )
            NotificationManager.shared.post(notification)
            lastWeatherAckTime = now
            lastWeatherPromptDate = todayStr
        }
        
        // 2. 天气剧变监测 (无按钮)
        if let last = lastWeatherConditions {
            let tempDiff = abs((Int(weather.temp) ?? 0) - last.temp)
            let isConditionChanged = last.text != weather.text
            
            var burstMsg: String? = nil
            if isConditionChanged {
                burstMsg = "启奏陛下！天色突变，现已转为「\(weather.text)」，还望圣躬留意！"
            } else if tempDiff >= 5 {
                burstMsg = "启奏陛下！温差骤变 \(tempDiff)°C，现下 \(weather.temp)°C，切勿受凉！"
            }
            
            if let msg = burstMsg {
                NotificationManager.shared.post(NearNotification(message: msg, type: .weather, autoDismissDelay: 5.0))
            }
        }
        
        // 更新记录快照
        lastWeatherConditions = (temp: Int(weather.temp) ?? 0, text: weather.text)
    }
    
    private func getTimeAwareGreeting() -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<5: return "夜深露重，伏维陛下早赐龙体歇息"
        case 5..<9: return "启奏陛下早安！奴才给您请早安了"
        case 9..<12: return "陛下日理万机，奴才御前侍立"
        case 12..<14: return "已届晌午，请陛下按时用膳小憩"
        case 14..<18: return "午后神清，奴才在侧侍奉陛下批阅"
        case 18..<22: return "向晚时分，陛下劳碌整日，宜宽心休沐"
        default: return "夜阑人静，陛下早些歇宿为要"
        }
    }
    
    
    private func getOptimalDockEdge(centerX: CGFloat, centerY: CGFloat, screen: NSScreen) -> (edge: DockEdge, rect: NSRect) {
        let fullFrame = screen.frame
        let visibleFrame = screen.visibleFrame
        let hasDockBottom = visibleFrame.minY > fullFrame.minY
        let hasDockLeft = visibleFrame.minX > fullFrame.minX
        let hasDockRight = visibleFrame.maxX < fullFrame.maxX
        
        let dockThreshold: CGFloat = 80.0
        var bestEdge: DockEdge = .none
        let distL = centerX - fullFrame.minX
        let distR = fullFrame.maxX - centerX
        let distB = centerY - fullFrame.minY
        let distT = fullFrame.maxY - centerY
        
        let distances: [(DockEdge, CGFloat, Bool)] = [
            (.left, distL, hasDockLeft),
            (.right, distR, hasDockRight),
            (.bottom, distB, hasDockBottom),
            (.top, distT, false)
        ]
        
        let validEdges = distances.filter { !$0.2 && $0.1 < dockThreshold }
        if let closest = validEdges.min(by: { $0.1 < $1.1 }) {
            bestEdge = closest.0
        }
        return (bestEdge, visibleFrame)
    }
    
    private func handleDocking(isDragging: Bool) {
        guard let window = petWindow else { return }
        let frame = window.frame
        let centerX = frame.origin.x + frame.width / 2
        let centerY = frame.origin.y + frame.height / 2
        
        let screen = window.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let (newEdge, visibleFrame) = getOptimalDockEdge(centerX: centerX, centerY: centerY, screen: screen)
        
        let shouldDock = newEdge != .none
        let wasAlreadyDocked = model.isDocked
        
        if model.isDocked != shouldDock || model.dockEdge != newEdge {
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                    self.model.isDocked = shouldDock
                    self.model.dockEdge = newEdge
                    if shouldDock { self.model.state = .docked }
                    else if self.model.state == .docked { self.model.state = .idle }
                }
                self.refreshAnimationState(reason: "dockingChanged")
                self.director?.reconcile(reason: "dockingChanged")

                if wasAlreadyDocked && !shouldDock {
                    self.saySomething(text: self.undockQuotes.randomElement() ?? "呼~ 被抓出来了")
                }
            }
        }
        
        if shouldDock && !isDragging {
            autoSnapToEdge(edge: newEdge, screen: screen.frame)
            if !wasAlreadyDocked {
                saySomething(text: dockQuotes.randomElement() ?? "在这儿歇会儿~")
            }
        }
        
        if isDragging && !visibleFrame.contains(CGPoint(x: centerX, y: centerY)) {
            if let window = petWindow {
                pushBackToVisible(window: window, visibleFrame: visibleFrame)
            }
        }
    }
    
    private let dockQuotes = [
        "奴才在此候旨，不扰陛下清修~",
        "奴才且在边上候着，陛下随时召见！",
        "奴才退至殿侧，屏息静气守候。",
        "陛下专注政务，奴才就在壁旁侍奉。"
    ]
    private let undockQuotes = [
        "奴才在！陛下有何御令差遣？🙇",
        "奴才奉旨前来伴驾！",
        "蒙陛下垂青召见，奴才万死不辞！",
        "奴才麻溜儿赶来御前侍驾~"
    ]
    
    /// 桌宠挪了：便签胶囊跟着走（参考项目贴屏幕边缘，我们贴桌宠——用户把宠物放哪就是他的视线焦点）
    func windowDidMove(_ notification: Notification) {
        guard NoteFeature.isEnabled,
              let window = notification.object as? NSWindow, window === petWindow else { return }
        let frame = window.frame
        Task { @MainActor in NoteCapsuleController.shared.follow(frame) }
    }

    private func pushBackToVisible(window: NSWindow, visibleFrame: NSRect) {
        var origin = window.frame.origin
        let centerX = origin.x + window.frame.width / 2
        let centerY = origin.y + window.frame.height / 2
        if centerX < visibleFrame.minX { origin.x = visibleFrame.minX - window.frame.width / 2 + 10 }
        if centerX > visibleFrame.maxX { origin.x = visibleFrame.maxX - window.frame.width / 2 - 10 }
        if centerY < visibleFrame.minY { origin.y = visibleFrame.minY - window.frame.height / 2 + 10 }
        if origin != window.frame.origin { window.setFrameOrigin(origin) }
    }
    
    private func autoSnapToEdge(edge: DockEdge, screen: NSRect) {
        guard let window = petWindow else { return }
        var origin = window.frame.origin
        let w = window.frame.width
        let h = window.frame.height
        switch edge {
        case .left: origin.x = screen.minX - w/2 + 10 // 静态化后边缘保留更少，使其更“贴”
        case .right: origin.x = screen.maxX - w/2 - 10
        case .bottom: origin.y = screen.minY - h/2 + 20
        case .top: origin.y = screen.maxY - h/2 - 20
        case .none: break
        }
        if abs(window.frame.origin.x - origin.x) > 1 || abs(window.frame.origin.y - origin.y) > 1 {
            window.setFrameOrigin(origin)
        }
    }
    
    private func handleSelfAwareness() {
        guard model.isSelfAwarenessEnabled else { return } // 开关检查
        // 贴边时老老实实待在边缘，不触发散步
        guard !model.isDocked && model.state == .idle else { return }
        // 表达性动作（忙碌/成功/失败等）展示期间不随机散步，避免打断
        if isExpressiveSemantic(model.semantic) { return }
        // 当用户正通过鼠标与桌宠进行眼神注视互动时，不突兀散步
        if let director = director, director.isLookingAtCursor { return }

        let now = Date()
        let elapsed = now.timeIntervalSince(model.lastWalkTime)

        // 自适应阶梯静默陪伴算法：
        // 1. 专注静默期 (0 ~ 180s / 0 ~ 3min): 绝对静止，不打扰用户专心工作
        guard elapsed >= 180.0 else { return }

        // 2. 阶梯爬升触发概率 (handleSelfAwareness 每秒被调用一次):
        let triggerProbability: Double
        if elapsed < 270.0 {
            // 3.0 ~ 4.5 分钟: 极低触发概率 (0.3%/s，此区间内触发几率约 23%)
            triggerProbability = 0.003
        } else if elapsed < 390.0 {
            // 4.5 ~ 6.5 分钟: 低触发概率 (0.8%/s，此区间内触发几率约 62%)
            triggerProbability = 0.008
        } else if elapsed < 480.0 {
            // 6.5 ~ 8.0 分钟: 中等触发概率 (2.0%/s)
            triggerProbability = 0.02
        } else {
            // > 8.0 分钟: 饱和平滑保底 (5.0%/s)
            triggerProbability = 0.05
        }

        if Double.random(in: 0...1) < triggerProbability {
            startRandomWalk()
        }
    }

    /// 是否属于“表达性动作”（展示期间应避免被低频 ambient 打断）
    private func isExpressiveSemantic(_ semantic: PetAnimSemantic) -> Bool {
        switch semantic {
        case .working, .waiting, .review, .success, .failure, .speaking, .lookAround: return true
        case .idle, .walking, .dragging, .docked, .lowPower: return false
        }
    }
    
    private func startRandomWalk() {
        guard let window = petWindow, let screen = window.screen else { return }
        guard !model.isDocked, model.state == .idle else { return }

        let s = screen.visibleFrame
        let edgePadding: CGFloat = 120.0 // 远离边缘安全区，防止意外吸附
        let minX = s.minX + edgePadding
        let maxX = s.maxX - edgePadding
        let minY = s.minY + edgePadding
        let maxY = s.maxY - edgePadding
        guard minX < maxX, minY < maxY else { return }

        let currentPos = window.frame.origin
        // 限制单次最大踱步距离为 50 ~ 100 点（小步踱步，优雅悠闲，绝不满屏乱窜）
        let walkDistance = CGFloat.random(in: 50.0...100.0)
        let goLeft = Bool.random()
        var deltaX = (goLeft ? -1.0 : 1.0) * walkDistance
        let deltaY = CGFloat.random(in: -15.0...15.0) // 主要是左右微调，上下微幅轻移

        var targetX = currentPos.x + deltaX
        var targetY = currentPos.y + deltaY

        // 碰壁保护：如果超出安全区，反向走回安全区内
        if targetX < minX {
            targetX = min(maxX, currentPos.x + walkDistance)
            deltaX = targetX - currentPos.x
        } else if targetX > maxX {
            targetX = max(minX, currentPos.x - walkDistance)
            deltaX = targetX - currentPos.x
        }
        targetY = max(minY, min(maxY, targetY))

        let target = CGPoint(x: targetX, y: targetY)
        let dx = target.x - currentPos.x
        let dy = target.y - currentPos.y
        let actualDist = hypot(dx, dy)
        guard actualDist >= 20.0 else { return }

        // 设置移动朝向：向左还是向右
        model.facingDirection = dx < 0 ? .left : .right
        model.state = .walking
        model.walkTarget = target
        director?.interrupt(.walking, reason: "walkStarted")
        refreshAnimationState(reason: "walkStarted")

        let targetFrame = NSRect(origin: target, size: window.frame.size)
        // 恒定优雅步速（28 pts/s），小碎步悠闲踱步，时长严格按实际距离计算
        let speed: CGFloat = 28.0
        let duration = actualDist / speed

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .linear)
            window.animator().setFrame(targetFrame, display: true)
        }, completionHandler: { [weak self] in
            guard let self = self, self.model.state == .walking else { return }
            self.stopWalking()
            if Double.random(in: 0...1) > 0.6 {
                self.notify(self.randomQuotes.randomElement() ?? "散步真开心~", level: .normal, type: .fun)
            }
        })
    }
    
    private func stopWalking() {
        walkTimer?.invalidate()
        walkTimer = nil
        model.state = .idle
        model.lastWalkTime = Date()
        model.walkTarget = nil
        director?.returnToAmbient(reason: "walkStopped")
        refreshAnimationState(reason: "walkStopped")
    }
    
    private let randomQuotes = [
        "奴才御前巡视一圈，一切承平~",
        "御前微步，奴才为主子探探路！",
        "奴才在殿前踱步守候，陛下有事尽请吩咐。",
        "四下祥和，奴才伴驾踱步~",
        "奴才微步巡视，不扰陛下圣听。"
    ]
    
    func notify(_ text: String, level: NotificationLevel = .normal, type: NotificationType = .interaction, duration: TimeInterval? = nil) {
        let now = Date()
        let typeKey = type.rawValue
        let lastTime = lastNotificationTimes[typeKey] ?? .distantPast
        
        // 基础冷却时间 (秒)
        var baseCD: TimeInterval = 0
        switch level {
        case .critical:  baseCD = 5.0   // 一级通知几乎无抑制
        case .important: baseCD = 300.0 // 二级通知 5 分钟
        case .normal:    baseCD = 600.0 // 三级通知 10 分钟
        }
        
        // 贴边缩起抑制逻辑
        if model.isDocked && level.rawValue > 1 {
            // 贴边时，非紧急通知冷却时间延长 3-5 倍
            let multiplier: Double = level == .important ? 3.0 : 5.0
            baseCD *= multiplier
        }
        
        // 冷却检查
        // 豁免逻辑：如果是系统电源/唤醒通知，则不进行 CD 抑制，确保用户感知
        if type != .power {
            guard now.timeIntervalSince(lastTime) >= baseCD else { return }
        }
        
        // 类型映射
        let msgType: PetMessageType
        switch type {
        case .system: msgType = .system
        case .health: msgType = .health
        case .power: msgType = .power
        case .fun: msgType = .fun
        case .weather: msgType = .weather
        case .interaction: msgType = .fun // 互动消息映射到日常互动
        }
        
        // 执行提醒
        LogManager.shared.append("[PET-NOTIFY] Type: \(typeKey), Level: \(level.rawValue), Text: \(text)")
        saySomething(text: text, type: msgType, duration: duration)
        lastNotificationTimes[typeKey] = now
    }
    
    func saySomething(text: String, type: PetMessageType = .fun, duration: TimeInterval? = nil, isFromManager: Bool = false, preserveAction: Bool = false) {
        // 如果不是来自 NotificationManager，且没有显式的 isFromManager，则需要清空按钮
        // 这通常是内部拟人化短句（如散步后的感慨）
        if !isFromManager {
            model.actions = []
        }
        
        LogManager.shared.append("[PET-SAY] Text: \(text), Type: \(type.rawValue)")
        
        // 设置消息类型
        model.messageType = type
        
        // 顶掉逻辑
        if model.isMessageVisible {
            model.oldMessage = model.message
            model.oldMessageId = model.messageId
        } else {
            model.oldMessage = ""
            model.oldMessageId = nil
        }
        
        model.message = text
        model.messageId = UUID()
        
        withAnimation { model.isMessageVisible = true }
        // preserveAction：仅显示气泡，不把当前动作（如成功跳跃/失败沮丧）切成"说话/挥手"
        if !preserveAction {
            director?.interrupt(.speaking, reason: "say", ttl: 3.0)
        }
        
        // 注意：如果是通过 NotificationManager 来的，自动消失由其管理，这里不启动自身的 timer
        if !isFromManager {
            let baseDuration = 1.5 + Double(text.count) * 0.1
            let displayDuration = duration ?? min(5.0, baseDuration)
            
            messageTimer?.invalidate()
            messageTimer = Timer.scheduledTimer(withTimeInterval: displayDuration, repeats: false) { [weak self] _ in
                withAnimation { self?.model.isMessageVisible = false }
            }
        }
    }
    
    func hidePet() {
        invalidateAllTimers()
        stopMouseTracking()
        director?.suspend()
        director = nil
        PetCommandServer.shared.onCommand = nil
        PetCommandServer.shared.stop()
        monitor?.stopMonitoring()
        RadialClipboardPanel.shared.dismissImmediately()
        ClipboardHistoryModalPanel.shared.dismissPanel()
        ImageQuickLookPanel.shared.dismissPanel()
        bubbleWindow?.orderOut(nil)
        petWindow?.orderOut(nil)
        // 便签胶囊跟着桌宠走：桌宠收了它也不该留在屏上
        if NoteFeature.isEnabled {
            Task { @MainActor in NoteCapsuleController.shared.hide() }
        }
        petWindow = nil
        bubbleWindow = nil
        model.isVisible = false
    }
    
    func windowWillClose(_ notification: Notification) { hidePet() }
}
