import SwiftUI
import Combine

/// 设置页主入口（装配各个独立设置模块，维持 372×600 物理窄窗内的纯粹优雅体验）
struct SettingsView: View {
    @Binding var isPresented: Bool
    @EnvironmentObject var aiService: AIService
    @EnvironmentObject var storageManager: StorageManager
    @EnvironmentObject var weatherService: WeatherService
    
    // 基础表单状态
    @State private var qWeatherKey: String = ""
    @State private var qWeatherHost: String = ""
    @State private var waqiToken: String = ""
    @State private var selectedTab: Int = 0
    
    // Multi-AI Config States
    @State private var showConfigSheet = false
    @State private var editingConfig: AIConfig? = nil
    
    // Deletion states
    @State private var showingDeleteAIAlert = false
    @State private var configToDelete: AIConfig? = nil
    
    // Pet Settings
    @State private var availablePets: [PetManifest] = []
    @State private var selectedPetID: String = "starcorn"
    @State private var isPetSelfAwarenessEnabled: Bool = true
    @State private var isPetSystemAwarenessEnabled: Bool = true
    @State private var isPetIntentAwarenessEnabled: Bool = true
    @State private var isHealthReminderEnabled: Bool = true
    @State private var isWindmillEnabled: Bool = true
    @State private var isDueScreenEnabled: Bool = true
    @State private var isShakeToSummonShelfEnabled: Bool = true
    @State private var isPetEnabled: Bool = true
    @State private var isAccessibilityGranted: Bool = false
    
    /// 待确认的危险操作（清空剪贴板 / 中转站）
    @State private var pendingDestructiveAction: DestructiveAction?
    
    // 反馈与调试
    @State private var saveFeedbackMessage: String? = nil
    @AppStorage("isDebugMode") private var isDebugMode = false
    @State private var devClickCount = 0
    
    var body: some View {
        ZStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // 头部标题与关闭按钮
                    HStack {
                        Text("设置")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(.nearTextPrimary)
                        
                        Spacer()
                        
                        Button(action: {
                            withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                                isPresented = false
                            }
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 24))
                                .foregroundColor(Color.gray.opacity(0.5))
                                .padding(8)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 10)

                    // 选项卡切换
                    NearTabPicker(
                        items: isDebugMode ? ["通用", "AI 配置", "天气", "桌宠", "日志"] : ["通用", "AI 配置", "天气", "桌宠"],
                        selection: $selectedTab
                    )
                    .padding(.bottom, 10)

                    // 模块内容呈现
                    if selectedTab == 0 {
                        SettingsGeneralSection(
                            isWindmillEnabled: $isWindmillEnabled,
                            isDueScreenEnabled: $isDueScreenEnabled,
                            isShakeToSummonShelfEnabled: $isShakeToSummonShelfEnabled,
                            isAccessibilityGranted: $isAccessibilityGranted,
                            pendingDestructiveAction: $pendingDestructiveAction,
                            isDebugMode: $isDebugMode,
                            devClickCount: $devClickCount,
                            selectedTab: $selectedTab,
                            onSave: saveGeneralSettings,
                            checkAccessibility: checkAccessibilityStatus
                        )
                    } else if selectedTab == 1 {
                        SettingsAISection(
                            showConfigSheet: $showConfigSheet,
                            editingConfig: $editingConfig,
                            showingDeleteAIAlert: $showingDeleteAIAlert,
                            configToDelete: $configToDelete,
                            onSwitchConfig: { config in
                                showSaveFeedback(message: "已切换至 \(config.name)")
                            }
                        )
                    } else if selectedTab == 2 {
                        SettingsWeatherSection(
                            qWeatherKey: $qWeatherKey,
                            qWeatherHost: $qWeatherHost,
                            waqiToken: $waqiToken,
                            onSave: saveWeatherSettings
                        )
                    } else if selectedTab == 3 {
                        SettingsPetSection(
                            isPetEnabled: $isPetEnabled,
                            selectedPetID: $selectedPetID,
                            availablePets: $availablePets,
                            isPetSelfAwarenessEnabled: $isPetSelfAwarenessEnabled,
                            isPetSystemAwarenessEnabled: $isPetSystemAwarenessEnabled,
                            isPetIntentAwarenessEnabled: $isPetIntentAwarenessEnabled,
                            isHealthReminderEnabled: $isHealthReminderEnabled,
                            isAccessibilityGranted: $isAccessibilityGranted,
                            selectedTab: $selectedTab,
                            onSave: savePetSettings,
                            checkAccessibility: checkAccessibilityStatus
                        )
                    } else if isDebugMode && selectedTab == 4 {
                        SettingsLogSection()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // 现代毛玻璃保存提示 Toast
            if let message = saveFeedbackMessage {
                HStack(spacing: 16) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient(colors: [.green.opacity(0.8), .mint.opacity(0.6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 32, height: 32)
                        Image(systemName: "checkmark")
                            .font(.system(size: 14, weight: .black))
                            .foregroundColor(.white)
                    }
                    
                    Text(message)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [.primary, .primary.opacity(0.8)], startPoint: .top, endPoint: .bottom))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 14)
                .background {
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .shadow(color: .black.opacity(0.1), radius: 20, x: 0, y: 10)
                }
                .overlay {
                    Capsule()
                        .stroke(LinearGradient(colors: [.white.opacity(0.5), .clear], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                }
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .scale(scale: 0.9)).combined(with: .opacity),
                    removal: .opacity.combined(with: .scale(scale: 1.1))
                ))
                .zIndex(200)
                .offset(y: 200)
            }
            
            // AI 配置表单浮层
            if showConfigSheet {
                Color.black.opacity(0.3)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { showConfigSheet = false }
                    }
                
                AIConfigSheet(config: $editingConfig, isPresented: $showConfigSheet) { savedConfig in
                    if let index = storageManager.aiStorage.configs.firstIndex(where: { $0.id == savedConfig.id }) {
                        storageManager.aiStorage.configs[index] = savedConfig
                    } else {
                        storageManager.aiStorage.configs.append(savedConfig)
                    }
                    storageManager.saveAIStorage()
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { showConfigSheet = false }
                    showSaveFeedback(message: "配置已保存")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.nearBackgroundEnd)
                .cornerRadius(16)
                .transition(.asymmetric(
                    insertion: .move(edge: .bottom).combined(with: .opacity),
                    removal: .move(edge: .bottom).combined(with: .opacity)
                ))
                .zIndex(150)
            }
            
            // AI 配置删除确认弹窗
            if showingDeleteAIAlert, let config = configToDelete {
                NearConfirmDialog(
                    title: "确定要删除此 AI 配置吗？",
                    message: "删除后将无法恢复，配置过往记录也将丢失。",
                    confirmTitle: "删除",
                    cancelTitle: "取消",
                    onConfirm: {
                        withAnimation {
                            storageManager.aiStorage.configs.removeAll { $0.id == config.id }
                            if storageManager.aiStorage.activeID == config.id {
                                storageManager.aiStorage.activeID = storageManager.aiStorage.configs.first?.id ?? UUID()
                            }
                            storageManager.saveAIStorage()
                            showingDeleteAIAlert = false
                            configToDelete = nil
                        }
                    },
                    onCancel: {
                        withAnimation {
                            showingDeleteAIAlert = false
                            configToDelete = nil
                        }
                    }
                )
                .zIndex(300)
            }

            // 危险操作确认（清空剪贴 / 中转站）
            if let action = pendingDestructiveAction {
                NearConfirmDialog(
                    title: action.title,
                    message: action.message,
                    confirmTitle: "清空",
                    cancelTitle: "取消",
                    onConfirm: {
                        withAnimation {
                            switch action {
                            case .clearClipboard:
                                ClipboardManager.shared.clearUnpinnedHistory()
                                showSaveFeedback(message: "已清空未置顶剪贴记录")
                            case .clearDropStation:
                                DropStationManager.shared.clearAll()
                                showSaveFeedback(message: "已清空中转站")
                            }
                            pendingDestructiveAction = nil
                        }
                    },
                    onCancel: {
                        withAnimation { pendingDestructiveAction = nil }
                    }
                )
                .zIndex(300)
            }
        }
        .onAppear {
            self.qWeatherKey = storageManager.qWeatherKey
            self.qWeatherHost = storageManager.qWeatherHost
            self.waqiToken = storageManager.waqiToken
            self.isPetSelfAwarenessEnabled = storageManager.isPetSelfAwarenessEnabled
            self.isPetSystemAwarenessEnabled = storageManager.isSystemAwarenessEnabled
            self.isPetIntentAwarenessEnabled = storageManager.isPetIntentAwarenessEnabled
            self.isHealthReminderEnabled = storageManager.isHealthReminderEnabled
            self.isPetEnabled = storageManager.isPetEnabled
            self.isWindmillEnabled = storageManager.isWindmillEnabled
            self.isDueScreenEnabled = storageManager.isDueScreenEnabled
            self.isShakeToSummonShelfEnabled = storageManager.isShakeToSummonShelfEnabled
            self.selectedPetID = PetManager.shared.model.petSkinID
            self.availablePets = PetLibrary.listAvailablePets()
            self.checkAccessibilityStatus()
        }
    }
    
    // MARK: - 逻辑处理
    
    private func checkAccessibilityStatus() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let granted = AXIsProcessTrustedWithOptions(options as CFDictionary)
        guard granted != isAccessibilityGranted else { return }
        isAccessibilityGranted = granted
        UserIntentMonitor.shared.checkAccessibility()
    }

    private func saveGeneralSettings() {
        storageManager.saveGeneralSettings(isWindmillEnabled: isWindmillEnabled)
        storageManager.saveDueScreenEnabled(isDueScreenEnabled)
        storageManager.saveShakeToSummonShelfEnabled(isShakeToSummonShelfEnabled)
        StatusBarManager.shared?.updateWindmillState()
        showSaveFeedback(message: "设置已保存")
    }

    private func savePetSettings() {
        storageManager.savePetSettings(
            isEnabled: isPetEnabled,
            isSelfAwareEnabled: isPetSelfAwarenessEnabled,
            isSystemAwareEnabled: isPetSystemAwarenessEnabled,
            isIntentAwareEnabled: isPetIntentAwarenessEnabled,
            isHealthReminderEnabled: isHealthReminderEnabled
        )
        
        storageManager.isPetSelfAwarenessEnabled = isPetSelfAwarenessEnabled
        storageManager.isSystemAwarenessEnabled = isPetSystemAwarenessEnabled
        storageManager.isPetIntentAwarenessEnabled = isPetIntentAwarenessEnabled
        PetManager.shared.model.isEnabled = isPetEnabled
        PetManager.shared.model.isSelfAwarenessEnabled = isPetSelfAwarenessEnabled
        PetManager.shared.model.isSystemAwarenessEnabled = isPetSystemAwarenessEnabled
        PetManager.shared.model.isIntentAwarenessEnabled = isPetIntentAwarenessEnabled
        PetManager.shared.model.isHealthReminderEnabled = isHealthReminderEnabled
        showSaveFeedback(message: "设置已保存")
    }

    private func saveWeatherSettings() {
        storageManager.qWeatherKey = qWeatherKey
        storageManager.qWeatherHost = qWeatherHost
        storageManager.waqiToken = waqiToken
        storageManager.saveQWeatherKey()
        weatherService.fetchWeather()
        showSaveFeedback(message: "天气配置已保存")
    }

    private func showSaveFeedback(message: String = "设置已保存") {
        withAnimation(.spring()) {
            saveFeedbackMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation {
                saveFeedbackMessage = nil
            }
        }
    }
}
