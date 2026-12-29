import SwiftUI

struct PrefsAIAndPromptView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var customTemplate: String = ""
    @State private var extraHint: String = ""
    @State private var seedText: String = "42"

    var body: some View {
        let s = config.settings
        Form {
            Section(
                header: Text("Language & Translation Style"),
                footer: Text("Custom Template supports {targetLanguage} and {glossary}. Override per app in Per-App Profiles.")
            ) {
                Picker("Target Language", selection: binding(\.defaultTargetLanguage)) {
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(lang)
                    }
                }

                Picker("Prompt Style", selection: binding(\.promptStyle)) {
                    ForEach(OmniTranslatePromptStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                if s.promptStyle == .custom {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Custom Prompt Template")
                            .font(.caption).foregroundColor(.secondary)
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $customTemplate)
                                .font(.system(.caption, design: .monospaced))
                                .frame(minHeight: 96)
                                .onChange(of: customTemplate) { _ in persistTexts() }
                            if customTemplate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text("Enter custom prompt template.\nSupports {targetLanguage} and {glossary}.")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(.secondary.opacity(0.65))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color.secondary.opacity(0.25), lineWidth: 1)
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Extra Global Instructions (Optional)")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("e.g. Keep RPG skill & item names in English", text: $extraHint)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: extraHint) { _ in persistTexts() }
                        .onSubmit { persistTexts() }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Temperature")
                        Spacer()
                        Text(String(format: "%.2f", s.temperature))
                            .font(.subheadline.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.temperature), in: 0.0 ... 2.0, step: 0.05)
                    HStack(spacing: 8) {
                        tempPresetButton("Exact 0.0", value: 0.0, current: s.temperature)
                        tempPresetButton("Balanced 0.25", value: 0.25, current: s.temperature)
                        tempPresetButton("Natural 0.55", value: 0.55, current: s.temperature)
                    }
                }
            }

            Section(
                header: Text("AI Dictionary / Glossary"),
                footer: Text("Terms in the global dictionary are enforced across all apps and merged with each app's own glossary.")
            ) {
                NavigationLink {
                    GlossaryManagerView(
                        title: "Global AI Dictionary",
                        entries: Binding(
                            get: { config.settings.globalGlossary },
                            set: { newList in config.update { $0.globalGlossary = newList } }
                        )
                    )
                } label: {
                    HStack {
                        Label("Manage Global Dictionary", systemImage: "book.closed.fill")
                        Spacer()
                        Text("\(s.globalGlossary.count) terms")
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section(
                header: Text("Advanced AI Tuning"),
                footer: Text("Thinking Effort sends reasoning_effort only on compatible models; Seed requests deterministic output on supported providers.")
            ) {
                DisclosureGroup {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Top-P (Nucleus Sampling)")
                            Spacer()
                            Text(String(format: "%.2f", s.topP))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.topP), in: 0.05 ... 1.0, step: 0.05)
                    }

                    Stepper("Max Output Tokens: \(s.maxTokens)", value: binding(\.maxTokens), in: 64 ... 8192, step: 64)
                    Stepper("Request Timeout: \(s.timeoutSeconds)s", value: binding(\.timeoutSeconds), in: 5 ... 180, step: 5)
                    Stepper("Dialogue Context Memory: \(s.contextWindowLines) lines", value: binding(\.contextWindowLines), in: 0 ... 10)

                    Toggle("Enable Thinking / Reasoning", isOn: binding(\.thinkingEnabled))
                    if s.thinkingEnabled {
                        Picker("Thinking Effort", selection: binding(\.thinkingEffort)) {
                            ForEach(OmniTranslateThinkingEffort.allCases, id: \.self) { effort in
                                Text(effort.displayName).tag(effort)
                            }
                        }
                    }
                    Toggle("Strip <think> Reasoning Tags", isOn: binding(\.stripThinkingTags))

                    Toggle("Use Deterministic Seed", isOn: binding(\.useSeed))
                    if s.useSeed {
                        HStack {
                            Text("Seed Value")
                            Spacer()
                            TextField("42", text: $seedText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 110)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { persistTexts() }
                                .onChange(of: seedText) { _ in persistTexts() }
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Frequency Penalty")
                            Spacer()
                            Text(String(format: "%.2f", s.frequencyPenalty))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.frequencyPenalty), in: -1.0 ... 2.0, step: 0.1)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Presence Penalty")
                            Spacer()
                            Text(String(format: "%.2f", s.presencePenalty))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.presencePenalty), in: -1.0 ... 2.0, step: 0.1)
                    }
                } label: {
                    HStack {
                        Text("Sampling, Limits & Reasoning")
                        Spacer()
                        Text("\(s.maxTokens) tok · \(s.thinkingEnabled ? "Think ON" : "NoThink")")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("AI Params & Prompts")
        .onAppear {
            customTemplate = config.settings.customPromptTemplate
            extraHint = config.settings.customSystemPrompt
            seedText = String(config.settings.seedValue)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            persistTexts()
        }
        .onDisappear { persistTexts() }
    }

    private func persistTexts() {
        let tpl = customTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        let hint = extraHint.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedSeed = Int(seedText.trimmingCharacters(in: .whitespacesAndNewlines))
        let cur = config.settings
        guard cur.customPromptTemplate != tpl
            || cur.customSystemPrompt != hint
            || (parsedSeed != nil && cur.seedValue != parsedSeed)
        else { return }
        config.update { s in
            s.customPromptTemplate = tpl
            s.customSystemPrompt = hint
            if let parsedSeed {
                s.seedValue = parsedSeed
            }
        }
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }

    private func tempPresetButton(_ label: String, value: Double, current: Double) -> some View {
        let isSelected = abs(current - value) < 0.03
        return Button {
            config.update { $0.temperature = value }
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundColor(isSelected ? .white : .blue)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? Color.blue : Color.blue.opacity(0.12))
                .cornerRadius(8)
        }
        .buttonStyle(.borderless)
    }
}

// MARK: - Reusable Glossary / Dictionary Manager (Global & Per-App)

struct GlossaryManagerView: View {
    let title: String
    @Binding var entries: [OmniTranslateGlossaryEntry]

    @State private var newSource = ""
    @State private var newTarget = ""
    @State private var newNote = ""
    @State private var showBulkImport = false
    @State private var bulkText = ""

    var body: some View {
        Form {
            Section(header: Text("Add New Term")) {
                TextField("Original term (e.g. HP, Nakama, 剣)", text: $newSource)
                    .textFieldStyle(.roundedBorder)
                TextField("Translation (e.g. Máu, Đồng đội, Kiếm)", text: $newTarget)
                    .textFieldStyle(.roundedBorder)
                TextField("Context note (optional, e.g. male protagonist)", text: $newNote)
                    .textFieldStyle(.roundedBorder)

                Button {
                    let s = newSource.trimmingCharacters(in: .whitespacesAndNewlines)
                    let t = newTarget.trimmingCharacters(in: .whitespacesAndNewlines)
                    let n = newNote.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !s.isEmpty, !t.isEmpty else { return }
                    entries.insert(OmniTranslateGlossaryEntry(source: s, target: t, note: n, enabled: true), at: 0)
                    newSource = ""
                    newTarget = ""
                    newNote = ""
                } label: {
                    Label("Add Term to Dictionary", systemImage: "plus.circle.fill")
                }
                .disabled(newSource.trimmingCharacters(in: .whitespaces).isEmpty || newTarget.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            Section(header: Text("Saved Terms (\(entries.count))")) {
                if entries.isEmpty {
                    Text("No dictionary terms yet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach($entries) { $entry in
                        HStack {
                            Toggle(isOn: $entry.enabled) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(entry.source)  →  \(entry.target)")
                                        .font(.subheadline)
                                    if !entry.note.isEmpty {
                                        Text(entry.note)
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        entries.remove(atOffsets: offsets)
                    }
                }
            }

            Section(header: Text("Bulk Import / Export")) {
                Button("Bulk Import / Edit Lines (Original = Translation)") {
                    bulkText = entries.map(\.formattedPromptLine).joined(separator: "\n")
                    showBulkImport = true
                }

                Button("Copy All Terms to Clipboard") {
                    UIPasteboard.general.string = entries.map(\.formattedPromptLine).joined(separator: "\n")
                }
                .disabled(entries.isEmpty)
            }
        }
        .navigationTitle(title)
        .sheet(isPresented: $showBulkImport) {
            NavigationView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("One entry per line in format: Original = Translation")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                    TextEditor(text: $bulkText)
                        .font(.system(.callout, design: .monospaced))
                        .padding(8)
                }
                .navigationTitle("Bulk Dictionary Editor")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showBulkImport = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Replace List") {
                            // Keep identity and the enabled flag of terms whose source text is unchanged,
                            // so bulk-editing doesn't silently re-enable disabled terms.
                            let previous = Dictionary(
                                entries.map { ($0.source.lowercased(), $0) },
                                uniquingKeysWith: { first, _ in first }
                            )
                            entries = OmniTranslateGlossaryEntry.parseLines(bulkText).map { parsed in
                                guard let old = previous[parsed.source.lowercased()] else { return parsed }
                                var merged = parsed
                                merged.id = old.id
                                merged.enabled = old.enabled
                                return merged
                            }
                            showBulkImport = false
                        }
                    }
                }
            }
            .navigationViewStyle(.stack)
        }
    }
}
