import SwiftUI

struct InstalledAppItem: Identifiable, Hashable {
    var id: String { bundleID }
    let bundleID: String
    let name: String
}

enum InstalledAppsLoader {
    static func loadInstalledApps() -> [InstalledAppItem] {
        guard let wsClass = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type,
              let ws = wsClass.perform(NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue(),
              let rawList = ws.perform(NSSelectorFromString("allInstalledApplications"))?.takeUnretainedValue() as? [NSObject]
        else {
            return []
        }

        var items: [InstalledAppItem] = []
        let appIDSel = NSSelectorFromString("applicationIdentifier")
        let nameSel = NSSelectorFromString("localizedName")
        let typeSel = NSSelectorFromString("applicationType")

        for proxy in rawList {
            guard proxy.responds(to: appIDSel),
                  let bid = proxy.perform(appIDSel)?.takeUnretainedValue() as? String,
                  !bid.isEmpty
            else { continue }

            let appType = proxy.responds(to: typeSel)
                ? (proxy.perform(typeSel)?.takeUnretainedValue() as? String ?? "")
                : ""
            if appType == "Internal" || bid.hasPrefix("com.apple.internal") {
                continue
            }

            let name = (proxy.responds(to: nameSel)
                ? (proxy.perform(nameSel)?.takeUnretainedValue() as? String)
                : nil) ?? bid

            items.append(InstalledAppItem(bundleID: bid, name: name))
        }
        return items.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct PrefsPerAppView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var showAddSheet = false

    var body: some View {
        Form {
            Section(
                header: Text("Per-App Profiles & Overrides"),
                footer: Text("Customize AI provider, language, OCR/Vision mode, custom prompt, dictionary terms, font, colors, and opacity independently for any game or app.")
            ) {
                Button {
                    showAddSheet = true
                } label: {
                    Label("Add App or Game Profile", systemImage: "plus.app.fill")
                }

                if config.settings.appOverrides.isEmpty {
                    Text("No app-specific profiles yet. Tap above to customize an app or game.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(config.settings.appOverrides) { ov in
                        NavigationLink {
                            PerAppOverrideEditorView(bundleID: ov.bundleID)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(ov.appName.isEmpty ? ov.bundleID : ov.appName)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Spacer()
                                    if let en = ov.enabled {
                                        Text(en ? "ON" : "OFF")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundColor(en ? .green : .red)
                                    }
                                }
                                Text(summary(for: ov))
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .onDelete { offsets in
                        config.update { $0.appOverrides.remove(atOffsets: offsets) }
                    }
                }
            }
        }
        .navigationTitle("Per-App Profiles")
        .sheet(isPresented: $showAddSheet) {
            AddAppOverrideSheet { bundleID, appName in
                addOrSelectApp(bundleID: bundleID, appName: appName)
            }
        }
    }

    private func summary(for ov: OmniTranslateAppOverride) -> String {
        var parts: [String] = [ov.bundleID]
        if let lang = ov.targetLanguage { parts.append(lang) }
        if let mode = ov.recognitionMode { parts.append(mode.shortName) }
        if let style = ov.promptStyle { parts.append(style.displayName) }
        if !ov.glossaryEntries.isEmpty { parts.append("\(ov.glossaryEntries.count) terms") }
        return parts.joined(separator: " · ")
    }

    private func addOrSelectApp(bundleID: String, appName: String) {
        let bid = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bid.isEmpty else { return }
        config.update { s in
            if !s.appOverrides.contains(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame }) {
                s.appOverrides.append(OmniTranslateAppOverride(bundleID: bid, appName: appName.isEmpty ? bid : appName))
            }
        }
    }
}

struct AddAppOverrideSheet: View {
    let onPick: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var installedApps: [InstalledAppItem] = []
    @State private var query = ""
    @State private var manualBundleID = ""
    @State private var manualName = ""

    private var filtered: [InstalledAppItem] {
        if query.isEmpty { return installedApps }
        return installedApps.filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("Manual Bundle ID")) {
                    TextField("App Name (optional, e.g. Genshin Impact)", text: $manualName)
                    TextField("Bundle ID (e.g. com.miHoYo.GenshinImpact)", text: $manualBundleID)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("Add Custom Bundle ID") {
                        onPick(manualBundleID, manualName)
                        dismiss()
                    }
                    .disabled(manualBundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if !filtered.isEmpty {
                    Section(header: Text("Installed Apps (\(filtered.count))")) {
                        ForEach(filtered) { app in
                            Button {
                                onPick(app.bundleID, app.name)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name)
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                    Text(app.bundleID)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Search installed apps or bundle IDs...")
            .navigationTitle("Add App Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onAppear {
                if installedApps.isEmpty {
                    installedApps = InstalledAppsLoader.loadInstalledApps()
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

// MARK: - Per-App Override Editor

struct PerAppOverrideEditorView: View {
    let bundleID: String
    @ObservedObject private var config = OmniTranslateConfig.shared

    private let languages = [
        "Vietnamese", "English", "Chinese", "Japanese", "Korean",
        "Thai", "Indonesian", "French", "German", "Spanish", "Russian", "Portuguese",
    ]

    private var index: Int? {
        config.settings.appOverrides.firstIndex { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private var current: OmniTranslateAppOverride {
        if let idx = index { return config.settings.appOverrides[idx] }
        return OmniTranslateAppOverride(bundleID: bundleID, appName: bundleID)
    }

    var body: some View {
        let ov = current
        Form {
            Section(header: Text("App Identity & Status")) {
                TextField("Display Name", text: appBinding(\.appName))
                Text(ov.bundleID)
                    .font(.caption)
                    .foregroundColor(.secondary)

                Picker("Enable State", selection: optionalBoolBinding(\.enabled)) {
                    Text("Inherit Global").tag(Optional<Bool>.none)
                    Text("Always Enabled").tag(Optional<Bool>.some(true))
                    Text("Disabled for This App").tag(Optional<Bool>.some(false))
                }
            }

            Section(header: Text("Engine, AI Profile & Language")) {
                Picker("Translation Engine", selection: optionalBinding(\.engineKind)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateEngineKind>.none)
                    ForEach(OmniTranslateEngineKind.allCases, id: \.self) { k in
                        Text(k.displayName).tag(Optional<OmniTranslateEngineKind>.some(k))
                    }
                }

                Picker("AI Provider Profile", selection: optionalBinding(\.profileID)) {
                    Text("Inherit Global Active").tag(Optional<UUID>.none)
                    ForEach(config.settings.providerProfiles) { p in
                        Text(p.name).tag(Optional<UUID>.some(p.id))
                    }
                }

                TextField("Model Override (blank = profile default)", text: optionalStringBinding(\.modelOverride))
                    .autocapitalization(.none).disableAutocorrection(true)

                TextField("Vision Model Override (blank = default)", text: optionalStringBinding(\.visionModelOverride))
                    .autocapitalization(.none).disableAutocorrection(true)

                Picker("Target Language", selection: optionalBinding(\.targetLanguage)) {
                    Text("Inherit Global").tag(Optional<String>.none)
                    ForEach(languages, id: \.self) { lang in
                        Text(lang).tag(Optional<String>.some(lang))
                    }
                }

                Picker("Text Recognition", selection: optionalBinding(\.recognitionMode)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateRecognitionMode>.none)
                    ForEach(OmniTranslateRecognitionMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(Optional<OmniTranslateRecognitionMode>.some(m))
                    }
                }
            }

            Section(
                header: Text("Custom Prompt & Dictionary for This App"),
                footer: Text("App dictionary terms are merged with the Global Dictionary when translating inside this app.")
            ) {
                Picker("Prompt Style", selection: optionalBinding(\.promptStyle)) {
                    Text("Inherit Global").tag(Optional<OmniTranslatePromptStyle>.none)
                    ForEach(OmniTranslatePromptStyle.allCases, id: \.self) { st in
                        Text(st.displayName).tag(Optional<OmniTranslatePromptStyle>.some(st))
                    }
                }

                if ov.promptStyle == .custom {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Custom Prompt Template ({targetLanguage}, {glossary})")
                            .font(.caption).foregroundColor(.secondary)
                        TextEditor(text: optionalStringBinding(\.customPromptTemplate))
                            .font(.system(.caption, design: .monospaced))
                            .frame(minHeight: 88)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Extra Instructions for This App (Optional)")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("e.g. Translate character dialogue casually", text: optionalStringBinding(\.customSystemPrompt))
                        .textFieldStyle(.roundedBorder)
                }

                NavigationLink {
                    GlossaryManagerView(
                        title: "\(ov.appName) Dictionary",
                        entries: Binding(
                            get: { current.glossaryEntries },
                            set: { newList in updateOverride { $0.glossaryEntries = newList } }
                        )
                    )
                } label: {
                    HStack {
                        Label("App-Specific Dictionary", systemImage: "book.fill")
                        Spacer()
                        Text("\(ov.glossaryEntries.count) terms")
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section(header: Text("Appearance & Eviction Override")) {
                Picker("Overlay Style", selection: optionalBinding(\.overlayStyle)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateOverlayStyle>.none)
                    ForEach(OmniTranslateOverlayStyle.allCases, id: \.self) { st in
                        Text(st.displayName).tag(Optional<OmniTranslateOverlayStyle>.some(st))
                    }
                }

                Picker("Text Color Mode", selection: optionalBinding(\.textColorMode)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateTextColorMode>.none)
                    ForEach(OmniTranslateTextColorMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(Optional<OmniTranslateTextColorMode>.some(m))
                    }
                }

                if ov.textColorMode == .custom {
                    ColorPicker("Custom Text Color", selection: appColorBinding(\.customTextColorHex, fallback: "#FFFFFF"), supportsOpacity: false)
                }

                if ov.overlayStyle == .customColor {
                    ColorPicker("Custom Background Color", selection: appColorBinding(\.customBgColorHex, fallback: "#10141C"), supportsOpacity: false)
                }

                Picker("Font Family", selection: optionalBinding(\.fontFamily)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateFontFamily>.none)
                    ForEach(OmniTranslateFontFamily.allCases, id: \.self) { f in
                        Text(f.displayName).tag(Optional<OmniTranslateFontFamily>.some(f))
                    }
                }

                Picker("Font Size Mode", selection: optionalBinding(\.fontSizeMode)) {
                    Text("Inherit Global").tag(Optional<OmniTranslateFontSizeMode>.none)
                    ForEach(OmniTranslateFontSizeMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(Optional<OmniTranslateFontSizeMode>.some(m))
                    }
                }

                if ov.fontSizeMode == .fixed {
                    VStack(alignment: .leading, spacing: 4) {
                        let sz = ov.fixedFontSize ?? config.settings.fixedFontSize
                        HStack {
                            Text("Fixed Font Size")
                            Spacer()
                            Text("\(Int(sz)) pt").foregroundColor(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { current.fixedFontSize ?? config.settings.fixedFontSize },
                                set: { val in updateOverride { $0.fixedFontSize = val } }
                            ),
                            in: 9 ... 32,
                            step: 1
                        )
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    let op = ov.bgOpacity ?? config.settings.bgOpacity
                    HStack {
                        Text("Background Opacity")
                        Spacer()
                        Text("\(Int(op * 100))%").foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { current.bgOpacity ?? config.settings.bgOpacity },
                            set: { val in updateOverride { $0.bgOpacity = val } }
                        ),
                        in: 0.0 ... 1.0,
                        step: 0.05
                    )
                }

                VStack(alignment: .leading, spacing: 4) {
                    let top = ov.textOpacity ?? config.settings.textOpacity
                    HStack {
                        Text("Text Opacity")
                        Spacer()
                        Text("\(Int(top * 100))%").foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { current.textOpacity ?? config.settings.textOpacity },
                            set: { val in updateOverride { $0.textOpacity = val } }
                        ),
                        in: 0.20 ... 1.0,
                        step: 0.05
                    )
                }

                Picker("Instant Clear Old Text", selection: optionalBoolBinding(\.instantClearOnChange)) {
                    Text("Inherit Global").tag(Optional<Bool>.none)
                    Text("On").tag(Optional<Bool>.some(true))
                    Text("Off").tag(Optional<Bool>.some(false))
                }
            }

            Section {
                Button(role: .destructive) {
                    config.update { s in
                        s.appOverrides.removeAll { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
                    }
                } label: {
                    Text("Reset & Remove This App Profile")
                }
            }
        }
        .navigationTitle(ov.appName.isEmpty ? bundleID : ov.appName)
    }

    private func updateOverride(_ mutate: (inout OmniTranslateAppOverride) -> Void) {
        config.update { s in
            if let idx = s.appOverrides.firstIndex(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) {
                mutate(&s.appOverrides[idx])
            } else {
                var created = OmniTranslateAppOverride(bundleID: bundleID, appName: bundleID)
                mutate(&created)
                s.appOverrides.append(created)
            }
        }
    }

    private func appBinding<T>(_ kp: WritableKeyPath<OmniTranslateAppOverride, T>) -> Binding<T> {
        Binding(
            get: { current[keyPath: kp] },
            set: { val in updateOverride { $0[keyPath: kp] = val } }
        )
    }

    private func optionalBinding<T: Hashable>(_ kp: WritableKeyPath<OmniTranslateAppOverride, T?>) -> Binding<T?> {
        Binding(
            get: { current[keyPath: kp] },
            set: { val in updateOverride { $0[keyPath: kp] = val } }
        )
    }

    private func optionalBoolBinding(_ kp: WritableKeyPath<OmniTranslateAppOverride, Bool?>) -> Binding<Bool?> {
        Binding(
            get: { current[keyPath: kp] },
            set: { val in updateOverride { $0[keyPath: kp] = val } }
        )
    }

    private func optionalStringBinding(_ kp: WritableKeyPath<OmniTranslateAppOverride, String?>) -> Binding<String> {
        Binding(
            get: { current[keyPath: kp] ?? "" },
            set: { val in
                let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
                updateOverride { $0[keyPath: kp] = trimmed.isEmpty ? nil : val }
            }
        )
    }

    private func appColorBinding(_ kp: WritableKeyPath<OmniTranslateAppOverride, String?>, fallback: String) -> Binding<Color> {
        Binding(
            get: { Color(UIColor(otHex: current[keyPath: kp] ?? fallback) ?? .white) },
            set: { newColor in
                let hex = UIColor(newColor).otHexString
                updateOverride { $0[keyPath: kp] = hex }
            }
        )
    }
}
