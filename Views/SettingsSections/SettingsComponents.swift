import SwiftUI
import Combine

/// 设置页输入行通用组件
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

/// 展开编辑多行提示词视图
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
        .cornerRadius(12)
        .shadow(radius: 20)
    }
}

/// AI 配置表单 Sheet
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

    private var resolvedMaxTokens: Int {
        let value = Int(maxTokensText.trimmingCharacters(in: .whitespaces)) ?? 8192
        return value > 0 ? value : 8192
    }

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
