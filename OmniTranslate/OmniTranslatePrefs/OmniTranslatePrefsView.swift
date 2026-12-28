import SwiftUI

struct OmniTranslatePrefsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @ObservedObject private var offline = OfflineTranslationManager.shared
    @State private var showResetConfirm = false
    @State private var showRespringConfirm = false
    @State private var isRespringing = false
    @State private var statusBanner: String?
    @State private var respringError: String?

    var body: some View {
        let s = config.settings
        let effectiveOCR = s.ocrEngine.isSupportedOnCurrentIOS ? s.ocrEngine : .appleAccurate
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(LinearGradient(colors: [.cyan, .teal, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 48, height: 48)
                                .shadow(color: .cyan.opacity(0.28), radius: 6, x: 0, y: 3)
                            Image(systemName: "character.bubble.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text("OmniTranslate")
                                    .font(.title3.weight(.bold))
                                Text("v\(Bundle.ot_packageVersion())")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.cyan)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.cyan.opacity(0.14))
                                    .clipShape(Capsule())
                            }
                            Text("Realtime Game & Screen Translator · \(OmniTranslateSystemCapabilities.iosVersionString)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if s.engineKind == .auto || s.engineKind == .customAIProfile {
                                let profName = s.activeProfile?.name ?? s.engineKind.shortName
                                let modelTxt = s.model.isEmpty ? "No Model" : s.model
                                let profURL = s.activeProfile?.baseURL ?? ""
                                let isLocal = profURL.contains("127.0.0.1") || profURL.contains("localhost")
                                let missingKey = (s.activeProfile?.apiKey ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocal
                                statusChip(icon: "sparkles", text: "\(profName) · \(modelTxt)", color: .blue)
                                if missingKey {
                                    statusChip(icon: "key.slash.fill", text: "Missing API Key", color: .orange)
                                }
                            } else {
                                statusChip(icon: "cpu", text: s.engineKind.shortName, color: .blue)
                            }
                            statusChip(icon: "globe", text: "→ \(s.defaultTargetLanguage)", color: .teal)
                            statusChip(icon: "viewfinder", text: effectiveOCR.shortName, color: .orange)
                            statusChip(
                                icon: "speedometer",
                                text: "\((s.defaultLayoutModeRaw == "subtitle" || s.defaultLayoutModeRaw == "subtitle_dock") ? "Sub" : "Tight") · \(String(format: "%.2gs", s.defaultScanIntervalSeconds))",
                                color: .purple
                            )
                            statusChip(
                                icon: offline.isNetworkAvailable ? "internaldrive.fill" : "wifi.slash",
                                text: offline.downloadedPacks.isEmpty
                                    ? (offline.isNetworkAvailable ? "Online" : "Offline")
                                    : "\(offline.downloadedPacks.count) Offline",
                                color: offline.downloadedPacks.isEmpty
                                    ? (offline.isNetworkAvailable ? .green : .orange)
                                    : .mint
                            )
                        }
                    }
                }
                .padding(.vertical, 4)

                Toggle("Enable OmniTranslate", isOn: binding(\.enabled))
            }

            Section(
                header: Text("Quick Setup & Presets"),
                footer: Text("Apply a curated preset tuned for fast action games, story/visual novels, or seamless background blending.")
            ) {
                Picker("Target Language", selection: binding(\.defaultTargetLanguage)) {
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                HStack(spacing: 8) {
                    presetCard(
                        icon: "bolt.fill",
                        title: "Action Fast",
                        subtitle: "0.55s · Dark",
                        color: .orange,
                        isSelected: s.defaultScanIntervalSeconds <= 0.6 && s.defaultOverlayStyle == .darkGlass
                    ) {
                        config.update {
                            $0.defaultScanIntervalSeconds = 0.55
                            $0.instantClearOnChange = true
                            $0.typewriterDebounceEnabled = false
                            $0.defaultOverlayStyle = .darkGlass
                            $0.defaultLayoutModeRaw = "tight"
                        }
                        statusBanner = "Applied Action Fast preset (0.55s scan, Dark Glass)."
                    }

                    presetCard(
                        icon: "book.fill",
                        title: "Visual Novel",
                        subtitle: "1.0s · Sub Box",
                        color: .purple,
                        isSelected: s.defaultLayoutModeRaw == "subtitle" && s.typewriterDebounceEnabled
                    ) {
                        config.update {
                            $0.defaultScanIntervalSeconds = 1.0
                            $0.typewriterDebounceEnabled = true
                            $0.dualLanguageSubtitle = true
                            $0.promptStyle = .naturalRPG
                            $0.defaultLayoutModeRaw = "subtitle"
                        }
                        statusBanner = "Applied Visual Novel preset (Subtitle Box, Typewriter Debounce)."
                    }

                    presetCard(
                        icon: "wand.and.stars",
                        title: "Seamless AI",
                        subtitle: "Inpaint · Blend",
                        color: .cyan,
                        isSelected: s.defaultOverlayStyle == .seamlessInpaint && s.textColorMode == .autoOriginalInk
                    ) {
                        config.update {
                            $0.defaultOverlayStyle = .seamlessInpaint
                            $0.textColorMode = .autoOriginalInk
                            $0.matchOriginalInkColor = true
                            $0.persistentCacheEnabled = true
                            $0.defaultLayoutModeRaw = "tight"
                        }
                        statusBanner = "Applied Seamless AI preset (Inpaint blend + Auto Original Ink)."
                    }
                }
                .padding(.vertical, 3)
            }

            Section(
                header: Text("Translation & Recognition"),
                footer: Text("Changes sync automatically with the In-App Settings sheet and OCR Menu.")
            ) {
                NavigationLink {
                    PrefsProvidersView()
                } label: {
                    moduleRow(
                        icon: "cpu",
                        color: .blue,
                        title: "AI Providers & Engines",
                        subtitle: providerSummary(s)
                    )
                }

                NavigationLink {
                    PrefsAIAndPromptView()
                } label: {
                    moduleRow(
                        icon: "globe",
                        color: .purple,
                        title: "Language, Prompts & Dictionary",
                        subtitle: aiSummary(s)
                    )
                }

                NavigationLink {
                    PrefsOfflinePacksView()
                } label: {
                    moduleRow(
                        icon: "arrow.down.circle.fill",
                        color: .mint,
                        title: "Offline Language Packs",
                        subtitle: offlineSummary()
                    )
                }

                NavigationLink {
                    PrefsOCRSettingsView()
                } label: {
                    moduleRow(
                        icon: "text.viewfinder",
                        color: .orange,
                        title: "OCR Engine & Text Filters",
                        subtitle: ocrSummary(s, effectiveOCR: effectiveOCR)
                    )
                }
            }

            Section(header: Text("Display, Realtime & Controls")) {
                NavigationLink {
                    PrefsAppearanceView()
                } label: {
                    moduleRow(
                        icon: "paintbrush.fill",
                        color: .pink,
                        title: "Appearance & Layout",
                        subtitle: appearanceSummary(s)
                    )
                }

                NavigationLink {
                    PrefsRealtimePerfView()
                } label: {
                    moduleRow(
                        icon: "speedometer",
                        color: .teal,
                        title: "Realtime Speed & Cache",
                        subtitle: realtimeSummary(s)
                    )
                }

                NavigationLink {
                    PrefsTriggersView()
                } label: {
                    moduleRow(
                        icon: "hand.tap.fill",
                        color: .green,
                        title: "Triggers & Disabled Apps",
                        subtitle: triggerSummary(s)
                    )
                }
            }

            Section(
                header: Text("Per-App Profiles"),
                footer: Text("Override language, AI model, OCR, or layout for specific games without changing global defaults.")
            ) {
                NavigationLink {
                    PrefsPerAppView()
                } label: {
                    moduleRow(
                        icon: "square.stack.3d.up.fill",
                        color: .indigo,
                        title: "Per-App Game Profiles",
                        subtitle: s.appOverrides.isEmpty ? "No custom game profiles yet" : "\(s.appOverrides.count) app profile(s) configured"
                    )
                }
            }

            Section(
                header: Text("System, Sync & Respring"),
                footer: Text("Most settings (AI engines, OCR, Appearance, Floating Bubble, Triggers) apply live when switching back to apps. Use Respring after changing Disabled Apps or if an active app retains a stale overlay.")
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.horizontal.circle.fill")
                            .foregroundColor(.green)
                        Text("Live Sync:")
                            .font(.caption.weight(.semibold))
                        Text("Engines, Language, OCR, Appearance, Bubble & Gestures")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                            .foregroundColor(.orange)
                        Text("App Restart / Respring:")
                            .font(.caption.weight(.semibold))
                        Text("Disabled Apps on open apps, or stuck overlays")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 2)

                DisclosureGroup {
                    HStack {
                        Text("System")
                        Spacer()
                        Text(OmniTranslateSystemCapabilities.iosVersionString)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("Apple Vision")
                        Spacer()
                        Text(OmniTranslateSystemCapabilities.visionRevisionLabel)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("OCR Engines")
                        Spacer()
                        Text("\(OmniTranslateOCREngine.availableForCurrentIOS.count) compatible")
                            .foregroundColor(.green)
                    }
                    Text(OmniTranslateSystemCapabilities.iosCompatibilityNote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                } label: {
                    Label("System Compatibility (\(OmniTranslateSystemCapabilities.iosVersionString))", systemImage: "info.circle")
                        .font(.subheadline)
                }

                Button {
                    config.bumpCacheClearEpoch()
                    offline.clearMemoryCache()
                    statusBanner = "Cleared all cached translations across active apps."
                } label: {
                    Label("Clear All Cached Translations", systemImage: "trash")
                }

                Button {
                    showRespringConfirm = true
                } label: {
                    HStack {
                        Label(isRespringing ? "Respringing..." : "Respring Device", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundColor(.orange)
                        Spacer()
                        if isRespringing {
                            ProgressView()
                        } else {
                            Text("Reload SpringBoard")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .disabled(isRespringing)

                if let respringError {
                    Text(respringError)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                Button(role: .destructive) {
                    showResetConfirm = true
                } label: {
                    Label("Reset Settings to Defaults", systemImage: "arrow.counterclockwise")
                }

                if let statusBanner {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showRespringConfirm = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Respring")
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .disabled(isRespringing)
            }
        }
        .onAppear {
            config.reload()
            offline.reloadAll()
            offline.resumeWaitingDownloadsIfOnline()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            config.reload()
            offline.reloadAll()
            offline.resumeWaitingDownloadsIfOnline()
        }
        .confirmationDialog("Respring Device?", isPresented: $showRespringConfirm, titleVisibility: .visible) {
            Button("Respring Now", role: .destructive) {
                triggerRespring()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restarts SpringBoard so all running apps and preferences reload cleanly.")
        }
        .confirmationDialog("Reset OmniTranslate Settings?", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("Reset Options (Keep AI Profiles)") {
                config.resetAllToDefaults(keepProfiles: true)
                statusBanner = "Reset options to defaults. Reopen active apps or Respring if overlays stay open."
            }
            Button("Factory Reset Everything", role: .destructive) {
                config.resetAllToDefaults(keepProfiles: false)
                statusBanner = "All settings restored to defaults. Respring recommended if active apps remain open."
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose whether to keep your saved API provider profiles or reset everything to factory defaults.")
        }
    }

    private func triggerRespring() {
        isRespringing = true
        respringError = nil
        config.flushGlobalSync()
        DispatchQueue.global(qos: .userInitiated).async {
            let err = Bundle.ot_performRespring()
            DispatchQueue.main.async {
                isRespringing = false
                if let err, !err.isEmpty {
                    respringError = err
                }
            }
        }
    }

    private func presetCard(
        icon: String,
        title: String,
        subtitle: String,
        color: Color,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(isSelected ? .white : color)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(isSelected ? .white : .primary)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(isSelected ? .white.opacity(0.86) : .secondary)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? color : color.opacity(0.11))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(color.opacity(isSelected ? 0.9 : 0.25), lineWidth: 0.8)
            )
        }
        .buttonStyle(.borderless)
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
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(color.opacity(0.12))
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(color.opacity(0.24), lineWidth: 0.6)
        )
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

    private func offlineSummary() -> String {
        let packCount = offline.downloadedPacks.count
        let memCount = offline.cachedMemoryCount
        if packCount == 0 && memCount == 0 {
            return "Download English/Vietnamese & game packs"
        }
        return "\(packCount) pack(s) · \(memCount) cached phrases"
    }

    private func aiSummary(_ s: OmniTranslateSettings) -> String {
        let temp = String(format: "%.2f", s.temperature)
        let think = s.thinkingEnabled ? "Think:\(s.thinkingEffort.displayName)" : "NoThink"
        return "\(s.defaultTargetLanguage) · \(s.promptStyle.displayName) · T:\(temp) · \(think) · \(s.globalGlossary.count) terms"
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

                Picker("Recognition Pipeline", selection: binding(\.recognitionMode)) {
                    ForEach(OmniTranslateRecognitionMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                if effectiveOCR == .googleCloudVision {
                    SecureField("Google Cloud Vision API Key (AIza...)", text: $googleVisKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: googleVisKey) { _ in saveTextFields() }
                } else if effectiveOCR == .azureVision {
                    TextField("Azure Endpoint (e.g. https://xxx.cognitiveservices.azure.com)", text: $azureEndpoint)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .keyboardType(.URL)
                        .onSubmit { saveTextFields() }
                        .onChange(of: azureEndpoint) { _ in saveTextFields() }
                    SecureField("Azure Vision Subscription Key", text: $azureKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: azureKey) { _ in saveTextFields() }
                } else if effectiveOCR == .ocrSpace {
                    TextField("API Key (leave blank for default: helloworld)", text: $ocrSpaceKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: ocrSpaceKey) { _ in saveTextFields() }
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
                        .onChange(of: baiduKey) { _ in saveTextFields() }
                    SecureField("Baidu OCR Secret Key", text: $baiduSecret)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: baiduSecret) { _ in saveTextFields() }
                } else if effectiveOCR == .youdaoOCR {
                    TextField("Youdao OCR AppKey (optional if Translate AppKey set)", text: $youdaoKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: youdaoKey) { _ in saveTextFields() }
                    SecureField("Youdao OCR AppSecret", text: $youdaoSecret)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .onSubmit { saveTextFields() }
                        .onChange(of: youdaoSecret) { _ in saveTextFields() }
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
                    TextField("e.g. ja-JP, zh-Hans, ko-KR, en-US", text: $ocrLangsText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveTextFields() }
                        .onChange(of: ocrLangsText) { _ in saveTextFields() }
                }

                Toggle("Ignore Pure Numbers / FPS / HP", isOn: binding(\.ignorePureNumbers))

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ignore Phrases (comma-separated)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("e.g. FPS, Ping, ms, Loading...", text: $ignorePhrasesText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveTextFields() }
                        .onChange(of: ignorePhrasesText) { _ in saveTextFields() }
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveTextFields()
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
        let langsRaw = ocrLangsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let finalLangs = langsRaw.isEmpty ? ["ja-JP", "zh-Hans", "ko-KR", "en-US"] : langsRaw
        let ignores = ignorePhrasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let gKey = googleVisKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let azEnd = azureEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let azKey = azureKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let spaceK = ocrSpaceKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalSpaceK = spaceK.isEmpty ? "helloworld" : spaceK
        let bKey = baiduKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let bSec = baiduSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let yKey = youdaoKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let ySec = youdaoSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        let cur = config.settings
        guard cur.ocrPreferredLanguages != finalLangs
            || cur.ignorePhrases != ignores
            || cur.googleVisionAPIKey != gKey
            || cur.azureVisionEndpoint != azEnd
            || cur.azureVisionAPIKey != azKey
            || cur.ocrSpaceAPIKey != finalSpaceK
            || cur.baiduOCRAPIKey != bKey
            || cur.baiduOCRSecretKey != bSec
            || cur.youdaoOCRAppKey != yKey
            || cur.youdaoOCRAppSecret != ySec
        else { return }

        config.update { s in
            s.ocrPreferredLanguages = finalLangs
            s.ignorePhrases = ignores
            s.googleVisionAPIKey = gKey
            s.azureVisionEndpoint = azEnd
            s.azureVisionAPIKey = azKey
            s.ocrSpaceAPIKey = finalSpaceK
            s.baiduOCRAPIKey = bKey
            s.baiduOCRSecretKey = bSec
            s.youdaoOCRAppKey = yKey
            s.youdaoOCRAppSecret = ySec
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
    @State private var newBundleIDInput: String = ""
    @State private var showAppPicker = false
    @State private var exclusionNotice: String?

    var body: some View {
        Form {
            Section(
                header: Text("Activation Triggers"),
                footer: Text("Changes apply live when switching back to apps. Tap the floating bubble to run the selected action (default: toggle Auto/Realtime Translate), or press & hold for the quick menu. Screen gestures are off by default to avoid accidental triggers.")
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
                footer: Text("Changes take effect on next app launch. If a disabled/re-enabled app is already running, reopen it or Respring.")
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

                HStack(spacing: 8) {
                    TextField("e.g. com.apple.mobilesafari, com.miHoYo.GenshinImpact", text: $newBundleIDInput)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addBundleIDsFromInput() }

                    Button("Add") {
                        addBundleIDsFromInput()
                    }
                    .disabled(newBundleIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let exclusionNotice {
                    Text(exclusionNotice)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .navigationTitle("Triggers & Exclusions")
        .onDisappear { addBundleIDsFromInput() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            addBundleIDsFromInput()
        }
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
        exclusionNotice = "Added \(bid). Reopen the app or Respring if it is already running."
    }

    private func removeDisabledApp(_ bundleID: String) {
        config.update { s in
            s.disabledBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
        }
        exclusionNotice = "Removed \(bundleID). Reopen the app or Respring if it is already running."
    }

    private func addBundleIDsFromInput() {
        let items = newBundleIDInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !items.isEmpty else { return }
        config.update { s in
            for bid in items {
                if !s.disabledBundleIDs.contains(where: { $0.caseInsensitiveCompare(bid) == .orderedSame }) {
                    s.disabledBundleIDs.append(bid)
                }
            }
        }
        newBundleIDInput = ""
        exclusionNotice = "Updated Disabled Apps. Reopen target apps or Respring if already running."
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}
