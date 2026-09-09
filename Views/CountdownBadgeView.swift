import SwiftUI

/// 挂载在桌宠右上角的极简倒计时微徽标组件
struct CountdownBadgeView: View {
    @ObservedObject var countdownMgr = CountdownManager.shared ?? CountdownManager(storageManager: StorageManager())
    @State private var showDetailPopover: Bool = false
    
    // 当前正在运行的最近倒计时（优先显示置顶，次之取时间最近的活跃倒计时）
    private var activeEvent: CountdownEvent? {
        if let pinned = countdownMgr.pinnedCountdown, !pinned.isCompleted {
            return pinned
        }
        return countdownMgr.activeCountdowns.first
    }
    
    var body: some View {
        if let event = activeEvent {
            HStack(spacing: 3) {
                Image(systemName: "timer")
                    .font(.system(size: 8, weight: .bold))
                
                Text(formattedRemaining(event.targetDate))
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
            }
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(Color.nearPrimary.opacity(0.92))
            )
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.35), lineWidth: 0.8)
            )
            .shadow(color: Color.nearPrimary.opacity(0.4), radius: 3, y: 1)
            // 点击弹出微型控制浮层（放弃/延时/查看名称）
            .onTapGesture {
                showDetailPopover.toggle()
            }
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
                    
                    Text("预定: \(SharedUtils.dateFormatter(format: "HH:mm").string(from: event.targetDate)) 提醒")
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
                                message: "奴才遵旨，已取消「\(event.name)」倒计时！",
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
            return "\(hours)h\(remainMins)m"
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
