import SwiftUI
import UniformTypeIdentifiers

/// 倒计时卡片原生拖拽排序代理
struct DragDropDelegate: DropDelegate {
    let destination: CountdownEvent?
    let countdownManager: CountdownManager
    @Binding var draggedEvent: CountdownEvent?

    func validateDrop(info: DropInfo) -> Bool {
        return info.hasItemsConforming(to: [.plainText, .text])
    }

    /// 必须实现：告知系统此处支持 Move 操作，否则 macOS AppKit 会直接禁用放置并拒绝 drop
    func dropUpdated(info: DropInfo) -> DropProposal? {
        return DropProposal(operation: .move)
    }

    /// 悬停进入目标卡片时，即时触发平滑重排（实现原生 App 般丝滑让位）
    func dropEntered(info: DropInfo) {
        guard let source = draggedEvent, let dest = destination, source.id != dest.id else {
            return
        }
        
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            countdownManager.moveCountdown(sourceId: source.id, destinationId: dest.id)
        }
    }

    /// 松手放置完成
    func performDrop(info: DropInfo) -> Bool {
        // 1. 优先使用当前内存中绑定的正在拖动的卡片
        if let source = draggedEvent {
            if let dest = destination {
                if source.id != dest.id {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        countdownManager.moveCountdown(sourceId: source.id, destinationId: dest.id)
                    }
                }
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                    countdownManager.moveCountdownToEnd(sourceId: source.id)
                }
            }
            self.draggedEvent = nil
            return true
        }

        // 2. 兜底方案：从 Pasteboard/ItemProvider 异步解包 UUID
        guard let item = info.itemProviders(for: [.plainText, .text]).first else {
            return false
        }

        _ = item.loadObject(ofClass: NSString.self) { (data, error) in
            guard let idString = data as? String, let sourceId = UUID(uuidString: idString) else {
                return
            }
            
            DispatchQueue.main.async {
                if let dest = self.destination {
                    if sourceId != dest.id {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                            self.countdownManager.moveCountdown(sourceId: sourceId, destinationId: dest.id)
                        }
                    }
                } else {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        self.countdownManager.moveCountdownToEnd(sourceId: sourceId)
                    }
                }
                self.draggedEvent = nil
            }
        }
        
        return true
    }
}
