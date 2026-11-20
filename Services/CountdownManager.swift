import Foundation
import Combine

class CountdownManager: ObservableObject {
    static var shared: CountdownManager? {
        StatusBarManager.shared?.countdownManager
    }
    
    @Published var countdowns: [CountdownEvent] = []
    @Published var pinnedCountdown: CountdownEvent?
    @Published var activeCountdowns: [CountdownEvent] = []
    @Published var completedCountdowns: [CountdownEvent] = []

    private var storageManager: StorageManager
    private var timer: Timer?
    private var lastSortClickTime: Date?
    private var backupCountdowns: [CountdownEvent]?
    private var cancellables = Set<AnyCancellable>()

    init(storageManager: StorageManager) {
        self.storageManager = storageManager
        self.countdowns = storageManager.countdowns
        updateFilteredCountdowns()
        startTimer()
        setupBindings()
    }
    
    private func setupBindings() {
        // Observe sort mode changes
        storageManager.$countdownSortMode
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateFilteredCountdowns()
                }
            }
            .store(in: &cancellables)
    }

    private func addSampleData() {
        let sampleCountdowns = [
            CountdownEvent(
                id: UUID(),
                name: "春节假期",
                startDate: Date(),
                targetDate: Calendar.current.date(byAdding: .day, value: 45, to: Date()) ?? Date(),
                icon: .star,
                isPinned: true,
                order: 0
            ),
            CountdownEvent(
                id: UUID(),
                name: "项目截止日期",
                startDate: Date(),
                targetDate: Calendar.current.date(byAdding: .day, value: 15, to: Date()) ?? Date(),
                icon: .code,
                isPinned: false,
                order: 1
            ),
            CountdownEvent(
                id: UUID(),
                name: "生日聚会",
                startDate: Date(),
                targetDate: Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date(),
                icon: .gift,
                isPinned: false,
                order: 2
            )
        ]

        countdowns = sampleCountdowns
        storageManager.saveCountdowns()
    }

    deinit {
        timer?.invalidate()
    }

    private func startTimer() {
        scheduleRefresh()
    }

    /// 下一次该在几秒后检查：离最近的「下一次到点」越近就查得越勤。
    /// 固定 60 秒的坏处是到点最多晚 1 分钟才提示；这里是「最多差 1 分钟」但临近时会收窄到 1 秒。
    private func scheduleRefresh() {
        timer?.invalidate()

        let seconds: TimeInterval
        if let next = CountdownCheck.check(countdowns, now: SharedUtils.now).next {
            let remaining = next.timeIntervalSince(SharedUtils.now)
            // 最后一分钟内逐秒查，其余最多 60 秒一次
            seconds = remaining <= 0 ? 1 : min(60, max(1, remaining))
        } else {
            // 没有要等的条目：低频瞄一眼（新建、被别处改过都能靠它接上）
            seconds = 60
        }

        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.updateFilteredCountdowns()
            // updateFilteredCountdowns 里可能又改了数据，重新排下一次
            self.scheduleRefresh()
        }
    }

    private func updateFilteredCountdowns() {
        var allCountdowns = countdowns
        
        switch storageManager.countdownSortMode {
        case .manual:
            allCountdowns.sort { $0.order < $1.order }
        case .timeAsc:
            allCountdowns.sort { $0.targetDate < $1.targetDate }
        case .timeDesc:
            allCountdowns.sort { $0.targetDate > $1.targetDate }
        }

        pinnedCountdown = allCountdowns.first { $0.isPinned }
        activeCountdowns = allCountdowns.filter { !$0.isCompleted && !$0.isPinned }
        completedCountdowns = allCountdowns.filter { $0.isCompleted && !$0.isPinned }

        checkAndNotifyCompletedCountdowns()
    }

    /// 到点检测与通知。判定在 `CountdownCheck`（纯函数），这里只管落标记、发通知。
    ///
    /// 注意这个方法会被「增删改」和「定时器」一起调用：所以只对 `CountdownCheck` 判出来的结果动手，
    /// 不在编辑的那一刻把 `isNotified` 翻掉再发通知（那正是原来「改个时间就误响」的原因）。
    private func checkAndNotifyCompletedCountdowns() {
        let now = SharedUtils.now

        // 系统时间往回调过：把跑到将来去了的「已通知」清掉，让它重新倒数
        for id in CountdownCheck.resetIfClockWentBack(countdowns, now: now) {
            if let index = countdowns.firstIndex(where: { $0.id == id }) {
                countdowns[index].isNotified = false
            }
        }

        let result = CountdownCheck.check(countdowns, now: now)
        guard !result.fire.isEmpty || !result.missed.isEmpty else { return }

        for id in result.fire + result.missed {
            if let index = countdowns.firstIndex(where: { $0.id == id }) {
                countdowns[index].isNotified = true
            }
        }

        // 到点的：还只有一条时照旧单独提示；几条同时到点就合成一条，
        // 否则通知只占一个槽位，后一条会把前一条顶掉，用户只看得到最后一条
        let fired = countdowns.filter { result.fire.contains($0.id) }
        if fired.count == 1, let event = fired.first {
            NotificationManager.shared.post(NearNotification(
                message: "启奏陛下，倒计时「\(event.name)」时刻已至！⏰",
                type: .countdown,
                actions: [NearNotificationAction(id: "ack", title: "准奏", color: .nearPrimary)],
                autoDismissDelay: 30.0
            ))
        } else if fired.count > 1 {
            let names = fired.map(\.name).joined(separator: "、")
            NotificationManager.shared.post(NearNotification(
                message: "启奏陛下，\(fired.count) 个倒计时同时到了：\(names)",
                type: .countdown,
                actions: [NearNotificationAction(id: "ack", title: "准奏", color: .nearPrimary)],
                autoDismissDelay: 30.0
            ))
        }

        // 错过的（合盖、休眠、退出期间过了的）：合并成一条，别一条条炸。
        // 注意这里**不弹全屏**：开机或唤醒时一次补出好几条，整屏拦截会很吓人
        if !result.missed.isEmpty {
            let missed = countdowns.filter { result.missed.contains($0.id) }
            let names = missed.map(\.name).joined(separator: "、")
            NotificationManager.shared.post(NearNotification(
                message: "启奏陛下，\(missed.count) 个倒计时在您离开时已经结束：\(names)",
                type: .countdown,
                actions: [NearNotificationAction(id: "ack", title: "知道了", color: .nearPrimary)],
                autoDismissDelay: 60.0
            ))
        }

        // 全屏提醒：只有「正当点」的那一条才盖屏，用户能在设置里关掉。
        // 同时到点好几条时用合并后的那句当副标题
        if storageManager.isDueScreenEnabled, let first = fired.first {
            let detail = fired.count == 1
                ? first.dateRangeString
                : fired.map(\.name).joined(separator: "、")
            DueScreenPanel.present(
                title: fired.count == 1 ? first.name : "\(fired.count) 个倒计时到点了",
                detail: detail
            )
        }

        storageManager.countdowns = self.countdowns
        storageManager.saveCountdowns()
    }

    func addCountdown(_ countdown: CountdownEvent) {
        // Breaking sort mode to ensure "New at top" is visible immediately in manual order
        if storageManager.countdownSortMode != .manual {
            storageManager.saveSortMode(.manual)
        }
        // 建的时候就设成了过去的时间：直接记成已通知，别存盘的瞬间弹一条过期提醒
        var event = countdown
        if CountdownCheck.shouldSkip(event.targetDate, now: SharedUtils.now) {
            event.isNotified = true
        }
        countdowns.insert(event, at: 0)
        reindexCountdowns()
    }

    func updateCountdown(_ countdown: CountdownEvent) {
        guard let index = countdowns.firstIndex(where: { $0.id == countdown.id }) else { return }
        var event = countdown
        // 改过时间就重新倒数：目标时刻还过没过决定它该不该再响一次。
        // 这一步必须跟着「换了目标时刻」一起做，否则要么不响、要么立刻误响
        if event.targetDate != countdowns[index].targetDate {
            event.isNotified = CountdownCheck.shouldSkip(event.targetDate, now: SharedUtils.now)
        }
        countdowns[index] = event
        syncAndSave()
    }

    func deleteCountdown(_ id: UUID) {
        countdowns.removeAll { $0.id == id }
        syncAndSave()
    }

    func togglePin(_ id: UUID) {
        if let index = countdowns.firstIndex(where: { $0.id == id }) {
            let wasPinned = countdowns[index].isPinned
            
            // Unpin all first
            for i in 0..<countdowns.count {
                countdowns[i].isPinned = false
            }
            
            // If it wasn't pinned before, pin it now
            if !wasPinned {
                countdowns[index].isPinned = true
            }
            
            syncAndSave()
        }
    }

    func unpinIfExpired(id: UUID) {
        if let index = countdowns.firstIndex(where: { $0.id == id }) {
            if countdowns[index].isCompleted && countdowns[index].isPinned {
                var updated = countdowns[index]
                updated.isPinned = false
                countdowns[index] = updated
                syncAndSave()
            }
        }
    }
    
    private func syncAndSave() {
        storageManager.countdowns = self.countdowns
        storageManager.saveCountdowns()
        updateFilteredCountdowns()
        // 数据变了，下一次该看的时间也变了
        scheduleRefresh()
    }

    func reorderCountdowns(fromOffsets source: IndexSet, toOffset destination: Int) {
        countdowns.move(fromOffsets: source, toOffset: destination)
        reindexCountdowns()
    }

    func getTopCountdownText() -> String? {
        guard let pinned = pinnedCountdown else { return nil }
        return "\(pinned.name): \(pinned.timeRemainingString)"
    }

    func moveActiveCountdowns(from source: IndexSet, to destination: Int) {
        if storageManager.countdownSortMode != .manual {
            storageManager.saveSortMode(.manual)
        }
        var activeItems = activeCountdowns
        activeItems.move(fromOffsets: source, toOffset: destination)

        // 更新主数组中的顺序
        let allItems = countdowns
        let pinnedItems = allItems.filter { $0.isPinned }
        let completedItems = allItems.filter { $0.isCompleted && !$0.isPinned }

        // 重新组合数组 (Ensures pinned stays top, active moved, completed stays bottom)
        self.countdowns = pinnedItems + activeItems + completedItems
        self.reindexCountdowns()
    }

    func moveCompletedCountdowns(from source: IndexSet, to destination: Int) {
        if storageManager.countdownSortMode != .manual {
            storageManager.saveSortMode(.manual)
        }
        var completedItems = completedCountdowns
        completedItems.move(fromOffsets: source, toOffset: destination)

        // 更新主数组中的顺序
        let allItems = countdowns
        let pinnedItems = allItems.filter { $0.isPinned }
        let activeItems = allItems.filter { !$0.isCompleted && !$0.isPinned }

        // 重新组合数组
        self.countdowns = pinnedItems + activeItems + completedItems
        self.reindexCountdowns()
    }

    func moveCountdown(sourceId: UUID, destinationId: UUID) {
        // 拖动排序属于用户手动干预，强制切回 manual 模式，避免被时间排序冲掉
        if storageManager.countdownSortMode != .manual {
            storageManager.countdownSortMode = .manual
        }

        // Find indices
        guard let sourceIndex = countdowns.firstIndex(where: { $0.id == sourceId }),
              let destinationIndex = countdowns.firstIndex(where: { $0.id == destinationId }) else {
            return
        }
        
        // Don't move if same
        if sourceIndex == destinationIndex { return }

        // Perform move
        let item = countdowns.remove(at: sourceIndex)
        countdowns.insert(item, at: destinationIndex)

        // Update orders
        self.reindexCountdowns()
    }
    
    func moveCountdownToEnd(sourceId: UUID) {
         if storageManager.countdownSortMode != .manual {
             storageManager.countdownSortMode = .manual
         }

         guard let sourceIndex = countdowns.firstIndex(where: { $0.id == sourceId }) else { return }
         
         let item = countdowns.remove(at: sourceIndex)
         countdowns.append(item)
         
         self.reindexCountdowns()
    }
    
    func reindexCountdowns() {
        for (index, countdown) in countdowns.enumerated() {
            var updated = countdown
            updated.order = index
            countdowns[index] = updated
        }
        
        // Ensure StorageManager is in sync before saving
        storageManager.countdowns = self.countdowns
        storageManager.saveCountdowns()
        updateFilteredCountdowns()
        scheduleRefresh()
    }
    
    func toggleSortMode() {
        let now = Date()
        let interval = now.timeIntervalSince(lastSortClickTime ?? Date.distantPast)
        
        if interval > 3.0 {
            // Start of a new cycle: Backup currently "visible/manual" order
            backupCountdowns = self.countdowns
            applySort(.timeAsc)
        } else {
            // Within 3s cycle: Asc -> Desc -> Restore (Manual)
            switch storageManager.countdownSortMode {
            case .timeAsc:
                applySort(.timeDesc)
            case .timeDesc:
                restoreOriginal()
            case .manual:
                // If they were already in manual, maybe they just want to start the cycle
                backupCountdowns = self.countdowns
                applySort(.timeAsc)
            }
        }
        lastSortClickTime = now
    }
    
    private func applySort(_ mode: SortMode) {
        storageManager.saveSortMode(mode)
        switch mode {
        case .timeAsc:
            countdowns.sort { $0.targetDate < $1.targetDate }
        case .timeDesc:
            countdowns.sort { $0.targetDate > $1.targetDate }
        case .manual:
            break
        }
        reindexCountdowns()
    }
    
    private func restoreOriginal() {
        if let backup = backupCountdowns {
            self.countdowns = backup
            storageManager.saveSortMode(.manual)
            reindexCountdowns()
        }
        // Cleanup after restore
        backupCountdowns = nil
    }
}