import SwiftUI
import Combine

struct SettingsView: View {
    @Binding var isPresented: Bool
    @EnvironmentObject var aiService: AIService
    @EnvironmentObject var storageManager: StorageManager
    
    @State private var baseURL: String = ""
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var systemPrompt: String = ""
    @State private var qWeatherKey: String = ""
    @State private var qWeatherHost: String = ""
    @State private var waqiToken: String = ""
    @State private var isTesting = false
    @State private var testMessage: String?
    @State private var locationSearchQuery: String = ""
    @State private var searchResults: [LocationInfo] = []
    @State private var isSearching = false
    @State private var weatherTestMessage: String?
    @State private var isTestingWeather = false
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
    @State private var isPetEnabled: Bool = true
    @State private var isAccessibilityGranted: Bool = false
    /// 待确认的危险操作（清空剪贴板 / 中转站）。危险操作一律先问
    @State private var pendingDestructiveAction: DestructiveAction?
    
    // Save Feedback
    @State private var saveFeedbackMessage: String? = nil
    
    @State private var showExpandedEditor = false
    @AppStorage("isDebugMode") private var isDebugMode = false
    @State private var devClickCount = 0
    @ObservedObject var logManager = LogManager.shared
    
    @State private var cancellables = Set<AnyCancellable>()
    
    var body: some View {
        ZStack { // 1. Main ZStack
            ScrollView(showsIndicators: false) {
                VStack(spacing: 24) {
                    // Header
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
                                .padding(8) // Expand hit area
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.bottom, 10)

                    // Tab Picker
                    NearTabPicker(items: isDebugMode ? ["通用", "AI 配置", "天气", "桌宠", "日志"] : ["通用", "AI 配置", "天气", "桌宠"], selection: $selectedTab)
                        .padding(.bottom, 10)

                    if selectedTab == 0 {
                        appSettingsSection
                    } else if selectedTab == 1 {
                        aiConfigSection
                    } else if selectedTab == 2 {
                        weatherConfigSection
                    } else if selectedTab == 3 {
                        petSettingsSection
                    } else if isDebugMode && selectedTab == 4 {
                        debugLogSection
                    }
                }
                .padding(24)
            }
            .blur(radius: showExpandedEditor ? 4 : 0) // Blur background when overlay is on
            
            // Expanded Editor Overlay
            if showExpandedEditor {
                Color.black.opacity(0.3)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { showExpandedEditor = false }
                    }
                
                ExpandedTextEditorView(text: $systemPrompt, isPresented: $showExpandedEditor)
                    .frame(maxWidth: .infinity)
                    .frame(height: 300)
                    .padding(.horizontal, 24)
                    .background(Color.clear)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
                    .zIndex(100)
            }
            
            // Modern Glassmorphism Toast Notification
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
                .offset(y: 200) // Lower center for better visibility
            }
            
            // AI Config Selection Overlay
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
            
            // Custom Delete Confirmation Overlay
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

            // 危险操作确认（清空剪贴 / 中转站）：一律先问，且不可撤销的写清楚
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
            self.selectedPetID = PetManager.shared.model.petSkinID
            self.availablePets = PetLibrary.listAvailablePets()
            self.checkAccessibilityStatus()
        }
    }
    
    private func checkAccessibilityStatus() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false]
        let granted = AXIsProcessTrustedWithOptions(options as CFDictionary)
        guard granted != isAccessibilityGranted else { return }
        isAccessibilityGranted = granted
        // 授权变了：让监听器跟着建 / 撤，否则界面上显示已授权、后台其实还停着
        UserIntentMonitor.shared.checkAccessibility()
    }
    
    // MARK: - 权限

    /// 权限分组：每项由 `Permissions.Kind` 驱动（图标、名称、用途、状态、按钮）。
    /// 未授权时橙色 `!` + 按钮，授权后绿色 ✓（顺带弹一下做正反馈）
    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "lock.shield.fill")
                    .foregroundColor(.nearPrimary)
                Text("权限")
                    .font(.headline)
                Spacer()
                if !isAccessibilityGranted {
                    Text("\(Permissions.Kind.allCases.filter { !$0.isGranted }.count) 项待授权")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.15))
                        .foregroundColor(.orange)
                        .cornerRadius(8)
                }
            }

            ForEach(Permissions.Kind.allCases) { kind in
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 15))
                        .foregroundColor(kind.isGranted ? .green : .nearPrimary)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(.system(size: 14, weight: .medium))
                        Text(kind.detail)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    if !kind.isGranted {
                        Button("去授权") {
                            // 先弹系统授权框；用户在系统设置里改完切回来，状态自动刷新
                            Permissions.requestAccessibility()
                            kind.openSettings()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.nearPrimary)
                        .cornerRadius(7)
                    }

                    Image(systemName: kind.isGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(kind.isGranted ? Color.green : Color.orange)
                        .help(kind.isGranted ? "已授权" : "未授权")
                }
                .padding(.vertical, 2)
            }

            HStack {
                Text("授权后若仍不生效，点这里重新检测。")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Spacer()
                Button("重新检测") {
                    // 强刷一次：不管之前是什么值，重新问系统
                    let granted = Permissions.isAccessibilityTrusted
                    if granted != isAccessibilityGranted {
                        isAccessibilityGranted = granted
                    }
                    UserIntentMonitor.shared.checkAccessibility()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.nearPrimary)
            }
        }
        .padding(16)
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            // 用户去系统设置授权完切回来：刷新一次
            checkAccessibilityStatus()
        }
    }

    /// 还在 DMG / 下载目录里跑时的提示：开机自启、授权、更新都会因此失效
    @ViewBuilder
    private var transientLocationWarning: some View {
        if AppLocation.isTransient {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                    .font(.system(size: 14))

                VStack(alignment: .leading, spacing: 3) {
                    Text("正在从临时位置运行")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.nearTextPrimary)
                    Text("请先把 Near 拖进「应用程序」文件夹再打开，否则开机自启、权限授权、应用内更新都可能失效。")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(AppLocation.current)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.7))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.08))
            .cornerRadius(10)
        }
    }

    // MARK: - 宠物形象
    private func petCell(_ pet: PetManifest) -> some View {
        let isSelected = selectedPetID == pet.id
        return Button(action: {
            selectedPetID = pet.id
            PetManager.shared.model.petSkinID = pet.id
            PetManager.shared.setSkin(id: pet.id)
        }) {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 12))
                Text(pet.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                }
            }
            .foregroundColor(isSelected ? .white : .nearTextPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.nearPrimary : Color(hex: "#F1F5F9"))
            )
        }
        .buttonStyle(.plain)
    }
    
    @EnvironmentObject var weatherService: WeatherService

    func testWeatherConnection() {
        isTestingWeather = true
        weatherTestMessage = nil
        weatherService.testConnection(key: qWeatherKey, host: qWeatherHost)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { completion in
                isTestingWeather = false
                if case .failure(let error) = completion {
                    weatherTestMessage = "测试失败: \(error.localizedDescription)"
                }
            }, receiveValue: { success in
                weatherTestMessage = success ? "Key 有效，测试成功！" : "Key 无效或异常"
            })
            .store(in: &cancellables)
    }

    func searchLocations() {
        guard !locationSearchQuery.isEmpty else { return }
        isSearching = true
        weatherService.searchLocation(query: locationSearchQuery, key: qWeatherKey, host: qWeatherHost)
            .receive(on: DispatchQueue.main)
            .sink(receiveCompletion: { completion in
                isSearching = false
                if case .failure(let error) = completion {
                    self.weatherTestMessage = "搜索失败: \(error.localizedDescription)"
                }
            },
                  receiveValue: { results in
                self.searchResults = results
                if results.isEmpty {
                    self.weatherTestMessage = "未找到相关城市"
                }
            })
            .store(in: &cancellables)
    }
    

    func saveAISettings() {
        // Now handled by sheet or direct selection
        storageManager.saveAIStorage()
        showSaveFeedback(message: "配置已更新")
    }
    func savePetSettings() {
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

    func saveWeatherSettings() {
        storageManager.qWeatherKey = qWeatherKey
        storageManager.qWeatherHost = qWeatherHost
        storageManager.waqiToken = waqiToken
        storageManager.saveQWeatherKey()
        weatherService.fetchWeather()
        showSaveFeedback(message: "天气配置已保存")
    }

    func saveGeneralSettings() {
        storageManager.saveGeneralSettings(isWindmillEnabled: isWindmillEnabled)
        storageManager.saveDueScreenEnabled(isDueScreenEnabled)
        StatusBarManager.shared?.updateWindmillState()
        showSaveFeedback(message: "设置已保存")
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
    
    // MARK: - Sections
    
    private var aiConfigSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "brain.head.profile")
                    .foregroundColor(.nearPrimary)
                Text("AI 平台管理")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
                
                Spacer()
                
                Button(action: {
                    editingConfig = AIConfig(name: "新配置", format: .openAI, baseURL: "", apiKey: "", model: "")
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        showConfigSheet = true
                    }
                }) {
                    Label("添加", systemImage: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.nearPrimary)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(Color.nearPrimary.opacity(0.1))
                        .cornerRadius(20)
                }
                .buttonStyle(.plain)
            }
            
            VStack(spacing: 8) {
                ForEach(storageManager.aiStorage.configs) { config in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(config.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(storageManager.aiStorage.activeID == config.id ? .nearPrimary : .nearTextPrimary)
                            Text("\(config.format.rawValue) · \(config.model)")
                                .font(.system(size: 11))
                                .foregroundColor(.nearTextSecondary)
                        }
                        
                        Spacer()
                        
                        if storageManager.aiStorage.activeID == config.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.nearPrimary)
                                .font(.system(size: 16))
                        }
                        
                        Button(action: {
                            editingConfig = config
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                showConfigSheet = true
                            }
                        }) {
                            Image(systemName: "pencil.circle")
                                .foregroundColor(.secondary)
                                .font(.system(size: 18))
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 8)
                        
                        if storageManager.aiStorage.configs.count > 1 {
                            Button(action: {
                                configToDelete = config
                                showingDeleteAIAlert = true
                            }) {
                                Image(systemName: "trash")
                                    .foregroundColor(.red.opacity(0.6))
                                    .font(.system(size: 14))
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }
                    }
                    .padding(12)
                    .background(storageManager.aiStorage.activeID == config.id ? Color.nearPrimary.opacity(0.05) : Color(hex: "#F8FAFC"))
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(storageManager.aiStorage.activeID == config.id ? Color.nearPrimary.opacity(0.2) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if storageManager.aiStorage.activeID != config.id {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                storageManager.aiStorage.activeID = config.id
                                storageManager.saveAIStorage()
                            }
                            showSaveFeedback(message: "已切换至 \(config.name)")
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            
            if let message = testMessage {
                Text(message).font(.caption).foregroundColor(message.contains("成功") ? .green : .red)
            }
        }
    }
    
    private var weatherConfigSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "cloud.sun.fill")
                    .foregroundColor(.orange)
                Text("天气服务精化")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
            }
            
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    SettingsInputRow(icon: "key", title: "API Key", placeholder: "填入您的 API Key", text: $qWeatherKey, isSecure: true)
                    
                    SettingsInputRow(icon: "globe", title: "API Host", placeholder: "https://devapi.qweather.com/v7", text: $qWeatherHost)
                    
                    SettingsInputRow(icon: "lock.shield", title: "WAQI Token", placeholder: "入您的 WAQI Token", text: $waqiToken, isSecure: true)
                    
                    HStack {
                        Button(action: testWeatherConnection) {
                            HStack {
                                if isTestingWeather { ProgressView().scaleEffect(0.5) }
                                else { Image(systemName: "checkmark.shield") }
                                Text("测试 Key")
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .disabled(isTestingWeather || qWeatherKey.isEmpty)
                        
                        if let msg = weatherTestMessage {
                            Text(msg)
                                .font(.system(size: 10))
                                .foregroundColor(msg.contains("成功") ? .green : .red)
                        }
                    }
                }
                
                Divider()
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("地域维护")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.nearTextSecondary)
                    
                    // Highlighted Current Location
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("当前选定地域")
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.8))
                            Text(storageManager.qWeatherLocationName)
                                .font(.system(size: 18, weight: .black))
                                .foregroundColor(.white)
                        }
                        Spacer()
                        Image(systemName: "location.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.white.opacity(0.5))
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(gradient: Gradient(colors: [.nearPrimary, .nearPrimary.opacity(0.8)]), startPoint: .topLeading, endPoint: .bottomTrailing))
                    .cornerRadius(12)
                    .shadow(color: Color.nearPrimary.opacity(0.3), radius: 8, x: 0, y: 4)

                    HStack {
                        TextField("搜索城市 (如: 济南)", text: $locationSearchQuery)
                            .textFieldStyle(PlainTextFieldStyle())
                            .padding(10)
                            .background(Color(hex: "#F1F5F9"))
                            .cornerRadius(8)
                        
                        Button(action: searchLocations) {
                            if isSearching {
                                ProgressView().scaleEffect(0.6).frame(width: 36, height: 36)
                            } else {
                                Image(systemName: "magnifyingglass")
                                    .padding(10)
                                    .background(Color.nearPrimary)
                                    .foregroundColor(.white)
                                    .cornerRadius(8)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(locationSearchQuery.isEmpty || isSearching)
                    }
                    
                    if let msg = weatherTestMessage {
                        Text(msg)
                            .font(.system(size: 11))
                            .foregroundColor(msg.contains("成功") ? .green : .red)
                            .padding(.horizontal, 4)
                    }
                    
                    if !searchResults.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("搜索建议")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                            
                            ScrollView {
                                VStack(spacing: 4) {
                                    ForEach(searchResults) { loc in
                                        Button(action: {
                                            storageManager.qWeatherLocationId = loc.id
                                            storageManager.qWeatherLocationName = loc.name
                                            // Save coordinates for minutely API
                                            UserDefaults.standard.set(loc.lon, forKey: "qWeatherLon")
                                            UserDefaults.standard.set(loc.lat, forKey: "qWeatherLat")
                                            
                                            storageManager.saveQWeatherKey()
                                            searchResults = []
                                            locationSearchQuery = ""
                                            weatherService.fetchWeather()
                                        }) {
                                            HStack {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack(alignment: .firstTextBaseline) {
                                                        Text(loc.name).font(.system(size: 14, weight: .bold))
                                                        Text(loc.type == "city" ? "城市" : loc.type).font(.system(size: 10)).padding(.horizontal, 4).background(Color.blue.opacity(0.1)).cornerRadius(4)
                                                    }
                                                    Text("\(loc.adm2), \(loc.adm1), \(loc.country)").font(.system(size: 11)).foregroundColor(.secondary)
                                                    HStack(spacing: 12) {
                                                        Label("\(loc.lat), \(loc.lon)", systemImage: "mappin.and.ellipse")
                                                        if let tz = loc.tz {
                                                            Label(tz, systemImage: "clock")
                                                        }
                                                    }
                                                    .font(.system(size: 9))
                                                    .foregroundColor(.nearTextLight)
                                                }
                                                Spacer()
                                                if storageManager.qWeatherLocationId == loc.id {
                                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                                }
                                            }
                                            .padding(12)
                                            .background(storageManager.qWeatherLocationId == loc.id ? Color.nearPrimary.opacity(0.05) : Color.white)
                                            .cornerRadius(10)
                                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(storageManager.qWeatherLocationId == loc.id ? Color.nearPrimary.opacity(0.2) : Color.clear, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(2)
                            }
                            .frame(maxHeight: 280) // Control height to prevent overflow
                            .background(Color(hex: "#F8FAFC"))
                            .cornerRadius(12)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            
            Button(action: saveWeatherSettings) {
                Text("保存天气配置")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color.orange).cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
    }
    
    private var petSettingsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "pawprint.fill")
                    .foregroundColor(.nearPrimary)
                Text("桌面宠物设置")
                    .font(.headline)
            }
            
            VStack(spacing: 0) {
                Toggle(isOn: $isPetEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用桌面宠物")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.nearPrimary)
                        Text("开启后，Near 宠物将常驻桌面为您提供陪伴。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                // 宠物形象选择
                VStack(alignment: .leading, spacing: 10) {
                    Text("宠物形象")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.nearPrimary)
                    
                    if availablePets.isEmpty {
                        Text("未找到可用皮肤。请安装社区宠物到 ~/.codex/pets 后重试。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    } else {
                        // 两列网格
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(availablePets, id: \.id) { pet in
                                petCell(pet)
                            }
                        }
                    }
                    
                    Text("社区皮肤自动扫描 ~/.codex/pets 与「应用程序支持/Near-Swift/Pets」。")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 16)
                
                Divider()
                
                Divider()
                
                Toggle(isOn: $isPetSelfAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("自我意识 (随机漫步)")
                            .font(.system(size: 14, weight: .medium))
                        Text("开启后，它会偶尔在桌面自由散步并自言自语。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                Toggle(isOn: $isPetSystemAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("系统感知 (负载反馈)")
                            .font(.system(size: 14, weight: .medium))
                        Text("根据 CPU 负载改变光环颜色并给出贴心提醒。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                Toggle(isOn: $isPetIntentAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("操作感知 (趣味互动)")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            if isPetIntentAwarenessEnabled {
                                Button(action: {
                                    UserIntentMonitor.shared.openLogFolder()
                                }) {
                                    Label("查看日志", systemImage: "folder")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearPrimary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("感知应用切换与操作频率，开启拟人化调侃互动。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                if isPetIntentAwarenessEnabled && !isAccessibilityGranted {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text("需要辅助功能权限")
                                .font(.system(size: 11, weight: .bold))
                        }
                        
                        Text("这项需要「辅助功能」授权。到 设置 › 通用 › 权限 里授权后即可生效。")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)

                        Button(action: {
                            // 统一到权限页：授权逻辑只在那里有一份，这里不重复实现
                            UserIntentMonitor.shared.requestAccessibility()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                selectedTab = 0
                            }
                        }) {
                            Text("去授权")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.nearPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.nearPrimary.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.05))
                    .cornerRadius(8)
                    .padding(.bottom, 16)
                }
                
                Divider()
                
                // 健康提醒设置
                Toggle(isOn: $isHealthReminderEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("健康助手 (饮水/站立)")
                            .font(.system(size: 14, weight: .medium))
                        Text("每隔一小时提醒您喝水或站立，并在 17:30 提供今日健康总结。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                if isHealthReminderEnabled {
                    HStack(spacing: 12) {
                        Button(action: { PetManager.shared.triggerTestReminder(type: "water") }) {
                            Label("测试喝水提醒", systemImage: "drop.fill")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.blue)
                        
                        Button(action: { PetManager.shared.triggerTestReminder(type: "stand") }) {
                            Label("测试站立提醒", systemImage: "figure.stand")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.green)
                        
                        Button(action: { PowerStateManager.shared.simulateIdle(duration: 180.0) }) {
                            Label("模拟闲置状态 (3分钟)", systemImage: "moon.stars.fill")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.purple.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.purple)
                        
                        Spacer()
                    }
                    .padding(.bottom, 12)
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            
            Button(action: savePetSettings) {
                Text("保存桌宠设置")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color.nearPrimary).cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .onAppear {
            self.checkAccessibilityStatus()
        }
    }
    
    private var appSettingsSection: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 权限（置顶）：功能不动时，用户第一眼该看到的地方
            permissionSection

            // 从 DMG / 下载目录里跑：先提醒，免得后面一堆玄学问题
            transientLocationWarning

            // General Info
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "app.badge.fill")
                        .foregroundColor(.nearPrimary)
                    Text("应用信息")
                        .font(.headline)
                }
                
                VStack(spacing: 12) {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v1.5.1")
                            .foregroundColor(.nearTextSecondary)
                    }
                    Divider()
                    HStack {
                        Text("开发者")
                        Spacer()
                        Text("sapling")
                            .foregroundColor(.nearTextSecondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        devClickCount += 1
                        if devClickCount >= 10 {
                            isDebugMode.toggle()
                            devClickCount = 0
                            // Reset tab if hiding logs
                            if !isDebugMode && selectedTab == 3 {
                                selectedTab = 0
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
                
                // Function Settings
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Image(systemName: "gearshape.2.fill")
                            .foregroundColor(.nearPrimary)
                        Text("功能设置")
                            .font(.headline)
                    }
                    
                    VStack(spacing: 0) {
                        Toggle(isOn: $isWindmillEnabled) {
                            HStack {
                                Image(systemName: "fan.fill")
                                    .foregroundColor(.nearTextSecondary)
                                VStack(alignment: .leading) {
                                    Text("状态栏风车转动")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("关闭后风车将停止转动以极致节省资源")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearTextSecondary)
                                }
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 12)

                        Divider()

                        Toggle(isOn: $isDueScreenEnabled) {
                            HStack {
                                Image(systemName: "rectangle.inset.filled.and.person.filled")
                                    .foregroundColor(.nearTextSecondary)
                                VStack(alignment: .leading) {
                                    Text("到点全屏提醒")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("倒计时到点时盖住整个屏幕，按 Esc 退出；错过的那几条不会弹")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearTextSecondary)
                                }
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 12)
                        
                        Button(action: saveGeneralSettings) {
                            HStack {
                                Spacer()
                                Text("保存通用设置")
                                    .font(.system(size: 14, weight: .bold))
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .background(Color.nearPrimary)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 16)
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
                
                // 随行文书阁（剪贴板 & 中转站）存储与设置
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Image(systemName: "tray.full.fill")
                            .foregroundColor(.nearPrimary)
                        Text("随行文书阁设置 (剪贴板 & 中转站)")
                            .font(.headline)
                    }
                    
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("缓存与存储说明")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.nearTextPrimary)
                                Text("暂存文件仅引用原文件路径，不产生任何额外硬盘复制占用；仅剪贴板中的截图产生极小缩略图缓存。")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineSpacing(2)
                            }
                            Spacer()
                        }
                        
                        Divider()
                        
                        HStack {
                            Text("剪贴板缩略图占用")
                                .font(.system(size: 13))
                            Spacer()
                            Text(ClipboardManager.shared.getCacheSizeString())
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.nearPrimary)
                        }
                        
                        HStack {
                            Text("当前文书数量")
                                .font(.system(size: 13))
                            Spacer()
                            Text("剪贴 \(ClipboardManager.shared.history.count) 条 · 中转 \(DropStationManager.shared.items.count) 件")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        
                        Divider()
                        
                        HStack(spacing: 12) {
                            Button(action: {
                                pendingDestructiveAction = .clearClipboard
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash")
                                    Text("清理未置顶剪贴")
                                }
                                .font(.system(size: 12))
                                .foregroundColor(.nearTextPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(hex: "#F1F5F9"))
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            
                            Button(action: {
                                pendingDestructiveAction = .clearDropStation
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash")
                                    Text("清空中转站")
                                }
                                .font(.system(size: 12))
                                .foregroundColor(.nearHoverRed)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.08))
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            
                            Spacer()
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            }
            
            // Other settings could go here
            VStack(alignment: .leading, spacing: 12) {
                Text("其他说明")
                    .font(.headline)
                Text("Near 是一款致力于通过极简设计提供倒计时与生活资讯的智能桌面助理。")
                    .font(.system(size: 13))
                    .foregroundColor(.nearTextSecondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.4))
                    .cornerRadius(12)
            }
        }
    }

    private var debugLogSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "terminal.fill")
                    .foregroundColor(.nearPrimary)
                Text("运行日志 (Debug)")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
                Spacer()
                
                Button(action: {
                    NSWorkspace.shared.open(LogManager.shared.logDirectory)
                }) {
                    Label("打开目录", systemImage: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.nearPrimary.opacity(0.1))
                .cornerRadius(6)
                
                Button(action: {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(LogManager.shared.logs, forType: .string)
                }) {
                    Label("复制", systemImage: "doc.on.doc")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.nearPrimary.opacity(0.1))
                .cornerRadius(6)
            }
            
            ScrollView {
                Text(LogManager.shared.logs.isEmpty ? "暂无日志数据..." : LogManager.shared.logs)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.nearTextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .textSelection(.enabled)
            }
            .frame(height: 350)
            .background(Color(hex: "#F8FAFC"))
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.nearTextSecondary.opacity(0.1), lineWidth: 1))
            
            HStack(spacing: 12) {
                Button(action: {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [.plainText]
                    panel.nameFieldStringValue = "near_weather_logs.txt"
                    if panel.runModal() == .OK, let url = panel.url {
                        try? LogManager.shared.logs.write(to: url, atomically: true, encoding: .utf8)
                    }
                }) {
                    Label("导出日志", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(height: 36)
                .background(Color.white)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.nearTextSecondary.opacity(0.2), lineWidth: 1))
                
                Button(action: { LogManager.shared.clear() }) {
                    Label("清空日志", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .frame(height: 36)
                .background(Color.red.opacity(0.1))
                .foregroundColor(.red)
                .cornerRadius(8)
            }
        }
    }
}

struct SettingsInputRow: View {
    let icon: String
    let title: String
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.nearTextSecondary)
            
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundColor(.nearTextLight)
                    .frame(width: 20)
                
                if isSecure {
                    SecureField(placeholder, text: $text)
                        .textFieldStyle(PlainTextFieldStyle())
                } else {
                    TextField(placeholder, text: $text)
                        .textFieldStyle(PlainTextFieldStyle())
                }
            }
            .padding(10)
            .background(Color(hex: "#F8FAFC"))
            .cornerRadius(8)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.nearTextSecondary.opacity(0.1), lineWidth: 1)
            )
        }
    }
}

struct ExpandedTextEditorView: View {
    @Binding var text: String
    @Binding var isPresented: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("编辑提示词")
                    .font(.headline)
                Spacer()
                Button("完成") {
                    isPresented = false
                }
                .font(.system(size: 14, weight: .bold))
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            TextEditor(text: $text)
                .font(.system(size: 13, design: .monospaced))
                .padding()
                .background(Color.white)
        }
        // Removed fixed frame from here, controlled by parent
        .cornerRadius(12)
        .shadow(radius: 20)
    }
}

struct AIConfigSheet: View {
    @Binding var config: AIConfig?
    @Binding var isPresented: Bool
    var onSave: (AIConfig) -> Void
    
    @State private var name: String = ""
    @State private var format: AIFormat = .openAI
    @State private var openAIEndpoint: OpenAIEndpoint = .chatCompletions
    @State private var disableThinking: Bool = true
    @State private var baseURL: String = ""
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var maxTokensText: String = "8192"
    @State private var systemPrompt: String = ""
    
    @State private var isTesting = false
    @State private var testMessage: String?
    
    @EnvironmentObject var aiService: AIService
    @State private var cancellables = Set<AnyCancellable>()
    
    @FocusState private var focusedField: Field?
    
    enum Field {
        case name, baseURL, apiKey, model, maxTokens, systemPrompt
    }

    /// 解析用户填写的最大输出 tokens（非法或空则回退 8192）
    private var resolvedMaxTokens: Int {
        let value = Int(maxTokensText.trimmingCharacters(in: .whitespaces)) ?? 8192
        return value > 0 ? value : 8192
    }

    /// 关闭思考的说明文字（与实际注入的参数保持一致）
    private var thinkingHint: String {
        if format == .anthropic {
            return "按模型注入 thinking（DeepSeek=off，其它=disabled）"
        }
        if openAIEndpoint == .responses {
            return "推理模型降到最低思考档位 (reasoning.effort)"
        }
        return "按模型注入关闭思考参数 (DeepSeek thinking、OpenAI reasoning_effort)"
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                    Button(action: {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                            isPresented = false
                        }
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.nearTextSecondary)
                            .frame(width: 32, height: 32)
                            .background(Color(hex: "#F1F5F9"))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                
                Spacer()
                
                Text(config?.id == nil ? "添加 AI 配置" : "编辑 AI 配置")
                    .font(.system(size: 18, weight: .bold))
                
                Spacer()
                
                Button(action: {
                    let newConfig = AIConfig(
                        id: config?.id ?? UUID(),
                        name: name.isEmpty ? "未命名配置" : name,
                        format: format,
                        openAIEndpoint: openAIEndpoint,
                        disableThinking: disableThinking,
                        baseURL: baseURL,
                        apiKey: apiKey,
                        model: model,
                        systemPrompt: systemPrompt,
                        maxTokens: resolvedMaxTokens
                    )
                    onSave(newConfig)
                }) {
                    Text("保存")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 20)
                        .frame(height: 36)
                        .background(LinearGradient(gradient: Gradient(colors: [.nearPrimary, .nearPrimary.opacity(0.8)]), startPoint: .topLeading, endPoint: .bottomTrailing))
                        .cornerRadius(10)
                        .shadow(color: .nearPrimary.opacity(0.3), radius: 4, x: 0, y: 2)
                }
                .buttonStyle(.plain)
                .disabled(apiKey.isEmpty || model.isEmpty)
                .opacity((apiKey.isEmpty || model.isEmpty) ? 0.5 : 1)
            }
            .padding(24)
            .background(Color.white.opacity(0.8))
            
            ScrollView {
                VStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 20) {
                        FormGroup(label: "配置名称") {
                            TextField("例如：Groq 高速", text: $name)
                                .textFieldStyle(PlainTextFieldStyle())
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .name ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .name)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .name }
                        }
                        
                        FormGroup(label: "接口格式") {
                            NearSegmentedPicker(items: AIFormat.allCases, selection: $format)
                        }
                        
                        if format == .openAI {
                            FormGroup(label: "API 类型") {
                                NearSegmentedPicker(items: OpenAIEndpoint.allCases, selection: $openAIEndpoint)
                            }
                        }
                        
                        FormGroup(label: "API 地址 (留空使用默认)") {
                            TextField(format == .anthropic ? "https://api.anthropic.com" : "https://api.openai.com/v1", text: $baseURL)
                                .textFieldStyle(PlainTextFieldStyle())
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .baseURL ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .baseURL)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .baseURL }
                        }
                        
                        FormGroup(label: "API 密钥") {
                            SecureField("sk-...", text: $apiKey)
                                .textFieldStyle(PlainTextFieldStyle())
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .apiKey ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .apiKey)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .apiKey }
                        }
                        
                        FormGroup(label: "模型名称") {
                            TextField("llama-3.3-70b-versatile", text: $model)
                                .textFieldStyle(PlainTextFieldStyle())
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .model ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .model)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .model }
                        }
                        
                        FormGroup(label: "最大输出 Tokens (按服务商上限填，如 8192/32768)") {
                            TextField("8192", text: $maxTokensText)
                                .textFieldStyle(PlainTextFieldStyle())
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .maxTokens ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .maxTokens)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .maxTokens }
                        }

                        FormGroup(label: "系统提示词 (可选)") {
                            TextEditor(text: $systemPrompt)
                                .font(.system(size: 12, design: .monospaced))
                                .frame(height: 120)
                                .padding(8)
                                .background(Color(hex: "#F8FAFC"))
                                .cornerRadius(12)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(focusedField == .systemPrompt ? Color.nearPrimary.opacity(0.5) : Color(hex: "#E2E8F0"), lineWidth: 1))
                                .focused($focusedField, equals: .systemPrompt)
                                .contentShape(Rectangle())
                                .onTapGesture { focusedField = .systemPrompt }
                        }
                        
                        Toggle(isOn: $disableThinking) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("禁用思考 (默认开启)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.nearTextPrimary)
                                Text(thinkingHint)
                                    .font(.system(size: 11))
                                    .foregroundColor(.nearTextSecondary)
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 4)
                    }
                    .padding(24)
                    .background(Color.white.opacity(0.4))
                    .cornerRadius(16)
                    
                    VStack(spacing: 12) {
                        Button(action: testConnection) {
                            HStack {
                                if isTesting { 
                                    ProgressView()
                                        .scaleEffect(0.6)
                                        .frame(width: 16, height: 16)
                                } else { 
                                    Image(systemName: "network") 
                                }
                                Text("点击测试此配置可用性")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .frame(maxWidth: .infinity).frame(height: 44)
                            .background(Color.white)
                            .cornerRadius(12)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: "#E2E8F0"), lineWidth: 1))
                        }
                        .buttonStyle(.plain).disabled(isTesting || apiKey.isEmpty)
                        
                        if let msg = testMessage {
                            HStack {
                                Image(systemName: msg.contains("成功") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                Text(msg)
                            }
                            .font(.caption)
                            .foregroundColor(msg.contains("成功") ? .green : .red)
                            .padding(.top, 4)
                        }
                    }
                }
                .padding(24)
            }
        }
        .background(
             LinearGradient(gradient: Gradient(colors: [.nearBackgroundStart, .nearBackgroundEnd]), startPoint: .topLeading, endPoint: .bottomTrailing)
        )
        .onAppear {
            if let config = config {
                self.name = config.name
                self.format = config.format
                self.openAIEndpoint = config.openAIEndpoint
                self.disableThinking = config.disableThinking
                self.baseURL = config.baseURL
                self.apiKey = config.apiKey
                self.model = config.model
                self.maxTokensText = String(config.maxTokens)
                self.systemPrompt = config.systemPrompt ?? ""
            }
        }
        .onChange(of: format) { newFormat in
            if baseURL.isEmpty {
                baseURL = newFormat == .anthropic ? "https://api.anthropic.com" : "https://api.openai.com/v1"
            }
        }
    }
    
    private func testConnection() {
        isTesting = true
        testMessage = nil

        var config = AIConfig(
            name: "测试",
            format: format,
            openAIEndpoint: openAIEndpoint,
            disableThinking: disableThinking,
            baseURL: baseURL,
            apiKey: apiKey,
            model: model,
            maxTokens: resolvedMaxTokens
        )
        if let current = self.config {
            config.id = current.id
        }

        aiService.testConnection(for: config)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { _ in
                    isTesting = false
                },
                receiveValue: { success in
                    testMessage = success ? "测试成功！" : "测试失败"
                }
            )
            .store(in: &cancellables)
    }
}

/// 设置页里会「删数据」的操作：一律走确认弹窗
enum DestructiveAction {
    case clearClipboard
    case clearDropStation

    var title: String {
        switch self {
        case .clearClipboard: return "清空未置顶的剪贴记录？"
        case .clearDropStation: return "清空中转站？"
        }
    }

    var message: String {
        switch self {
        case .clearClipboard:
            return "收藏的条目会保留，其余剪贴记录会被删除，无法撤销。"
        case .clearDropStation:
            return "中转站里暂存的文件引用会被全部移除（原文件不受影响），无法撤销。"
        }
    }
}
