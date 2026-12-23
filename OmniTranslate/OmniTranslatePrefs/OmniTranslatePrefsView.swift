import SwiftUI

struct OmniTranslatePrefsView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var enabled: Bool
    @State private var providerSource: OmniTranslateProviderSource
    @State private var baseURL: String
    @State private var apiKey: String
    @State private var model: String
    @State private var availableModels: [String]
    @State private var pathMode: OmniTranslatePathMode
    @State private var timeoutSeconds: Int
    @State private var customSystemPrompt: String
    @State private var defaultTargetLanguage: String
    @State private var tapBubbleAction: OmniTranslateBubbleTapAction
    @State private var floatingBubbleEnabled: Bool
    @State private var twoFingerLongPressEnabled: Bool
    @State private var threeFingerTapEnabled: Bool
    @State private var statusBarDoubleTapEnabled: Bool
    @State private var shakeEnabled: Bool
    @State private var disabledBundleIDsText: String

    @State private var revealKey = false
    @State private var isTesting = false
    @State private var isFetchingModels = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    private let languages = ["Vietnamese", "English", "Chinese", "Japanese", "Korean", "Thai", "Indonesian", "French", "German", "Spanish"]

    init() {
        let s = OmniTranslateConfig.shared.settings
        _enabled = State(initialValue: s.enabled)
        _providerSource = State(initialValue: s.providerSource)
        _baseURL = State(initialValue: s.baseURL)
        _apiKey = State(initialValue: s.apiKey)
        _model = State(initialValue: s.model)
        _availableModels = State(initialValue: s.availableModels)
        _pathMode = State(initialValue: s.pathMode)
        _timeoutSeconds = State(initialValue: s.timeoutSeconds)
        _customSystemPrompt = State(initialValue: s.customSystemPrompt)
        _defaultTargetLanguage = State(initialValue: s.defaultTargetLanguage)
        _tapBubbleAction = State(initialValue: s.tapBubbleAction)
        _floatingBubbleEnabled = State(initialValue: s.floatingBubbleEnabled)
        _twoFingerLongPressEnabled = State(initialValue: s.twoFingerLongPressEnabled)
        _threeFingerTapEnabled = State(initialValue: s.threeFingerTapEnabled)
        _statusBarDoubleTapEnabled = State(initialValue: s.statusBarDoubleTapEnabled)
        _shakeEnabled = State(initialValue: s.shakeEnabled)
        _disabledBundleIDsText = State(initialValue: s.disabledBundleIDs.joined(separator: ", "))
    }

    var body: some View {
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

                Toggle("Enable OmniTranslate", isOn: $enabled)
            }

            Section(header: Text("Translation Language & Behavior")) {
                Picker("Target Language", selection: $defaultTargetLanguage) {
                    ForEach(languages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Picker("Tap Floating Bubble", selection: $tapBubbleAction) {
                    ForEach(OmniTranslateBubbleTapAction.allCases, id: \.self) { act in
                        Text(act.displayName).tag(act)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Global Context / Prompt Hint (Optional)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("e.g. Keep RPG skill names in English", text: $customSystemPrompt)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Section(
                header: Text("AI Provider Endpoint"),
                footer: Text("Auto uses your Custom API if an API key is set, otherwise automatically borrows OmniAI (AIGate) daemon on port 5540 if installed.")
            ) {
                Picker("Source", selection: $providerSource) {
                    ForEach(OmniTranslateProviderSource.allCases, id: \.self) { src in
                        Text(src.displayName).tag(src)
                    }
                }

                if providerSource != .aigate {
                    TextField("Base URL (e.g. https://api.openai.com/v1)", text: $baseURL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)

                    HStack {
                        if revealKey {
                            TextField("API Key", text: $apiKey)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        } else {
                            SecureField("API Key", text: $apiKey)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        }
                        Button(revealKey ? "Hide" : "Show") {
                            revealKey.toggle()
                        }
                        .font(.caption.bold())
                    }

                    TextField("Model ID (e.g. gpt-4o-mini, gemini-2.5-flash)", text: $model)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)

                    if !availableModels.isEmpty {
                        Picker("Quick Pick Model", selection: $model) {
                            ForEach(availableModels, id: \.self) { m in
                                Text(m).tag(m)
                            }
                        }
                    }

                    Picker("Path Mode", selection: $pathMode) {
                        ForEach(OmniTranslatePathMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(m)
                        }
                    }

                    Stepper("Timeout: \(timeoutSeconds)s", value: $timeoutSeconds, in: 8 ... 90, step: 2)
                }

                HStack(spacing: 12) {
                    Button {
                        fetchModelsAction()
                    } label: {
                        HStack {
                            if isFetchingModels { ProgressView().scaleEffect(0.8) }
                            Text("Fetch Models")
                        }
                    }
                    .disabled(isFetchingModels || isTesting || providerSource == .aigate)

                    Spacer()

                    Button {
                        testConnectionAction()
                    } label: {
                        HStack {
                            if isTesting { ProgressView().scaleEffect(0.8) }
                            Text("Test Connection")
                        }
                    }
                    .disabled(isTesting || isFetchingModels)
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundColor(statusIsError ? .red : .green)
                }
            }

            Section(header: Text("Triggers & Gestures")) {
                Toggle("Floating Translate Bubble", isOn: $floatingBubbleEnabled)
                Toggle("3-Finger Tap (Quick OCR)", isOn: $threeFingerTapEnabled)
                Toggle("2-Finger Long Press", isOn: $twoFingerLongPressEnabled)
                Toggle("Double-Tap Status Bar Area", isOn: $statusBarDoubleTapEnabled)
                Toggle("Shake Device to Scan", isOn: $shakeEnabled)
            }

            Section(
                header: Text("App Exclusions (Blacklist)"),
                footer: Text("Comma-separated Bundle IDs where OmniTranslate bubble and gestures stay hidden (e.g. com.apple.camera).")
            ) {
                TextField("com.example.app1, com.example.app2", text: $disabledBundleIDsText)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
            }

            Section {
                Button("Reset to Default Settings", role: .destructive) {
                    applySettings(.default)
                    syncStates(from: .default)
                    statusMessage = "Settings reset to defaults."
                    statusIsError = false
                }
            }
        }
        .onChange(of: enabled) { _ in commit() }
        .onChange(of: providerSource) { _ in commit() }
        .onChange(of: baseURL) { _ in commit() }
        .onChange(of: apiKey) { _ in commit() }
        .onChange(of: model) { _ in commit() }
        .onChange(of: pathMode) { _ in commit() }
        .onChange(of: timeoutSeconds) { _ in commit() }
        .onChange(of: customSystemPrompt) { _ in commit() }
        .onChange(of: defaultTargetLanguage) { _ in commit() }
        .onChange(of: tapBubbleAction) { _ in commit() }
        .onChange(of: floatingBubbleEnabled) { _ in commit() }
        .onChange(of: twoFingerLongPressEnabled) { _ in commit() }
        .onChange(of: threeFingerTapEnabled) { _ in commit() }
        .onChange(of: statusBarDoubleTapEnabled) { _ in commit() }
        .onChange(of: shakeEnabled) { _ in commit() }
        .onChange(of: disabledBundleIDsText) { _ in commit() }
    }

    private func buildCurrentSettings() -> OmniTranslateSettings {
        let blacklist = disabledBundleIDsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return OmniTranslateSettings(
            enabled: enabled,
            providerSource: providerSource,
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            availableModels: availableModels,
            pathMode: pathMode,
            timeoutSeconds: timeoutSeconds,
            customSystemPrompt: customSystemPrompt,
            defaultTargetLanguage: defaultTargetLanguage,
            ocrPreferredLanguages: config.settings.ocrPreferredLanguages,
            tapBubbleAction: tapBubbleAction,
            floatingBubbleEnabled: floatingBubbleEnabled,
            twoFingerLongPressEnabled: twoFingerLongPressEnabled,
            threeFingerTapEnabled: threeFingerTapEnabled,
            statusBarDoubleTapEnabled: statusBarDoubleTapEnabled,
            shakeEnabled: shakeEnabled,
            disabledBundleIDs: blacklist
        )
    }

    private func commit() {
        applySettings(buildCurrentSettings())
    }

    private func applySettings(_ next: OmniTranslateSettings) {
        OmniTranslateConfig.shared.save(next)
    }

    private func syncStates(from s: OmniTranslateSettings) {
        enabled = s.enabled
        providerSource = s.providerSource
        baseURL = s.baseURL
        apiKey = s.apiKey
        model = s.model
        availableModels = s.availableModels
        pathMode = s.pathMode
        timeoutSeconds = s.timeoutSeconds
        customSystemPrompt = s.customSystemPrompt
        defaultTargetLanguage = s.defaultTargetLanguage
        tapBubbleAction = s.tapBubbleAction
        floatingBubbleEnabled = s.floatingBubbleEnabled
        twoFingerLongPressEnabled = s.twoFingerLongPressEnabled
        threeFingerTapEnabled = s.threeFingerTapEnabled
        statusBarDoubleTapEnabled = s.statusBarDoubleTapEnabled
        shakeEnabled = s.shakeEnabled
        disabledBundleIDsText = s.disabledBundleIDs.joined(separator: ", ")
    }

    private func fetchModelsAction() {
        let snapshot = buildCurrentSettings()
        commit()
        isFetchingModels = true
        statusMessage = nil
        OmniTranslateClient.fetchModels(settings: snapshot) { result in
            DispatchQueue.main.async {
                isFetchingModels = false
                switch result {
                case let .success(ids):
                    if ids.isEmpty {
                        statusMessage = "Connected, but server returned 0 models."
                        statusIsError = true
                    } else {
                        availableModels = ids
                        if !ids.contains(model), let first = ids.first {
                            model = first
                        }
                        commit()
                        statusMessage = "Loaded \(ids.count) model(s)."
                        statusIsError = false
                    }
                case let .failure(err):
                    statusMessage = err.localizedDescription
                    statusIsError = true
                }
            }
        }
    }

    private func testConnectionAction() {
        let snapshot = buildCurrentSettings()
        commit()
        isTesting = true
        statusMessage = nil
        OmniTranslateClient.chatCompletion(
            systemPrompt: "Reply with only OK.",
            userPrompt: "Ping",
            temperature: 0.0,
            settings: snapshot
        ) { result in
            DispatchQueue.main.async {
                isTesting = false
                switch result {
                case let .success(reply):
                    statusMessage = "Connection OK: \(String(reply.prefix(80)))"
                    statusIsError = false
                case let .failure(err):
                    statusMessage = err.localizedDescription
                    statusIsError = true
                }
            }
        }
    }
}
