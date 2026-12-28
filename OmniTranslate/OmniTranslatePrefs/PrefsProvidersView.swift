//
//  PrefsProvidersView.swift
//  OmniTranslatePrefs
//

import SwiftUI

struct PrefsProvidersView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var testStatusText: String?
    @State private var isTesting = false
    @State private var isFetchingQuickModels = false
    @State private var showQuickPrimaryPicker = false
    @State private var showQuickVisionPicker = false
    @State private var showQuickFallbackPicker = false

    private var activeProfileIndex: Int? {
        if let pid = config.settings.activeProfileID,
           let idx = config.settings.providerProfiles.firstIndex(where: { $0.id == pid })
        {
            return idx
        }
        return config.settings.providerProfiles.isEmpty ? nil : 0
    }

    private var activeProfile: OmniTranslateProviderProfile? {
        activeProfileIndex.map { config.settings.providerProfiles[$0] }
    }

    var body: some View {
        let isUsingAI = (config.settings.engineKind == .auto || config.settings.engineKind == .customAIProfile)
        Form {
            Section(
                header: Text("Active Setup"),
                footer: Text(isUsingAI ? "Pick your active AI provider profile and models, then verify with Test Connection." : "Built-in translators work without an AI key.")
            ) {
                Picker("Primary Engine", selection: engineBinding) {
                    ForEach(OmniTranslateEngineKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                if isUsingAI, let prof = activeProfile, let pIdx = activeProfileIndex {
                    let isLocal = prof.baseURL.contains("127.0.0.1") || prof.baseURL.contains("localhost")
                    let missingKey = prof.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocal

                    if config.settings.providerProfiles.count > 1 {
                        Picker("Active AI Profile", selection: activeProfileBinding) {
                            ForEach(config.settings.providerProfiles) { item in
                                Text(item.name).tag(Optional<UUID>.some(item.id))
                            }
                        }
                    }

                    if missingKey {
                        NavigationLink(destination: ProfileEditorView(profileID: prof.id)) {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.orange)
                                Text("API Key is empty for \(prof.name) — tap to add")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.orange)
                            }
                        }
                    }

                    Button {
                        showQuickPrimaryPicker = true
                    } label: {
                        HStack {
                            Text("Translation Model")
                                .foregroundColor(.primary)
                            Spacer()
                            Text(prof.model.isEmpty ? "Select..." : prof.model)
                                .foregroundColor(.blue)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        showQuickVisionPicker = true
                    } label: {
                        HStack {
                            Text("Vision Model")
                                .foregroundColor(.primary)
                            Spacer()
                            Text(prof.visionModel.isEmpty ? "Same as Translation" : prof.visionModel)
                                .foregroundColor(.blue)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }

                    HStack {
                        Button(isFetchingQuickModels ? "Fetching Models..." : "Fetch Models from API") {
                            fetchModelsForActiveProfile(index: pIdx)
                        }
                        .disabled(isFetchingQuickModels || prof.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Spacer()
                        if isFetchingQuickModels {
                            ProgressView()
                        } else if !prof.availableModels.isEmpty {
                            Text("\(prof.availableModels.count) loaded")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if config.settings.engineKind == .offlinePack {
                    NavigationLink(destination: PrefsOfflinePacksView()) {
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundColor(.mint)
                            Text("Manage Offline Language Packs")
                                .font(.subheadline.weight(.medium))
                        }
                    }
                }

                HStack {
                    Button(isTesting ? "Testing Active Engine..." : "Test Connection") {
                        runConnectionTest()
                    }
                    .disabled(isTesting)
                    Spacer()
                    if isTesting {
                        ProgressView()
                    }
                }

                if let testStatusText {
                    Text(testStatusText)
                        .font(.caption)
                        .foregroundColor(testStatusText.hasPrefix("OK") ? .green : .orange)
                }
            }

            Section(
                header: Text("AI Provider Profiles"),
                footer: Text("Tap a profile to edit its API key, endpoint URL, or models. Profiles sync automatically with all apps.")
            ) {
                ForEach(config.settings.providerProfiles) { profile in
                    let badge = providerBadge(for: profile)
                    let isLocal = profile.baseURL.contains("127.0.0.1") || profile.baseURL.contains("localhost")
                    let missingKey = profile.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocal
                    NavigationLink(destination: ProfileEditorView(profileID: profile.id)) {
                        HStack(spacing: 10) {
                            Image(systemName: badge.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(badge.color)
                                .frame(width: 28, height: 28)
                                .background(badge.color.opacity(0.14))
                                .cornerRadius(7)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(profile.name)
                                        .font(.headline)
                                    if profile.id == config.settings.activeProfileID {
                                        Text("ACTIVE")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green.opacity(0.2))
                                            .foregroundColor(.green)
                                            .cornerRadius(4)
                                    }
                                    if profile.id == config.settings.fallbackProfileID {
                                        Text("BACKUP")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.2))
                                            .foregroundColor(.orange)
                                            .cornerRadius(4)
                                    }
                                    if missingKey {
                                        Text("NO KEY")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(Color.red.opacity(0.15))
                                            .foregroundColor(.red)
                                            .cornerRadius(4)
                                    }
                                }
                                Text("\(profile.model) · \(profile.baseURL)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                }
                .onDelete(perform: deleteProfiles)

                Button {
                    addNewProfile()
                } label: {
                    Label("Add New AI Profile", systemImage: "plus.circle.fill")
                }

                Menu {
                    Button("OpenAI (api.openai.com/v1)") {
                        addPreset(name: "OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o-mini", vision: "gpt-4o-mini", fallbacks: ["gpt-4.1-mini", "gpt-4o"])
                    }
                    Button("Google Gemini (OpenAI Compat)") {
                        addPreset(name: "Google Gemini", url: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-2.5-flash", vision: "gemini-2.5-flash", fallbacks: ["gemini-2.0-flash"])
                    }
                    Button("DeepSeek (api.deepseek.com/v1)") {
                        addPreset(name: "DeepSeek", url: "https://api.deepseek.com/v1", model: "deepseek-chat", vision: "", fallbacks: ["deepseek-reasoner"])
                    }
                    Button("Groq (api.groq.com/openai/v1)") {
                        addPreset(name: "Groq Fast", url: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile", vision: "meta-llama/llama-4-scout-17b-16e-instruct", fallbacks: ["llama-3.1-8b-instant"])
                    }
                    Button("OpenRouter (openrouter.ai/api/v1)") {
                        addPreset(name: "OpenRouter", url: "https://openrouter.ai/api/v1", model: "google/gemini-2.0-flash-001", vision: "google/gemini-2.0-flash-001", fallbacks: ["openai/gpt-4o-mini", "deepseek/deepseek-chat-v3-0324"])
                    }
                    Button("Qwen DashScope (Compatible Mode)") {
                        addPreset(name: "Qwen DashScope", url: "https://dashscope-intl.aliyuncs.com/compatible-mode/v1", model: "qwen-plus", vision: "qwen-vl-plus", fallbacks: ["qwen-turbo"])
                    }
                    Button("Local Ollama (127.0.0.1:11434/v1)") {
                        addPreset(name: "Local Ollama", url: "http://127.0.0.1:11434/v1", model: "qwen2.5:7b", vision: "qwen2.5vl:7b", fallbacks: [])
                    }
                } label: {
                    Label("Add Quick Preset Profile", systemImage: "wand.and.stars")
                }
            }

            Section(
                header: Text("Fallback & Free Translators"),
                footer: Text("When the primary model fails or hits rate limits, OmniTranslate tries Backup Models → Fallback Profile → Fallback Free Engine.")
            ) {
                DisclosureGroup {
                    if isUsingAI, let prof = activeProfile, let pIdx = activeProfileIndex {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Backup AI Models")
                                    .font(.subheadline)
                                Spacer()
                                Button {
                                    showQuickFallbackPicker = true
                                } label: {
                                    Label("Add", systemImage: "plus.circle.fill")
                                        .font(.subheadline)
                                }
                            }

                            if prof.fallbackModels.isEmpty {
                                Text("No backup models configured.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(Array(prof.fallbackModels.enumerated()), id: \.offset) { idx, fbModel in
                                    HStack(spacing: 8) {
                                        Text("#\(idx + 1)")
                                            .font(.caption.monospacedDigit())
                                            .foregroundColor(.secondary)
                                        Text(fbModel)
                                            .font(.subheadline)
                                            .lineLimit(1)
                                        Spacer()
                                        if idx > 0 {
                                            Button {
                                                moveFallbackModel(inProfileAt: pIdx, from: idx, to: idx - 1)
                                            } label: {
                                                Image(systemName: "arrow.up.circle")
                                                    .foregroundColor(.blue)
                                            }
                                            .buttonStyle(.borderless)
                                        }
                                        Button {
                                            removeFallbackModel(inProfileAt: pIdx, at: idx)
                                        } label: {
                                            Image(systemName: "minus.circle.fill")
                                                .foregroundColor(.red)
                                        }
                                        .buttonStyle(.borderless)
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }

                        Picker("Fallback AI Profile", selection: fallbackProfileBinding) {
                            Text("None").tag(Optional<UUID>.none)
                            ForEach(config.settings.providerProfiles) { item in
                                if item.id != prof.id {
                                    Text("\(item.name) (\(item.model))").tag(Optional<UUID>.some(item.id))
                                }
                            }
                        }
                    }

                    Picker("Fallback Free Engine", selection: fallbackBinding) {
                        ForEach(OmniTranslateFallbackEngine.allCases, id: \.self) { fb in
                            Text(fb.displayName).tag(fb)
                        }
                    }
                } label: {
                    let fbCount = activeProfile?.fallbackModels.count ?? 0
                    HStack {
                        Text("Fallback Chain")
                        Spacer()
                        Text("\(fbCount) model(s) · \(config.settings.fallbackEngine.displayName)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("DeepL API Key or DeepLX Endpoint")
                            .font(.caption).foregroundColor(.secondary)
                        TextField("DeepL Auth Key (ends with :fx for Free)", text: stringBinding(\.deeplAPIKey))
                            .autocapitalization(.none).disableAutocorrection(true).textFieldStyle(.roundedBorder)
                        TextField("Custom DeepLX URL (e.g. http://127.0.0.1:1188/translate)", text: stringBinding(\.deeplCustomURL))
                            .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL).textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Yandex Cloud API Key (blank = Free Web)")
                            .font(.caption).foregroundColor(.secondary)
                        SecureField("Yandex Cloud API Key (optional)", text: stringBinding(\.yandexAPIKey))
                            .autocapitalization(.none).disableAutocorrection(true).textFieldStyle(.roundedBorder)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Youdao OpenAPI AppKey & Secret (blank = Free Web)")
                            .font(.caption).foregroundColor(.secondary)
                        TextField("Youdao App Key (optional)", text: stringBinding(\.youdaoAppKey))
                            .autocapitalization(.none).disableAutocorrection(true).textFieldStyle(.roundedBorder)
                        SecureField("Youdao App Secret (optional)", text: stringBinding(\.youdaoAppSecret))
                            .autocapitalization(.none).disableAutocorrection(true).textFieldStyle(.roundedBorder)
                    }
                } label: {
                    Text("Optional Free Translator API Keys")
                }
            }
        }
        .navigationTitle("Engines & Providers")
        .onAppear { config.reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            config.reload()
        }
        .sheet(isPresented: $showQuickPrimaryPicker) {
            if let prof = activeProfile, let pIdx = activeProfileIndex {
                ModelPickerSheet(
                    title: "Select Translation Model",
                    models: prof.availableModels,
                    baseURL: prof.baseURL,
                    apiKey: prof.apiKey,
                    pathMode: prof.pathMode,
                    selectedID: Binding(
                        get: { activeProfile?.model ?? "" },
                        set: { newVal in
                            config.update { s in
                                guard s.providerProfiles.indices.contains(pIdx) else { return }
                                s.providerProfiles[pIdx].model = newVal
                            }
                        }
                    ),
                    visionOnly: false,
                    onFetchedModels: { fetched in
                        config.update { s in
                            guard s.providerProfiles.indices.contains(pIdx) else { return }
                            s.providerProfiles[pIdx].availableModels = fetched
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showQuickVisionPicker) {
            if let prof = activeProfile, let pIdx = activeProfileIndex {
                ModelPickerSheet(
                    title: "Select Vision Model",
                    models: prof.availableModels,
                    baseURL: prof.baseURL,
                    apiKey: prof.apiKey,
                    pathMode: prof.pathMode,
                    selectedID: Binding(
                        get: { activeProfile?.visionModel ?? "" },
                        set: { newVal in
                            config.update { s in
                                guard s.providerProfiles.indices.contains(pIdx) else { return }
                                s.providerProfiles[pIdx].visionModel = newVal
                            }
                        }
                    ),
                    visionOnly: true,
                    onFetchedModels: { fetched in
                        config.update { s in
                            guard s.providerProfiles.indices.contains(pIdx) else { return }
                            s.providerProfiles[pIdx].availableModels = fetched
                        }
                    }
                )
            }
        }
        .sheet(isPresented: $showQuickFallbackPicker) {
            if let prof = activeProfile, let pIdx = activeProfileIndex {
                ModelPickerSheet(
                    title: "Add Fallback AI Model",
                    models: prof.availableModels,
                    baseURL: prof.baseURL,
                    apiKey: prof.apiKey,
                    pathMode: prof.pathMode,
                    selectedID: Binding(
                        get: { "" },
                        set: { newVal in
                            let clean = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            config.update { s in
                                guard s.providerProfiles.indices.contains(pIdx) else { return }
                                if !s.providerProfiles[pIdx].fallbackModels.contains(clean) {
                                    s.providerProfiles[pIdx].fallbackModels.append(clean)
                                }
                            }
                        }
                    ),
                    visionOnly: false,
                    onFetchedModels: { fetched in
                        config.update { s in
                            guard s.providerProfiles.indices.contains(pIdx) else { return }
                            s.providerProfiles[pIdx].availableModels = fetched
                        }
                    }
                )
            }
        }
    }

    private var engineBinding: Binding<OmniTranslateEngineKind> {
        Binding(
            get: { config.settings.engineKind },
            set: { val in config.update { $0.engineKind = val } }
        )
    }

    private var activeProfileBinding: Binding<UUID?> {
        Binding(
            get: { config.settings.activeProfileID },
            set: { val in config.update { $0.activeProfileID = val } }
        )
    }

    private var fallbackProfileBinding: Binding<UUID?> {
        Binding(
            get: { config.settings.fallbackProfileID },
            set: { val in config.update { $0.fallbackProfileID = val } }
        )
    }

    private var fallbackBinding: Binding<OmniTranslateFallbackEngine> {
        Binding(
            get: { config.settings.fallbackEngine },
            set: { val in config.update { $0.fallbackEngine = val } }
        )
    }

    private func stringBinding(_ kp: WritableKeyPath<OmniTranslateSettings, String>) -> Binding<String> {
        Binding(
            get: { config.settings[keyPath: kp] },
            set: { val in config.update { $0[keyPath: kp] = val } }
        )
    }

    private func moveFallbackModel(inProfileAt pIdx: Int, from: Int, to: Int) {
        config.update { s in
            guard s.providerProfiles.indices.contains(pIdx),
                  s.providerProfiles[pIdx].fallbackModels.indices.contains(from),
                  s.providerProfiles[pIdx].fallbackModels.indices.contains(to)
            else { return }
            let item = s.providerProfiles[pIdx].fallbackModels.remove(at: from)
            s.providerProfiles[pIdx].fallbackModels.insert(item, at: to)
        }
    }

    private func removeFallbackModel(inProfileAt pIdx: Int, at idx: Int) {
        config.update { s in
            guard s.providerProfiles.indices.contains(pIdx),
                  s.providerProfiles[pIdx].fallbackModels.indices.contains(idx)
            else { return }
            s.providerProfiles[pIdx].fallbackModels.remove(at: idx)
        }
    }

    private func fetchModelsForActiveProfile(index: Int) {
        guard config.settings.providerProfiles.indices.contains(index) else { return }
        isFetchingQuickModels = true
        let prof = config.settings.providerProfiles[index]
        OmniTranslateClient.fetchModels(settings: config.settings, profile: prof) { res in
            DispatchQueue.main.async {
                isFetchingQuickModels = false
                switch res {
                case let .success(models):
                    config.update { s in
                        guard s.providerProfiles.indices.contains(index) else { return }
                        s.providerProfiles[index].availableModels = models
                    }
                    testStatusText = "OK: Loaded \(models.count) models from \(prof.name)."
                case let .failure(err):
                    testStatusText = "Error fetching models: \(err.localizedDescription)"
                }
            }
        }
    }

    private func providerBadge(for profile: OmniTranslateProviderProfile) -> (icon: String, color: Color) {
        let low = "\(profile.name) \(profile.baseURL)".lowercased()
        if low.contains("generativelanguage") || low.contains("gemini") { return ("sparkles", .blue) }
        if low.contains("openai") { return ("cpu.fill", .green) }
        if low.contains("deepseek") { return ("brain.head.profile", .purple) }
        if low.contains("groq") { return ("bolt.fill", .orange) }
        if low.contains("openrouter") { return ("arrow.triangle.branch", .pink) }
        if low.contains("dashscope") || low.contains("qwen") { return ("cloud.fill", .indigo) }
        if low.contains("localhost") || low.contains("127.0.0.1") || low.contains("ollama") { return ("desktopcomputer", .teal) }
        return ("server.rack", .cyan)
    }

    private func addNewProfile() {
        config.update { s in
            let p = OmniTranslateProviderProfile(
                name: "AI Profile \(s.providerProfiles.count + 1)",
                baseURL: "https://api.openai.com/v1",
                apiKey: "",
                model: "gpt-4o-mini",
                visionModel: "gpt-4o-mini",
                fallbackModels: []
            )
            s.providerProfiles.append(p)
            s.activeProfileID = p.id
        }
    }

    private func addPreset(name: String, url: String, model: String, vision: String, fallbacks: [String]) {
        config.update { s in
            let p = OmniTranslateProviderProfile(
                name: name,
                baseURL: url,
                apiKey: "",
                model: model,
                visionModel: vision,
                fallbackModels: fallbacks
            )
            s.providerProfiles.append(p)
            s.activeProfileID = p.id
        }
    }

    private func deleteProfiles(at offsets: IndexSet) {
        config.update { s in
            guard s.providerProfiles.count > 1 else { return }
            s.providerProfiles.remove(atOffsets: offsets)
            if let pid = s.activeProfileID, !s.providerProfiles.contains(where: { $0.id == pid }) {
                s.activeProfileID = s.providerProfiles.first?.id
            }
            if let fpid = s.fallbackProfileID, !s.providerProfiles.contains(where: { $0.id == fpid }) {
                s.fallbackProfileID = nil
            }
        }
    }

    private func runConnectionTest() {
        isTesting = true
        testStatusText = nil
        OmniTranslateClient.testConnection(settings: config.settings) { res in
            isTesting = false
            switch res {
            case let .success(msg):
                testStatusText = msg
            case let .failure(err):
                testStatusText = "Error: \(err.localizedDescription)"
            }
        }
    }
}

// MARK: - Profile Editor

struct ProfileEditorView: View {
    let profileID: UUID
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var isFetchingModels = false
    @State private var isTesting = false
    @State private var statusText: String?
    @State private var showPrimaryPicker = false
    @State private var showVisionPicker = false
    @State private var showFallbackAddPicker = false

    private var profileIndex: Int? {
        config.settings.providerProfiles.firstIndex { $0.id == profileID }
    }

    private var profile: OmniTranslateProviderProfile {
        if let idx = profileIndex {
            return config.settings.providerProfiles[idx]
        }
        return OmniTranslateProviderProfile(name: "Profile", baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini")
    }

    var body: some View {
        Form {
            Section(header: Text("Profile Identity")) {
                TextField("Profile Name", text: fieldBinding(\.name))
                Button {
                    config.update {
                        $0.activeProfileID = profileID
                        if $0.fallbackProfileID == profileID {
                            $0.fallbackProfileID = nil
                        }
                    }
                } label: {
                    HStack {
                        Text(config.settings.activeProfileID == profileID ? "Currently Active Profile" : "Set as Active Profile")
                        Spacer()
                        if config.settings.activeProfileID == profileID {
                            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                        }
                    }
                }

                if config.settings.activeProfileID != profileID {
                    Button {
                        config.update {
                            $0.fallbackProfileID = ($0.fallbackProfileID == profileID) ? nil : profileID
                        }
                    } label: {
                        HStack {
                            Text(config.settings.fallbackProfileID == profileID ? "Currently Backup Profile" : "Set as Backup Profile")
                            Spacer()
                            if config.settings.fallbackProfileID == profileID {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.orange)
                            }
                        }
                    }
                }

                Button {
                    var copy = profile
                    copy.id = UUID()
                    copy.name = "\(profile.name) Copy"
                    config.update { $0.providerProfiles.append(copy) }
                    statusText = "OK: Duplicated profile as \"\(copy.name)\"."
                } label: {
                    Label("Duplicate Profile", systemImage: "doc.on.doc")
                }
            }

            Section(
                header: Text("Endpoint & Credentials"),
                footer: Text("Auto path mode appends /v1/chat/completions unless your URL already ends with a version segment like /v1, /v1beta, or /openai.")
            ) {
                TextField("Base URL (e.g. https://api.openai.com/v1)", text: fieldBinding(\.baseURL))
                    .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL)
                SecureField("API Key", text: fieldBinding(\.apiKey))
                    .autocapitalization(.none).disableAutocorrection(true)
                Picker("Endpoint Path Mode", selection: fieldBinding(\.pathMode)) {
                    ForEach(OmniTranslatePathMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                TextField("Extra Header (optional, e.g. HTTP-Referer: https://app)", text: fieldBinding(\.organizationOrExtraHeader))
                    .autocapitalization(.none).disableAutocorrection(true)
            }

            Section(
                header: Text("Primary & Vision Models"),
                footer: Text("Tap Select to choose from fetched server models or popular suggestions. Use Fetch Models below to pull the live catalog from your endpoint.")
            ) {
                HStack {
                    TextField("Primary Translation Model", text: fieldBinding(\.model))
                        .autocapitalization(.none).disableAutocorrection(true)
                    Button("Select") {
                        showPrimaryPicker = true
                    }
                }

                HStack {
                    TextField("Vision Model (blank = same)", text: fieldBinding(\.visionModel))
                        .autocapitalization(.none).disableAutocorrection(true)
                    Button("Select") {
                        showVisionPicker = true
                    }
                }

                HStack {
                    Button(isFetchingModels ? "Fetching Models..." : "Fetch Available Models") {
                        fetchModels()
                    }
                    .disabled(isFetchingModels)
                    Spacer()
                    if isFetchingModels { ProgressView() }
                }

                HStack {
                    Button(isTesting ? "Testing..." : "Test This Profile") {
                        testThisProfile()
                    }
                    .disabled(isTesting)
                    Spacer()
                    if isTesting { ProgressView() }
                }

                if let statusText {
                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(statusText.hasPrefix("OK") ? .green : .orange)
                }
            }

            Section(
                header: Text("Fallback AI Models (Ordered)"),
                footer: Text("If the primary model fails (HTTP error, rate limit, or unsupported model), OmniTranslate automatically falls back through this list before trying another profile or free engine.")
            ) {
                ForEach(Array(profile.fallbackModels.enumerated()), id: \.offset) { idx, modelName in
                    HStack {
                        Text("#\(idx + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                        Text(modelName)
                        Spacer()
                        if idx > 0 {
                            Button {
                                mutateProfile { p in
                                    let moved = p.fallbackModels.remove(at: idx)
                                    p.fallbackModels.insert(moved, at: idx - 1)
                                }
                            } label: {
                                Image(systemName: "arrow.up.circle").foregroundColor(.blue)
                            }
                            .buttonStyle(.borderless)
                        }
                        Button {
                            mutateProfile { p in
                                p.fallbackModels.remove(at: idx)
                            }
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundColor(.red)
                        }
                        .buttonStyle(.borderless)
                    }
                }

                Button {
                    showFallbackAddPicker = true
                } label: {
                    Label("Add Fallback Model", systemImage: "plus.circle.fill")
                }
            }
        }
        .navigationTitle(profile.name)
        .sheet(isPresented: $showPrimaryPicker) {
            ModelPickerSheet(
                title: "Select Translation Model",
                models: profile.availableModels,
                baseURL: profile.baseURL,
                apiKey: profile.apiKey,
                pathMode: profile.pathMode,
                selectedID: fieldBinding(\.model),
                visionOnly: false,
                onFetchedModels: { fetched in
                    mutateProfile { $0.availableModels = fetched }
                }
            )
        }
        .sheet(isPresented: $showVisionPicker) {
            ModelPickerSheet(
                title: "Select Vision Model",
                models: profile.availableModels,
                baseURL: profile.baseURL,
                apiKey: profile.apiKey,
                pathMode: profile.pathMode,
                selectedID: fieldBinding(\.visionModel),
                visionOnly: true,
                onFetchedModels: { fetched in
                    mutateProfile { $0.availableModels = fetched }
                }
            )
        }
        .sheet(isPresented: $showFallbackAddPicker) {
            ModelPickerSheet(
                title: "Add Fallback AI Model",
                models: profile.availableModels,
                baseURL: profile.baseURL,
                apiKey: profile.apiKey,
                pathMode: profile.pathMode,
                selectedID: Binding(
                    get: { "" },
                    set: { newVal in
                        let clean = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        mutateProfile { p in
                            if !p.fallbackModels.contains(clean) {
                                p.fallbackModels.append(clean)
                            }
                        }
                    }
                ),
                visionOnly: false,
                onFetchedModels: { fetched in
                    mutateProfile { $0.availableModels = fetched }
                }
            )
        }
    }

    private func mutateProfile(_ block: (inout OmniTranslateProviderProfile) -> Void) {
        config.update { s in
            guard let idx = s.providerProfiles.firstIndex(where: { $0.id == profileID }) else { return }
            block(&s.providerProfiles[idx])
        }
    }

    private func fieldBinding<T>(_ kp: WritableKeyPath<OmniTranslateProviderProfile, T>) -> Binding<T> {
        Binding(
            get: { profile[keyPath: kp] },
            set: { val in
                mutateProfile { $0[keyPath: kp] = val }
            }
        )
    }

    private func fetchModels() {
        isFetchingModels = true
        statusText = nil
        OmniTranslateClient.fetchModels(settings: config.settings, profile: profile) { res in
            isFetchingModels = false
            switch res {
            case let .success(infos):
                mutateProfile { $0.availableModels = infos }
                statusText = "OK: Fetched \(infos.count) models."
            case let .failure(err):
                statusText = "Error: \(err.localizedDescription)"
            }
        }
    }

    private func testThisProfile() {
        isTesting = true
        statusText = nil
        OmniTranslateClient.testConnection(
            settings: config.settings,
            overrideProfile: profile,
            overrideEngine: .customAIProfile
        ) { res in
            isTesting = false
            switch res {
            case let .success(msg): statusText = msg
            case let .failure(err): statusText = "Error: \(err.localizedDescription)"
            }
        }
    }
}

// MARK: - Searchable Model Picker Sheet (Fetched + Suggested + Live Fetch)

struct ModelPickerSheet: View {
    let title: String
    let models: [OmniTranslateModelInfo]
    var baseURL: String = ""
    var apiKey: String = ""
    var pathMode: OmniTranslatePathMode = .auto
    @Binding var selectedID: String
    let visionOnly: Bool
    var onFetchedModels: (([OmniTranslateModelInfo]) -> Void)? = nil

    @Environment(\.presentationMode) private var presentationMode
    @State private var searchText = ""
    @State private var onlyVisionFilter = false
    @State private var customInput = ""
    @State private var liveFetched: [OmniTranslateModelInfo] = []
    @State private var isFetching = false
    @State private var fetchError: String?

    private var combinedModels: [OmniTranslateModelInfo] {
        let primaryList = liveFetched.isEmpty ? models : liveFetched
        let suggested = OmniTranslateConfig.popularModelSuggestions(for: baseURL)
        var merged = primaryList
        for s in suggested where !merged.contains(where: { $0.id.caseInsensitiveCompare(s.id) == .orderedSame }) {
            merged.append(s)
        }
        return merged
    }

    private var filtered: [OmniTranslateModelInfo] {
        let base = combinedModels.filter { item in
            if onlyVisionFilter && !item.inferredSupportsVision { return false }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return item.id.lowercased().contains(q)
                || (item.displayName?.lowercased().contains(q) ?? false)
        }
        return base
    }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Custom Model ID")) {
                    HStack {
                        TextField("Enter model ID manually...", text: $customInput)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Button("Use") {
                            let clean = customInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty {
                                selectedID = clean
                                presentationMode.wrappedValue.dismiss()
                            }
                        }
                        .disabled(customInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Section {
                        HStack {
                            Button(isFetching ? "Fetching Live Models..." : "Fetch Live Models from Server") {
                                runLiveFetch()
                            }
                            .disabled(isFetching)
                            Spacer()
                            if isFetching { ProgressView() }
                        }
                        if let fetchError {
                            Text(fetchError)
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                }

                Section(header: Text(liveFetched.isEmpty && models.isEmpty ? "Suggested Models (\(filtered.count))" : "Available & Suggested Models (\(filtered.count))")) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundColor(.secondary)
                        TextField("Search models...", text: $searchText)
                            .autocapitalization(.none).disableAutocorrection(true)
                    }
                    Toggle("Vision-Capable Models Only", isOn: $onlyVisionFilter)

                    ForEach(filtered) { item in
                        Button {
                            selectedID = item.id
                            presentationMode.wrappedValue.dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.id)
                                        .font(.subheadline.bold())
                                        .foregroundColor(.primary)
                                    HStack(spacing: 6) {
                                        if let ctx = item.formattedContextLabel {
                                            badge(ctx, color: .blue)
                                        }
                                        if item.inferredSupportsVision {
                                            badge("Vision", color: .green)
                                        }
                                        if item.inferredSupportsReasoning {
                                            badge("Thinking", color: .purple)
                                        }
                                    }
                                }
                                Spacer()
                                if item.id == selectedID {
                                    Image(systemName: "checkmark").foregroundColor(.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                onlyVisionFilter = visionOnly
            }
        }
    }

    private func runLiveFetch() {
        isFetching = true
        fetchError = nil
        let tempProfile = OmniTranslateProviderProfile(
            name: "Temp",
            baseURL: baseURL,
            apiKey: apiKey,
            model: selectedID.isEmpty ? "gpt-4o-mini" : selectedID,
            pathMode: pathMode
        )
        OmniTranslateClient.fetchModels(settings: OmniTranslateConfig.shared.settings, profile: tempProfile) { res in
            DispatchQueue.main.async {
                isFetching = false
                switch res {
                case let .success(infos):
                    liveFetched = infos
                    onFetchedModels?(infos)
                case let .failure(err):
                    fetchError = err.localizedDescription
                }
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundColor(color)
            .cornerRadius(4)
    }
}
