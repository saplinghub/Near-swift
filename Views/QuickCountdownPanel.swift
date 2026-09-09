import AppKit
import SwiftUI

/// 极简单行液态毛玻璃倒计时输入面板
class QuickCountdownPanel: NSPanel {
    static let shared = QuickCountdownPanel()
    
    private var localEventMonitor: Any?
    private var globalEventMonitor: Any?
    
    var isPanelVisible: Bool {
        return self.isVisible
    }
    
    private init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 72),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        let hostingView = NSHostingView(rootView: QuickCountdownInputView())
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        self.contentView = hostingView
    }
    
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    
    func showNearPet(petFrame: NSRect) {
        // 计算居中于桌宠上方的位置
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panelWidth: CGFloat = 320
        let panelHeight: CGFloat = 72
        
        var targetX = petFrame.midX - panelWidth / 2
        var targetY = petFrame.maxY + 15
        
        // 边界检查：若桌宠太靠上，则显示在桌宠下方
        if targetY + panelHeight > screen.maxY - 10 {
            targetY = petFrame.minY - panelHeight - 15
        }
        // 横向边界防止出屏
        if targetX < screen.minX + 10 {
            targetX = screen.minX + 10
        } else if targetX + panelWidth > screen.maxX - 10 {
            targetX = screen.maxX - panelWidth - 10
        }
        
        self.setFrame(NSRect(x: targetX, y: targetY, width: panelWidth, height: panelHeight), display: true)
        self.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        setupEventMonitors()
        
        // 发送通知重置输入状态并自动聚焦
        NotificationCenter.default.post(name: .quickCountdownPanelDidShow, object: nil)
    }
    
    func dismissPanel() {
        removeEventMonitors()
        self.orderOut(nil)
    }
    
    // 监听全局与本地鼠标点击，点击面板外部时收回；监听 ESC 键随时收回
    private func setupEventMonitors() {
        removeEventMonitors()
        
        // 1. 本地事件监听（应用内按键或点击）
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self = self, self.isVisible else { return event }
            
            // ESC 键 (keyCode 53)
            if event.type == .keyDown && event.keyCode == 53 {
                self.dismissPanel()
                return nil
            }
            
            // 点击外部
            if event.type == .leftMouseDown || event.type == .rightMouseDown {
                let clickLocation = NSEvent.mouseLocation
                if !self.frame.contains(clickLocation) {
                    self.dismissPanel()
                    return event
                }
            }
            return event
        }
        
        // 2. 全局事件监听（当用户点击应用外其它窗口时关闭）
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self, self.isVisible else { return }
            let clickLocation = NSEvent.mouseLocation
            if !self.frame.contains(clickLocation) {
                DispatchQueue.main.async {
                    self.dismissPanel()
                }
            }
        }
    }
    
    private func removeEventMonitors() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalEventMonitor {
            NSEvent.removeMonitor(global)
            globalEventMonitor = nil
        }
    }
}

extension Notification.Name {
    static let quickCountdownPanelDidShow = Notification.Name("quickCountdownPanelDidShow")
}

/// 单行输入视图
struct QuickCountdownInputView: View {
    @State private var inputText: String = ""
    @FocusState private var isFocused: Bool
    @State private var hintText: String = "输入时长/时刻，回车定下"
    @State private var previewInfo: String? = nil
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "timer")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.nearPrimary)
                
                TextField("如: 10, 25 方案, 15:30 评审, 下班", text: $inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .medium))
                    .focused($isFocused)
                    .onChange(of: inputText) { newValue in
                        updatePreview(text: newValue)
                    }
                    .onSubmit {
                        submitCountdown()
                    }
                
                if !inputText.isEmpty {
                    Button(action: {
                        inputText = ""
                        previewInfo = nil
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.gray.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(NSColor.controlBackgroundColor).opacity(0.8))
            )
            
            // 底部预览解析提示
            HStack {
                if let preview = previewInfo {
                    Text(preview)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.nearPrimary)
                } else {
                    Text(hintText)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Text("ESC 取消 · ⏎ 准奏")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary.opacity(0.8))
            }
            .padding(.horizontal, 4)
        }
        .padding(12)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.ultraThinMaterial)
                    .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 5)
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.white.opacity(0.4), lineWidth: 1)
            }
        )
        .frame(width: 320)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isFocused = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .quickCountdownPanelDidShow)) { _ in
            inputText = ""
            previewInfo = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isFocused = true
            }
        }
    }
    
    private func updatePreview(text: String) {
        if let parsed = QuickCountdownParser.parse(text) {
            let mins = max(1, Int(ceil(parsed.durationSeconds / 60.0)))
            let timeStr = SharedUtils.dateFormatter(format: "HH:mm").string(from: parsed.targetDate)
            previewInfo = "⚡ \(parsed.name): \(mins)分钟 (至 \(timeStr))"
        } else {
            previewInfo = nil
        }
    }
    
    private func submitCountdown() {
        guard let parsed = QuickCountdownParser.parse(inputText) else {
            QuickCountdownPanel.shared.dismissPanel()
            return
        }
        
        let newEvent = CountdownEvent(
            name: parsed.name,
            startDate: Date(),
            targetDate: parsed.targetDate,
            icon: .work,
            isPinned: false
        )
        
        CountdownManager.shared?.addCountdown(newEvent)
        QuickCountdownPanel.shared.dismissPanel()
        
        // 内侍通报
        let mins = max(1, Int(ceil(parsed.durationSeconds / 60.0)))
        NotificationManager.shared.post(NearNotification(
            message: "启奏陛下，已立下「\(parsed.name)」倒计时（\(mins)分钟），奴才严加守候！⏰",
            type: .countdown,
            autoDismissDelay: 4.0
        ))
    }
}
