import SwiftUI

struct OmniTranslatePrefsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var showResetConfirm = false
    @State private var statusBanner: String?

    private let languages = [
        "Vietnamese", "English", "Chinese", "Japanese", "Korean",
        "Thai", "Indonesian", "French", "German", "Spanish", "Russian", "Portuguese",
    ]

    var body: some View {
        let s = config.settings
        let effectiveOCR = s.ocrEngine.isSupportedOnCurrentIOS ? s.ocrEngine : .appleAccurate
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [.cyan, .teal, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 46, height: 46)
                            Image(systemName: "character.bubble.fill")
                                .font(.system(size: 21, weight: .bold))
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("OmniTranslate")
                                    .font(.headline)
                                Text("v\(Bundle.ot_packageVersion())")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.cyan)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.cyan.opacity(0.14))
                                    .cornerRadius(6)
                            }
                            Text("Realtime Game & Screen Translator · \(OmniTranslateSystemCapabilities.iosVersionString)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            statusChip(icon: "iphone", text: OmniTranslateSystemCapabilities.iosVersionString, color: .cyan)
                            statusChip(icon: "cpu", text: s.engineKind.shortName, color: .blue)
                            if s.engineKind == .auto || s.engineKind == .customAIProfile {
                                let fbCount = s.activeProfile?.fallbackModels.count ?? s.fallbackModels.count
                                let modelTxt = s.model.isEmpty ? "No Model" : (fbCount > 0 ? "\(s.model) +\(fbCount)" : s.model)
                                statusChip(icon: "sparkles", text: modelTxt, color: .purple)
                            }
                            statusChip(icon: "globe", text: s.defaultTargetLanguage, color: .teal)
                            statusChip(icon: "viewfinder", text: effectiveOCR.shortName, color: .orange)
                            statusChip(icon: "bubble.left.fill", text: s.floatingBubbleEnabled ? "Bubble ON" : "Bubble OFF", color: s.floatingBubbleEnabled ? .green : .gray)
                        }
                    }
                }
                .padding(.vertical, 4)

                Toggle("Enable OmniTranslate", isOn: binding(\.enabled))
            }

            Section(header: Text("Quick Setup")) {
                Picker("Target Language", selection: binding(\.defaultTargetLanguage)) {
                    ForEach(languages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Picker("Translation Engine", selection: binding(\.engineKind)) {
                    ForEach(OmniTranslateEngineKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                Picker("OCR Engine", selection: compatibleOCREngineBinding) {
                    ForEach(OmniTranslateOCREngine.availableForCurrentIOS, id: \.self) { eng in
                        Text(eng.displayName).tag(eng)
                    }
                }

                Picker("Recognition Pipeline", selection: binding(\.recognitionMode)) {
                    ForEach(OmniTranslateRecognitionMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Picker("Tap Floating Bubble", selection: binding(\.tapBubbleAction)) {
                    ForEach(OmniTranslateBubbleTapAction.allCases, id: \.self) { act in
                        Text(act.displayName).tag(act)
                    }
                }
            }

            Section(
                header: Text("Configuration Modules"),
                footer: Text("All settings apply globally and sync live with the In-App Settings sheet. Customize individual games in Per-App Profiles.")
            ) {
                NavigationLink {
                    PrefsProvidersView()
                } label: {
                    moduleRow(
                        icon: "cpu",
                        color: .blue,
                        title: "Translation Engines & AI Providers",
                        subtitle: providerSummary(s)
                    )
                }

                NavigationLink {
                    PrefsAIAndPromptView()
                } label: {
                    moduleRow(
                        icon: "slider.horizontal.3",
                        color: .purple,
                        title: "AI Parameters, Prompts & Dictionary",
                        subtitle: aiSummary(s)
                    )
                }

                NavigationLink {
                    PrefsOCRSettingsView()
                } label: {
                    moduleRow(
                        icon: "text.viewfinder",
                        color: .orange,
                        title: "OCR Engines, Languages & Filters",
                        subtitle: ocrSummary(s, effectiveOCR: effectiveOCR)
                    )
                }

                NavigationLink {
                    PrefsRealtimePerfView()
                } label: {
                    moduleRow(
                        icon: "speedometer",
                        color: .teal,
                        title: "Realtime Speed, Motion & Cache",
                        subtitle: realtimeSummary(s)
                    )
                }

                NavigationLink {
                    PrefsAppearanceView()
                } label: {
                    moduleRow(
                        icon: "paintbrush.fill",
                        color: .pink,
                        title: "Appearance (Font, Colors, Blur & Layout)",
                        subtitle: appearanceSummary(s)
                    )
                }

                NavigationLink {
                    PrefsPerAppView()
                } label: {
                    moduleRow(
                        icon: "square.stack.3d.up.fill",
                        color: .indigo,
                        title: "Per-App Profiles & Game Rules",
                        subtitle: s.appOverrides.isEmpty ? "No app overrides yet" : "\(s.appOverrides.count) app profile(s) configured"
                    )
                }

                NavigationLink {
                    PrefsTriggersView()
                } label: {
                    moduleRow(
                        icon: "hand.tap.fill",
                        color: .green,
                        title: "Triggers, Auto-Pause & Disabled Apps",
                        subtitle: triggerSummary(s)
                    )
                }
            }

            Section(
                header: Text("System & iOS Compatibility"),
                footer: Text(OmniTranslateSystemCapabilities.iosCompatibilityNote)
            ) {
                HStack {
                    Text("Detected System")
                    Spacer()
                    Text(OmniTranslateSystemCapabilities.iosVersionString)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Apple Vision Engine")
                    Spacer()
                    Text(OmniTranslateSystemCapabilities.visionRevisionLabel)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Available OCR Engines")
                    Spacer()
                    Text("\(OmniTranslateOCREngine.availableForCurrentIOS.count) compatible")
                        .foregroundColor(.green)
                }
            }

            Section(header: Text("Reset")) {
                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("Reset Settings to Defaults", systemImage: "arrow.counterclockwise")
                }

                if let statusBanner {
                    Text(statusBanner)
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            config.reload()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            config.reload()
        }
        .confirmationDialog("Reset OmniTranslate Settings?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Reset Options (Keep AI Profiles)") {
                config.resetAllToDefaults(keepProfiles: true)
                statusBanner = "Reset options to defaults while keeping your AI provider profiles."
            }
            Button("Factory Reset Everything", role: .destructive) {
                config.resetAllToDefaults(keepProfiles: false)
                statusBanner = "All settings and provider profiles restored to factory defaults."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose whether to keep your saved API provider profiles or reset everything to factory defaults.")
        }
    }

    private var compatibleOCREngineBinding: Binding<OmniTranslateOCREngine> {
        Binding(
            get: {
                let raw = config.settings.ocrEngine
                return raw.isSupportedOnCurrentIOS ? raw : .appleAccurate
            },
            set: { newEng in
                config.update { $0.ocrEngine = newEng }
            }
        )
    }

    private func statusChip(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.13))
        .cornerRadius(7)
    }

    private func moduleRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.16))
                    .frame(width: 32, height: 32)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    private func providerSummary(_ s: OmniTranslateSettings) -> String {
        let engine = s.engineKind.shortName
        if s.engineKind == .auto || s.engineKind == .customAIProfile {
            let profName = s.activeProfile?.name ?? "Default"
            let modelName = s.model.isEmpty ? "unset" : s.model
            let fbCount = s.activeProfile?.fallbackModels.count ?? s.fallbackModels.count
            let fbTag = fbCount > 0 ? " +\(fbCount) backup" : ""
            return "\(engine) · \(profName) (\(modelName)\(fbTag))"
        }
        return "\(engine) · Fallback: \(s.fallbackEngine.displayName)"
    }

    private func aiSummary(_ s: OmniTranslateSettings) -> String {
        let temp = String(format: "%.2f", s.temperature)
        let think = s.thinkingEnabled ? "Think:\(s.thinkingEffort.displayName)" : "NoThink"
        return "\(s.promptStyle.displayName) · T:\(temp) · \(think) · \(s.globalGlossary.count) terms"
    }

    private func ocrSummary(_ s: OmniTranslateSettings, effectiveOCR: OmniTranslateOCREngine) -> String {
        "\(effectiveOCR.shortName) · Min \(String(format: "%.1f%%", s.minTextHeightPercent)) · Clarity \(Int(round(s.minOCRConfidence * 100)))%"
    }

    private func realtimeSummary(_ s: OmniTranslateSettings) -> String {
        let iv = String(format: "%.2fs", s.defaultScanIntervalSeconds)
        let cache = s.persistentCacheEnabled ? "Disk Cache ON" : "RAM Cache"
        return "\(iv) scan · \(s.instantClearOnChange ? "Instant Clear" : "Wait") · \(cache)"
    }

    private func appearanceSummary(_ s: OmniTranslateSettings) -> String {
        let sizeText = s.fontSizeMode == .fixed ? "\(Int(s.fixedFontSize))pt" : "Auto"
        return "\(s.defaultOverlayStyle.shortHUDTitle) · \(s.fontFamily.displayName) (\(sizeText)) · Bg \(Int(s.bgOpacity * 100))%"
    }

    private func triggerSummary(_ s: OmniTranslateSettings) -> String {
        var parts: [String] = []
        if s.floatingBubbleEnabled { parts.append("Bubble") }
        if s.twoFingerLongPressEnabled { parts.append("2F Hold") }
        if s.threeFingerTapEnabled { parts.append("3F Tap") }
        if s.statusBarDoubleTapEnabled { parts.append("StatusBar") }
        if s.shakeEnabled { parts.append("Shake") }
        let triggers = parts.isEmpty ? "None" : parts.joined(separator: ", ")
        return "\(triggers) · \(s.disabledBundleIDs.count) disabled"
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { newVal in
                config.update { $0[keyPath: keyPath] = newVal }
            }
        )
    }
}

// MARK: - OCR Engines, Languages & Detection Filters Subview

struct PrefsOCRSettingsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var ocrLangsText: String = ""
    @State private var ignorePhrasesText: String = ""

    @State private var googleVisKey: String = ""
    @State private var azureEndpoint: String = ""
    @State private var azureKey: String = ""
    @State private var ocrSpaceKey: String = ""
    @State private var baiduKey: String = ""
    @State private var baiduSecret: String = ""
    @State private var youdaoKey: String = ""
    @State private var youdaoSecret: String = ""
    @State private var isTestingOCR: Bool = false
    @State private var ocrTestResult: String?

    var body: some View {
        let s = config.settings
        let effectiveOCR = s.ocrEngine.isSupportedOnCurrentIOS ? s.ocrEngine : .appleAccurate
        Form {
            Section(
                header: Text("OCR Engine (\(OmniTranslateSystemCapabilities.iosVersionString))"),
                footer: Text(OmniTranslateSystemCapabilities.iosCompatibilityNote)
            ) {
                Picker("Active OCR Engine", selection: compatibleOCREngineBinding) {
                    ForEach(OmniTranslateOCREngine.availableForCurrentIOS, id: \.self) { eng in
                        Text(eng.displayName).tag(eng)
                    }
                }

                if effectiveOCR == .googleCloudVision {
                    SecureField("Google Cloud Vision API Key", text: $googleVisKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                } else if effectiveOCR == .azureVision {
                    TextField("Azure Endpoint (https://xxx.cognitiveservices.azure.com)", text: $azureEndpoint)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                    SecureField("Azure Vision Subscription Key", text: $azureKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                } else if effectiveOCR == .ocrSpace {
                    TextField("OCR.space API Key (default: helloworld)", text: $ocrSpaceKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                    Picker("OCR.space Engine", selection: binding(\.ocrSpaceEngine)) {
                        Text("Engine 2 (Best for Games / Scene Text)").tag(2)
                        Text("Engine 1 (Fast Standard)").tag(1)
                        Text("Engine 3 (Multilingual)").tag(3)
                        Text("Engine 5 (Dense Docs)").tag(5)
                    }
                } else if effectiveOCR == .baiduOCR {
                    TextField("Baidu OCR API Key", text: $baiduKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                    SecureField("Baidu OCR Secret Key", text: $baiduSecret)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                } else if effectiveOCR == .youdaoOCR {
                    TextField("Youdao OCR AppKey (blank uses Translate AppKey)", text: $youdaoKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                    SecureField("Youdao OCR AppSecret", text: $youdaoSecret)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                }

                Button {
                    saveTextFields()
                    runOCRTest()
                } label: {
                    HStack {
                        Label(isTestingOCR ? "Testing OCR..." : "Test Active OCR Engine", systemImage: "viewfinder.circle.fill")
                        Spacer()
                        if isTestingOCR { ProgressView() }
                    }
                }
                .disabled(isTestingOCR)

                if let ocrTestResult {
                    Text(ocrTestResult)
                        .font(.caption)
                        .foregroundColor(ocrTestResult.hasPrefix("Error") ? .red : .green)
                }
            }

            Section(
                header: Text("Languages & Noise Filters"),
                footer: Text("Ignored phrases and pure numbers/counters (FPS, Ping, HP) are skipped before sending to AI to save tokens and keep the HUD clean.")
            ) {
                if OmniTranslateSystemCapabilities.isIOS16OrLater {
                    Toggle("Auto-Detect OCR Language (iOS 16+)", isOn: binding(\.ocrAutoDetectLanguage))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("OCR Preferred Languages (BCP-47)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("ja-JP, zh-Hans, ko-KR, en-US", text: $ocrLangsText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveTextFields() }
                }

                Toggle("Ignore Pure Numbers / FPS / HP", isOn: binding(\.ignorePureNumbers))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ignore Phrases (comma-separated)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("FPS, Ping, Loading..., Skip", text: $ignorePhrasesText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveTextFields() }
                }
            }

            Section(
                header: Text("OCR Size & Clarity Thresholds (%)"),
                footer: Text("Filter out tiny HUD clutter below Min Height %, oversized titles above Max Height %, or blurry noise below Min Clarity %.")
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Min Text Height (% of screen)")
                        Spacer()
                        Text(String(format: "%.1f%%", s.minTextHeightPercent))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.minTextHeightPercent), in: 0.0 ... 8.0, step: 0.1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    let maxVal = s.maxTextHeightPercent >= 35.0 ? 35.0 : s.maxTextHeightPercent
                    HStack {
                        Text("Max Text Height (% of screen)")
                        Spacer()
                        Text(maxVal >= 34.8 ? "Unlimited" : String(format: "%.1f%%", maxVal))
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { config.settings.maxTextHeightPercent >= 35.0 ? 35.0 : max(2.0, config.settings.maxTextHeightPercent) },
                            set: { newVal in
                                config.update { $0.maxTextHeightPercent = newVal >= 34.8 ? 100.0 : newVal }
                            }
                        ),
                        in: 2.0 ... 35.0,
                        step: 0.2
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Min OCR Clarity Confidence")
                        Spacer()
                        Text("\(Int(round(s.minOCRConfidence * 100)))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.minOCRConfidence), in: 0.0 ... 0.95, step: 0.05)
                }
            }
        }
        .navigationTitle("OCR & Filters")
        .onAppear {
            ocrLangsText = config.settings.ocrPreferredLanguages.joined(separator: ", ")
            ignorePhrasesText = config.settings.ignorePhrases.joined(separator: ", ")
            googleVisKey = config.settings.googleVisionAPIKey
            azureEndpoint = config.settings.azureVisionEndpoint
            azureKey = config.settings.azureVisionAPIKey
            ocrSpaceKey = config.settings.ocrSpaceAPIKey
            baiduKey = config.settings.baiduOCRAPIKey
            baiduSecret = config.settings.baiduOCRSecretKey
            youdaoKey = config.settings.youdaoOCRAppKey
            youdaoSecret = config.settings.youdaoOCRAppSecret
        }
        .onDisappear { saveTextFields() }
    }

    private var compatibleOCREngineBinding: Binding<OmniTranslateOCREngine> {
        Binding(
            get: {
                let raw = config.settings.ocrEngine
                return raw.isSupportedOnCurrentIOS ? raw : .appleAccurate
            },
            set: { newEng in
                config.update { $0.ocrEngine = newEng }
            }
        )
    }

    private func runOCRTest() {
        isTestingOCR = true
        ocrTestResult = nil
        let targetEng = config.settings.ocrEngine.isSupportedOnCurrentIOS ? config.settings.ocrEngine : .appleAccurate
        OmniTranslateClient.testOCREngine(engine: targetEng, settings: config.settings) { res in
            DispatchQueue.main.async {
                isTestingOCR = false
                switch res {
                case let .success(msg):
                    ocrTestResult = msg
                case let .failure(err):
                    ocrTestResult = "Error: \(err.localizedDescription)"
                }
            }
        }
    }

    private func saveTextFields() {
        let langs = ocrLangsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let ignores = ignorePhrasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        config.update { s in
            s.ocrPreferredLanguages = langs.isEmpty ? ["ja-JP", "zh-Hans", "ko-KR", "en-US"] : langs
            s.ignorePhrases = ignores
            s.googleVisionAPIKey = googleVisKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.azureVisionEndpoint = azureEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            s.azureVisionAPIKey = azureKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let spaceK = ocrSpaceKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.ocrSpaceAPIKey = spaceK.isEmpty ? "helloworld" : spaceK
            s.baiduOCRAPIKey = baiduKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.baiduOCRSecretKey = baiduSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            s.youdaoOCRAppKey = youdaoKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.youdaoOCRAppSecret = youdaoSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}

// MARK: - Realtime Speed, Scene Detection & Cache Subview

struct PrefsRealtimePerfView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var cacheNotice: String?

    var body: some View {
        let s = config.settings
        Form {
            Section(
                header: Text("Scan Speed & Interaction"),
                footer: Text("Lower scan intervals react faster in action games; Eco mode saves battery during reading or VN dialogue.")
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Default Scan Interval")
                        Spacer()
                        Text(String(format: "%.2fs", s.defaultScanIntervalSeconds))
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.defaultScanIntervalSeconds), in: 0.45 ... 3.5, step: 0.05)
                    HStack(spacing: 8) {
                        speedPresetButton("Fast 0.55s", value: 0.55, current: s.defaultScanIntervalSeconds)
                        speedPresetButton("Balanced 1.0s", value: 1.0, current: s.defaultScanIntervalSeconds)
                        speedPresetButton("Eco 2.0s", value: 2.0, current: s.defaultScanIntervalSeconds)
                    }
                }

                Toggle("Pass-Through Touches to Game", isOn: binding(\.defaultPassThroughTouches))
            }

            Section(
                header: Text("Scene Change & Stabilization"),
                footer: Text("Instant Clear removes stale overlays immediately when screen pixels change by at least the Scene-Cut Threshold.")
            ) {
                Toggle("Typewriter Dialogue Debounce", isOn: binding(\.typewriterDebounceEnabled))
                Toggle("Instant Clear When Text Changes", isOn: binding(\.instantClearOnChange))

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Scene-Cut Clear Sensitivity")
                        Spacer()
                        Text(String(format: "%.1f", s.sceneCutClearThreshold))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.sceneCutClearThreshold), in: 2.2 ... 18.0, step: 0.4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("OCR Re-Scan Pixel Diff (MAD)")
                        Spacer()
                        Text(String(format: "%.1f", s.madThreshold))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.madThreshold), in: 0.5 ... 6.0, step: 0.2)
                }
            }

            Section(header: Text("Translation Memory Cache")) {
                Toggle("Persistent Per-Game Cache (2,000 lines)", isOn: binding(\.persistentCacheEnabled))

                Button(role: .destructive) {
                    config.bumpCacheClearEpoch()
                    cacheNotice = "Cleared all saved per-game translation caches."
                } label: {
                    Text("Clear Saved Translation Cache")
                }

                if let cacheNotice {
                    Text(cacheNotice)
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        }
        .navigationTitle("Realtime & Cache")
    }

    private func speedPresetButton(_ label: String, value: Double, current: Double) -> some View {
        let isSelected = abs(current - value) < 0.04
        return Button {
            config.update { $0.defaultScanIntervalSeconds = value }
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(isSelected ? .white : .teal)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.teal : Color.teal.opacity(0.12))
                .cornerRadius(8)
        }
        .buttonStyle(.borderless)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}

// MARK: - Triggers, Auto-Pause & Exclusions Subview

struct PrefsTriggersView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var disabledBundlesText: String = ""
    @State private var showAppPicker = false

    var body: some View {
        Form {
            Section(
                header: Text("Activation Triggers"),
                footer: Text("Tap the floating bubble to run the selected action (default: toggle Auto/Realtime Translate), or press & hold the bubble for the quick menu. Screen gestures are off by default to avoid accidental triggers during gameplay.")
            ) {
                Picker("Tap Floating Bubble", selection: binding(\.tapBubbleAction)) {
                    ForEach(OmniTranslateBubbleTapAction.allCases, id: \.self) { act in
                        Text(act.displayName).tag(act)
                    }
                }
                Toggle("Floating Translate Bubble", isOn: binding(\.floatingBubbleEnabled))
                Toggle("2-Finger Long Press", isOn: binding(\.twoFingerLongPressEnabled))
                Toggle("3-Finger Double Tap", isOn: binding(\.threeFingerTapEnabled))
                Toggle("Status Bar Double Tap (Visible Bar Only)", isOn: binding(\.statusBarDoubleTapEnabled))
                Toggle("Shake Device", isOn: binding(\.shakeEnabled))
            }

            Section(header: Text("Smart Auto-Pause")) {
                Toggle("Auto-Pause While Keyboard Is Open", isOn: binding(\.autoPauseOnKeyboard))
                Toggle("Auto-Pause When App Goes Background", isOn: binding(\.autoPauseOnBackground))
            }

            Section(
                header: Text("Disabled Apps (Never Inject Bubble/Gestures)"),
                footer: Text("Pick apps from your device or enter bundle IDs separated by commas.")
            ) {
                Button {
                    showAppPicker = true
                } label: {
                    Label("Browse Installed Apps to Disable", systemImage: "plus.app.fill")
                }

                ForEach(config.settings.disabledBundleIDs, id: \.self) { bid in
                    HStack {
                        Text(bid)
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            removeDisabledApp(bid)
                        } label: {
                            Image(systemName: "minus.circle.fill")
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }

                TextField("Or type bundle IDs: com.apple.mobilesafari, ...", text: $disabledBundlesText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveDisabledBundles() }
            }
        }
        .navigationTitle("Triggers & Exclusions")
        .onAppear {
            disabledBundlesText = config.settings.disabledBundleIDs.joined(separator: ", ")
        }
        .onDisappear { saveDisabledBundles() }
        .sheet(isPresented: $showAppPicker) {
            AddAppOverrideSheet { bundleID, _ in
                addDisabledApp(bundleID)
            }
        }
    }

    private func addDisabledApp(_ bundleID: String) {
        let bid = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bid.isEmpty else { return }
        config.update { s in
            if !s.disabledBundleIDs.contains(where: { $0.caseInsensitiveCompare(bid) == .orderedSame }) {
                s.disabledBundleIDs.append(bid)
            }
        }
        disabledBundlesText = config.settings.disabledBundleIDs.joined(separator: ", ")
    }

    private func removeDisabledApp(_ bundleID: String) {
        config.update { s in
            s.disabledBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        }
        disabledBundlesText = config.settings.disabledBundleIDs.joined(separator: ", ")
    }

    private func saveDisabledBundles() {
        let items = disabledBundlesText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        config.update { s in
            s.disabledBundleIDs = items
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}
