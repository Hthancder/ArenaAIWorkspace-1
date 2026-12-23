import SwiftUI

struct OmniTranslatePrefsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared

    private let languages = [
        "Vietnamese", "English", "Chinese", "Japanese", "Korean",
        "Thai", "Indonesian", "French", "German", "Spanish", "Russian", "Portuguese",
    ]

    var body: some View {
        let s = config.settings
        Form {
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
                        Text("Realtime Game & Screen Translator · v\(Bundle.ot_packageVersion())")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)

                Toggle("Enable OmniTranslate", isOn: binding(\.enabled))
            }

            Section(header: Text("Quick Translation Setup")) {
                Picker("Target Language", selection: binding(\.defaultTargetLanguage)) {
                    ForEach(languages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Picker("Text Recognition", selection: binding(\.recognitionMode)) {
                    ForEach(OmniTranslateRecognitionMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                Toggle("Instant Clear Old Text on Change", isOn: binding(\.instantClearOnChange))
            }

            Section(
                header: Text("Configuration Modules"),
                footer: Text("Every setting below applies globally and can be customized per app or game in Per-App Profiles.")
            ) {
                NavigationLink {
                    PrefsProvidersView()
                } label: {
                    moduleRow(
                        icon: "cpu",
                        color: .blue,
                        title: "Engines, Providers & Models",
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
                    PrefsAppearanceView()
                } label: {
                    moduleRow(
                        icon: "paintbrush.fill",
                        color: .pink,
                        title: "Appearance (Font, Colors & Opacity)",
                        subtitle: appearanceSummary(s)
                    )
                }

                NavigationLink {
                    PrefsPerAppView()
                } label: {
                    moduleRow(
                        icon: "square.stack.3d.up.fill",
                        color: .orange,
                        title: "Per-App Profiles & Custom Prompts",
                        subtitle: "\(s.appOverrides.count) app override(s) configured"
                    )
                }

                NavigationLink {
                    PrefsOCRCacheView()
                } label: {
                    moduleRow(
                        icon: "text.viewfinder",
                        color: .teal,
                        title: "OCR, Noise Filters & Cache",
                        subtitle: s.persistentCacheEnabled ? "2,000-line disk cache ON" : "Memory cache only"
                    )
                }

                NavigationLink {
                    PrefsTriggersView()
                } label: {
                    moduleRow(
                        icon: "hand.tap.fill",
                        color: .green,
                        title: "Triggers, Auto-Pause & Exclusions",
                        subtitle: "Tap: \(s.tapBubbleAction.displayName)"
                    )
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func moduleRow(icon: String, color: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(color.opacity(0.16))
                    .frame(width: 30, height: 30)
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(color)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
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
            return "\(engine) · \(profName) (\(modelName))"
        }
        return "\(engine) · Fallback: \(s.fallbackEngine.displayName)"
    }

    private func aiSummary(_ s: OmniTranslateSettings) -> String {
        let temp = String(format: "%.2f", s.temperature)
        let think = s.thinkingEnabled ? "Think:\(s.thinkingEffort.displayName)" : "NoThink"
        return "\(s.promptStyle.displayName) · T:\(temp) · \(think) · \(s.globalGlossary.count) terms"
    }

    private func appearanceSummary(_ s: OmniTranslateSettings) -> String {
        let sizeText = s.fontSizeMode == .fixed ? "\(Int(s.fixedFontSize))pt" : "Auto"
        return "\(s.defaultOverlayStyle.shortHUDTitle) · \(s.fontFamily.displayName) (\(sizeText)) · Bg \(Int(s.bgOpacity * 100))%"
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

// MARK: - OCR, Filters & Cache Subview

struct PrefsOCRCacheView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var ocrLangsText: String = ""
    @State private var ignorePhrasesText: String = ""
    @State private var cacheNotice: String?

    var body: some View {
        Form {
            Section(
                header: Text("OCR & Scene Change Detection"),
                footer: Text("Instant Clear removes old translations immediately when screen pixels change by at least the Scene-Cut Threshold, without waiting for the next translation response.")
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("OCR Preferred Languages (BCP-47)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("ja-JP, zh-Hans, ko-KR, en-US", text: $ocrLangsText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Ignore Phrases (comma-separated)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("FPS, Ping, Loading..., Skip", text: $ignorePhrasesText)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .textFieldStyle(.roundedBorder)
                }

                Toggle("Typewriter Dialogue Debounce", isOn: binding(\.typewriterDebounceEnabled))
                Toggle("Instant Clear When Text Changes", isOn: binding(\.instantClearOnChange))
                Toggle("Enable Blur Effect (Higher GPU Usage)", isOn: binding(\.enableOverlayBlur))

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Scene-Cut Clear Sensitivity")
                        Spacer()
                        Text(String(format: "%.1f", config.settings.sceneCutClearThreshold))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.sceneCutClearThreshold), in: 2.2 ... 18.0, step: 0.4)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("OCR Re-Scan Pixel Diff (MAD)")
                        Spacer()
                        Text(String(format: "%.1f", config.settings.madThreshold))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.madThreshold), in: 0.5 ... 6.0, step: 0.2)
                }
            }

            Section(
                header: Text("OCR Size & Clarity Thresholds (%)"),
                footer: Text("Filter out tiny HUD clutter below Min Height %, oversized game titles/logos above Max Height %, or blurry background noise below Min Clarity %. You can also tap detected text directly in-game via OCR Inspector.")
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Min Text Height (% of screen)")
                        Spacer()
                        Text(String(format: "%.1f%%", config.settings.minTextHeightPercent))
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.minTextHeightPercent), in: 0.0 ... 8.0, step: 0.1)
                }

                VStack(alignment: .leading, spacing: 4) {
                    let maxVal = config.settings.maxTextHeightPercent >= 35.0 ? 35.0 : config.settings.maxTextHeightPercent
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
                        Text("\(Int(round(config.settings.minOCRConfidence * 100)))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.minOCRConfidence), in: 0.0 ... 0.95, step: 0.05)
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
        .navigationTitle("OCR & Cache")
        .onAppear {
            ocrLangsText = config.settings.ocrPreferredLanguages.joined(separator: ", ")
            ignorePhrasesText = config.settings.ignorePhrases.joined(separator: ", ")
        }
        .onDisappear { saveTextFields() }
    }

    private func saveTextFields() {
        let langs = ocrLangsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let ignores = ignorePhrasesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        config.update { s in
            s.ocrPreferredLanguages = langs.isEmpty ? ["ja-JP", "zh-Hans", "ko-KR", "en-US"] : langs
            s.ignorePhrases = ignores
        }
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

    var body: some View {
        Form {
            Section(
                header: Text("Activation Triggers"),
                footer: Text("Long-press the floating bubble for full-screen OCR picker, or double-tap it to toggle Realtime Live mode.")
            ) {
                Picker("Tap Floating Bubble", selection: binding(\.tapBubbleAction)) {
                    ForEach(OmniTranslateBubbleTapAction.allCases, id: \.self) { act in
                        Text(act.displayName).tag(act)
                    }
                }
                Toggle("Floating Translate Bubble", isOn: binding(\.floatingBubbleEnabled))
                Toggle("2-Finger Long Press", isOn: binding(\.twoFingerLongPressEnabled))
                Toggle("3-Finger Double Tap", isOn: binding(\.threeFingerTapEnabled))
                Toggle("Status Bar Double Tap", isOn: binding(\.statusBarDoubleTapEnabled))
                Toggle("Shake Device", isOn: binding(\.shakeEnabled))
            }

            Section(header: Text("Smart Auto-Pause")) {
                Toggle("Auto-Pause While Keyboard Is Open", isOn: binding(\.autoPauseOnKeyboard))
                Toggle("Auto-Pause When App Goes Background", isOn: binding(\.autoPauseOnBackground))
            }

            Section(header: Text("Disabled Apps (Never Inject Bubble/Gestures)")) {
                TextField("com.apple.mobilesafari, ...", text: $disabledBundlesText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .textFieldStyle(.roundedBorder)
            }
        }
        .navigationTitle("Triggers & Exclusions")
        .onAppear {
            disabledBundlesText = config.settings.disabledBundleIDs.joined(separator: ", ")
        }
        .onDisappear {
            let list = disabledBundlesText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            config.update { $0.disabledBundleIDs = list }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}
