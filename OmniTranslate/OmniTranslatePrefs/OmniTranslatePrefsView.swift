import SwiftUI

struct OmniTranslatePrefsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var enabled: Bool
    @State private var providerSource: OmniTranslateProviderSource
    @State private var baseURL: String
    @State private var apiKey: String
    @State private var model: String
    @State private var visionModel: String
    @State private var availableModels: [String]
    @State private var pathMode: OmniTranslatePathMode
    @State private var timeoutSeconds: Int

    @State private var temperature: Double
    @State private var topP: Double
    @State private var maxTokens: Int
    @State private var stripThinkingTags: Bool
    @State private var contextWindowLines: Int

    @State private var promptStyle: OmniTranslatePromptStyle
    @State private var customPromptTemplate: String
    @State private var customSystemPrompt: String
    @State private var defaultTargetLanguage: String
    @State private var tapBubbleAction: OmniTranslateBubbleTapAction

    @State private var defaultOverlayStyle: OmniTranslateOverlayStyle
    @State private var matchOriginalInkColor: Bool
    @State private var overlayCornerRadius: Double
    @State private var overlayFontWeight: OmniTranslateFontWeight
    @State private var dualLanguageSubtitle: Bool

    @State private var ocrLanguagesText: String
    @State private var ignorePhrasesText: String
    @State private var persistentCacheEnabled: Bool
    @State private var typewriterDebounceEnabled: Bool
    @State private var madThreshold: Double

    @State private var floatingBubbleEnabled: Bool
    @State private var twoFingerLongPressEnabled: Bool
    @State private var threeFingerTapEnabled: Bool
    @State private var statusBarDoubleTapEnabled: Bool
    @State private var shakeEnabled: Bool
    @State private var autoPauseOnKeyboard: Bool
    @State private var autoPauseOnBackground: Bool
    @State private var disabledBundleIDsText: String

    @State private var revealKey = false
    @State private var isTesting = false
    @State private var isFetchingModels = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private let languages = [
        "Vietnamese", "English", "Chinese", "Japanese", "Korean",
        "Thai", "Indonesian", "French", "German", "Spanish", "Russian", "Portuguese",
    ]

    init() {
        let s = OmniTranslateConfig.shared.settings
        _enabled = State(initialValue: s.enabled)
        _providerSource = State(initialValue: s.providerSource)
        _baseURL = State(initialValue: s.baseURL)
        _apiKey = State(initialValue: s.apiKey)
        _model = State(initialValue: s.model)
        _visionModel = State(initialValue: s.visionModel)
        _availableModels = State(initialValue: s.availableModels)
        _pathMode = State(initialValue: s.pathMode)
        _timeoutSeconds = State(initialValue: s.timeoutSeconds)

        _temperature = State(initialValue: s.temperature)
        _topP = State(initialValue: s.topP)
        _maxTokens = State(initialValue: s.maxTokens)
        _stripThinkingTags = State(initialValue: s.stripThinkingTags)
        _contextWindowLines = State(initialValue: s.contextWindowLines)

        _promptStyle = State(initialValue: s.promptStyle)
        _customPromptTemplate = State(initialValue: s.customPromptTemplate)
        _customSystemPrompt = State(initialValue: s.customSystemPrompt)
        _defaultTargetLanguage = State(initialValue: s.defaultTargetLanguage)
        _tapBubbleAction = State(initialValue: s.tapBubbleAction)

        _defaultOverlayStyle = State(initialValue: s.defaultOverlayStyle)
        _matchOriginalInkColor = State(initialValue: s.matchOriginalInkColor)
        _overlayCornerRadius = State(initialValue: s.overlayCornerRadius)
        _overlayFontWeight = State(initialValue: s.overlayFontWeight)
        _dualLanguageSubtitle = State(initialValue: s.dualLanguageSubtitle)

        _ocrLanguagesText = State(initialValue: s.ocrPreferredLanguages.joined(separator: ", "))
        _ignorePhrasesText = State(initialValue: s.ignorePhrases.joined(separator: ", "))
        _persistentCacheEnabled = State(initialValue: s.persistentCacheEnabled)
        _typewriterDebounceEnabled = State(initialValue: s.typewriterDebounceEnabled)
        _madThreshold = State(initialValue: s.madThreshold)

        _floatingBubbleEnabled = State(initialValue: s.floatingBubbleEnabled)
        _twoFingerLongPressEnabled = State(initialValue: s.twoFingerLongPressEnabled)
        _threeFingerTapEnabled = State(initialValue: s.threeFingerTapEnabled)
        _statusBarDoubleTapEnabled = State(initialValue: s.statusBarDoubleTapEnabled)
        _shakeEnabled = State(initialValue: s.shakeEnabled)
        _autoPauseOnKeyboard = State(initialValue: s.autoPauseOnKeyboard)
        _autoPauseOnBackground = State(initialValue: s.autoPauseOnBackground)
        _disabledBundleIDsText = State(initialValue: s.disabledBundleIDs.joined(separator: ", "))
    }

    var body: some View {
        Form {
            headerSection
            languageAndPromptSection
            providerAndModelsSection
            aiParametersSection
            visualBlendingSection
            ocrAndCacheSection
            triggersSection
            saveAndAboutSection
        }
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { persistAll() }
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: [.cyan, .teal, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 44, height: 44)
                    Image(systemName: "character.bubble.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("OmniTranslate")
                        .font(.headline)
                    Text("Seamless Game & Screen Translator · v\(Bundle.ot_packageVersion())")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(.vertical, 4)

            Toggle("Enable OmniTranslate", isOn: $enabled)
        }
    }

    private var languageAndPromptSection: some View {
        Section(
            header: Text("Translation & Prompt Customization"),
            footer: Text("In Custom mode, you can use {targetLanguage} and {glossary} placeholders in your prompt template.")
        ) {
            Picker("Target Language", selection: $defaultTargetLanguage) {
                ForEach(languages, id: \.self) { lang in
                    Text(lang).tag(lang)
                }
            }

            Picker("Prompt Style / Tone", selection: $promptStyle) {
                ForEach(OmniTranslatePromptStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                if promptStyle == .custom {
                    Text("Custom Prompt Template")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextEditor(text: $customPromptTemplate)
                        .font(.system(.caption, design: .monospaced))
                        .frame(minHeight: 92)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                }
                Text("Extra Prompt Hint / Context (Optional)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("e.g. Keep RPG skill & item names in English", text: $customSystemPrompt)
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var providerAndModelsSection: some View {
        Section(
            header: Text("AI Provider & Models"),
            footer: Text("Auto uses Custom API if a key is set, else borrows OmniAI (AIGate:5540), or falls back to Google Translate Free if you choose Free mode.")
        ) {
            Picker("Provider Mode", selection: $providerSource) {
                ForEach(OmniTranslateProviderSource.allCases, id: \.self) { src in
                    Text(src.displayName).tag(src)
                }
            }

            if providerSource != .googleFree && providerSource != .aigate {
                Menu("Apply Quick Provider Preset") {
                    Button("OpenAI (gpt-4o-mini)") {
                        applyPreset(url: "https://api.openai.com/v1", model: "gpt-4o-mini", vision: "gpt-4o-mini", path: .auto)
                    }
                    Button("Google Gemini (OpenAI Compat)") {
                        applyPreset(url: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-2.0-flash", vision: "gemini-2.0-flash", path: .auto)
                    }
                    Button("Groq (Llama 3.3 70B)") {
                        applyPreset(url: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile", vision: "", path: .auto)
                    }
                    Button("DeepSeek (deepseek-chat)") {
                        applyPreset(url: "https://api.deepseek.com/v1", model: "deepseek-chat", vision: "", path: .auto)
                    }
                    Button("OpenRouter") {
                        applyPreset(url: "https://openrouter.ai/api/v1", model: "google/gemini-2.0-flash-001", vision: "google/gemini-2.0-flash-001", path: .auto)
                    }
                    Button("Local Ollama (127.0.0.1:11434)") {
                        applyPreset(url: "http://127.0.0.1:11434/v1", model: "qwen2.5:7b", vision: "", path: .auto)
                    }
                }

                TextField("Base URL (e.g. https://api.openai.com/v1)", text: $baseURL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)

                HStack {
                    if revealKey {
                        TextField("API Key (optional for local Ollama)", text: $apiKey)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    } else {
                        SecureField("API Key (optional for local Ollama)", text: $apiKey)
                    }
                    Button {
                        revealKey.toggle()
                    } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Primary Translation Model")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    HStack {
                        TextField("e.g. gpt-4o-mini", text: $model)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        if !availableModels.isEmpty {
                            Menu {
                                ForEach(availableModels, id: \.self) { m in
                                    Button(m) { model = m }
                                }
                            } label: {
                                Image(systemName: "chevron.down.circle")
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Vision Model Override (Optional, for Screenshot AI)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("Leave blank to use Primary Model", text: $visionModel)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }

                Picker("Endpoint Path", selection: $pathMode) {
                    ForEach(OmniTranslatePathMode.allCases, id: \.self) { p in
                        Text(p.displayName).tag(p)
                    }
                }
            }

            HStack {
                if providerSource != .googleFree && providerSource != .aigate {
                    Button {
                        fetchModelsNow()
                    } label: {
                        if isFetchingModels {
                            ProgressView()
                        } else {
                            Text("Fetch Models")
                        }
                    }
                    .disabled(isFetchingModels)
                }

                Spacer()

                Button {
                    testConnectionNow()
                } label: {
                    if isTesting {
                        ProgressView()
                    } else {
                        Text("Test Connection")
                            .fontWeight(.semibold)
                    }
                }
                .disabled(isTesting)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundColor(statusIsError ? .red : .green)
            }
        }
    }

    private var aiParametersSection: some View {
        Section(header: Text("AI Parameters & Context")) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Temperature")
                    Spacer()
                    Text(String(format: "%.2f", temperature))
                        .foregroundColor(.secondary)
                }
                Slider(value: $temperature, in: 0.0 ... 1.2, step: 0.05)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Top-P Nucleus Sampling")
                    Spacer()
                    Text(String(format: "%.2f", topP))
                        .foregroundColor(.secondary)
                }
                Slider(value: $topP, in: 0.1 ... 1.0, step: 0.05)
            }

            Stepper("Max Output Tokens: \(maxTokens)", value: $maxTokens, in: 128 ... 4096, step: 128)
            Stepper("Request Timeout: \(timeoutSeconds)s", value: $timeoutSeconds, in: 10 ... 120, step: 5)
            Stepper("Rolling Dialogue Memory: \(contextWindowLines) lines", value: $contextWindowLines, in: 0 ... 6)
            Toggle("Strip <think> Reasoning Tags", isOn: $stripThinkingTags)
        }
    }

    private var visualBlendingSection: some View {
        Section(
            header: Text("Visual Blending & Overlay"),
            footer: Text("Seamless Blend reconstructs a 4-edge background patch over the original text and matches original glyph ink colors for natural in-game immersion.")
        ) {
            Picker("Overlay Style", selection: $defaultOverlayStyle) {
                ForEach(OmniTranslateOverlayStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            }

            Toggle("Match Original Ink Color (WCAG Boosted)", isOn: $matchOriginalInkColor)
            Toggle("Dual-Language in Subtitle Box", isOn: $dualLanguageSubtitle)

            Picker("Overlay Font Weight", selection: $overlayFontWeight) {
                ForEach(OmniTranslateFontWeight.allCases, id: \.self) { w in
                    Text(w.displayName).tag(w)
                }
            }

            Stepper("Box Corner Radius: \(Int(overlayCornerRadius))pt", value: $overlayCornerRadius, in: 0 ... 14, step: 1)
        }
    }

    private var ocrAndCacheSection: some View {
        Section(header: Text("OCR, Noise Filters & Cache")) {
            VStack(alignment: .leading, spacing: 4) {
                Text("OCR Preferred Languages (BCP-47)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("ja-JP, zh-Hans, ko-KR, en-US", text: $ocrLanguagesText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Ignore Phrases (comma-separated)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("FPS, Ping, Loading..., Skip", text: $ignorePhrasesText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }

            Toggle("Typewriter Dialogue Debounce", isOn: $typewriterDebounceEnabled)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Frame Diff Sensitivity (MAD)")
                    Spacer()
                    Text(String(format: "%.1f", madThreshold))
                        .foregroundColor(.secondary)
                }
                Slider(value: $madThreshold, in: 0.8 ... 6.0, step: 0.2)
            }

            Toggle("Persistent Per-Game Cache (2,000 lines)", isOn: $persistentCacheEnabled)

            Button(role: .destructive) {
                OmniTranslateConfig.shared.bumpCacheClearEpoch()
                statusMessage = "Cleared saved game translation cache."
                statusIsError = false
            } label: {
                Text("Clear Saved Translation Cache")
            }
        }
    }

    private var triggersSection: some View {
        Section(
            header: Text("Triggers, Auto-Pause & App Exclusions"),
            footer: Text("Tip: Long-press the floating bubble for full-screen OCR picker, or double-tap it to toggle Realtime Live mode.")
        ) {
            Picker("Tap Floating Bubble", selection: $tapBubbleAction) {
                ForEach(OmniTranslateBubbleTapAction.allCases, id: \.self) { act in
                    Text(act.displayName).tag(act)
                }
            }

            Toggle("Floating Translate Bubble", isOn: $floatingBubbleEnabled)
            Toggle("2-Finger Long Press", isOn: $twoFingerLongPressEnabled)
            Toggle("3-Finger Double Tap", isOn: $threeFingerTapEnabled)
            Toggle("Status Bar Double Tap", isOn: $statusBarDoubleTapEnabled)
            Toggle("Shake Device", isOn: $shakeEnabled)
            Toggle("Auto-Pause While Typing (Keyboard)", isOn: $autoPauseOnKeyboard)
            Toggle("Auto-Pause in Background", isOn: $autoPauseOnBackground)

            VStack(alignment: .leading, spacing: 6) {
                Text("Disabled Bundle IDs (comma-separated)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextField("com.apple.mobilesafari, ...", text: $disabledBundleIDsText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }
        }
    }

    private var saveAndAboutSection: some View {
        Section {
            Button("Save Settings Now") {
                persistAll()
                statusMessage = "Settings saved."
                statusIsError = false
            }
        }
    }

    private func applyPreset(url: String, model: String, vision: String, path: OmniTranslatePathMode) {
        baseURL = url
        self.model = model
        visionModel = vision
        pathMode = path
        if providerSource == .googleFree || providerSource == .aigate {
            providerSource = .custom
        }
        statusMessage = "Preset applied (\(model)). Enter API Key if required and tap Test."
        statusIsError = false
    }

    private func persistAll() {
        let disabled = disabledBundleIDsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let ocrLangs = ocrLanguagesText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let ignores = ignorePhrasesText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        config.update { s in
            s.enabled = enabled
            s.providerSource = providerSource
            s.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            s.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
            s.visionModel = visionModel.trimmingCharacters(in: .whitespacesAndNewlines)
            s.availableModels = availableModels
            s.pathMode = pathMode
            s.timeoutSeconds = timeoutSeconds
            s.temperature = temperature
            s.topP = topP
            s.maxTokens = maxTokens
            s.stripThinkingTags = stripThinkingTags
            s.contextWindowLines = contextWindowLines
            s.promptStyle = promptStyle
            s.customPromptTemplate = customPromptTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            s.customSystemPrompt = customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
            s.defaultTargetLanguage = defaultTargetLanguage
            s.tapBubbleAction = tapBubbleAction
            s.defaultOverlayStyle = defaultOverlayStyle
            s.matchOriginalInkColor = matchOriginalInkColor
            s.overlayCornerRadius = overlayCornerRadius
            s.overlayFontWeight = overlayFontWeight
            s.dualLanguageSubtitle = dualLanguageSubtitle
            s.ocrPreferredLanguages = ocrLangs.isEmpty ? ["ja-JP", "zh-Hans", "ko-KR", "en-US"] : ocrLangs
            s.ignorePhrases = ignores
            s.persistentCacheEnabled = persistentCacheEnabled
            s.typewriterDebounceEnabled = typewriterDebounceEnabled
            s.madThreshold = madThreshold
            s.floatingBubbleEnabled = floatingBubbleEnabled
            s.twoFingerLongPressEnabled = twoFingerLongPressEnabled
            s.threeFingerTapEnabled = threeFingerTapEnabled
            s.statusBarDoubleTapEnabled = statusBarDoubleTapEnabled
            s.shakeEnabled = shakeEnabled
            s.autoPauseOnKeyboard = autoPauseOnKeyboard
            s.autoPauseOnBackground = autoPauseOnBackground
            s.disabledBundleIDs = disabled
        }
    }

    private func fetchModelsNow() {
        persistAll()
        isFetchingModels = true
        statusMessage = nil
        OmniTranslateClient.fetchModels(settings: config.settings) { result in
            DispatchQueue.main.async {
                isFetchingModels = false
                switch result {
                case let .success(list):
                    availableModels = list
                    if model.isEmpty, let first = list.first {
                        model = first
                    }
                    persistAll()
                    statusMessage = "Loaded \(list.count) model(s)."
                    statusIsError = false
                case let .failure(err):
                    statusMessage = err.localizedDescription
                    statusIsError = true
                }
            }
        }
    }

    private func testConnectionNow() {
        persistAll()
        isTesting = true
        statusMessage = nil
        OmniTranslateClient.testConnection { result in
            isTesting = false
            switch result {
            case let .success(msg):
                statusMessage = msg
                statusIsError = false
            case let .failure(err):
                statusMessage = err.localizedDescription
                statusIsError = true
            }
        }
    }
}
