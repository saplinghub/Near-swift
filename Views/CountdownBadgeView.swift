import SwiftUI

/// 挂载在桌宠右上角的极简倒计时微图标指示器
/// 保持极致简洁：仅展示一个精致的小沙漏/小铃铛圆形徽标，不占空间，不被文字撑爆
struct CountdownBadgeView: View {
    @ObservedObject var countdownMgr = CountdownManager.shared ?? CountdownManager(storageManager: StorageManager())
    @State private var showDetailPopover: Bool = false
    
    // 取当前活跃且距离现在最近的未完成倒计时
    private var activeEvent: CountdownEvent? {
        if let pinned = countdownMgr.pinnedCountdown, !pinned.isCompleted {
            return pinned
        }
        return countdownMgr.activeCountdowns.first
    }
    
    var body: some View {
        if let event = activeEvent {
            Button(action: {
                showDetailPopover.toggle()
            }) {
                ZStack {
                    Circle()
                        .fill(Color.nearPrimary.opacity(0.95))
                        .frame(width: 16, height: 16)
                    
                    Image(systemName: "hourglass")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                }
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.5), lineWidth: 1)
                )
                .shadow(color: Color.nearPrimary.opacity(0.4), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showDetailPopover, arrowEdge: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(event.name)
                            .font(.system(size: 12, weight: .bold))
                            .lineLimit(1)
                        Spacer()
                        Text(formattedRemaining(event.targetDate))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(.nearPrimary)
                    }
                    
                    Text("预定: \(SharedUtils.dateFormatter(format: "HH:mm").string(from: event.targetDate)) 进言提醒")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                    
                    Divider()
                    
                    HStack(spacing: 8) {
                        Button("顺延5分钟") {
                            snooze(event: event, minutes: 5)
                            showDetailPopover = false
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(.nearPrimary)
                        
                        Spacer()
                        
                        Button("取消计时", role: .destructive) {
                            countdownMgr.deleteCountdown(event.id)
                            showDetailPopover = false
                            NotificationManager.shared.post(NearNotification(
                                message: "奴才遵旨，已撤销「\(event.name)」倒计时！",
                                type: .fun,
                                autoDismissDelay: 3.0
                            ))
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .foregroundColor(.red)
                    }
                }
                .padding(10)
                .frame(width: 170)
            }
        }
    }
    
    private func formattedRemaining(_ targetDate: Date) -> String {
        let diff = max(0, targetDate.timeIntervalSince(Date()))
        let totalSec = Int(diff)
        let mins = totalSec / 60
        let secs = totalSec % 60
        if mins >= 60 {
            let hours = mins / 60
            let remainMins = mins % 60
            return "\(hours)小时\(remainMins)分"
        }
        return String(format: "%02d:%02d", mins, secs)
    }
    
    private func snooze(event: CountdownEvent, minutes: Int) {
        var updated = event
        updated.targetDate = updated.targetDate.addingTimeInterval(Double(minutes * 60))
        countdownMgr.updateCountdown(updated)
        NotificationManager.shared.post(NearNotification(
            message: "已为陛下顺延「\(event.name)」\(minutes)分钟！",
            type: .fun,
            autoDismissDelay: 3.0
        ))
    }
}
