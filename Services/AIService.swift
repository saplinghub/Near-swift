import Foundation
import Combine

class AIService: ObservableObject {
    private let storageManager: StorageManager
    @Published var isLoading = false
    @Published var errorMessage: String?

    private var cancellables = Set<AnyCancellable>()
    
    static let defaultSystemPrompt = """
        你是一个智能倒计时事件解析助手。当前时间：{YEAR}年{MONTH}月{DAY}日{HOUR}时{MINUTE}分。
        核心规则：
        1. 意图理解：智能识别事件类型，自动推算目标日期，并润色事件名称，事件名称简洁有趣，可加emoji。
        2. 数据结构：必须严格返回以下 JSON 格式：
        {
        "name": "事件名称",
        "startDate": "YYYY-MM-DD HH:mm",
        "date": "YYYY-MM-DD HH:mm",
        "icon": "iconKey"
        }
        3. 时间逻辑：
        - startDate：事件起始锚点。如果是进度类（如“今年进度”），设为起始日；如果是倒计时类，设为当前日期。
        - date：目标截止时间。需根据自然语言（如“下周五”）自动推算准确数值。
        4. 图标规范：必须从以下预设库中选择，禁止自定义：
        - [star, leaf, headphones, code, gift, birthday, travel, work, anniversary, game, sports, study, shopping]

        映射建议：
        - 生日/纪念日 -> birthday/anniversary/gift
        - 工作/上线/开发 -> work/code
        - 旅游/假期/户外 -> travel/leaf
        - 学习/考试/考研 -> study/book

        示例参考：
        - 用户：过年倒计时
        -> {"name":"春节倒计时🧧", "startDate":"2026-01-16 00:00", "date":"2027-01-29 00:00", "icon":"leaf"}
        - 用户：下周五下午3点项目上线
        -> {"name":"项目上线🚀", "startDate":"2026-01-16 00:00", "date":"2026-01-23 15:00", "icon":"code"}

        输出强制要求 (Strict Constraints)：
        1. 禁止包含 <think> 标签或任何推理过程。
        2. 禁止包含 Markdown 代码块标记（即不要用 ```json 开头）。
        3. 禁止包含 任何正文解释、前言或后记。
        4. 结果必须 是一个合法的、可直接通过 JSON.parse() 解析的纯字符串。
        """
    
    init(storageManager: StorageManager) {
        self.storageManager = storageManager
    }

    // MARK: - 请求构建公共逻辑

    /// 计算最终请求 URL（配置可覆盖默认 host）
    static func resolveRequestURL(for config: AIConfig) -> URL? {
        let base = config.baseURL.isEmpty ? config.defaultBaseURL : config.baseURL
        return URL(string: base + config.requestPath)
    }

    /// 请求头：Anthropic 增加版本头
    static func makeRequest(for config: AIConfig) -> URLRequest? {
        guard let url = resolveRequestURL(for: config) else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        if config.format == .anthropic {
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        return request
    }

    /// 组织 body：根据格式差异化为 OpenAI / Responses / Anthropic 三种形态
    /// 关闭思考（disableThinking）会尽量让模型跳过推理、直接出结果以加快返回：
    ///   - Anthropic 格式的 Claude: thinking={"type":"disabled"}
    ///   - Anthropic 格式 + DeepSeek 模型: thinking={"type":"off"}（网关按 off/low/... 校验）
    ///   - OpenAI 推理模型(o1/o3/o4/gpt-5): 降到关闭/最低推理档位
    ///   - 其它模型不注入（见 thinkingDisableParams）
    static func makeBody(for config: AIConfig, systemPrompt: String, userMessage: String, temperature: Double, maxTokens: Int?) -> [String: Any] {
        var body: [String: Any] = [
            "model": config.model
        ]

        switch config.format {
        case .anthropic:
            body["system"] = systemPrompt
            body["messages"] = [["role": "user", "content": userMessage]]
            if let maxTokens = maxTokens {
                body["max_tokens"] = maxTokens
            }
            if config.disableThinking {
                body["thinking"] = ["type": disabledThinkingType(forModel: config.model)]
            }
        case .openAI:
            switch config.openAIEndpoint {
            case .responses:
                body["instructions"] = systemPrompt
                body["input"] = userMessage
                body["max_output_tokens"] = maxTokens ?? 4096
                if config.disableThinking {
                    thinkingDisableParams(forModel: config.model, endpoint: .responses)
                        .forEach { body[$0] = $1 }
                }
            case .chatCompletions:
                body["messages"] = [
                    ["role": "system", "content": systemPrompt],
                    ["role": "user", "content": userMessage]
                ]
                body["temperature"] = temperature
                if let maxTokens = maxTokens {
                    body["max_tokens"] = maxTokens
                }
                if config.disableThinking {
                    thinkingDisableParams(forModel: config.model, endpoint: .chatCompletions)
                        .forEach { body[$0] = $1 }
                }
            }
        }
        return body
    }

    /// 按模型名返回「关闭思考」的附加参数，目前只覆盖 OpenAI 与 DeepSeek：
    ///   - DeepSeek（deepseek-flash / deepseek-v4.1-flash 等）: OpenAI 格式用 thinking.type = off
    ///   - OpenAI 推理模型(o1/o3/o4/gpt-5): 用 reasoning_effort / reasoning.effort 的关闭档位
    /// 识别不出来（如普通 gpt-4o）时返回空，避免严格端点因未知参数报 400。
    static func thinkingDisableParams(forModel model: String, endpoint: OpenAIEndpoint) -> [String: Any] {
        let m = model.lowercased()

        // DeepSeek：官方 OpenAI 格式用 thinking.type 关闭；同时把 reasoning_effort 压到最低。
        // 因为部分聚合网关会忽略 thinking，只认 effort；压到 low 能大幅缩短思考耗时。
        // 注意：thinking.type 只能是 off/low/medium/high/xhigh/max，传 disabled 会被网关 400。
        // Responses 格式不适用该字段。
        if m.contains("deepseek") {
            return endpoint == .responses ? [:] : ["thinking": ["type": "off"], "reasoning_effort": "low"]
        }
        // OpenAI 推理模型：降到关闭/最低档
        if let effort = reasoningEffortForDisable(model: m) {
            switch endpoint {
            case .responses: return ["reasoning": ["effort": effort]]
            case .chatCompletions: return ["reasoning_effort": effort]
            }
        }
        return [:]
    }

    /// OpenAI 推理模型的「关思考」取值：gpt-5 及之后支持 none（完全关闭），o 系列最低为 low
    private static func reasoningEffortForDisable(model: String) -> String? {
        if model.contains("gpt-5") || model.contains("gpt-6") { return "none" }
        if model.hasPrefix("o1") || model.hasPrefix("o3") || model.hasPrefix("o4") { return "low" }
        return nil
    }

    /// 「关闭思考」时 thinking.type 的取值，各家校验规则不同：
    ///   - DeepSeek（以及 api.smallsapling.cn 这类统一网关）：只接受 off/low/medium/high/xhigh/max，
    ///     传 Anthropic 的 disabled 会直接 400 Invalid option
    ///   - Claude 官方：只接受 enabled/disabled
    static func disabledThinkingType(forModel model: String) -> String {
        model.lowercased().contains("deepseek") ? "off" : "disabled"
    }

    /// 去掉思考相关参数（服务端不认这些字段时用于降级重试）
    static func removingThinkingParams(from body: [String: Any]) -> [String: Any]? {
        var stripped = body
        var removed = false
        for key in ["thinking", "reasoning", "reasoning_effort"] where stripped[key] != nil {
            stripped.removeValue(forKey: key)
            removed = true
        }
        return removed ? stripped : nil
    }

    /// 是否为「思考参数不被服务端接受」导致的 400
    /// 这类错误通常只回一句 Invalid option，不带字段名，因此一并匹配关键字
    static func isThinkingParamRejection(_ error: Error) -> Bool {
        guard let rejection = error as? ServerRejection, rejection.status == 400 else { return false }
        let text = rejection.body.lowercased()
        return text.contains("thinking") || text.contains("reasoning") || text.contains("invalid option")
    }

    /// 从各格式响应中提取纯文本（返回 nil 表示需要走 fallback）
    static func extractText(from data: Data, for config: AIConfig) -> String? {
        switch config.format {
        case .anthropic:
            let response = try? JSONDecoder().decode(AnthropicChatResponse.self, from: data)
            return joinedAnthropicText(response?.content)
        case .openAI:
            switch config.openAIEndpoint {
            case .responses:
                let response = try? JSONDecoder().decode(OpenAIResponsesResponse.self, from: data)
                return response?.extractText()
            case .chatCompletions:
                let response = try? JSONDecoder().decode(OpenAIChatResponse.self, from: data)
                return response?.extractedText
            }
        }
    }

    /// 尝试其它格式兜底（如网关返回了别的包装格式）
    static func extractFallbackText(from data: Data) -> String? {
        // Responses API / Anthropic 风格均可能出现在网关中
        let responses = try? JSONDecoder().decode(OpenAIResponsesResponse.self, from: data)
        if let text = responses?.extractText(), !text.isEmpty { return text }
        let anthropic = try? JSONDecoder().decode(AnthropicChatResponse.self, from: data)
        if let text = joinedAnthropicText(anthropic?.content), !text.isEmpty { return text }
        return nil
    }

    /// 拼接 Anthropic 内容块中的纯文本（thinking 块已在解码阶段被过滤，不会混入正文）
    private static func joinedAnthropicText(_ contents: [AnthropicChatResponse.Content]?) -> String? {
        let joined = (contents ?? [])
            .map { $0.text }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    /// 服务端非 200 的错误，保留状态码与响应体，便于判断能否降级重试
    struct ServerRejection: LocalizedError {
        let status: Int
        let body: String
        var errorDescription: String? {
            "HTTP \(status): \(String(body.prefix(300)))"
        }
    }

    /// 序列化 body 并发送，返回清洗后的纯文本
    private func performRequest(
        _ baseRequest: URLRequest,
        body: [String: Any],
        config: AIConfig,
        logTag: String
    ) -> AnyPublisher<String, Error> {
        do {
            let bodyData = try JSONSerialization.data(withJSONObject: body, options: .prettyPrinted)
            var request = baseRequest
            request.httpBody = bodyData
            if let bodyString = String(data: bodyData, encoding: .utf8) {
                LogManager.shared.append("[AI Request][\(logTag)] URL: \(request.url?.absoluteString ?? ""), Body: \(bodyString)")
            }

            return URLSession.shared.dataTaskPublisher(for: request)
                .tryMap { data, response -> Data in
                    guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                        let responseBody = String(data: data, encoding: .utf8) ?? ""
                        LogManager.shared.append("[AI Error][\(logTag)] HTTP \(status): \(responseBody.prefix(500))")
                        throw ServerRejection(status: status, body: responseBody)
                    }
                    return data
                }
                .tryMap { data -> String in
                    // 1. 首选当前格式解析
                    if let content = AIService.extractText(from: data, for: config) {
                        LogManager.shared.append("[AI Response][\(logTag)] Content: \(content)")
                        return self.cleanAIContent(content)
                    }
                    // 2. 跨格式兜底（兼容网关包装）
                    if let fallback = AIService.extractFallbackText(from: data) {
                        LogManager.shared.append("[AI Response][\(logTag)] Content (fallback): \(fallback)")
                        return self.cleanAIContent(fallback)
                    }
                    throw NSError(domain: "AI Error", code: -1, userInfo: [NSLocalizedDescriptionKey: "AI 返回内容为空或无法解析"])
                }
                .eraseToAnyPublisher()
        } catch {
            return Fail(error: error).eraseToAnyPublisher()
        }
    }

    /// 发送单一 AI 请求，返回清洗后的纯文本内容
    private func sendAIRequest(
        userMessage: String,
        systemPrompt: String,
        temperature: Double,
        maxTokens: Int?,
        logTag: String
    ) -> Future<String, Error> {
        Future<String, Error> { [weak self] promise in
            guard let self = self else { return }
            let config = self.storageManager.activeAIConfig

            guard let request = AIService.makeRequest(for: config) else {
                self.isLoading = false
                promise(.failure(NSError(domain: "Invalid URL", code: 0, userInfo: [NSLocalizedDescriptionKey: "URL 无效"])))
                return
            }

            let body = AIService.makeBody(
                for: config,
                systemPrompt: systemPrompt,
                userMessage: userMessage,
                temperature: temperature,
                maxTokens: maxTokens
            )

            self.performRequest(request, body: body, config: config, logTag: logTag)
                .catch { [weak self] error -> AnyPublisher<String, Error> in
                    // 网关/服务商不认注入的思考参数（400 Invalid option）时，去掉参数重试一次，
                    // 避免换模型或换网关后整条链路直接失败；重试仍失败则回传原始错误以便定位。
                    guard let self = self,
                          AIService.isThinkingParamRejection(error),
                          let retryBody = AIService.removingThinkingParams(from: body) else {
                        return Fail(error: error).eraseToAnyPublisher()
                    }
                    LogManager.shared.append("[AI Retry][\(logTag)] 思考参数被拒绝，去掉 thinking/reasoning 后重试")
                    return self.performRequest(request, body: retryBody, config: config, logTag: logTag)
                        .mapError { retryError -> Error in
                            LogManager.shared.append("[AI Retry][\(logTag)] 重试仍失败: \(retryError.localizedDescription)")
                            return error
                        }
                        .eraseToAnyPublisher()
                }
                .receive(on: DispatchQueue.main)
                .sink(
                    receiveCompletion: { completion in
                        self.isLoading = false
                        if case .failure(let error) = completion {
                            promise(.failure(error))
                        }
                    },
                    receiveValue: { content in
                        promise(.success(content))
                    }
                )
                .store(in: &self.cancellables)
        }
    }

    // MARK: - Countdown Events

    /// 解析「下周五下午3点 交周报」这类自然语言。
    ///
    /// 顺序：本地解析能认出来的就直接用（不联网、无需 key，断网也能用）；
    /// 认不出来才交给 AI（它还能润色标题、挑图标）；AI 失败（没配 key、断网、模型输出不是 JSON）时
    /// 再退回本地解析——认不出就是 nil，交给界面提示用户。
    func parseCountdown(input: String) -> AnyPublisher<CountdownEvent?, Error> {
        errorMessage = nil

        let local = AIService.localCountdown(input: input)
        // 本地认出时间就用它：省一次请求，断网也能建
        if let local {
            return Just(local)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        let config = storageManager.activeAIConfig
        // 没配 key：不可能是「AI 说得更好」，直接按本地结果（nil = 认不出）
        guard !config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Just<CountdownEvent?>(nil)
                .setFailureType(to: Error.self)
                .eraseToAnyPublisher()
        }

        self.isLoading = true

        let currentYear = SharedUtils.dateFormatter(format: "yyyy").string(from: Date())
        let currentMonth = SharedUtils.dateFormatter(format: "MM").string(from: Date())
        let currentDay = SharedUtils.dateFormatter(format: "dd").string(from: Date())
        let currentHour = SharedUtils.dateFormatter(format: "HH").string(from: Date())
        let currentMinute = SharedUtils.dateFormatter(format: "mm").string(from: Date())

        var systemPrompt = config.systemPrompt ?? AIService.defaultSystemPrompt
        if systemPrompt.isEmpty { systemPrompt = AIService.defaultSystemPrompt }

        systemPrompt = systemPrompt
            .replacingOccurrences(of: "{YEAR}", with: currentYear)
            .replacingOccurrences(of: "{MONTH}", with: currentMonth)
            .replacingOccurrences(of: "{DAY}", with: currentDay)
            .replacingOccurrences(of: "{HOUR}", with: currentHour)
            .replacingOccurrences(of: "{MINUTE}", with: currentMinute)

        return sendAIRequest(
            userMessage: "解析倒计时事件：\(input)",
            systemPrompt: systemPrompt,
            temperature: 0.3,
            maxTokens: config.maxTokens,
            logTag: "ParseCountdown"
        )
        .tryMap { content -> Data in
            // 兼容模型在 JSON 前后夹带解释性文字
            let json = AIService.extractJSONObject(from: content) ?? content
            return json.data(using: .utf8) ?? Data()
        }
        .decode(type: AIContentResponse.self, decoder: JSONDecoder())
        .map { $0.toCountdownEvent() }
        // AI 挂了也别把用户晾着：能本地解析就用本地的（只是认不出时返回 nil）
        .catch { error -> Just<CountdownEvent?> in
            LogManager.shared.append("[AI Parse] 失败，回退本地解析: \(error.localizedDescription)")
            return Just(AIService.localCountdown(input: input))
        }
        .setFailureType(to: Error.self)
        .eraseToAnyPublisher()
    }

    /// 本地解析「下周五下午3点 交周报」（不联网）。认不出时间给 nil。
    /// 标题用原话里去掉时间后剩下的内容，图标按关键词猜一个。
    static func localCountdown(input: String) -> CountdownEvent? {
        guard let parsed = NaturalTimeParser.parse(input) else { return nil }
        return CountdownEvent(
            id: UUID(),
            name: parsed.title ?? "新倒计时",
            startDate: SharedUtils.now,
            targetDate: parsed.date,
            icon: AIService.guessIcon(for: input)
        )
    }

    /// 按关键词给个图标（本地解析没有模型可用，只能猜；用户随时能改）
    static func guessIcon(for text: String) -> IconType {
        let rules: [(IconType, [String])] = [
            (.birthday, ["生日", "诞辰"]),
            (.anniversary, ["纪念", "周年", "结婚"]),
            (.gift, ["礼物", "节日", "圣诞", "春节", "过年", "新年"]),
            (.work, ["工作", "上线", "发布", "截止", "项目", "周报", "汇报", "开会", "会议"]),
            (.code, ["代码", "开发", "编程", "重构", "版本"]),
            (.study, ["考试", "学习", "考研", "复习", "答辩", "论文"]),
            (.travel, ["旅游", "旅行", "出发", "航班", "机票", "假期", "放假"]),
            (.sports, ["运动", "健身", "跑步", "比赛"]),
            (.headphones, ["音乐", "演唱会", "听歌"]),
            (.game, ["游戏", "开服", "公测"]),
            (.shopping, ["购物", "买", "快递", "还款", "房租", "交费"]),
            (.leaf, ["假期", "休息", "旅行"]),
        ]
        for (icon, words) in rules where words.contains(where: { text.contains($0) }) {
            return icon
        }
        return .star
    }
    
    func analyzeLogs(content: String, logType: String) -> AnyPublisher<String, Error> {
        self.isLoading = true
        errorMessage = nil

        let systemPrompt = "你是一个桌宠助手，请分析用户的「\(logType)」日志并给出 30 字以内的毒舌点评。\n重要：请直接返回点评内容，不要包含任何思考过程或额外解释。"

        return sendAIRequest(
            userMessage: "请分析日志：\n\(content.prefix(3000))",
            systemPrompt: systemPrompt,
            temperature: 0.5,
            maxTokens: 256,
            logTag: "AnalyzeLogs"
        )
        .eraseToAnyPublisher()
    }

    func testConnection() -> AnyPublisher<Bool, Never> {
        return parseCountdown(input: "测试")
            .map { _ in true }
            .replaceError(with: false)
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    /// 使用指定配置（而非当前激活配置）测试连通性，供配置表单编辑中使用
    func testConnection(for candidate: AIConfig) -> AnyPublisher<Bool, Never> {
        guard let baseRequest = AIService.makeRequest(for: candidate) else {
            return Just(false).eraseToAnyPublisher()
        }

        let userMessage = "解析倒计时事件：测试"
        let body = AIService.makeBody(
            for: candidate,
            systemPrompt: AIService.defaultSystemPrompt,
            userMessage: userMessage,
            temperature: 0.3,
            maxTokens: 32
        )

        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            return Just(false).eraseToAnyPublisher()
        }

        var request = baseRequest
        request.httpBody = bodyData

        return URLSession.shared.dataTaskPublisher(for: request)
            .tryMap { data, response -> Bool in
                guard let http = response as? HTTPURLResponse else { return false }
                // 测试只关心能否拿到 200（连通性），不解析语义
                return http.statusCode == 200
            }
            .replaceError(with: false)
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }
    
    func fetchAlmanac() -> AnyPublisher<AlmanacResponse, Error> {
        self.isLoading = true
        errorMessage = nil

        let date = Date()
        let formatter = SharedUtils.dateFormatter(format: "yyyy年MM月dd日")
        let dateStr = formatter.string(from: date)
        let lunarInfo = self.getLunarInfo(for: date)

        let weekdayStr = SharedUtils.dateFormatter(format: "EEEE").string(from: date)
        let systemPrompt = """
        你是一位经验丰富的黄历解说师。今天是\(dateStr)，\(weekdayStr)，农历日期为：\(lunarInfo.date)，干支为：\(lunarInfo.ganZhi)。
        请以传统钦天监老黄历的风格，生成今日完整黄历，并附上温暖治愈的现代解读。

        你必须严格以 JSON 格式返回，且所有值必须为字符串 (String) 格式。包含以下字段：
        - date: 阳历 (yyyy-MM-dd)
        - lunarDate: 准确农历日期
        - ganZhi: 年月日干支 (单行字符串，如：乙亥年 丙子月 丁未日)
        - weekday: 星期X
        - chongSha: 冲XXX煞XXX
        - yi: 宜 (5-8项，用、分隔)
        - ji: 忌 (5-8项，用、分隔)
        - jiShen: 吉神 (2-4个)
        - xiongSha: 凶煞 (2-4个)
        - zhiShen: 值神
        - pengZu: 彭祖百忌
        - fortune: 今日运势箴言 (80-150字，古今结合，温暖治愈)
        - luckyColor: 幸运颜色
        - luckyNumber: 幸运数字 (字符串格式)
        - luckyDirection: 开运方位

        重要：直接返回 JSON，禁止包含 <think> 标签、Markdown 代码块或任何额外正文。确保 JSON 结构扁平，不要嵌套对象。
        """

        return sendAIRequest(
            userMessage: "生成 \(dateStr) 的完整黄历",
            systemPrompt: systemPrompt,
            temperature: 0.7,
            maxTokens: storageManager.activeAIConfig.maxTokens,
            logTag: "FetchAlmanac"
        )
        .tryMap { content -> Data in
            let json = AIService.extractJSONObject(from: content) ?? content
            return json.data(using: .utf8) ?? Data()
        }
        .decode(type: AlmanacResponse.self, decoder: JSONDecoder())
        .eraseToAnyPublisher()
    }
    
    /// 去除模型可能输出的推理过程标签（think / thinking / reasoning 等）
    /// 同时处理完整配对标签，以及因 max_tokens 截断而缺失闭合标签的情况
    private func stripThinkingTags(_ text: String) -> String {
        var result = text
        let patterns = [
            // 完整配对：<think ...>...</think> / <thinking>...</thinking> / <reasoning>...
            "<\\s*(?:think|thinking|reasoning|analysis|reflection)(?:\\s[^>]*)?>[\\s\\S]*?<\\s*/\\s*(?:think|thinking|reasoning|analysis|reflection)\\s*>",
            // 缺失闭合标签（被截断）：从开标签一直删到结尾
            "<\\s*(?:think|thinking|reasoning|analysis|reflection)(?:\\s[^>]*)?>[\\s\\S]*$"
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }
        return result
    }

    /// 从文本中提取首个 `{` 到最后一个 `}` 之间的 JSON 子串
    /// 用于容错模型在 JSON 前后夹带的解释性文字
    static func extractJSONObject(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start < end else { return nil }
        return String(text[start...end])
    }

    private func cleanAIContent(_ content: String) -> String {
        var cleaned = content

        // 1. Remove thinking / reasoning tags and their content
        cleaned = stripThinkingTags(cleaned)

        // 2. Remove markdown code blocks
        if cleaned.contains("```json") {
            cleaned = cleaned.replacingOccurrences(of: "```json", with: "").replacingOccurrences(of: "```", with: "")
        } else if cleaned.contains("```") {
            cleaned = cleaned.replacingOccurrences(of: "```", with: "")
        }

        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func getLunarInfo(for date: Date) -> (date: String, ganZhi: String) {
        let calendar = Calendar.current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        
        let stems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
        let branches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
        let sixtyCycle = ["甲子", "乙丑", "丙寅", "丁卯", "戊辰", "己巳", "庚午", "辛未", "壬申", "癸酉", "甲戌", "乙亥", "丙子", "丁丑", "戊寅", "己卯", "庚辰", "辛巳", "壬午", "癸未", "甲申", "乙酉", "丙戌", "丁亥", "戊子", "己丑", "庚寅", "辛卯", "壬辰", "癸巳", "甲午", "乙未", "丙申", "丁酉", "戊戌", "己亥", "庚子", "辛丑", "壬寅", "癸卯", "甲辰", "乙巳", "丙午", "丁未", "戊申", "己酉", "庚戌", "辛亥", "壬子", "癸丑", "甲寅", "乙卯", "丙辰", "丁巳", "戊午", "己未", "庚申", "辛酉", "壬戌", "癸亥"]

        // 1. 农历月日 (汉字格式)
        let chineseCalendar = Calendar(identifier: .chinese)
        let lMonth = chineseCalendar.component(.month, from: date)
        let lDay = chineseCalendar.component(.day, from: date)
        let isLeap = chineseCalendar.dateComponents([.month], from: date).isLeapMonth ?? false
        let chineseMonths = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
        let chineseDays = ["初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十", 
                           "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十", 
                           "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"]
        let lunarDate = (isLeap ? "闰" : "") + chineseMonths[(lMonth - 1) % 12] + chineseDays[(lDay - 1) % 30]

        // 2. 确定节气月索引 (1-12, 1为寅月)
        var solarMonthIdx = 0
        let mmdd = month * 100 + day
        if mmdd < 105 { solarMonthIdx = 11 } // 12月前段 (子月)
        else if mmdd < 204 { solarMonthIdx = 12 } // 12月后段 (丑月)
        else if mmdd < 305 { solarMonthIdx = 1 } // 1月 (寅月)
        else if mmdd < 405 { solarMonthIdx = 2 } // 2月 (卯月)
        else if mmdd < 505 { solarMonthIdx = 3 } // 3月 (辰月)
        else if mmdd < 605 { solarMonthIdx = 4 } // 4月 (巳月)
        else if mmdd < 707 { solarMonthIdx = 5 } // 5月 (午月)
        else if mmdd < 807 { solarMonthIdx = 6 } // 6月 (未月)
        else if mmdd < 907 { solarMonthIdx = 7 } // 7月 (申月)
        else if mmdd < 1008 { solarMonthIdx = 8 } // 8月 (酉月)
        else if mmdd < 1107 { solarMonthIdx = 9 } // 9月 (戌月)
        else if mmdd < 1207 { solarMonthIdx = 10 } // 10月 (亥月)
        else { solarMonthIdx = 11 } // 11月后段 (子月)

        // 3. 干支年 (以立春为界)
        var gzYear = year
        if mmdd < 204 { gzYear -= 1 }
        let yearIdx = (gzYear - 4) % 60
        let effectiveYearIdx = yearIdx >= 0 ? yearIdx : yearIdx + 60
        let yearGanzhi = sixtyCycle[effectiveYearIdx]
        let yearStemIdx = effectiveYearIdx % 10

        // 4. 干支月 (五虎遁)
        let mStemIdx = (yearStemIdx % 5 * 2 + 2 + (solarMonthIdx - 1)) % 10
        let mBranchIdx = (solarMonthIdx + 2 - 1) % 12
        let monthGanzhi = stems[mStemIdx] + branches[mBranchIdx]

        // 5. 干支日 (基准点偏移)
        let refDate = calendar.date(from: DateComponents(year: 2000, month: 1, day: 1))!
        let diff = calendar.dateComponents([.day], from: refDate, to: date).day ?? 0
        let dIdx = (54 + diff) % 60
        let dayGanzhi = sixtyCycle[dIdx >= 0 ? dIdx : dIdx + 60]

        return (lunarDate, "\(yearGanzhi)年 \(monthGanzhi)月 \(dayGanzhi)日")
    }
}
