import SwiftUI

struct PrefsAppearanceView: View {
    @ObservedObject private var config = OmniTranslateConfig.shared
    @State private var showFontBrowser = false
    @State private var previewBgIndex: Int = 0

    private let previewBackgrounds: [(name: String, colors: [Color])] = [
        ("Dark Game", [Color(red: 0.11, green: 0.18, blue: 0.28), Color(red: 0.22, green: 0.14, blue: 0.28)]),
        ("Bright Sky", [Color(red: 0.62, green: 0.80, blue: 0.96), Color(red: 0.86, green: 0.92, blue: 0.98)]),
        ("Boss UI", [Color(red: 0.42, green: 0.12, blue: 0.14), Color(red: 0.16, green: 0.08, blue: 0.10)]),
    ]

    var body: some View {
        let s = config.settings
        Form {
            Section(header: Text("Live Overlay Preview")) {
                VStack(spacing: 8) {
                    ZStack {
                        LinearGradient(
                            colors: previewBackgrounds[previewBgIndex].colors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(height: 112)
                        .cornerRadius(12)

                        previewOverlayBox(s)
                            .padding(14)
                    }

                    Picker("Preview Scene", selection: $previewBgIndex) {
                        ForEach(0 ..< previewBackgrounds.count, id: \.self) { idx in
                            Text(previewBackgrounds[idx].name).tag(idx)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
            }

            Section(header: Text("Typography (Font & Size)")) {
                Picker("Font Family", selection: binding(\.fontFamily)) {
                    ForEach(OmniTranslateFontFamily.allCases, id: \.self) { fam in
                        Text(fam.displayName).tag(fam)
                    }
                }

                if s.fontFamily == .custom {
                    HStack {
                        TextField("Exact UIFont name (e.g. AvenirNext-DemiBold)", text: binding(\.customFontName))
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        Button("Browse") {
                            showFontBrowser = true
                        }
                    }
                }

                Picker("Font Weight", selection: binding(\.overlayFontWeight)) {
                    ForEach(OmniTranslateFontWeight.allCases, id: \.self) { w in
                        Text(w.displayName).tag(w)
                    }
                }

                Picker("Font Size Mode", selection: binding(\.fontSizeMode)) {
                    ForEach(OmniTranslateFontSizeMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }

                if s.fontSizeMode == .fixed {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Fixed Font Size")
                            Spacer()
                            Text("\(Int(s.fixedFontSize)) pt")
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.fixedFontSize), in: 9 ... 48, step: 1)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Auto-Fit Size Scale")
                            Spacer()
                            Text(String(format: "%.2fx", s.autoFontScale))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.autoFontScale), in: 0.70 ... 2.20, step: 0.05)
                    }
                }
            }

            Section(header: Text("Text Color & Opacity")) {
                Picker("Text Color Mode", selection: textColorModeBinding) {
                    ForEach(OmniTranslateTextColorMode.allCases, id: \.self) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }

                if s.textColorMode == .custom {
                    ColorPicker("Custom Text Color", selection: hexColorBinding(\.customTextColorHex), supportsOpacity: false)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Text Opacity")
                        Spacer()
                        Text("\(Int(s.textOpacity * 100))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.textOpacity), in: 0.20 ... 1.0, step: 0.05)
                }
            }

            Section(
                header: Text("Background Style, Color & Opacity"),
                footer: Text("Seamless Blend reconstructs the game's original background behind the text. Choose Custom Solid Color to pick any fixed background hue + transparency.")
            ) {
                Picker("Background Mode", selection: binding(\.defaultOverlayStyle)) {
                    ForEach(OmniTranslateOverlayStyle.allCases, id: \.self) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                if s.defaultOverlayStyle == .customColor {
                    ColorPicker("Custom Background Color", selection: hexColorBinding(\.customBgColorHex), supportsOpacity: false)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Background Opacity")
                        Spacer()
                        Text("\(Int(s.bgOpacity * 100))%")
                            .foregroundColor(.secondary)
                    }
                    Slider(value: binding(\.bgOpacity), in: 0.0 ... 1.0, step: 0.05)
                }
            }

            Section(header: Text("Text Outline, Box Shape & Layout")) {
                Picker("Default Overlay Layout", selection: Binding(
                    get: {
                        let raw = config.settings.defaultLayoutModeRaw
                        return (raw == "subtitle" || raw == "subtitle_dock") ? "subtitle" : "tight"
                    },
                    set: { newVal in
                        config.update { $0.defaultLayoutModeRaw = newVal }
                    }
                )) {
                    Text("On-Screen Floating").tag("tight")
                    Text("Bottom Subtitle Box").tag("subtitle")
                }

                Picker("Text Outline / Stroke", selection: binding(\.strokeMode)) {
                    ForEach(OmniTranslateStrokeMode.allCases, id: \.self) { m in
                        Text(m.displayName).tag(m)
                    }
                }

                if s.strokeMode != .off {
                    ColorPicker("Outline Color", selection: hexColorBinding(\.strokeColorHex), supportsOpacity: false)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Outline Thickness")
                            Spacer()
                            Text(String(format: "%.1f", s.strokeWidth))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: binding(\.strokeWidth), in: 0.8 ... 5.0, step: 0.2)
                    }
                }

                Stepper("Box Corner Radius: \(Int(s.overlayCornerRadius)) pt", value: binding(\.overlayCornerRadius), in: 0 ... 18, step: 1)
                Stepper("Inner Padding: \(Int(s.boxPadding)) pt", value: binding(\.boxPadding), in: 1 ... 12, step: 1)
                Toggle("Dual-Language in Subtitle Box", isOn: binding(\.dualLanguageSubtitle))
                Toggle("Show Region Outlines on Screen", isOn: binding(\.showRegionGuides))
                Toggle("Overlay Blur Effect (Higher GPU Usage)", isOn: binding(\.enableOverlayBlur))
            }
        }
        .navigationTitle("Appearance")
        .sheet(isPresented: $showFontBrowser) {
            SystemFontPickerSheet(selectedFont: s.customFontName) { chosen in
                config.update { $0.customFontName = chosen }
            }
        }
    }

    @ViewBuilder
    private func previewOverlayBox(_ s: OmniTranslateSettings) -> some View {
        let previewFontSize: CGFloat = s.fontSizeMode == .fixed ? CGFloat(s.fixedFontSize) : CGFloat(15.0 * s.autoFontScale)
        let uiFont = s.fontFamily.makeUIFont(
            size: min(24, max(10, previewFontSize)),
            weight: s.overlayFontWeight.uiFontWeight,
            customName: s.customFontName
        )

        let bgColor: Color = {
            switch s.defaultOverlayStyle {
            case .transparentOutline:
                return .clear
            case .darkGlass:
                return Color.black.opacity(s.bgOpacity)
            case .customColor:
                return Color(UIColor(otHex: s.customBgColorHex) ?? .black).opacity(s.bgOpacity)
            case .seamlessInpaint:
                return Color(red: 0.16, green: 0.22, blue: 0.34).opacity(s.bgOpacity)
            case .adaptiveGradient:
                return Color(red: 0.12, green: 0.18, blue: 0.28).opacity(s.bgOpacity)
            }
        }()

        let fgColor: Color = {
            switch s.textColorMode {
            case .custom:
                return Color(UIColor(otHex: s.customTextColorHex) ?? .white).opacity(s.textOpacity)
            case .autoContrast, .autoOriginalInk:
                return Color(red: 0.96, green: 0.93, blue: 0.78).opacity(s.textOpacity)
            }
        }()

        let shadowColor: Color = s.strokeMode == .off ? .clear : Color(UIColor(otHex: s.strokeColorHex) ?? .black).opacity(0.85)

        Text("Chào nhà lữ hành, nhiệm vụ mới đã mở!")
            .font(Font(uiFont))
            .foregroundColor(fgColor)
            .shadow(color: shadowColor, radius: s.strokeMode == .off ? 0 : CGFloat(s.strokeWidth * 0.6))
            .padding(.horizontal, CGFloat(s.boxPadding) + 4)
            .padding(.vertical, CGFloat(s.boxPadding))
            .background(bgColor)
            .cornerRadius(CGFloat(s.overlayCornerRadius))
    }

    private var textColorModeBinding: Binding<OmniTranslateTextColorMode> {
        Binding(
            get: { config.settings.textColorMode },
            set: { mode in
                config.update { s in
                    s.textColorMode = mode
                    s.matchOriginalInkColor = (mode == .autoOriginalInk)
                }
            }
        )
    }

    private func hexColorBinding(_ keyPath: WritableKeyPath<OmniTranslateSettings, String>) -> Binding<Color> {
        Binding(
            get: { Color(UIColor(otHex: config.settings[keyPath: keyPath]) ?? .white) },
            set: { newColor in
                let ui = UIColor(newColor)
                config.update { $0[keyPath: keyPath] = ui.otHexString }
            }
        )
    }

    private func binding<T>(_ keyPath: WritableKeyPath<OmniTranslateSettings, T>) -> Binding<T> {
        Binding(
            get: { config.settings[keyPath: keyPath] },
            set: { val in config.update { $0[keyPath: keyPath] = val } }
        )
    }
}

struct SystemFontPickerSheet: View {
    let selectedFont: String
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var allFontNames: [String] = []

    /// Enumerated once (on appear), then filtered per keystroke — avoids re-walking
    /// every system font family on each SwiftUI body evaluation.
    private var fontNames: [String] {
        if query.isEmpty { return allFontNames }
        return allFontNames.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    private static func enumerateSystemFonts() -> [String] {
        var all: [String] = []
        for fam in UIFont.familyNames.sorted() {
            let names = UIFont.fontNames(forFamilyName: fam)
            if names.isEmpty {
                all.append(fam)
            } else {
                all.append(contentsOf: names)
            }
        }
        return all
    }

    var body: some View {
        NavigationView {
            List(fontNames, id: \.self) { name in
                Button {
                    onSelect(name)
                    dismiss()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text("Xin chào · Hello · こんにちは")
                                .font(Font(UIFont(name: name, size: 15) ?? .systemFont(ofSize: 15)))
                                .foregroundColor(.primary)
                        }
                        Spacer()
                        if name == selectedFont {
                            Image(systemName: "checkmark").foregroundColor(.accentColor)
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "Filter system fonts...")
            .onAppear {
                if allFontNames.isEmpty { allFontNames = Self.enumerateSystemFonts() }
            }
            .navigationTitle("System Fonts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
