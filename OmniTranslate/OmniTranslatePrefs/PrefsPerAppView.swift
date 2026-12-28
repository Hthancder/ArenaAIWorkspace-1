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
                                HStack(spacing: 6) {
                                    Text(ov.appName.isEmpty ? ov.bundleID : ov.appName)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    if ov.overrideCount > 0 {
                                        Text("\(ov.overrideCount) custom")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(.orange)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.14))
                                            .cornerRadius(5)
                                    }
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
        if let ocr = ov.ocrEngine { parts.append(ocr.shortName) }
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
    @Environment(\.dismiss) private var dismiss

    @State private var showModelPicker = false
    @State private var showVisionPicker = false
    @State private var showFallbackAddPicker = false
    @State private var ignorePhrasesText = ""
    @State private var expandAIModels = false
    @State private var expandOCR = false
    @State private var expandAppearance = false
    @State private var expandBehavior = false

    private var index: Int? {
        config.settings.appOverrides.firstIndex { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    private var current: OmniTranslateAppOverride {
        if let idx = index { return config.settings.appOverrides[idx] }
        return OmniTranslateAppOverride(bundleID: bundleID, appName: bundleID)
    }

    private var effectiveProfile: OmniTranslateProviderProfile? {
        if let pid = current.profileID, let found = config.settings.providerProfiles.first(where: { $0.id == pid }) {
            return found
        }
        return config.settings.activeProfile
    }

    private func aiModelsCount(_ ov: OmniTranslateAppOverride) -> Int {
        var c = 0
        if !(ov.modelOverride ?? "").isEmpty { c += 1 }
        if !(ov.visionModelOverride ?? "").isEmpty { c += 1 }
        if !(ov.fallbackModelsOverride ?? []).isEmpty { c += 1 }
        if ov.promptStyle != nil { c += 1 }
        if !(ov.customPromptTemplate ?? "").isEmpty { c += 1 }
        if !(ov.customSystemPrompt ?? "").isEmpty { c += 1 }
        if !ov.glossaryEntries.isEmpty { c += 1 }
        return c
    }

    private func ocrOverrideCount(_ ov: OmniTranslateAppOverride) -> Int {
        var c = 0
        if ov.ocrEngine != nil { c += 1 }
        if ov.recognitionMode != nil { c += 1 }
        if ov.ocrAutoDetectLanguage != nil { c += 1 }
        if ov.ignorePureNumbers != nil { c += 1 }
        if ov.minTextHeightPercent != nil { c += 1 }
        if ov.maxTextHeightPercent != nil { c += 1 }
        if ov.minOCRConfidence != nil { c += 1 }
        if !(ov.ignorePhrases ?? []).isEmpty { c += 1 }
        return c
    }

    private func appearanceOverrideCount(_ ov: OmniTranslateAppOverride) -> Int {
        var c = 0
        if ov.layoutModeRaw != nil { c += 1 }
        if ov.overlayStyle != nil { c += 1 }
        if ov.textColorMode != nil { c += 1 }
        if ov.fontFamily != nil { c += 1 }
        if ov.fontSizeMode != nil { c += 1 }
        if ov.bgOpacity != nil { c += 1 }
        if ov.textOpacity != nil { c += 1 }
        if ov.dualLanguageSubtitle != nil { c += 1 }
        if ov.enableOverlayBlur != nil { c += 1 }
        return c
    }

    private func behaviorOverrideCount(_ ov: OmniTranslateAppOverride) -> Int {
        var c = 0
        if ov.instantClearOnChange != nil { c += 1 }
        if ov.typewriterDebounceEnabled != nil { c += 1 }
        if ov.passThroughTouches != nil { c += 1 }
        if ov.showRegionGuides != nil { c += 1 }
        if ov.persistentCacheEnabled != nil { c += 1 }
        return c
    }

    var body: some View {
        let ov = current
        Form {
            Section(header: Text("App Identity & Status")) {
                TextField("Display Name", text: appBinding(\.appName))
                HStack {
                    Text(ov.bundleID)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(ov.overrideCount == 0 ? "All Inherit" : "\(ov.overrideCount) Override(s)")
                        .font(.caption2.bold())
                        .foregroundColor(ov.overrideCount == 0 ? .secondary : .orange)
                }

                Picker("Enable State", selection: optionalBoolBinding(\.enabled)) {
                    Text("Inherit Global").tag(Optional<Bool>.none)
                    Text("Always Enabled").tag(Optional<Bool>.some(true))
                    Text("Disabled for This App").tag(Optional<Bool>.some(false))
                }
            }

            Section(
                header: Text("Quick App Overrides"),
                footer: Text("Settings left on Inherit Global automatically follow your main settings.")
            ) {
                Picker("Target Language", selection: optionalBinding(\.targetLanguage)) {
                    Text("Inherit Global").tag(Optional<String>.none)
                    ForEach(OmniTranslateConfig.supportedLanguages, id: \.self) { lang in
                        Text(lang).tag(Optional<String>.some(lang))
                    }
                }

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

                VStack(alignment: .leading, spacing: 4) {
                    let iv = ov.scanIntervalSeconds ?? config.settings.defaultScanIntervalSeconds
                    HStack {
                        Text("Scan Speed Interval")
                        Spacer()
                        Text(ov.scanIntervalSeconds == nil ? String(format: "Inherit (%.2fs)", iv) : String(format: "%.2fs", iv))
                            .foregroundColor(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { current.scanIntervalSeconds ?? config.settings.defaultScanIntervalSeconds },
                            set: { val in updateOverride { $0.scanIntervalSeconds = val } }
                        ),
                        in: 0.45 ... 3.5,
                        step: 0.05
                    )
                }
            }

            Section(header: Text("Detailed Category Overrides")) {
                DisclosureGroup(isExpanded: $expandAIModels) {
                    HStack {
                        TextField("Model Override (blank = profile default)", text: optionalStringBinding(\.modelOverride))
                            .autocapitalization(.none).disableAutocorrection(true)
                        Button("Select") { showModelPicker = true }
                    }

                    HStack {
                        TextField("Vision Model Override (blank = default)", text: optionalStringBinding(\.visionModelOverride))
                            .autocapitalization(.none).disableAutocorrection(true)
                        Button("Select") { showVisionPicker = true }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Fallback AI Models (This App)")
                                .font(.subheadline)
                            Spacer()
                            Button {
                                showFallbackAddPicker = true
                            } label: {
                                Label("Add", systemImage: "plus.circle.fill")
                                    .font(.subheadline)
                            }
                        }
                        let fbList = ov.fallbackModelsOverride ?? []
                        if fbList.isEmpty {
                            Text("Inheriting global profile fallback models")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(Array(fbList.enumerated()), id: \.offset) { idx, name in
                                HStack {
                                    Text("#\(idx + 1) \(name)")
                                        .font(.caption)
                                    Spacer()
                                    Button {
                                        updateOverride { appOv in
                                            var arr = appOv.fallbackModelsOverride ?? []
                                            if arr.indices.contains(idx) {
                                                arr.remove(at: idx)
                                            }
                                            appOv.fallbackModelsOverride = arr.isEmpty ? nil : arr
                                        }
                                    } label: {
                                        Image(systemName: "minus.circle.fill").foregroundColor(.red)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                    }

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
                            ZStack(alignment: .topLeading) {
                                TextEditor(text: optionalStringBinding(\.customPromptTemplate))
                                    .font(.system(.caption, design: .monospaced))
                                    .frame(minHeight: 88)
                                if (ov.customPromptTemplate ?? "").isEmpty {
                                    Text("Leave blank to inherit global template.\nSupports {targetLanguage} and {glossary}.")
                                        .font(.system(.caption, design: .monospaced))
                                        .foregroundColor(.secondary.opacity(0.65))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 8)
                                        .allowsHitTesting(false)
                                }
                            }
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
                } label: {
                    overrideGroupHeader(title: "AI Models, Prompt & Dictionary", count: aiModelsCount(ov), icon: "sparkles", color: .purple)
                }

                DisclosureGroup(isExpanded: $expandOCR) {
                    Picker("OCR Engine", selection: Binding<OmniTranslateOCREngine?>(
                        get: {
                            guard let raw = current.ocrEngine else { return nil }
                            return raw.isSupportedOnCurrentIOS ? raw : .appleAccurate
                        },
                        set: { newVal in
                            updateOverride { $0.ocrEngine = newVal }
                        }
                    )) {
                        Text("Inherit Global").tag(Optional<OmniTranslateOCREngine>.none)
                        ForEach(OmniTranslateOCREngine.availableForCurrentIOS, id: \.self) { eng in
                            Text(eng.displayName).tag(Optional<OmniTranslateOCREngine>.some(eng))
                        }
                    }

                    Picker("Recognition Pipeline", selection: optionalBinding(\.recognitionMode)) {
                        Text("Inherit Global").tag(Optional<OmniTranslateRecognitionMode>.none)
                        ForEach(OmniTranslateRecognitionMode.allCases, id: \.self) { m in
                            Text(m.displayName).tag(Optional<OmniTranslateRecognitionMode>.some(m))
                        }
                    }

                    if OmniTranslateSystemCapabilities.isIOS16OrLater {
                        Picker("Auto-Detect OCR Language (iOS 16+)", selection: optionalBoolBinding(\.ocrAutoDetectLanguage)) {
                            Text("Inherit Global").tag(Optional<Bool>.none)
                            Text("On").tag(Optional<Bool>.some(true))
                            Text("Off").tag(Optional<Bool>.some(false))
                        }
                    }

                    Picker("Ignore Pure Numbers / FPS / HP", selection: optionalBoolBinding(\.ignorePureNumbers)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        let minP = ov.minTextHeightPercent ?? config.settings.minTextHeightPercent
                        HStack {
                            Text("Min Text Height (%)")
                            Spacer()
                            Text(ov.minTextHeightPercent == nil ? String(format: "Inherit (%.1f%%)", minP) : String(format: "%.1f%%", minP))
                                .foregroundColor(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { current.minTextHeightPercent ?? config.settings.minTextHeightPercent },
                                set: { val in updateOverride { $0.minTextHeightPercent = val } }
                            ),
                            in: 0.0 ... 8.0,
                            step: 0.1
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        let rawMax = ov.maxTextHeightPercent ?? config.settings.maxTextHeightPercent
                        HStack {
                            Text("Max Text Height (%)")
                            Spacer()
                            Text(rawMax >= 34.8 ? (ov.maxTextHeightPercent == nil ? "Inherit (Unlimited)" : "Unlimited") : String(format: "%.1f%%", rawMax))
                                .foregroundColor(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: {
                                    let raw = current.maxTextHeightPercent ?? config.settings.maxTextHeightPercent
                                    return raw >= 35.0 ? 35.0 : max(2.0, raw)
                                },
                                set: { val in updateOverride { $0.maxTextHeightPercent = val >= 34.8 ? 100.0 : val } }
                            ),
                            in: 2.0 ... 35.0,
                            step: 0.2
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        let conf = ov.minOCRConfidence ?? config.settings.minOCRConfidence
                        HStack {
                            Text("Min OCR Clarity (%)")
                            Spacer()
                            Text(ov.minOCRConfidence == nil ? "Inherit (\(Int(round(conf * 100)))%)" : "\(Int(round(conf * 100)))%")
                                .foregroundColor(.secondary)
                        }
                        Slider(
                            value: Binding(
                                get: { current.minOCRConfidence ?? config.settings.minOCRConfidence },
                                set: { val in updateOverride { $0.minOCRConfidence = val } }
                            ),
                            in: 0.0 ... 0.95,
                            step: 0.05
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Ignored Phrases for This App (comma-separated)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("e.g. MENU, BOSS, LV.99", text: $ignorePhrasesText)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: ignorePhrasesText) { _ in saveIgnorePhrasesText() }
                            .onSubmit { saveIgnorePhrasesText() }
                    }

                    if ov.minTextHeightPercent != nil || ov.maxTextHeightPercent != nil || ov.minOCRConfidence != nil {
                        Button("Reset Thresholds to Global") {
                            updateOverride {
                                $0.minTextHeightPercent = nil
                                $0.maxTextHeightPercent = nil
                                $0.minOCRConfidence = nil
                            }
                        }
                    }
                } label: {
                    overrideGroupHeader(title: "OCR Engine & Filters", count: ocrOverrideCount(ov), icon: "text.viewfinder", color: .orange)
                }

                DisclosureGroup(isExpanded: $expandAppearance) {
                    Picker("Default Overlay Layout", selection: Binding<String?>(
                        get: {
                            guard let raw = current.layoutModeRaw else { return nil }
                            return (raw == "subtitle" || raw == "subtitle_dock") ? "subtitle" : "tight"
                        },
                        set: { newVal in updateOverride { $0.layoutModeRaw = newVal } }
                    )) {
                        Text("Inherit Global").tag(Optional<String>.none)
                        Text("On-Screen Floating").tag(Optional<String>.some("tight"))
                        Text("Bottom Subtitle Box").tag(Optional<String>.some("subtitle"))
                    }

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
                                in: 9 ... 48,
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

                    Picker("Dual-Language Subtitle", selection: optionalBoolBinding(\.dualLanguageSubtitle)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    Picker("Blur Effect (High GPU)", selection: optionalBoolBinding(\.enableOverlayBlur)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off (Fast)").tag(Optional<Bool>.some(false))
                    }
                } label: {
                    overrideGroupHeader(title: "Appearance & Layout", count: appearanceOverrideCount(ov), icon: "paintbrush.fill", color: .pink)
                }

                DisclosureGroup(isExpanded: $expandBehavior) {
                    Picker("Instant Clear Old Text", selection: optionalBoolBinding(\.instantClearOnChange)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    Picker("Typewriter Dialogue Debounce", selection: optionalBoolBinding(\.typewriterDebounceEnabled)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    Picker("Pass-Through Touches", selection: optionalBoolBinding(\.passThroughTouches)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    Picker("Show Region Outlines", selection: optionalBoolBinding(\.showRegionGuides)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }

                    Picker("Persistent Per-Game Cache", selection: optionalBoolBinding(\.persistentCacheEnabled)) {
                        Text("Inherit Global").tag(Optional<Bool>.none)
                        Text("On").tag(Optional<Bool>.some(true))
                        Text("Off").tag(Optional<Bool>.some(false))
                    }
                } label: {
                    overrideGroupHeader(title: "Realtime Behavior & Cache", count: behaviorOverrideCount(ov), icon: "speedometer", color: .teal)
                }
            }

            Section {
                if ov.overrideCount > 0 {
                    Button {
                        updateOverride { $0.resetOverrides(keepGlossary: true) }
                    } label: {
                        Label("Reset Overrides to Inherit Global", systemImage: "arrow.counterclockwise")
                    }
                }

                Button(role: .destructive) {
                    config.update { s in
                        s.appOverrides.removeAll { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
                    }
                    dismiss()
                } label: {
                    Text("Delete This App Profile")
                }
            }
        }
        .navigationTitle(ov.appName.isEmpty ? bundleID : ov.appName)
        .onAppear {
            ignorePhrasesText = (current.ignorePhrases ?? []).joined(separator: ", ")
            if aiModelsCount(ov) > 0 { expandAIModels = true }
            if ocrOverrideCount(ov) > 0 { expandOCR = true }
            if appearanceOverrideCount(ov) > 0 { expandAppearance = true }
            if behaviorOverrideCount(ov) > 0 { expandBehavior = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveIgnorePhrasesText()
        }
        .onDisappear {
            saveIgnorePhrasesText()
        }
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(
                title: "Model Override for \(ov.appName)",
                models: effectiveProfile?.availableModels ?? [],
                baseURL: effectiveProfile?.baseURL ?? config.settings.baseURL,
                apiKey: effectiveProfile?.apiKey ?? config.settings.apiKey,
                pathMode: effectiveProfile?.pathMode ?? config.settings.pathMode,
                selectedID: optionalStringBinding(\.modelOverride),
                visionOnly: false,
                onFetchedModels: { fetched in
                    saveFetchedModelsToEffectiveProfile(fetched)
                }
            )
        }
        .sheet(isPresented: $showVisionPicker) {
            ModelPickerSheet(
                title: "Vision Override for \(ov.appName)",
                models: effectiveProfile?.availableModels ?? [],
                baseURL: effectiveProfile?.baseURL ?? config.settings.baseURL,
                apiKey: effectiveProfile?.apiKey ?? config.settings.apiKey,
                pathMode: effectiveProfile?.pathMode ?? config.settings.pathMode,
                selectedID: optionalStringBinding(\.visionModelOverride),
                visionOnly: true,
                onFetchedModels: { fetched in
                    saveFetchedModelsToEffectiveProfile(fetched)
                }
            )
        }
        .sheet(isPresented: $showFallbackAddPicker) {
            ModelPickerSheet(
                title: "Add Fallback Model",
                models: effectiveProfile?.availableModels ?? [],
                baseURL: effectiveProfile?.baseURL ?? config.settings.baseURL,
                apiKey: effectiveProfile?.apiKey ?? config.settings.apiKey,
                pathMode: effectiveProfile?.pathMode ?? config.settings.pathMode,
                selectedID: Binding(
                    get: { "" },
                    set: { val in
                        let clean = val.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        updateOverride { appOv in
                            var arr = appOv.fallbackModelsOverride ?? []
                            if !arr.contains(clean) {
                                arr.append(clean)
                            }
                            appOv.fallbackModelsOverride = arr
                        }
                    }
                ),
                visionOnly: false,
                onFetchedModels: { fetched in
                    saveFetchedModelsToEffectiveProfile(fetched)
                }
            )
        }
    }

    @ViewBuilder
    private func overrideGroupHeader(title: String, count: Int, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 22)
            Text(title)
                .font(.subheadline.weight(.medium))
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.caption2.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(color)
                    .cornerRadius(6)
            }
        }
    }

    private func saveIgnorePhrasesText() {
        let items = ignorePhrasesText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let target: [String]? = items.isEmpty ? nil : items
        if current.ignorePhrases != target {
            updateOverride { $0.ignorePhrases = target }
        }
    }

    private func saveFetchedModelsToEffectiveProfile(_ fetched: [OmniTranslateModelInfo]) {
        guard let targetID = effectiveProfile?.id else { return }
        config.update { s in
            if let idx = s.providerProfiles.firstIndex(where: { $0.id == targetID }) {
                s.providerProfiles[idx].availableModels = fetched
            }
        }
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
