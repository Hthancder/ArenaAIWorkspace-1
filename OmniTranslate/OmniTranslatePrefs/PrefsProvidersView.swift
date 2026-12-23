import SwiftUI

struct PrefsProvidersView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var isTestingActive = false
    @State private var activeTestStatus: String?
    @State private var activeTestError = false

    @State private var deeplKey: String = ""
    @State private var deeplURL: String = ""
    @State private var yandexKey: String = ""
    @State private var youdaoKey: String = ""
    @State private var youdaoSecret: String = ""

    var body: some View {
        Form {
            Section(
                header: Text("Primary & Fallback Engine"),
                footer: Text("Built-in Web translators (Google GTX/Web, Microsoft/Bing, Yandex, Youdao, Tencent) work immediately with no API key. AI Profiles unlock context memory, custom prompts, glossary, and Vision AI OCR.")
            ) {
                Picker("Primary Engine", selection: binding(\.engineKind)) {
                    ForEach(OmniTranslateEngineKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                Picker("Fallback on Error", selection: binding(\.fallbackEngine)) {
                    ForEach(OmniTranslateFallbackEngine.allCases, id: \.self) { fb in
                        Text(fb.displayName).tag(fb)
                    }
                }

                Button {
                    testActiveEngine()
                } label: {
                    HStack {
                        Text("Test Primary Engine")
                        Spacer()
                        if isTestingActive { ProgressView() }
                    }
                }
                .disabled(isTestingActive)

                if let activeTestStatus {
                    Text(activeTestStatus)
                        .font(.caption)
                        .foregroundColor(activeTestError ? .red : .green)
                }
            }

            Section(
                header: Text("Named AI Provider Profiles"),
                footer: Text("Create multiple named AI providers (e.g. 'DeepSeek Fast', 'Gemini Vision', 'Local Ollama'), fetch their models with context & vision metadata, and switch globally or per app.")
            ) {
                ForEach(config.settings.providerProfiles) { prof in
                    let isSelected = prof.id == config.settings.activeProfileID
                    HStack(spacing: 10) {
                        Button {
                            config.update { $0.activeProfileID = prof.id }
                        } label: {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .foregroundColor(isSelected ? .accentColor : .secondary)
                        }
                        .buttonStyle(.plain)

                        NavigationLink {
                            ProfileEditorView(profileID: prof.id)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(prof.name.isEmpty ? "Unnamed Profile" : prof.name)
                                        .font(.subheadline)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                    if isSelected {
                                        Text("ACTIVE")
                                            .font(.system(size: 9, weight: .bold))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.accentColor.opacity(0.16))
                                            .foregroundColor(.accentColor)
                                            .cornerRadius(4)
                                    }
                                }
                                Text("\(prof.model.isEmpty ? "no model" : prof.model) · \(prof.baseURL)")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .onDelete(perform: deleteProfiles)

                Button {
                    addNewProfile()
                } label: {
                    Label("Add New AI Provider Profile", systemImage: "plus.circle.fill")
                }
            }

            Section(
                header: Text("Dedicated Translator Credentials (Optional)"),
                footer: Text("Leave Yandex & Youdao keys blank to use their free Web endpoints. DeepL requires either an official API key (Free/Pro) or a DeepLX server URL.")
            ) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("DeepL API Key (ends with :fx for Free)")
                        .font(.caption).foregroundColor(.secondary)
                    SecureField("Optional DeepL Auth Key", text: $deeplKey)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("DeepLX Custom Endpoint URL (Optional)")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("http://127.0.0.1:1188/translate", text: $deeplURL)
                        .autocapitalization(.none).disableAutocorrection(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Yandex Cloud API Key (Optional)")
                        .font(.caption).foregroundColor(.secondary)
                    SecureField("Blank = Free Yandex Web", text: $yandexKey)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Youdao OpenAPI AppKey & Secret (Optional)")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("AppKey (blank = Free Youdao Web)", text: $youdaoKey)
                        .autocapitalization(.none).disableAutocorrection(true)
                    SecureField("AppSecret", text: $youdaoSecret)
                }
            }
        }
        .navigationTitle("Engines & Providers")
        .onAppear {
            let s = config.settings
            deeplKey = s.deeplAPIKey
            deeplURL = s.deeplCustomURL
            yandexKey = s.yandexAPIKey
            youdaoKey = s.youdaoAppKey
            youdaoSecret = s.youdaoAppSecret
        }
        .onDisappear { saveDedicatedKeys() }
    }

    private func saveDedicatedKeys() {
        config.update { s in
            s.deeplAPIKey = deeplKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.deeplCustomURL = deeplURL.trimmingCharacters(in: .whitespacesAndNewlines)
            s.yandexAPIKey = yandexKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.youdaoAppKey = youdaoKey.trimmingCharacters(in: .whitespacesAndNewlines)
            s.youdaoAppSecret = youdaoSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func addNewProfile() {
        let newProf = OmniTranslateProviderProfile(
            name: "Provider \(config.settings.providerProfiles.count + 1)",
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini",
            visionModel: "gpt-4o-mini",
            pathMode: .auto
        )
        config.update { s in
            s.providerProfiles.append(newProf)
            s.activeProfileID = newProf.id
        }
    }

    private func deleteProfiles(at offsets: IndexSet) {
        config.update { s in
            guard s.providerProfiles.count > 1 else { return }
            s.providerProfiles.remove(atOffsets: offsets)
            if let active = s.activeProfileID, !s.providerProfiles.contains(where: { $0.id == active }) {
                s.activeProfileID = s.providerProfiles.first?.id
            }
        }
    }

    private func testActiveEngine() {
        saveDedicatedKeys()
        isTestingActive = true
        activeTestStatus = nil
        OmniTranslateClient.testConnection(settings: config.settings) { res in
            DispatchQueue.main.async {
                isTestingActive = false
                switch res {
                case let .success(msg):
                    activeTestStatus = msg
                    activeTestError = false
                case let .failure(err):
                    activeTestStatus = err.localizedDescription
                    activeTestError = true
                }
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}

// MARK: - Named AI Profile Editor + Rich Model Inspector

struct ProfileEditorView: View {
    let profileID: UUID
    @ObservedObject private var config = OmniTranslateConfig.shared

    @State private var name: String = ""
    @State private var baseURL: String = ""
    @State private var apiKey: String = ""
    @State private var model: String = ""
    @State private var visionModel: String = ""
    @State private var pathMode: OmniTranslatePathMode = .auto
    @State private var availableModels: [OmniTranslateModelInfo] = []

    @State private var revealKey = false
    @State private var isFetchingModels = false
    @State private var isTesting = false
    @State private var statusMsg: String?
    @State private var statusIsErr = false

    @State private var showModelPicker = false
    @State private var pickingForVision = false

    var body: some View {
        Form {
            Section(header: Text("Provider Identity & Presets")) {
                TextField("Provider Name (e.g. Gemini Vision)", text: $name)
                    .textFieldStyle(.roundedBorder)

                Menu("Apply Quick Preset") {
                    Button("OpenAI (gpt-4o-mini)") {
                        applyPreset(name: "OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o-mini", vision: "gpt-4o-mini")
                    }
                    Button("Google Gemini (OpenAI Compat)") {
                        applyPreset(name: "Gemini", url: "https://generativelanguage.googleapis.com/v1beta/openai", model: "gemini-2.0-flash", vision: "gemini-2.0-flash")
                    }
                    Button("OpenRouter (Multi-Model + Metadata)") {
                        applyPreset(name: "OpenRouter", url: "https://openrouter.ai/api/v1", model: "google/gemini-2.0-flash-001", vision: "google/gemini-2.0-flash-001")
                    }
                    Button("Groq (Llama 3.3)") {
                        applyPreset(name: "Groq", url: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile", vision: "")
                    }
                    Button("DeepSeek (Chat / R1)") {
                        applyPreset(name: "DeepSeek", url: "https://api.deepseek.com/v1", model: "deepseek-chat", vision: "")
                    }
                    Button("Local Ollama (127.0.0.1:11434)") {
                        applyPreset(name: "Local Ollama", url: "http://127.0.0.1:11434/v1", model: "qwen2.5:7b", vision: "")
                    }
                }
            }

            Section(header: Text("Endpoint & Authentication")) {
                TextField("Base URL", text: $baseURL)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)

                HStack {
                    if revealKey {
                        TextField("API Key (optional for local)", text: $apiKey)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    } else {
                        SecureField("API Key (optional for local)", text: $apiKey)
                    }
                    Button { revealKey.toggle() } label: {
                        Image(systemName: revealKey ? "eye.slash" : "eye").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                Picker("Endpoint Path", selection: $pathMode) {
                    ForEach(OmniTranslatePathMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }
            }

            Section(
                header: Text("Models & Capabilities"),
                footer: Text("Fetch Models reads context window length, image/vision input support, and reasoning/thinking capabilities when exposed by the provider (or infers them from model IDs).")
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Primary Translation Model")
                            .font(.caption).foregroundColor(.secondary)
                        Spacer()
                        if let info = availableModels.first(where: { $0.id == model }) {
                            ModelBadgesRow(info: info)
                        }
                    }
                    HStack {
                        TextField("e.g. gpt-4o-mini", text: $model)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Button("Browse") {
                            pickingForVision = false
                            showModelPicker = true
                        }
                        .disabled(availableModels.isEmpty)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Vision Model (Images & Direct Vision AI)")
                            .font(.caption).foregroundColor(.secondary)
                        Spacer()
                        let vID = visionModel.isEmpty ? model : visionModel
                        if let info = availableModels.first(where: { $0.id == vID }) {
                            ModelBadgesRow(info: info)
                        }
                    }
                    HStack {
                        TextField("Leave blank to reuse Primary Model", text: $visionModel)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Button("Browse") {
                            pickingForVision = true
                            showModelPicker = true
                        }
                        .disabled(availableModels.isEmpty)
                    }
                }

                HStack {
                    Button {
                        fetchNow()
                    } label: {
                        if isFetchingModels { ProgressView() } else { Text("Fetch Models (\(availableModels.count))") }
                    }
                    .disabled(isFetchingModels)

                    Spacer()

                    Button {
                        testNow()
                    } label: {
                        if isTesting { ProgressView() } else { Text("Test Profile").fontWeight(.semibold) }
                    }
                    .disabled(isTesting)
                }

                if let statusMsg {
                    Text(statusMsg)
                        .font(.caption)
                        .foregroundColor(statusIsErr ? .red : .green)
                }
            }
        }
        .navigationTitle(name.isEmpty ? "Edit Profile" : name)
        .onAppear { loadProfile() }
        .onDisappear { saveProfile() }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(
                models: availableModels,
                selectedID: pickingForVision ? visionModel : model,
                forVision: pickingForVision
            ) { chosenID in
                if pickingForVision {
                    visionModel = chosenID
                } else {
                    model = chosenID
                }
                saveProfile()
            }
        }
    }

    private func currentSnapshotProfile() -> OmniTranslateProviderProfile {
        OmniTranslateProviderProfile(
            id: profileID,
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines),
            visionModel: visionModel.trimmingCharacters(in: .whitespacesAndNewlines),
            pathMode: pathMode,
            availableModels: availableModels
        )
    }

    private func loadProfile() {
        guard let p = config.settings.providerProfiles.first(where: { $0.id == profileID }) else { return }
        name = p.name
        baseURL = p.baseURL
        apiKey = p.apiKey
        model = p.model
        visionModel = p.visionModel
        pathMode = p.pathMode
        availableModels = p.availableModels
    }

    private func saveProfile() {
        let updated = currentSnapshotProfile()
        config.update { s in
            if let idx = s.providerProfiles.firstIndex(where: { $0.id == profileID }) {
                s.providerProfiles[idx] = updated
            }
        }
    }

    private func applyPreset(name: String, url: String, model: String, vision: String) {
        if self.name.hasPrefix("Provider ") || self.name == "Default OpenAI" || self.name.isEmpty {
            self.name = name
        }
        baseURL = url
        self.model = model
        visionModel = vision
        pathMode = .auto
        saveProfile()
        statusMsg = "Applied \(name) preset."
        statusIsErr = false
    }

    private func fetchNow() {
        saveProfile()
        isFetchingModels = true
        statusMsg = nil
        OmniTranslateClient.fetchModels(settings: config.settings, profile: currentSnapshotProfile()) { res in
            DispatchQueue.main.async {
                isFetchingModels = false
                switch res {
                case let .success(list):
                    availableModels = list
                    if model.isEmpty, let first = list.first { model = first.id }
                    saveProfile()
                    let visionCount = list.filter(\.inferredSupportsVision).count
                    statusMsg = "Fetched \(list.count) model(s) (\(visionCount) with Vision)."
                    statusIsErr = false
                case let .failure(err):
                    statusMsg = err.localizedDescription
                    statusIsErr = true
                }
            }
        }
    }

    private func testNow() {
        saveProfile()
        isTesting = true
        statusMsg = nil
        OmniTranslateClient.testConnection(
            settings: config.settings,
            overrideProfile: currentSnapshotProfile(),
            overrideEngine: .customAIProfile
        ) { res in
            DispatchQueue.main.async {
                isTesting = false
                switch res {
                case let .success(msg):
                    statusMsg = msg
                    statusIsErr = false
                case let .failure(err):
                    statusMsg = err.localizedDescription
                    statusIsErr = true
                }
            }
        }
    }
}

struct ModelBadgesRow: View {
    let info: OmniTranslateModelInfo

    var body: some View {
        HStack(spacing: 4) {
            if let ctx = info.formattedContextLabel {
                badge(ctx, color: .blue)
            }
            if info.inferredSupportsVision {
                badge("Vision", color: .green)
            }
            if info.inferredSupportsReasoning {
                badge("Think", color: .purple)
            }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.16))
            .foregroundColor(color)
            .cornerRadius(4)
    }
}

struct ModelPickerSheet: View {
    let models: [OmniTranslateModelInfo]
    let selectedID: String
    let forVision: Bool
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var visionOnly = false

    private var filtered: [OmniTranslateModelInfo] {
        models.filter { info in
            if visionOnly && !info.inferredSupportsVision { return false }
            if query.isEmpty { return true }
            return info.id.localizedCaseInsensitiveContains(query)
                || (info.displayName?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Toggle("Show Vision-Capable Models Only", isOn: $visionOnly)

                ForEach(filtered) { item in
                    Button {
                        onSelect(item.id)
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.id)
                                    .font(.subheadline)
                                    .foregroundColor(.primary)
                                ModelBadgesRow(info: item)
                            }
                            Spacer()
                            if item.id == selectedID {
                                Image(systemName: "checkmark")
                                    .foregroundColor(.accentColor)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search models...")
            .navigationTitle(forVision ? "Choose Vision Model" : "Choose Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .onAppear {
                if forVision { visionOnly = true }
            }
        }
        .navigationViewStyle(.stack)
    }
}
