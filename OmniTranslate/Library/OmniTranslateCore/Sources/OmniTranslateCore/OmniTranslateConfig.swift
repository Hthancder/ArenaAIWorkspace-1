//
//  OmniTranslateConfig.swift
//  OmniTranslateCore
//

import Combine
import CoreFoundation
import Foundation
import UIKit

// MARK: - Translation Engines & Named Provider Profiles

public enum OmniTranslateEngineKind: String, Codable, CaseIterable {
    case auto = "auto"
    case customAIProfile = "custom_ai"
    case aigate = "aigate"
    case googleFree = "google_free"
    case googleWeb = "google_web"
    case microsoftBing = "microsoft_bing"
    case deepl = "deepl"
    case yandex = "yandex"
    case youdao = "youdao"
    case tencent = "tencent"
    case offlinePack = "offline_pack"

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Active AI -> OmniAI -> Free / Offline)"
        case .customAIProfile: return "Custom AI Profile (OpenAI-Compat)"
        case .aigate: return "OmniAI Shared Daemon (:5540)"
        case .googleFree: return "Google Translate (Free GTX)"
        case .googleWeb: return "Google Translate Web (Mobile)"
        case .microsoftBing: return "Microsoft / Bing Translator (Free)"
        case .deepl: return "DeepL (API / DeepLX)"
        case .yandex: return "Yandex Translate (Web / API)"
        case .youdao: return "Youdao Translate (Web / OpenAPI)"
        case .tencent: return "Tencent Transmart (Free)"
        case .offlinePack: return "Offline Language Pack (No Internet)"
        }
    }

    public var shortName: String {
        switch self {
        case .auto: return "Auto"
        case .customAIProfile: return "AI Profile"
        case .aigate: return "OmniAI"
        case .googleFree: return "Google GTX"
        case .googleWeb: return "Google Web"
        case .microsoftBing: return "Bing/MS"
        case .deepl: return "DeepL"
        case .yandex: return "Yandex"
        case .youdao: return "Youdao"
        case .tencent: return "Tencent"
        case .offlinePack: return "Offline"
        }
    }

    public var supportsVision: Bool {
        self == .auto || self == .customAIProfile || self == .aigate
    }
}

public enum OmniTranslateFallbackEngine: String, Codable, CaseIterable {
    case none = "none"
    case googleFree = "google_free"
    case googleWeb = "google_web"
    case microsoftBing = "microsoft_bing"
    case yandex = "yandex"
    case youdao = "youdao"
    case tencent = "tencent"
    case offlinePack = "offline_pack"

    public var displayName: String {
        switch self {
        case .none: return "Disabled (Show Error)"
        case .googleFree: return "Google Translate (Free GTX)"
        case .googleWeb: return "Google Translate Web"
        case .microsoftBing: return "Microsoft / Bing (Free)"
        case .yandex: return "Yandex Translate"
        case .youdao: return "Youdao Translate"
        case .tencent: return "Tencent Transmart"
        case .offlinePack: return "Offline Language Pack (Local)"
        }
    }

    public var asEngineKind: OmniTranslateEngineKind? {
        switch self {
        case .none: return nil
        case .googleFree: return .googleFree
        case .googleWeb: return .googleWeb
        case .microsoftBing: return .microsoftBing
        case .yandex: return .yandex
        case .youdao: return .youdao
        case .tencent: return .tencent
        case .offlinePack: return .offlinePack
        }
    }
}

public enum OmniTranslatePathMode: String, Codable, CaseIterable {
    case auto = "auto"
    case raw = "raw"

    public var displayName: String {
        switch self {
        case .auto: return "Auto (/v1 smart)"
        case .raw: return "Raw (as entered)"
        }
    }
}

public struct OmniTranslateModelInfo: Codable, Equatable, Identifiable {
    public var id: String
    public var displayName: String?
    public var contextWindow: Int?
    public var supportsVision: Bool?
    public var supportsReasoning: Bool?
    public var maxOutputTokens: Int?
    public var ownedBy: String?

    public init(
        id: String,
        displayName: String? = nil,
        contextWindow: Int? = nil,
        supportsVision: Bool? = nil,
        supportsReasoning: Bool? = nil,
        maxOutputTokens: Int? = nil,
        ownedBy: String? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.contextWindow = contextWindow
        self.supportsVision = supportsVision
        self.supportsReasoning = supportsReasoning
        self.maxOutputTokens = maxOutputTokens
        self.ownedBy = ownedBy
    }

    public var inferredSupportsVision: Bool {
        if let supportsVision { return supportsVision }
        return Self.inferVisionSupport(modelID: id)
    }

    public var inferredSupportsReasoning: Bool {
        if let supportsReasoning { return supportsReasoning }
        return Self.inferReasoningSupport(modelID: id)
    }

    public var inferredContextWindow: Int? {
        if let contextWindow, contextWindow > 0 { return contextWindow }
        return Self.inferContextWindow(modelID: id)
    }

    public var formattedContextLabel: String? {
        guard let ctx = inferredContextWindow, ctx > 0 else { return nil }
        if ctx >= 1_000_000 {
            let m = Double(ctx) / 1_000_000.0
            return String(format: "%.1fM ctx", m).replacingOccurrences(of: ".0M", with: "M")
        }
        return "\(ctx / 1000)K ctx"
    }

    public static func inferVisionSupport(modelID: String) -> Bool {
        let lower = modelID.lowercased()
        let tokens = [
            "gpt-4o", "gpt-4-turbo", "gpt-4.1", "gpt-4.5", "gpt-5",
            "o1", "o3", "o4",
            "gemini", "claude-3", "claude-sonnet-4", "claude-opus-4", "claude-haiku-4",
            "vision", "-vl", "vl-", "pixtral", "qvq", "qwen2.5-vl", "qwen3-vl",
            "llama-3.2-11b", "llama-3.2-90b", "llama-4", "internvl", "minicpm-v",
            "grok-2-vision", "grok-3", "grok-4", "mistral-small-3",
        ]
        return tokens.contains { lower.contains($0) }
    }

    public static func inferReasoningSupport(modelID: String) -> Bool {
        let lower = modelID.lowercased()
        let tokens = [
            "o1", "o3", "o4", "deepseek-r1", "deepseek-reasoner", "r1-",
            "qwq", "qwen3", "thinking", "reasoner", "gemini-2.5", "claude-3-7",
            "claude-sonnet-4", "claude-opus-4", "gpt-5", "grok-3-mini",
        ]
        return tokens.contains { lower.contains($0) }
    }

    public static func inferContextWindow(modelID: String) -> Int? {
        let lower = modelID.lowercased()
        if lower.contains("gemini-1.5-pro") { return 2_000_000 }
        if lower.contains("gemini-2") || lower.contains("gemini-1.5") { return 1_048_576 }
        if lower.contains("claude-3") || lower.contains("claude-sonnet-4") || lower.contains("claude-opus-4") { return 200_000 }
        if lower.contains("gpt-4.1") { return 1_047_576 }
        if lower.contains("gpt-4o") || lower.contains("o1") || lower.contains("o3") || lower.contains("o4") { return 128_000 }
        if lower.contains("deepseek") { return 64_000 }
        if lower.contains("llama-3.3") || lower.contains("llama-3.1") { return 128_000 }
        if lower.contains("qwen2.5") || lower.contains("qwen3") { return 128_000 }
        return nil
    }
}

public struct OmniTranslateProviderProfile: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var visionModel: String
    public var fallbackModels: [String]
    public var pathMode: OmniTranslatePathMode
    public var availableModels: [OmniTranslateModelInfo]
    public var organizationOrExtraHeader: String

    public init(
        id: UUID = UUID(),
        name: String,
        baseURL: String,
        apiKey: String = "",
        model: String,
        visionModel: String = "",
        fallbackModels: [String] = [],
        pathMode: OmniTranslatePathMode = .auto,
        availableModels: [OmniTranslateModelInfo] = [],
        organizationOrExtraHeader: String = ""
    ) {
        self.id = id
        self.name = name
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.visionModel = visionModel
        self.fallbackModels = fallbackModels
        self.pathMode = pathMode
        self.availableModels = availableModels
        self.organizationOrExtraHeader = organizationOrExtraHeader
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, baseURL, apiKey, model, visionModel, fallbackModels, pathMode, availableModels, organizationOrExtraHeader
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? "AI Profile"
        baseURL = (try? c.decode(String.self, forKey: .baseURL)) ?? "https://api.openai.com/v1"
        apiKey = (try? c.decode(String.self, forKey: .apiKey)) ?? ""
        model = (try? c.decode(String.self, forKey: .model)) ?? "gpt-4o-mini"
        visionModel = (try? c.decode(String.self, forKey: .visionModel)) ?? ""
        fallbackModels = (try? c.decode([String].self, forKey: .fallbackModels)) ?? []
        pathMode = (try? c.decode(OmniTranslatePathMode.self, forKey: .pathMode)) ?? .auto
        availableModels = (try? c.decode([OmniTranslateModelInfo].self, forKey: .availableModels)) ?? []
        organizationOrExtraHeader = (try? c.decode(String.self, forKey: .organizationOrExtraHeader)) ?? ""
    }
}

// MARK: - iOS Version & Runtime Capabilities Detection

public enum OmniTranslateSystemCapabilities {
    public static var osVersion: OperatingSystemVersion {
        ProcessInfo.processInfo.operatingSystemVersion
    }

    public static var iosMajorVersion: Int {
        osVersion.majorVersion
    }

    public static var iosMinorVersion: Int {
        osVersion.minorVersion
    }

    public static var iosVersionString: String {
        if osVersion.patchVersion > 0 {
            return "iOS \(osVersion.majorVersion).\(osVersion.minorVersion).\(osVersion.patchVersion)"
        }
        return "iOS \(osVersion.majorVersion).\(osVersion.minorVersion)"
    }

    public static var isIOS16OrLater: Bool {
        if #available(iOS 16.0, *) { return true }
        return false
    }

    public static var isIOS17OrLater: Bool {
        if #available(iOS 17.0, *) { return true }
        return false
    }

    public static var visionRevisionLabel: String {
        isIOS16OrLater ? "Vision Rev 3 (CJK + VN + Auto-Lang)" : "Vision Rev 2 (iOS 15 Base)"
    }

    public static var iosCompatibilityNote: String {
        if isIOS16OrLater {
            return "\(iosVersionString) detected · All on-device Vision Rev 3 (CJK/Vietnamese/Auto-Detect), CoreImage Metal, and Cloud OCR engines are active."
        }
        return "\(iosVersionString) detected · iOS 16+ Vision Rev 3 & Auto-Lang options are hidden automatically. Apple Vision on iOS 15 works best with Latin & Chinese; for Japanese/Korean/Vietnamese on iOS 15, use Game Enhancer, Cloud OCR (Google/Baidu/OCR.space), or Direct Vision AI."
    }
}

// MARK: - OCR Engines (On-Device + Best Cloud OCR Providers)

public enum OmniTranslateOCREngine: String, Codable, CaseIterable {
    case appleAccurate = "apple_accurate"
    case appleFast = "apple_fast"
    case appleVisionRev3Auto = "apple_vision_rev3_auto"
    case appleGameEnhanced = "apple_game_enhanced"
    case appleNativePlusOCR = "apple_native_plus_ocr"
    case googleCloudVision = "google_cloud_vision"
    case azureVision = "azure_vision"
    case ocrSpace = "ocr_space"
    case baiduOCR = "baidu_ocr"
    case youdaoOCR = "youdao_ocr"

    public var isSupportedOnCurrentIOS: Bool {
        switch self {
        case .appleVisionRev3Auto:
            return OmniTranslateSystemCapabilities.isIOS16OrLater
        default:
            return true
        }
    }

    public static var availableForCurrentIOS: [OmniTranslateOCREngine] {
        allCases.filter(\.isSupportedOnCurrentIOS)
    }

    public var displayName: String {
        switch self {
        case .appleAccurate: return "Apple Vision Accurate (On-Device)"
        case .appleFast: return "Apple Vision Fast (On-Device Game)"
        case .appleVisionRev3Auto: return "Apple Vision Rev 3 Auto-Lang (iOS 16+)"
        case .appleGameEnhanced: return "Apple Vision + Game Enhancer (CoreImage)"
        case .appleNativePlusOCR: return "Hybrid Native UI + Apple Vision"
        case .googleCloudVision: return "Google Cloud Vision OCR (Best Cloud)"
        case .azureVision: return "Microsoft Azure AI Vision Read OCR"
        case .ocrSpace: return "OCR.space API (Free Key Supported)"
        case .baiduOCR: return "Baidu OCR (Best CJK/Manhua)"
        case .youdaoOCR: return "Youdao OCR (CJK/Game API)"
        }
    }

    public var shortName: String {
        switch self {
        case .appleAccurate: return "Vision Acc"
        case .appleFast: return "Vision Fast"
        case .appleVisionRev3Auto: return "Vision Auto"
        case .appleGameEnhanced: return "Game Enhancer"
        case .appleNativePlusOCR: return "Native+OCR"
        case .googleCloudVision: return "Google Vision"
        case .azureVision: return "Azure OCR"
        case .ocrSpace: return "OCR.space"
        case .baiduOCR: return "Baidu OCR"
        case .youdaoOCR: return "Youdao OCR"
        }
    }

    public var isCloudEngine: Bool {
        switch self {
        case .appleAccurate, .appleFast, .appleVisionRev3Auto, .appleGameEnhanced, .appleNativePlusOCR:
            return false
        case .googleCloudVision, .azureVision, .ocrSpace, .baiduOCR, .youdaoOCR:
            return true
        }
    }
}

// MARK: - Recognition Mode, AI Thinking & Prompts

public enum OmniTranslateRecognitionMode: String, Codable, CaseIterable {
    case appleOCR = "apple_ocr"
    case hybridVision = "hybrid_vision"
    case visionAIDirect = "vision_ai_direct"

    public var displayName: String {
        switch self {
        case .appleOCR: return "Apple Vision OCR (Fastest)"
        case .hybridVision: return "Hybrid (OCR + Vision AI Fallback)"
        case .visionAIDirect: return "Direct Vision AI (Replace OCR)"
        }
    }

    public var shortName: String {
        switch self {
        case .appleOCR: return "Apple OCR"
        case .hybridVision: return "Hybrid"
        case .visionAIDirect: return "Vision AI"
        }
    }
}

public enum OmniTranslateThinkingEffort: String, Codable, CaseIterable {
    case off = "off"
    case minimal = "minimal"
    case low = "low"
    case medium = "medium"
    case high = "high"

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .minimal: return "Minimal"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }
}

public enum OmniTranslatePromptStyle: String, Codable, CaseIterable {
    case conciseGameUI = "concise_game_ui"
    case naturalRPG = "natural_rpg"
    case mangaComic = "manga_comic"
    case literalLearning = "literal"
    case custom = "custom"

    public var displayName: String {
        switch self {
        case .conciseGameUI: return "Concise Game UI"
        case .naturalRPG: return "Natural Story / RPG"
        case .mangaComic: return "Manga / Comic"
        case .literalLearning: return "Literal / Study"
        case .custom: return "Custom Template"
        }
    }
}

// MARK: - Appearance Customization (Font, Size, Colors, Opacity)

public enum OmniTranslateOverlayStyle: String, Codable, CaseIterable {
    case seamlessInpaint = "seamless"
    case adaptiveGradient = "adaptive"
    case transparentOutline = "transparent"
    case darkGlass = "dark_glass"
    case customColor = "custom_color"

    public var displayName: String {
        switch self {
        case .seamlessInpaint: return "Auto · Seamless Blend"
        case .adaptiveGradient: return "Auto · Adaptive Tint"
        case .transparentOutline: return "Transparent (No Bg)"
        case .darkGlass: return "Dark HUD Glass"
        case .customColor: return "Custom Solid Color"
        }
    }

    public var shortHUDTitle: String {
        switch self {
        case .seamlessInpaint: return "Seamless"
        case .adaptiveGradient: return "Adaptive"
        case .transparentOutline: return "Clear"
        case .darkGlass: return "Dark"
        case .customColor: return "Custom"
        }
    }
}

public enum OmniTranslateTextColorMode: String, Codable, CaseIterable {
    case autoOriginalInk = "auto_original"
    case autoContrast = "auto_contrast"
    case custom = "custom"

    public var displayName: String {
        switch self {
        case .autoOriginalInk: return "Auto · Match Original Ink"
        case .autoContrast: return "Auto · Best Contrast (B/W)"
        case .custom: return "Custom Color"
        }
    }
}

public enum OmniTranslateFontFamily: String, Codable, CaseIterable {
    case system = "system"
    case rounded = "rounded"
    case serif = "serif"
    case monospace = "monospace"
    case custom = "custom"

    public var displayName: String {
        switch self {
        case .system: return "System (San Francisco)"
        case .rounded: return "Rounded"
        case .serif: return "Serif (Editorial)"
        case .monospace: return "Monospace"
        case .custom: return "Custom System Font"
        }
    }

    public func makeUIFont(size: CGFloat, weight: UIFont.Weight, customName: String) -> UIFont {
        switch self {
        case .system:
            return UIFont.systemFont(ofSize: size, weight: weight)
        case .rounded:
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.rounded) {
                return UIFont(descriptor: desc, size: size)
            }
            return base
        case .serif:
            let base = UIFont.systemFont(ofSize: size, weight: weight)
            if let desc = base.fontDescriptor.withDesign(.serif) {
                return UIFont(descriptor: desc, size: size)
            }
            return UIFont(name: "Georgia", size: size) ?? base
        case .monospace:
            return UIFont.monospacedSystemFont(ofSize: size, weight: weight)
        case .custom:
            let trimmed = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let custom = UIFont(name: trimmed, size: size) {
                return custom
            }
            return UIFont.systemFont(ofSize: size, weight: weight)
        }
    }
}

public enum OmniTranslateFontSizeMode: String, Codable, CaseIterable {
    case autoFit = "auto"
    case fixed = "fixed"

    public var displayName: String {
        switch self {
        case .autoFit: return "Auto Fit Box"
        case .fixed: return "Fixed Custom Size"
        }
    }
}

public enum OmniTranslateFontWeight: String, Codable, CaseIterable {
    case light = "light"
    case regular = "regular"
    case medium = "medium"
    case semibold = "semibold"
    case bold = "bold"

    public var displayName: String {
        switch self {
        case .light: return "Light"
        case .regular: return "Regular"
        case .medium: return "Medium"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        }
    }

    public var uiFontWeight: UIFont.Weight {
        switch self {
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

public enum OmniTranslateStrokeMode: String, Codable, CaseIterable {
    case auto = "auto"
    case alwaysOn = "always_on"
    case off = "off"

    public var displayName: String {
        switch self {
        case .auto: return "Auto (When Low Contrast)"
        case .alwaysOn: return "Always On"
        case .off: return "Off"
        }
    }
}

public enum OmniTranslateBubbleTapAction: String, Codable, CaseIterable {
    case realtime = "realtime"
    case ocr = "ocr"
    case region = "region"
    case menu = "menu"

    public var displayName: String {
        switch self {
        case .realtime: return "Realtime Game Translate"
        case .ocr: return "Screen OCR Picker"
        case .region: return "Drag Region to Translate"
        case .menu: return "Quick Action Menu"
        }
    }
}

// MARK: - AI Glossary Dictionary Entry

public struct OmniTranslateGlossaryEntry: Codable, Equatable, Identifiable {
    public var id: UUID
    public var source: String
    public var target: String
    public var note: String
    public var enabled: Bool

    public init(
        id: UUID = UUID(),
        source: String,
        target: String,
        note: String = "",
        enabled: Bool = true
    ) {
        self.id = id
        self.source = source
        self.target = target
        self.note = note
        self.enabled = enabled
    }

    public var formattedPromptLine: String {
        let s = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !t.isEmpty else { return "" }
        return n.isEmpty ? "\(s) = \(t)" : "\(s) = \(t) (\(n))"
    }

    public static func parseLines(_ raw: String) -> [OmniTranslateGlossaryEntry] {
        raw.components(separatedBy: .newlines).compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
            let parts = trimmed.split(separator: "=", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            // Round-trip the export format "Source = Target (note)": a trailing "(note)" is the context note,
            // not part of the translation. A bare "(...)" with nothing before it stays part of the target.
            var target = parts[1]
            var note = ""
            if target.hasSuffix(")"), let open = target.lastIndex(of: "("), open > target.startIndex {
                let before = String(target[..<open]).trimmingCharacters(in: .whitespaces)
                let inner = String(target[target.index(after: open) ..< target.index(before: target.endIndex)])
                if !before.isEmpty {
                    target = before
                    note = inner.trimmingCharacters(in: .whitespaces)
                }
            }
            return OmniTranslateGlossaryEntry(source: parts[0], target: target, note: note)
        }
    }
}

// MARK: - Per-App Override Profile

public struct OmniTranslateAppOverride: Codable, Equatable, Identifiable {
    public var id: String { bundleID }
    public var bundleID: String
    public var appName: String
    public var enabled: Bool?

    // Engine / Model override
    public var engineKind: OmniTranslateEngineKind?
    public var profileID: UUID?
    public var modelOverride: String?
    public var visionModelOverride: String?
    public var fallbackModelsOverride: [String]?

    // Language & Recognition override
    public var targetLanguage: String?
    public var recognitionMode: OmniTranslateRecognitionMode?
    public var ocrEngine: OmniTranslateOCREngine?

    // Custom Prompt & Glossary for this specific App
    public var promptStyle: OmniTranslatePromptStyle?
    public var customPromptTemplate: String?
    public var customSystemPrompt: String?
    public var glossaryEntries: [OmniTranslateGlossaryEntry]

    // Appearance override
    public var overlayStyle: OmniTranslateOverlayStyle?
    public var textColorMode: OmniTranslateTextColorMode?
    public var customTextColorHex: String?
    public var textOpacity: Double?
    public var customBgColorHex: String?
    public var bgOpacity: Double?
    public var fontFamily: OmniTranslateFontFamily?
    public var customFontName: String?
    public var fontSizeMode: OmniTranslateFontSizeMode?
    public var fixedFontSize: Double?
    public var autoFontScale: Double?
    public var fontWeight: OmniTranslateFontWeight?
    public var strokeMode: OmniTranslateStrokeMode?
    public var strokeColorHex: String?
    public var strokeWidth: Double?
    public var overlayCornerRadius: Double?
    public var boxPadding: Double?
    public var dualLanguageSubtitle: Bool?

    // Behavior & Detection Filter override
    public var layoutModeRaw: String?
    public var ignorePureNumbers: Bool?
    public var passThroughTouches: Bool?
    public var showRegionGuides: Bool?
    public var ocrAutoDetectLanguage: Bool?
    public var typewriterDebounceEnabled: Bool?
    public var persistentCacheEnabled: Bool?
    public var instantClearOnChange: Bool?
    public var scanIntervalSeconds: Double?
    public var minTextHeightPercent: Double?
    public var maxTextHeightPercent: Double?
    public var minOCRConfidence: Double?
    public var ignorePhrases: [String]?
    public var enableOverlayBlur: Bool?

    public init(
        bundleID: String,
        appName: String,
        enabled: Bool? = nil,
        glossaryEntries: [OmniTranslateGlossaryEntry] = []
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.enabled = enabled
        self.glossaryEntries = glossaryEntries
    }

    public var overrideCount: Int {
        var count = 0
        if enabled != nil { count += 1 }
        if engineKind != nil { count += 1 }
        if profileID != nil { count += 1 }
        if !(modelOverride ?? "").isEmpty { count += 1 }
        if !(visionModelOverride ?? "").isEmpty { count += 1 }
        if !(fallbackModelsOverride ?? []).isEmpty { count += 1 }
        if targetLanguage != nil { count += 1 }
        if recognitionMode != nil { count += 1 }
        if ocrEngine != nil { count += 1 }
        if promptStyle != nil { count += 1 }
        if !(customPromptTemplate ?? "").isEmpty { count += 1 }
        if !(customSystemPrompt ?? "").isEmpty { count += 1 }
        if overlayStyle != nil { count += 1 }
        if textColorMode != nil { count += 1 }
        if customTextColorHex != nil { count += 1 }
        if textOpacity != nil { count += 1 }
        if customBgColorHex != nil { count += 1 }
        if bgOpacity != nil { count += 1 }
        if fontFamily != nil { count += 1 }
        if !(customFontName ?? "").isEmpty { count += 1 }
        if fontSizeMode != nil { count += 1 }
        if fixedFontSize != nil { count += 1 }
        if autoFontScale != nil { count += 1 }
        if fontWeight != nil { count += 1 }
        if strokeMode != nil { count += 1 }
        if strokeColorHex != nil { count += 1 }
        if strokeWidth != nil { count += 1 }
        if overlayCornerRadius != nil { count += 1 }
        if boxPadding != nil { count += 1 }
        if dualLanguageSubtitle != nil { count += 1 }
        if layoutModeRaw != nil { count += 1 }
        if ignorePureNumbers != nil { count += 1 }
        if passThroughTouches != nil { count += 1 }
        if showRegionGuides != nil { count += 1 }
        if ocrAutoDetectLanguage != nil { count += 1 }
        if typewriterDebounceEnabled != nil { count += 1 }
        if persistentCacheEnabled != nil { count += 1 }
        if instantClearOnChange != nil { count += 1 }
        if scanIntervalSeconds != nil { count += 1 }
        if minTextHeightPercent != nil { count += 1 }
        if maxTextHeightPercent != nil { count += 1 }
        if minOCRConfidence != nil { count += 1 }
        if !(ignorePhrases ?? []).isEmpty { count += 1 }
        if enableOverlayBlur != nil { count += 1 }
        return count
    }

    public mutating func resetOverrides(keepGlossary: Bool = true) {
        let savedGlossary = keepGlossary ? glossaryEntries : []
        self = OmniTranslateAppOverride(bundleID: bundleID, appName: appName, enabled: nil, glossaryEntries: savedGlossary)
    }
}

// MARK: - Legacy Provider Source Compat

public enum OmniTranslateProviderSource: String, Codable, CaseIterable {
    case auto = "auto"
    case custom = "custom"
    case aigate = "aigate"
    case googleFree = "google_free"

    public var asEngineKind: OmniTranslateEngineKind {
        switch self {
        case .auto: return .auto
        case .custom: return .customAIProfile
        case .aigate: return .aigate
        case .googleFree: return .googleFree
        }
    }
}

// MARK: - Complete Settings Struct

public struct OmniTranslateSettings: Codable, Equatable {
    public var enabled: Bool
    public var engineKind: OmniTranslateEngineKind
    public var fallbackEngine: OmniTranslateFallbackEngine

    // Named AI Provider Profiles
    public var providerProfiles: [OmniTranslateProviderProfile]
    public var activeProfileID: UUID?
    public var fallbackProfileID: UUID?

    // Legacy / Quick-access fields synced with Active Profile
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var visionModel: String
    public var fallbackModels: [String]
    public var availableModels: [OmniTranslateModelInfo]
    public var pathMode: OmniTranslatePathMode
    public var timeoutSeconds: Int

    // Built-in Translation Service Credentials (optional)
    public var deeplAPIKey: String
    public var deeplCustomURL: String // e.g. DeepLX self-hosted endpoint
    public var yandexAPIKey: String
    public var youdaoAppKey: String
    public var youdaoAppSecret: String
    public var tencentAPIKey: String // Optional SecretId:SecretKey; blank uses free Transmart web

    // AI Parameters
    public var temperature: Double
    public var topP: Double
    public var maxTokens: Int
    public var useSeed: Bool
    public var seedValue: Int
    public var thinkingEnabled: Bool
    public var thinkingEffort: OmniTranslateThinkingEffort
    public var stripThinkingTags: Bool
    public var frequencyPenalty: Double
    public var presencePenalty: Double
    public var contextWindowLines: Int

    // Prompt, Language, Recognition & Global Glossary
    public var recognitionMode: OmniTranslateRecognitionMode
    public var ocrEngine: OmniTranslateOCREngine
    public var googleVisionAPIKey: String
    public var azureVisionEndpoint: String
    public var azureVisionAPIKey: String
    public var ocrSpaceAPIKey: String
    public var ocrSpaceEngine: Int
    public var baiduOCRAPIKey: String
    public var baiduOCRSecretKey: String
    public var youdaoOCRAppKey: String
    public var youdaoOCRAppSecret: String
    public var promptStyle: OmniTranslatePromptStyle
    public var customPromptTemplate: String
    public var customSystemPrompt: String
    public var defaultTargetLanguage: String
    public var ocrPreferredLanguages: [String]
    public var ignorePhrases: [String]
    public var globalGlossary: [OmniTranslateGlossaryEntry]

    // Appearance (Font, Colors, Opacity, Stroke)
    public var defaultOverlayStyle: OmniTranslateOverlayStyle
    public var matchOriginalInkColor: Bool
    public var textColorMode: OmniTranslateTextColorMode
    public var customTextColorHex: String
    public var textOpacity: Double
    public var customBgColorHex: String
    public var bgOpacity: Double
    public var fontFamily: OmniTranslateFontFamily
    public var customFontName: String
    public var fontSizeMode: OmniTranslateFontSizeMode
    public var fixedFontSize: Double
    public var autoFontScale: Double
    public var overlayFontWeight: OmniTranslateFontWeight
    public var strokeMode: OmniTranslateStrokeMode
    public var strokeColorHex: String
    public var strokeWidth: Double
    public var overlayCornerRadius: Double
    public var boxPadding: Double
    public var dualLanguageSubtitle: Bool

    // Realtime Performance, Eviction, Detection Thresholds & Cache
    public var defaultScanIntervalSeconds: Double
    public var defaultLayoutModeRaw: String
    public var ignorePureNumbers: Bool
    public var defaultPassThroughTouches: Bool
    public var showRegionGuides: Bool
    public var ocrAutoDetectLanguage: Bool
    public var instantClearOnChange: Bool
    public var sceneCutClearThreshold: Double
    public var persistentCacheEnabled: Bool
    public var typewriterDebounceEnabled: Bool
    public var madThreshold: Double
    public var minTextHeightPercent: Double
    public var maxTextHeightPercent: Double
    public var minOCRConfidence: Double
    public var enableOverlayBlur: Bool

    // Triggers & App Exclusions & Per-App Overrides
    public var floatingBubbleEnabled: Bool
    public var tapBubbleAction: OmniTranslateBubbleTapAction
    public var twoFingerLongPressEnabled: Bool
    public var threeFingerTapEnabled: Bool
    public var statusBarDoubleTapEnabled: Bool
    public var shakeEnabled: Bool
    public var autoPauseOnKeyboard: Bool
    public var autoPauseOnBackground: Bool
    public var disabledBundleIDs: [String]
    public var appOverrides: [OmniTranslateAppOverride]
    public var cacheClearEpoch: Int
    public var updatedAt: TimeInterval

    public var activeProfile: OmniTranslateProviderProfile? {
        if let activeProfileID, let found = providerProfiles.first(where: { $0.id == activeProfileID }) {
            return found
        }
        return providerProfiles.first
    }

    public var fallbackProfile: OmniTranslateProviderProfile? {
        guard let fallbackProfileID, fallbackProfileID != activeProfile?.id else { return nil }
        return providerProfiles.first(where: { $0.id == fallbackProfileID })
    }

    public static let defaultCustomPromptTemplate = """
    You are a game & screen translator. Translate naturally into {targetLanguage} so text fits cleanly inside original UI boxes.
    {glossary}
    Keep proper names, numbers, stats, and symbols intact.
    """

    public static var `default`: OmniTranslateSettings {
        let initialProfile = OmniTranslateProviderProfile(
            name: "Default OpenAI",
            baseURL: "https://api.openai.com/v1",
            apiKey: "",
            model: "gpt-4o-mini",
            visionModel: "gpt-4o-mini",
            fallbackModels: [],
            pathMode: .auto,
            availableModels: []
        )
        return OmniTranslateSettings(
            enabled: true,
            engineKind: .auto,
            fallbackEngine: .googleFree,
            providerProfiles: [initialProfile],
            activeProfileID: initialProfile.id,
            fallbackProfileID: nil,
            baseURL: initialProfile.baseURL,
            apiKey: "",
            model: initialProfile.model,
            visionModel: initialProfile.visionModel,
            fallbackModels: [],
            availableModels: [],
            pathMode: .auto,
            timeoutSeconds: 30,
            deeplAPIKey: "",
            deeplCustomURL: "",
            yandexAPIKey: "",
            youdaoAppKey: "",
            youdaoAppSecret: "",
            tencentAPIKey: "",
            temperature: 0.25,
            topP: 0.95,
            maxTokens: 1024,
            useSeed: false,
            seedValue: 42,
            thinkingEnabled: false,
            thinkingEffort: .off,
            stripThinkingTags: true,
            frequencyPenalty: 0.0,
            presencePenalty: 0.0,
            contextWindowLines: 3,
            recognitionMode: .appleOCR,
            ocrEngine: .appleAccurate,
            googleVisionAPIKey: "",
            azureVisionEndpoint: "",
            azureVisionAPIKey: "",
            ocrSpaceAPIKey: "helloworld",
            ocrSpaceEngine: 2,
            baiduOCRAPIKey: "",
            baiduOCRSecretKey: "",
            youdaoOCRAppKey: "",
            youdaoOCRAppSecret: "",
            promptStyle: .conciseGameUI,
            customPromptTemplate: defaultCustomPromptTemplate,
            customSystemPrompt: "",
            defaultTargetLanguage: "Vietnamese",
            ocrPreferredLanguages: ["ja-JP", "zh-Hans", "ko-KR", "en-US"],
            ignorePhrases: ["FPS", "Ping", "ms", "Loading..."],
            globalGlossary: [],
            defaultOverlayStyle: .seamlessInpaint,
            matchOriginalInkColor: true,
            textColorMode: .autoOriginalInk,
            customTextColorHex: "#FFFFFF",
            textOpacity: 1.0,
            customBgColorHex: "#10141C",
            bgOpacity: 0.85,
            fontFamily: .system,
            customFontName: "",
            fontSizeMode: .autoFit,
            fixedFontSize: 14.0,
            autoFontScale: 1.0,
            overlayFontWeight: .semibold,
            strokeMode: .auto,
            strokeColorHex: "#000000",
            strokeWidth: 2.2,
            overlayCornerRadius: 6.0,
            boxPadding: 4.0,
            dualLanguageSubtitle: false,
            defaultScanIntervalSeconds: 1.0,
            defaultLayoutModeRaw: "tight",
            ignorePureNumbers: true,
            defaultPassThroughTouches: true,
            showRegionGuides: true,
            ocrAutoDetectLanguage: OmniTranslateSystemCapabilities.isIOS16OrLater,
            instantClearOnChange: true,
            sceneCutClearThreshold: 6.5,
            persistentCacheEnabled: true,
            typewriterDebounceEnabled: true,
            madThreshold: 1.8,
            minTextHeightPercent: 0.5,
            maxTextHeightPercent: 100.0,
            minOCRConfidence: 0.25,
            enableOverlayBlur: false,
            floatingBubbleEnabled: true,
            tapBubbleAction: .realtime,
            twoFingerLongPressEnabled: false,
            threeFingerTapEnabled: false,
            statusBarDoubleTapEnabled: false,
            shakeEnabled: false,
            autoPauseOnKeyboard: true,
            autoPauseOnBackground: true,
            disabledBundleIDs: [],
            appOverrides: [],
            cacheClearEpoch: 0,
            updatedAt: 0
        )
    }

    // Flexible decoding for seamless upgrade from earlier versions
    public init(from decoder: Decoder) throws {
        let d = OmniTranslateSettings.default
        let c = try decoder.container(keyedBy: CodingKeys.self)

        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? d.enabled
        if let ek = try? c.decode(OmniTranslateEngineKind.self, forKey: .engineKind) {
            engineKind = ek
        } else if let legacySrc = try? c.decode(OmniTranslateProviderSource.self, forKey: .legacyProviderSource) {
            engineKind = legacySrc.asEngineKind
        } else {
            engineKind = d.engineKind
        }
        fallbackEngine = (try? c.decode(OmniTranslateFallbackEngine.self, forKey: .fallbackEngine)) ?? d.fallbackEngine

        let decodedBase = (try? c.decode(String.self, forKey: .baseURL)) ?? d.baseURL
        let decodedKey = (try? c.decode(String.self, forKey: .apiKey)) ?? d.apiKey
        let decodedModel = (try? c.decode(String.self, forKey: .model)) ?? d.model
        let decodedVision = (try? c.decode(String.self, forKey: .visionModel)) ?? d.visionModel
        let decodedPath = (try? c.decode(OmniTranslatePathMode.self, forKey: .pathMode)) ?? d.pathMode

        let decodedModels: [OmniTranslateModelInfo]
        if let infos = try? c.decode([OmniTranslateModelInfo].self, forKey: .availableModels) {
            decodedModels = infos
        } else if let strList = try? c.decode([String].self, forKey: .availableModels) {
            decodedModels = strList.map { OmniTranslateModelInfo(id: $0) }
        } else {
            decodedModels = []
        }

        if let profiles = try? c.decode([OmniTranslateProviderProfile].self, forKey: .providerProfiles), !profiles.isEmpty {
            providerProfiles = profiles
            activeProfileID = (try? c.decode(UUID.self, forKey: .activeProfileID)) ?? profiles.first?.id
        } else {
            let migrated = OmniTranslateProviderProfile(
                name: "Primary AI",
                baseURL: decodedBase,
                apiKey: decodedKey,
                model: decodedModel,
                visionModel: decodedVision,
                fallbackModels: [],
                pathMode: decodedPath,
                availableModels: decodedModels
            )
            providerProfiles = [migrated]
            activeProfileID = migrated.id
        }
        fallbackProfileID = try? c.decode(UUID.self, forKey: .fallbackProfileID)

        baseURL = decodedBase
        apiKey = decodedKey
        model = decodedModel
        visionModel = decodedVision
        fallbackModels = (try? c.decode([String].self, forKey: .fallbackModels)) ?? d.fallbackModels
        availableModels = decodedModels
        pathMode = decodedPath
        timeoutSeconds = (try? c.decode(Int.self, forKey: .timeoutSeconds)) ?? d.timeoutSeconds

        deeplAPIKey = (try? c.decode(String.self, forKey: .deeplAPIKey)) ?? d.deeplAPIKey
        deeplCustomURL = (try? c.decode(String.self, forKey: .deeplCustomURL)) ?? d.deeplCustomURL
        yandexAPIKey = (try? c.decode(String.self, forKey: .yandexAPIKey)) ?? d.yandexAPIKey
        youdaoAppKey = (try? c.decode(String.self, forKey: .youdaoAppKey)) ?? d.youdaoAppKey
        youdaoAppSecret = (try? c.decode(String.self, forKey: .youdaoAppSecret)) ?? d.youdaoAppSecret
        tencentAPIKey = (try? c.decode(String.self, forKey: .tencentAPIKey)) ?? d.tencentAPIKey

        temperature = (try? c.decode(Double.self, forKey: .temperature)) ?? d.temperature
        topP = (try? c.decode(Double.self, forKey: .topP)) ?? d.topP
        maxTokens = (try? c.decode(Int.self, forKey: .maxTokens)) ?? d.maxTokens
        useSeed = (try? c.decode(Bool.self, forKey: .useSeed)) ?? d.useSeed
        seedValue = (try? c.decode(Int.self, forKey: .seedValue)) ?? d.seedValue
        thinkingEnabled = (try? c.decode(Bool.self, forKey: .thinkingEnabled)) ?? d.thinkingEnabled
        thinkingEffort = (try? c.decode(OmniTranslateThinkingEffort.self, forKey: .thinkingEffort)) ?? d.thinkingEffort
        stripThinkingTags = (try? c.decode(Bool.self, forKey: .stripThinkingTags)) ?? d.stripThinkingTags
        frequencyPenalty = (try? c.decode(Double.self, forKey: .frequencyPenalty)) ?? d.frequencyPenalty
        presencePenalty = (try? c.decode(Double.self, forKey: .presencePenalty)) ?? d.presencePenalty
        contextWindowLines = (try? c.decode(Int.self, forKey: .contextWindowLines)) ?? d.contextWindowLines

        recognitionMode = (try? c.decode(OmniTranslateRecognitionMode.self, forKey: .recognitionMode)) ?? d.recognitionMode
        ocrEngine = (try? c.decode(OmniTranslateOCREngine.self, forKey: .ocrEngine)) ?? d.ocrEngine
        googleVisionAPIKey = (try? c.decode(String.self, forKey: .googleVisionAPIKey)) ?? d.googleVisionAPIKey
        azureVisionEndpoint = (try? c.decode(String.self, forKey: .azureVisionEndpoint)) ?? d.azureVisionEndpoint
        azureVisionAPIKey = (try? c.decode(String.self, forKey: .azureVisionAPIKey)) ?? d.azureVisionAPIKey
        ocrSpaceAPIKey = (try? c.decode(String.self, forKey: .ocrSpaceAPIKey)) ?? d.ocrSpaceAPIKey
        ocrSpaceEngine = (try? c.decode(Int.self, forKey: .ocrSpaceEngine)) ?? d.ocrSpaceEngine
        baiduOCRAPIKey = (try? c.decode(String.self, forKey: .baiduOCRAPIKey)) ?? d.baiduOCRAPIKey
        baiduOCRSecretKey = (try? c.decode(String.self, forKey: .baiduOCRSecretKey)) ?? d.baiduOCRSecretKey
        youdaoOCRAppKey = (try? c.decode(String.self, forKey: .youdaoOCRAppKey)) ?? d.youdaoOCRAppKey
        youdaoOCRAppSecret = (try? c.decode(String.self, forKey: .youdaoOCRAppSecret)) ?? d.youdaoOCRAppSecret
        promptStyle = (try? c.decode(OmniTranslatePromptStyle.self, forKey: .promptStyle)) ?? d.promptStyle
        customPromptTemplate = (try? c.decode(String.self, forKey: .customPromptTemplate)) ?? d.customPromptTemplate
        customSystemPrompt = (try? c.decode(String.self, forKey: .customSystemPrompt)) ?? d.customSystemPrompt
        defaultTargetLanguage = (try? c.decode(String.self, forKey: .defaultTargetLanguage)) ?? d.defaultTargetLanguage
        ocrPreferredLanguages = (try? c.decode([String].self, forKey: .ocrPreferredLanguages)) ?? d.ocrPreferredLanguages
        ignorePhrases = (try? c.decode([String].self, forKey: .ignorePhrases)) ?? d.ignorePhrases
        globalGlossary = (try? c.decode([OmniTranslateGlossaryEntry].self, forKey: .globalGlossary)) ?? d.globalGlossary

        defaultOverlayStyle = (try? c.decode(OmniTranslateOverlayStyle.self, forKey: .defaultOverlayStyle)) ?? d.defaultOverlayStyle
        matchOriginalInkColor = (try? c.decode(Bool.self, forKey: .matchOriginalInkColor)) ?? d.matchOriginalInkColor
        if let tcm = try? c.decode(OmniTranslateTextColorMode.self, forKey: .textColorMode) {
            textColorMode = tcm
        } else {
            textColorMode = matchOriginalInkColor ? .autoOriginalInk : .autoContrast
        }
        customTextColorHex = (try? c.decode(String.self, forKey: .customTextColorHex)) ?? d.customTextColorHex
        textOpacity = (try? c.decode(Double.self, forKey: .textOpacity)) ?? d.textOpacity
        customBgColorHex = (try? c.decode(String.self, forKey: .customBgColorHex)) ?? d.customBgColorHex
        bgOpacity = (try? c.decode(Double.self, forKey: .bgOpacity)) ?? d.bgOpacity
        fontFamily = (try? c.decode(OmniTranslateFontFamily.self, forKey: .fontFamily)) ?? d.fontFamily
        customFontName = (try? c.decode(String.self, forKey: .customFontName)) ?? d.customFontName
        fontSizeMode = (try? c.decode(OmniTranslateFontSizeMode.self, forKey: .fontSizeMode)) ?? d.fontSizeMode
        fixedFontSize = (try? c.decode(Double.self, forKey: .fixedFontSize)) ?? d.fixedFontSize
        autoFontScale = (try? c.decode(Double.self, forKey: .autoFontScale)) ?? d.autoFontScale
        overlayFontWeight = (try? c.decode(OmniTranslateFontWeight.self, forKey: .overlayFontWeight)) ?? d.overlayFontWeight
        strokeMode = (try? c.decode(OmniTranslateStrokeMode.self, forKey: .strokeMode)) ?? d.strokeMode
        strokeColorHex = (try? c.decode(String.self, forKey: .strokeColorHex)) ?? d.strokeColorHex
        strokeWidth = (try? c.decode(Double.self, forKey: .strokeWidth)) ?? d.strokeWidth
        overlayCornerRadius = (try? c.decode(Double.self, forKey: .overlayCornerRadius)) ?? d.overlayCornerRadius
        boxPadding = (try? c.decode(Double.self, forKey: .boxPadding)) ?? d.boxPadding
        dualLanguageSubtitle = (try? c.decode(Bool.self, forKey: .dualLanguageSubtitle)) ?? d.dualLanguageSubtitle

        defaultScanIntervalSeconds = (try? c.decode(Double.self, forKey: .defaultScanIntervalSeconds)) ?? d.defaultScanIntervalSeconds
        defaultLayoutModeRaw = (try? c.decode(String.self, forKey: .defaultLayoutModeRaw)) ?? d.defaultLayoutModeRaw
        ignorePureNumbers = (try? c.decode(Bool.self, forKey: .ignorePureNumbers)) ?? d.ignorePureNumbers
        defaultPassThroughTouches = (try? c.decode(Bool.self, forKey: .defaultPassThroughTouches)) ?? d.defaultPassThroughTouches
        showRegionGuides = (try? c.decode(Bool.self, forKey: .showRegionGuides)) ?? d.showRegionGuides
        ocrAutoDetectLanguage = (try? c.decode(Bool.self, forKey: .ocrAutoDetectLanguage)) ?? d.ocrAutoDetectLanguage
        instantClearOnChange = (try? c.decode(Bool.self, forKey: .instantClearOnChange)) ?? d.instantClearOnChange
        sceneCutClearThreshold = (try? c.decode(Double.self, forKey: .sceneCutClearThreshold)) ?? d.sceneCutClearThreshold
        persistentCacheEnabled = (try? c.decode(Bool.self, forKey: .persistentCacheEnabled)) ?? d.persistentCacheEnabled
        typewriterDebounceEnabled = (try? c.decode(Bool.self, forKey: .typewriterDebounceEnabled)) ?? d.typewriterDebounceEnabled
        madThreshold = (try? c.decode(Double.self, forKey: .madThreshold)) ?? d.madThreshold
        minTextHeightPercent = (try? c.decode(Double.self, forKey: .minTextHeightPercent)) ?? d.minTextHeightPercent
        maxTextHeightPercent = (try? c.decode(Double.self, forKey: .maxTextHeightPercent)) ?? d.maxTextHeightPercent
        minOCRConfidence = (try? c.decode(Double.self, forKey: .minOCRConfidence)) ?? d.minOCRConfidence
        enableOverlayBlur = (try? c.decode(Bool.self, forKey: .enableOverlayBlur)) ?? d.enableOverlayBlur

        floatingBubbleEnabled = (try? c.decode(Bool.self, forKey: .floatingBubbleEnabled)) ?? d.floatingBubbleEnabled
        tapBubbleAction = (try? c.decode(OmniTranslateBubbleTapAction.self, forKey: .tapBubbleAction)) ?? d.tapBubbleAction
        twoFingerLongPressEnabled = (try? c.decode(Bool.self, forKey: .twoFingerLongPressEnabled)) ?? d.twoFingerLongPressEnabled
        threeFingerTapEnabled = (try? c.decode(Bool.self, forKey: .threeFingerTapEnabled)) ?? d.threeFingerTapEnabled
        statusBarDoubleTapEnabled = (try? c.decode(Bool.self, forKey: .statusBarDoubleTapEnabled)) ?? d.statusBarDoubleTapEnabled
        shakeEnabled = (try? c.decode(Bool.self, forKey: .shakeEnabled)) ?? d.shakeEnabled
        autoPauseOnKeyboard = (try? c.decode(Bool.self, forKey: .autoPauseOnKeyboard)) ?? d.autoPauseOnKeyboard
        autoPauseOnBackground = (try? c.decode(Bool.self, forKey: .autoPauseOnBackground)) ?? d.autoPauseOnBackground
        disabledBundleIDs = (try? c.decode([String].self, forKey: .disabledBundleIDs)) ?? d.disabledBundleIDs
        appOverrides = (try? c.decode([OmniTranslateAppOverride].self, forKey: .appOverrides)) ?? d.appOverrides
        cacheClearEpoch = (try? c.decode(Int.self, forKey: .cacheClearEpoch)) ?? d.cacheClearEpoch
        updatedAt = (try? c.decode(TimeInterval.self, forKey: .updatedAt)) ?? d.updatedAt
    }

    public init(
        enabled: Bool,
        engineKind: OmniTranslateEngineKind,
        fallbackEngine: OmniTranslateFallbackEngine,
        providerProfiles: [OmniTranslateProviderProfile],
        activeProfileID: UUID?,
        fallbackProfileID: UUID?,
        baseURL: String,
        apiKey: String,
        model: String,
        visionModel: String,
        fallbackModels: [String],
        availableModels: [OmniTranslateModelInfo],
        pathMode: OmniTranslatePathMode,
        timeoutSeconds: Int,
        deeplAPIKey: String,
        deeplCustomURL: String,
        yandexAPIKey: String,
        youdaoAppKey: String,
        youdaoAppSecret: String,
        tencentAPIKey: String,
        temperature: Double,
        topP: Double,
        maxTokens: Int,
        useSeed: Bool,
        seedValue: Int,
        thinkingEnabled: Bool,
        thinkingEffort: OmniTranslateThinkingEffort,
        stripThinkingTags: Bool,
        frequencyPenalty: Double,
        presencePenalty: Double,
        contextWindowLines: Int,
        recognitionMode: OmniTranslateRecognitionMode,
        ocrEngine: OmniTranslateOCREngine = .appleAccurate,
        googleVisionAPIKey: String = "",
        azureVisionEndpoint: String = "",
        azureVisionAPIKey: String = "",
        ocrSpaceAPIKey: String = "helloworld",
        ocrSpaceEngine: Int = 2,
        baiduOCRAPIKey: String = "",
        baiduOCRSecretKey: String = "",
        youdaoOCRAppKey: String = "",
        youdaoOCRAppSecret: String = "",
        promptStyle: OmniTranslatePromptStyle,
        customPromptTemplate: String,
        customSystemPrompt: String,
        defaultTargetLanguage: String,
        ocrPreferredLanguages: [String],
        ignorePhrases: [String],
        globalGlossary: [OmniTranslateGlossaryEntry],
        defaultOverlayStyle: OmniTranslateOverlayStyle,
        matchOriginalInkColor: Bool,
        textColorMode: OmniTranslateTextColorMode,
        customTextColorHex: String,
        textOpacity: Double,
        customBgColorHex: String,
        bgOpacity: Double,
        fontFamily: OmniTranslateFontFamily,
        customFontName: String,
        fontSizeMode: OmniTranslateFontSizeMode,
        fixedFontSize: Double,
        autoFontScale: Double,
        overlayFontWeight: OmniTranslateFontWeight,
        strokeMode: OmniTranslateStrokeMode,
        strokeColorHex: String,
        strokeWidth: Double,
        overlayCornerRadius: Double,
        boxPadding: Double,
        dualLanguageSubtitle: Bool,
        defaultScanIntervalSeconds: Double = 1.0,
        defaultLayoutModeRaw: String = "tight",
        ignorePureNumbers: Bool = true,
        defaultPassThroughTouches: Bool = true,
        showRegionGuides: Bool = true,
        ocrAutoDetectLanguage: Bool = OmniTranslateSystemCapabilities.isIOS16OrLater,
        instantClearOnChange: Bool,
        sceneCutClearThreshold: Double,
        persistentCacheEnabled: Bool,
        typewriterDebounceEnabled: Bool,
        madThreshold: Double,
        minTextHeightPercent: Double,
        maxTextHeightPercent: Double,
        minOCRConfidence: Double,
        enableOverlayBlur: Bool,
        floatingBubbleEnabled: Bool,
        tapBubbleAction: OmniTranslateBubbleTapAction,
        twoFingerLongPressEnabled: Bool,
        threeFingerTapEnabled: Bool,
        statusBarDoubleTapEnabled: Bool,
        shakeEnabled: Bool,
        autoPauseOnKeyboard: Bool,
        autoPauseOnBackground: Bool,
        disabledBundleIDs: [String],
        appOverrides: [OmniTranslateAppOverride],
        cacheClearEpoch: Int = 0,
        updatedAt: TimeInterval = 0
    ) {
        self.enabled = enabled
        self.engineKind = engineKind
        self.fallbackEngine = fallbackEngine
        self.providerProfiles = providerProfiles
        self.activeProfileID = activeProfileID
        self.fallbackProfileID = fallbackProfileID
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.visionModel = visionModel
        self.fallbackModels = fallbackModels
        self.availableModels = availableModels
        self.pathMode = pathMode
        self.timeoutSeconds = timeoutSeconds
        self.deeplAPIKey = deeplAPIKey
        self.deeplCustomURL = deeplCustomURL
        self.yandexAPIKey = yandexAPIKey
        self.youdaoAppKey = youdaoAppKey
        self.youdaoAppSecret = youdaoAppSecret
        self.tencentAPIKey = tencentAPIKey
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.useSeed = useSeed
        self.seedValue = seedValue
        self.thinkingEnabled = thinkingEnabled
        self.thinkingEffort = thinkingEffort
        self.stripThinkingTags = stripThinkingTags
        self.frequencyPenalty = frequencyPenalty
        self.presencePenalty = presencePenalty
        self.contextWindowLines = contextWindowLines
        self.recognitionMode = recognitionMode
        self.ocrEngine = ocrEngine
        self.googleVisionAPIKey = googleVisionAPIKey
        self.azureVisionEndpoint = azureVisionEndpoint
        self.azureVisionAPIKey = azureVisionAPIKey
        self.ocrSpaceAPIKey = ocrSpaceAPIKey
        self.ocrSpaceEngine = ocrSpaceEngine
        self.baiduOCRAPIKey = baiduOCRAPIKey
        self.baiduOCRSecretKey = baiduOCRSecretKey
        self.youdaoOCRAppKey = youdaoOCRAppKey
        self.youdaoOCRAppSecret = youdaoOCRAppSecret
        self.promptStyle = promptStyle
        self.customPromptTemplate = customPromptTemplate
        self.customSystemPrompt = customSystemPrompt
        self.defaultTargetLanguage = defaultTargetLanguage
        self.ocrPreferredLanguages = ocrPreferredLanguages
        self.ignorePhrases = ignorePhrases
        self.globalGlossary = globalGlossary
        self.defaultOverlayStyle = defaultOverlayStyle
        self.matchOriginalInkColor = matchOriginalInkColor
        self.textColorMode = textColorMode
        self.customTextColorHex = customTextColorHex
        self.textOpacity = textOpacity
        self.customBgColorHex = customBgColorHex
        self.bgOpacity = bgOpacity
        self.fontFamily = fontFamily
        self.customFontName = customFontName
        self.fontSizeMode = fontSizeMode
        self.fixedFontSize = fixedFontSize
        self.autoFontScale = autoFontScale
        self.overlayFontWeight = overlayFontWeight
        self.strokeMode = strokeMode
        self.strokeColorHex = strokeColorHex
        self.strokeWidth = strokeWidth
        self.overlayCornerRadius = overlayCornerRadius
        self.boxPadding = boxPadding
        self.dualLanguageSubtitle = dualLanguageSubtitle
        self.defaultScanIntervalSeconds = defaultScanIntervalSeconds
        self.defaultLayoutModeRaw = defaultLayoutModeRaw
        self.ignorePureNumbers = ignorePureNumbers
        self.defaultPassThroughTouches = defaultPassThroughTouches
        self.showRegionGuides = showRegionGuides
        self.ocrAutoDetectLanguage = ocrAutoDetectLanguage
        self.instantClearOnChange = instantClearOnChange
        self.sceneCutClearThreshold = sceneCutClearThreshold
        self.persistentCacheEnabled = persistentCacheEnabled
        self.typewriterDebounceEnabled = typewriterDebounceEnabled
        self.madThreshold = madThreshold
        self.minTextHeightPercent = minTextHeightPercent
        self.maxTextHeightPercent = maxTextHeightPercent
        self.minOCRConfidence = minOCRConfidence
        self.enableOverlayBlur = enableOverlayBlur
        self.floatingBubbleEnabled = floatingBubbleEnabled
        self.tapBubbleAction = tapBubbleAction
        self.twoFingerLongPressEnabled = twoFingerLongPressEnabled
        self.threeFingerTapEnabled = threeFingerTapEnabled
        self.statusBarDoubleTapEnabled = statusBarDoubleTapEnabled
        self.shakeEnabled = shakeEnabled
        self.autoPauseOnKeyboard = autoPauseOnKeyboard
        self.autoPauseOnBackground = autoPauseOnBackground
        self.disabledBundleIDs = disabledBundleIDs
        self.appOverrides = appOverrides
        self.cacheClearEpoch = cacheClearEpoch
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, engineKind, fallbackEngine
        case legacyProviderSource = "providerSource"
        case providerProfiles, activeProfileID, fallbackProfileID
        case baseURL, apiKey, model, visionModel, fallbackModels, availableModels, pathMode, timeoutSeconds
        case deeplAPIKey, deeplCustomURL, yandexAPIKey, youdaoAppKey, youdaoAppSecret, tencentAPIKey
        case temperature, topP, maxTokens, useSeed, seedValue
        case thinkingEnabled, thinkingEffort, stripThinkingTags
        case frequencyPenalty, presencePenalty, contextWindowLines
        case recognitionMode, ocrEngine
        case googleVisionAPIKey, azureVisionEndpoint, azureVisionAPIKey
        case ocrSpaceAPIKey, ocrSpaceEngine, baiduOCRAPIKey, baiduOCRSecretKey
        case youdaoOCRAppKey, youdaoOCRAppSecret
        case promptStyle, customPromptTemplate, customSystemPrompt
        case defaultTargetLanguage, ocrPreferredLanguages, ignorePhrases, globalGlossary
        case defaultOverlayStyle, matchOriginalInkColor
        case textColorMode, customTextColorHex, textOpacity
        case customBgColorHex, bgOpacity
        case fontFamily, customFontName, fontSizeMode, fixedFontSize, autoFontScale, overlayFontWeight
        case strokeMode, strokeColorHex, strokeWidth, overlayCornerRadius, boxPadding, dualLanguageSubtitle
        case defaultScanIntervalSeconds, defaultLayoutModeRaw, ignorePureNumbers
        case defaultPassThroughTouches, showRegionGuides, ocrAutoDetectLanguage
        case instantClearOnChange, sceneCutClearThreshold
        case persistentCacheEnabled, typewriterDebounceEnabled, madThreshold
        case minTextHeightPercent, maxTextHeightPercent, minOCRConfidence, enableOverlayBlur
        case floatingBubbleEnabled, tapBubbleAction
        case twoFingerLongPressEnabled, threeFingerTapEnabled, statusBarDoubleTapEnabled
        case shakeEnabled, autoPauseOnKeyboard, autoPauseOnBackground
        case disabledBundleIDs, appOverrides, cacheClearEpoch, updatedAt
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(enabled, forKey: .enabled)
        try c.encode(engineKind, forKey: .engineKind)
        try c.encode(fallbackEngine, forKey: .fallbackEngine)
        try c.encode(providerProfiles, forKey: .providerProfiles)
        try c.encodeIfPresent(activeProfileID, forKey: .activeProfileID)
        try c.encodeIfPresent(fallbackProfileID, forKey: .fallbackProfileID)
        try c.encode(baseURL, forKey: .baseURL)
        try c.encode(apiKey, forKey: .apiKey)
        try c.encode(model, forKey: .model)
        try c.encode(visionModel, forKey: .visionModel)
        try c.encode(fallbackModels, forKey: .fallbackModels)
        try c.encode(availableModels, forKey: .availableModels)
        try c.encode(pathMode, forKey: .pathMode)
        try c.encode(timeoutSeconds, forKey: .timeoutSeconds)
        try c.encode(deeplAPIKey, forKey: .deeplAPIKey)
        try c.encode(deeplCustomURL, forKey: .deeplCustomURL)
        try c.encode(yandexAPIKey, forKey: .yandexAPIKey)
        try c.encode(youdaoAppKey, forKey: .youdaoAppKey)
        try c.encode(youdaoAppSecret, forKey: .youdaoAppSecret)
        try c.encode(tencentAPIKey, forKey: .tencentAPIKey)
        try c.encode(temperature, forKey: .temperature)
        try c.encode(topP, forKey: .topP)
        try c.encode(maxTokens, forKey: .maxTokens)
        try c.encode(useSeed, forKey: .useSeed)
        try c.encode(seedValue, forKey: .seedValue)
        try c.encode(thinkingEnabled, forKey: .thinkingEnabled)
        try c.encode(thinkingEffort, forKey: .thinkingEffort)
        try c.encode(stripThinkingTags, forKey: .stripThinkingTags)
        try c.encode(frequencyPenalty, forKey: .frequencyPenalty)
        try c.encode(presencePenalty, forKey: .presencePenalty)
        try c.encode(contextWindowLines, forKey: .contextWindowLines)
        try c.encode(recognitionMode, forKey: .recognitionMode)
        try c.encode(ocrEngine, forKey: .ocrEngine)
        try c.encode(googleVisionAPIKey, forKey: .googleVisionAPIKey)
        try c.encode(azureVisionEndpoint, forKey: .azureVisionEndpoint)
        try c.encode(azureVisionAPIKey, forKey: .azureVisionAPIKey)
        try c.encode(ocrSpaceAPIKey, forKey: .ocrSpaceAPIKey)
        try c.encode(ocrSpaceEngine, forKey: .ocrSpaceEngine)
        try c.encode(baiduOCRAPIKey, forKey: .baiduOCRAPIKey)
        try c.encode(baiduOCRSecretKey, forKey: .baiduOCRSecretKey)
        try c.encode(youdaoOCRAppKey, forKey: .youdaoOCRAppKey)
        try c.encode(youdaoOCRAppSecret, forKey: .youdaoOCRAppSecret)
        try c.encode(promptStyle, forKey: .promptStyle)
        try c.encode(customPromptTemplate, forKey: .customPromptTemplate)
        try c.encode(customSystemPrompt, forKey: .customSystemPrompt)
        try c.encode(defaultTargetLanguage, forKey: .defaultTargetLanguage)
        try c.encode(ocrPreferredLanguages, forKey: .ocrPreferredLanguages)
        try c.encode(ignorePhrases, forKey: .ignorePhrases)
        try c.encode(globalGlossary, forKey: .globalGlossary)
        try c.encode(defaultOverlayStyle, forKey: .defaultOverlayStyle)
        try c.encode(matchOriginalInkColor, forKey: .matchOriginalInkColor)
        try c.encode(textColorMode, forKey: .textColorMode)
        try c.encode(customTextColorHex, forKey: .customTextColorHex)
        try c.encode(textOpacity, forKey: .textOpacity)
        try c.encode(customBgColorHex, forKey: .customBgColorHex)
        try c.encode(bgOpacity, forKey: .bgOpacity)
        try c.encode(fontFamily, forKey: .fontFamily)
        try c.encode(customFontName, forKey: .customFontName)
        try c.encode(fontSizeMode, forKey: .fontSizeMode)
        try c.encode(fixedFontSize, forKey: .fixedFontSize)
        try c.encode(autoFontScale, forKey: .autoFontScale)
        try c.encode(overlayFontWeight, forKey: .overlayFontWeight)
        try c.encode(strokeMode, forKey: .strokeMode)
        try c.encode(strokeColorHex, forKey: .strokeColorHex)
        try c.encode(strokeWidth, forKey: .strokeWidth)
        try c.encode(overlayCornerRadius, forKey: .overlayCornerRadius)
        try c.encode(boxPadding, forKey: .boxPadding)
        try c.encode(dualLanguageSubtitle, forKey: .dualLanguageSubtitle)
        try c.encode(defaultScanIntervalSeconds, forKey: .defaultScanIntervalSeconds)
        try c.encode(defaultLayoutModeRaw, forKey: .defaultLayoutModeRaw)
        try c.encode(ignorePureNumbers, forKey: .ignorePureNumbers)
        try c.encode(defaultPassThroughTouches, forKey: .defaultPassThroughTouches)
        try c.encode(showRegionGuides, forKey: .showRegionGuides)
        try c.encode(ocrAutoDetectLanguage, forKey: .ocrAutoDetectLanguage)
        try c.encode(instantClearOnChange, forKey: .instantClearOnChange)
        try c.encode(sceneCutClearThreshold, forKey: .sceneCutClearThreshold)
        try c.encode(persistentCacheEnabled, forKey: .persistentCacheEnabled)
        try c.encode(typewriterDebounceEnabled, forKey: .typewriterDebounceEnabled)
        try c.encode(madThreshold, forKey: .madThreshold)
        try c.encode(minTextHeightPercent, forKey: .minTextHeightPercent)
        try c.encode(maxTextHeightPercent, forKey: .maxTextHeightPercent)
        try c.encode(minOCRConfidence, forKey: .minOCRConfidence)
        try c.encode(enableOverlayBlur, forKey: .enableOverlayBlur)
        try c.encode(floatingBubbleEnabled, forKey: .floatingBubbleEnabled)
        try c.encode(tapBubbleAction, forKey: .tapBubbleAction)
        try c.encode(twoFingerLongPressEnabled, forKey: .twoFingerLongPressEnabled)
        try c.encode(threeFingerTapEnabled, forKey: .threeFingerTapEnabled)
        try c.encode(statusBarDoubleTapEnabled, forKey: .statusBarDoubleTapEnabled)
        try c.encode(shakeEnabled, forKey: .shakeEnabled)
        try c.encode(autoPauseOnKeyboard, forKey: .autoPauseOnKeyboard)
        try c.encode(autoPauseOnBackground, forKey: .autoPauseOnBackground)
        try c.encode(disabledBundleIDs, forKey: .disabledBundleIDs)
        try c.encode(appOverrides, forKey: .appOverrides)
        try c.encode(cacheClearEpoch, forKey: .cacheClearEpoch)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    // MARK: - Resolve Effective Settings for a Specific App

    public func resolvedForApp(bundleID: String) -> OmniTranslateSettings {
        var resolved = self
        if let active = activeProfile {
            resolved.baseURL = active.baseURL
            resolved.apiKey = active.apiKey
            resolved.model = active.model
            resolved.visionModel = active.visionModel
            resolved.fallbackModels = active.fallbackModels
            resolved.pathMode = active.pathMode
            resolved.availableModels = active.availableModels
        }
        guard let ov = appOverrides.first(where: { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }) else {
            return resolved
        }
        if let v = ov.enabled { resolved.enabled = v }
        if let v = ov.engineKind { resolved.engineKind = v }
        if let pid = ov.profileID, let prof = providerProfiles.first(where: { $0.id == pid }) {
            resolved.activeProfileID = prof.id
            resolved.baseURL = prof.baseURL
            resolved.apiKey = prof.apiKey
            resolved.model = prof.model
            resolved.visionModel = prof.visionModel
            resolved.fallbackModels = prof.fallbackModels
            resolved.pathMode = prof.pathMode
            resolved.availableModels = prof.availableModels
        }
        if let v = ov.modelOverride, !v.isEmpty { resolved.model = v }
        if let v = ov.visionModelOverride, !v.isEmpty { resolved.visionModel = v }
        if let v = ov.fallbackModelsOverride { resolved.fallbackModels = v }
        if let v = ov.targetLanguage, !v.isEmpty { resolved.defaultTargetLanguage = v }
        if let v = ov.recognitionMode { resolved.recognitionMode = v }
        if let v = ov.ocrEngine { resolved.ocrEngine = v }
        if let v = ov.promptStyle { resolved.promptStyle = v }
        if let v = ov.customPromptTemplate, !v.isEmpty { resolved.customPromptTemplate = v }
        if let v = ov.customSystemPrompt, !v.isEmpty { resolved.customSystemPrompt = v }
        if !ov.glossaryEntries.isEmpty {
            resolved.globalGlossary = resolved.globalGlossary + ov.glossaryEntries
        }
        if let v = ov.overlayStyle { resolved.defaultOverlayStyle = v }
        if let v = ov.textColorMode {
            resolved.textColorMode = v
            resolved.matchOriginalInkColor = (v == .autoOriginalInk)
        }
        if let v = ov.customTextColorHex, !v.isEmpty { resolved.customTextColorHex = v }
        if let v = ov.textOpacity { resolved.textOpacity = v }
        if let v = ov.customBgColorHex, !v.isEmpty { resolved.customBgColorHex = v }
        if let v = ov.bgOpacity { resolved.bgOpacity = v }
        if let v = ov.fontFamily { resolved.fontFamily = v }
        if let v = ov.customFontName { resolved.customFontName = v }
        if let v = ov.fontSizeMode { resolved.fontSizeMode = v }
        if let v = ov.fixedFontSize { resolved.fixedFontSize = v }
        if let v = ov.autoFontScale { resolved.autoFontScale = v }
        if let v = ov.fontWeight { resolved.overlayFontWeight = v }
        if let v = ov.strokeMode { resolved.strokeMode = v }
        if let v = ov.strokeColorHex, !v.isEmpty { resolved.strokeColorHex = v }
        if let v = ov.strokeWidth { resolved.strokeWidth = v }
        if let v = ov.overlayCornerRadius { resolved.overlayCornerRadius = v }
        if let v = ov.boxPadding { resolved.boxPadding = v }
        if let v = ov.dualLanguageSubtitle { resolved.dualLanguageSubtitle = v }
        if let v = ov.layoutModeRaw, !v.isEmpty { resolved.defaultLayoutModeRaw = v }
        if let v = ov.ignorePureNumbers { resolved.ignorePureNumbers = v }
        if let v = ov.passThroughTouches { resolved.defaultPassThroughTouches = v }
        if let v = ov.showRegionGuides { resolved.showRegionGuides = v }
        if let v = ov.ocrAutoDetectLanguage { resolved.ocrAutoDetectLanguage = v }
        if let v = ov.typewriterDebounceEnabled { resolved.typewriterDebounceEnabled = v }
        if let v = ov.persistentCacheEnabled { resolved.persistentCacheEnabled = v }
        if let v = ov.scanIntervalSeconds { resolved.defaultScanIntervalSeconds = v }
        if let v = ov.instantClearOnChange { resolved.instantClearOnChange = v }
        if let v = ov.minTextHeightPercent { resolved.minTextHeightPercent = v }
        if let v = ov.maxTextHeightPercent { resolved.maxTextHeightPercent = v }
        if let v = ov.minOCRConfidence { resolved.minOCRConfidence = v }
        if let v = ov.enableOverlayBlur { resolved.enableOverlayBlur = v }
        if let v = ov.ignorePhrases, !v.isEmpty {
            resolved.ignorePhrases = resolved.ignorePhrases + v
        }
        return resolved
    }
}

// MARK: - Config Singleton & Cross-Process Sync

public final class OmniTranslateConfig: ObservableObject {
    public static let shared = OmniTranslateConfig()

    public static let supportedLanguages: [String] = [
        "Vietnamese", "English", "Chinese", "Japanese", "Korean",
        "Thai", "Indonesian", "French", "German", "Spanish", "Russian", "Portuguese",
    ]

    public static let suiteName = "wiki.qaq.omnitranslate"
    private static let settingsKey = "OmniTranslateSettingsV2"
    private static let legacySettingsKeyV1 = "OmniTranslateSettingsV1"
    private static let cacheEpochKey = "OmniTranslateCacheClearEpoch"
    private static let globalMirrorSettingsKey = "wiki.qaq.omnitranslate.SettingsV2"
    private static let globalMirrorEpochKey = "wiki.qaq.omnitranslate.CacheEpochV2"
    private static let localPendingKey = "OmniTranslateLocalPendingSettingsV2"
    private static let lastKnownGlobalUpdatedAtKey = "OmniTranslateLastGlobalUpdatedAtV2"
    private static let defaultSharedJSONPaths: [String] = [
        "/var/mobile/Library/Preferences/wiki.qaq.omnitranslate.json",
        "/var/jb/var/mobile/Library/Preferences/wiki.qaq.omnitranslate.json",
    ]
    private static let extraJSONPathsLock = NSLock()
    private static var extraSharedJSONPaths: [String] = []
    public static let darwinSettingsChangedName = "wiki.qaq.omnitranslate.settings.changed"
    public static let settingsDidUpdateNotification = Notification.Name("OmniTranslateSettingsDidUpdate")

    @Published public private(set) var settings: OmniTranslateSettings
    @Published public private(set) var lastSaveSyncedGlobally: Bool = true

    private let stateLock = NSLock()
    private var cachedEffective: (bundleID: String, updatedAt: TimeInterval, resolved: OmniTranslateSettings)?
    private var cachedEpoch: Int
    private var lastReloadTimestamp: CFAbsoluteTime = 0

    private static var isPreferencesProcess: Bool {
        Bundle.main.bundleIdentifier == "com.apple.Preferences"
    }

    public static func registerSharedJSONPath(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        extraJSONPathsLock.lock()
        if !defaultSharedJSONPaths.contains(trimmed) && !extraSharedJSONPaths.contains(trimmed) {
            extraSharedJSONPaths.append(trimmed)
        }
        extraJSONPathsLock.unlock()
        if Thread.isMainThread {
            shared.reload()
        } else {
            DispatchQueue.main.async {
                shared.reload()
            }
        }
    }

    private static func allSharedJSONPaths() -> [String] {
        extraJSONPathsLock.lock()
        let combined = defaultSharedJSONPaths + extraSharedJSONPaths
        extraJSONPathsLock.unlock()
        var seen = Set<String>()
        return combined.filter { seen.insert($0).inserted }
    }

    public static func sharedPacksDirectories() -> [String] {
        var dirs: [String] = []
        for p in allSharedJSONPaths() {
            let dir = URL(fileURLWithPath: p).deletingLastPathComponent().appendingPathComponent("OmniTranslatePacks").path
            if !dirs.contains(dir) {
                dirs.append(dir)
            }
        }
        return dirs
    }

    private init() {
        let initial = Self.loadFromStore()
        settings = initial
        cachedEpoch = max(Self.readGlobalCacheEpoch(), initial.cacheClearEpoch)
        registerDarwinObserver()
    }

    public var isEnabledForCurrentApp: Bool {
        let bid = Bundle.main.bundleIdentifier ?? ""
        let eff = effectiveSettings(for: bid)
        guard eff.enabled else { return false }
        if !bid.isEmpty && eff.disabledBundleIDs.contains(where: { $0.caseInsensitiveCompare(bid) == .orderedSame }) {
            return false
        }
        return true
    }

    @discardableResult
    public func toggleCurrentAppDisabled() -> Bool {
        guard let bid = Bundle.main.bundleIdentifier, !bid.isEmpty else { return false }
        var nowDisabled = false
        update { s in
            if let idx = s.disabledBundleIDs.firstIndex(where: { $0.caseInsensitiveCompare(bid) == .orderedSame }) {
                s.disabledBundleIDs.remove(at: idx)
                nowDisabled = false
            } else {
                s.disabledBundleIDs.append(bid)
                nowDisabled = true
            }
        }
        return nowDisabled
    }

    public func effectiveSettings(for bundleID: String = Bundle.main.bundleIdentifier ?? "") -> OmniTranslateSettings {
        stateLock.lock()
        let currentSettings = settings
        if let cached = cachedEffective,
           cached.bundleID == bundleID,
           cached.updatedAt == currentSettings.updatedAt
        {
            stateLock.unlock()
            return cached.resolved
        }
        stateLock.unlock()

        let resolved = currentSettings.resolvedForApp(bundleID: bundleID)
        stateLock.lock()
        if settings.updatedAt == currentSettings.updatedAt {
            cachedEffective = (bundleID, currentSettings.updatedAt, resolved)
        }
        stateLock.unlock()
        return resolved
    }

    public func updateCurrentAppOverride(_ mutate: (inout OmniTranslateAppOverride) -> Void) {
        let bid = Bundle.main.bundleIdentifier ?? ""
        guard !bid.isEmpty else { return }
        let appName = (Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String)
            ?? (Bundle.main.infoDictionary?["CFBundleName"] as? String)
            ?? bid
        update { s in
            if let idx = s.appOverrides.firstIndex(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame }) {
                mutate(&s.appOverrides[idx])
            } else {
                var ov = OmniTranslateAppOverride(bundleID: bid, appName: appName)
                mutate(&ov)
                s.appOverrides.append(ov)
            }
        }
    }

    public func resetCurrentAppOverrides(keepGlossary: Bool = true) {
        let bid = Bundle.main.bundleIdentifier ?? ""
        guard !bid.isEmpty else { return }
        update { s in
            guard let idx = s.appOverrides.firstIndex(where: { $0.bundleID.caseInsensitiveCompare(bid) == .orderedSame }) else { return }
            s.appOverrides[idx].resetOverrides(keepGlossary: keepGlossary)
            if s.appOverrides[idx].overrideCount == 0 && s.appOverrides[idx].glossaryEntries.isEmpty {
                s.appOverrides.remove(at: idx)
            }
        }
    }

    public func resetAllToDefaults(keepProfiles: Bool = true) {
        update { s in
            let savedProfiles = s.providerProfiles
            let savedActiveID = s.activeProfileID
            let savedFallbackID = s.fallbackProfileID
            let savedEpoch = s.cacheClearEpoch
            var fresh = OmniTranslateSettings.default
            fresh.cacheClearEpoch = savedEpoch
            if keepProfiles && !savedProfiles.isEmpty {
                fresh.providerProfiles = savedProfiles
                fresh.activeProfileID = savedProfiles.contains(where: { $0.id == savedActiveID }) ? savedActiveID : savedProfiles.first?.id
                fresh.fallbackProfileID = savedProfiles.contains(where: { $0.id == savedFallbackID }) ? savedFallbackID : nil
            }
            s = fresh
        }
    }

    private static func readGlobalCacheEpoch() -> Int {
        CFPreferencesSynchronize(suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesAppSynchronize(suiteName as CFString)
        let v1 = (CFPreferencesCopyValue(cacheEpochKey as CFString, suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? NSNumber)?.intValue
        let v2 = (CFPreferencesCopyAppValue(cacheEpochKey as CFString, suiteName as CFString) as? NSNumber)?.intValue
        return max(v1 ?? 0, v2 ?? 0)
    }

    public var cacheClearEpoch: Int {
        stateLock.lock()
        let val = cachedEpoch
        stateLock.unlock()
        return val
    }

    public func bumpCacheClearEpoch() {
        stateLock.lock()
        let currentSettingsEpoch = settings.cacheClearEpoch
        let currentCachedEpoch = cachedEpoch
        stateLock.unlock()

        let next = max(Self.readGlobalCacheEpoch(), max(currentSettingsEpoch, currentCachedEpoch)) + 1
        stateLock.lock()
        cachedEpoch = next
        stateLock.unlock()
        CFPreferencesSetValue(Self.cacheEpochKey as CFString, next as NSNumber, Self.suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSynchronize(Self.suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        if Self.isPreferencesProcess, let suite = UserDefaults(suiteName: Self.suiteName) {
            suite.set(next, forKey: Self.cacheEpochKey)
            suite.synchronize()
        }
        // Persist inside OmniTranslateSettings as well so sharedJSONPath propagates across sandboxed RootHide apps
        update { s in
            s.cacheClearEpoch = next
        }
    }

    public func update(_ transform: (inout OmniTranslateSettings) -> Void) {
        func runLockedUpdate(_ fn: (inout OmniTranslateSettings) -> Void) -> OmniTranslateSettings {
            stateLock.lock()
            var next = settings
            fn(&next)
            next.updatedAt = Date().timeIntervalSince1970
            // Keep active profile synced with top-level baseURL/apiKey/model/visionModel/fallbackModels
            if let pid = next.activeProfileID, let idx = next.providerProfiles.firstIndex(where: { $0.id == pid }) {
                next.baseURL = next.providerProfiles[idx].baseURL
                next.apiKey = next.providerProfiles[idx].apiKey
                next.model = next.providerProfiles[idx].model
                next.visionModel = next.providerProfiles[idx].visionModel
                next.fallbackModels = next.providerProfiles[idx].fallbackModels
                next.pathMode = next.providerProfiles[idx].pathMode
                next.availableModels = next.providerProfiles[idx].availableModels
            }
            settings = next
            cachedEffective = nil
            stateLock.unlock()
            return next
        }

        let committed: OmniTranslateSettings
        if Thread.isMainThread {
            committed = runLockedUpdate(transform)
        } else {
            committed = DispatchQueue.main.sync {
                runLockedUpdate(transform)
            }
        }

        let synced = saveToStore(committed)
        if Thread.isMainThread {
            lastSaveSyncedGlobally = synced
            NotificationCenter.default.post(name: Self.settingsDidUpdateNotification, object: nil)
        } else {
            DispatchQueue.main.async {
                self.lastSaveSyncedGlobally = synced
                NotificationCenter.default.post(name: Self.settingsDidUpdateNotification, object: nil)
            }
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(Self.darwinSettingsChangedName as CFString),
            nil, nil, true
        )
    }

    public func reloadIfNeeded(maxAge: TimeInterval = 0.6) {
        let now = CFAbsoluteTimeGetCurrent()
        stateLock.lock()
        let shouldCheck = (now - lastReloadTimestamp) >= maxAge
        stateLock.unlock()
        if shouldCheck {
            reload()
        }
    }

    public func reload() {
        let loaded = Self.loadFromStore()
        let latestEpoch = max(Self.readGlobalCacheEpoch(), loaded.cacheClearEpoch)

        func applyReloadOnMain() {
            stateLock.lock()
            lastReloadTimestamp = CFAbsoluteTimeGetCurrent()
            let settingsChanged = loaded != settings
            let epochChanged = latestEpoch != cachedEpoch
            cachedEpoch = latestEpoch
            if settingsChanged {
                settings = loaded
                cachedEffective = nil
            }
            stateLock.unlock()

            if settingsChanged || epochChanged {
                NotificationCenter.default.post(name: Self.settingsDidUpdateNotification, object: nil)
            }
        }

        if Thread.isMainThread {
            applyReloadOnMain()
        } else {
            DispatchQueue.main.async {
                applyReloadOnMain()
            }
        }
    }

    private static func readGlobalStore() -> OmniTranslateSettings? {
        CFPreferencesSynchronize(suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesAppSynchronize(suiteName as CFString)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        var candidates: [OmniTranslateSettings] = []
        let decoder = JSONDecoder()

        if let data = CFPreferencesCopyValue(settingsKey as CFString, suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data,
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: data)
        {
            candidates.append(decoded)
        }
        if let dataApp = CFPreferencesCopyAppValue(settingsKey as CFString, suiteName as CFString) as? Data,
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: dataApp)
        {
            candidates.append(decoded)
        }
        if let mirrorData = CFPreferencesCopyValue(globalMirrorSettingsKey as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data,
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: mirrorData)
        {
            candidates.append(decoded)
        }
        if let stdMirror = UserDefaults.standard.data(forKey: globalMirrorSettingsKey),
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: stdMirror)
        {
            candidates.append(decoded)
        }
        for jsonPath in allSharedJSONPaths() {
            if let jsonData = try? Data(contentsOf: URL(fileURLWithPath: jsonPath)),
               let decoded = try? decoder.decode(OmniTranslateSettings.self, from: jsonData)
            {
                candidates.append(decoded)
            }
        }
        if isPreferencesProcess, let suite = UserDefaults(suiteName: suiteName),
           let data = suite.data(forKey: settingsKey),
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: data)
        {
            candidates.append(decoded)
        }

        if let newest = candidates.max(by: { $0.updatedAt < $1.updatedAt }) {
            return newest
        }

        if let dataV1 = CFPreferencesCopyAppValue(legacySettingsKeyV1 as CFString, suiteName as CFString) as? Data,
           let decoded = try? decoder.decode(OmniTranslateSettings.self, from: dataV1)
        {
            return decoded
        }
        return nil
    }

    private static func loadFromStore() -> OmniTranslateSettings {
        let global = readGlobalStore()
        if let global {
            let lastSeenGlobal = UserDefaults.standard.double(forKey: lastKnownGlobalUpdatedAtKey)
            let globalAdvancedSinceLastSeen = global.updatedAt > lastSeenGlobal + 0.001

            if !isPreferencesProcess,
               let localData = UserDefaults.standard.data(forKey: localPendingKey),
               var local = try? JSONDecoder().decode(OmniTranslateSettings.self, from: localData)
            {
                if global.updatedAt >= local.updatedAt || globalAdvancedSinceLastSeen {
                    // Settings app updated globally: adopt global settings and drop stale local pending copy.
                    UserDefaults.standard.removeObject(forKey: localPendingKey)
                    UserDefaults.standard.set(global.updatedAt, forKey: lastKnownGlobalUpdatedAtKey)
                    return global
                }
                // Local app changes are newer than global, still merge any newly added global AI provider profiles.
                let existingIDs = Set(local.providerProfiles.map(\.id))
                let extraProfiles = global.providerProfiles.filter { !existingIDs.contains($0.id) }
                if !extraProfiles.isEmpty {
                    local.providerProfiles.append(contentsOf: extraProfiles)
                }
                return local
            }
            UserDefaults.standard.set(global.updatedAt, forKey: lastKnownGlobalUpdatedAtKey)
            return global
        }

        if !isPreferencesProcess,
           let localData = UserDefaults.standard.data(forKey: localPendingKey),
           let local = try? JSONDecoder().decode(OmniTranslateSettings.self, from: localData)
        {
            return local
        }
        return .default
    }

    public func flushGlobalSync() {
        stateLock.lock()
        let snapshot = settings
        stateLock.unlock()
        _ = saveToStore(snapshot)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(Self.darwinSettingsChangedName as CFString),
            nil, nil, true
        )
    }

    @discardableResult
    private func saveToStore(_ value: OmniTranslateSettings) -> Bool {
        guard let data = try? JSONEncoder().encode(value) else { return false }

        CFPreferencesSetValue(Self.settingsKey as CFString, data as CFData, Self.suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let cfSyncOK = CFPreferencesSynchronize(Self.suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesAppSynchronize(Self.suiteName as CFString)

        var jsonWriteOK = false
        let fm = FileManager.default
        for jsonPath in Self.allSharedJSONPaths() {
            let jsonURL = URL(fileURLWithPath: jsonPath)
            let parentDir = jsonURL.deletingLastPathComponent().path
            if !fm.fileExists(atPath: parentDir) {
                try? fm.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
            }
            if (try? data.write(to: jsonURL, options: [.atomic])) != nil {
                _ = try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: jsonPath)
                jsonWriteOK = true
            }
        }

        if Self.isPreferencesProcess {
            // Mirror into kCFPreferencesAnyApplication so strict sandboxed apps (RootHide / App Store) can always read it
            CFPreferencesSetValue(Self.globalMirrorSettingsKey as CFString, data as CFData, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

            if let suite = UserDefaults(suiteName: Self.suiteName) {
                suite.set(data, forKey: Self.settingsKey)
                suite.synchronize()
            }
            UserDefaults.standard.removeObject(forKey: Self.localPendingKey)
            return true
        }

        // Verify whether CFPreferences persisted globally across sandbox boundary
        var verifiedGlobal = jsonWriteOK
        if cfSyncOK,
           let readBack = CFPreferencesCopyValue(Self.settingsKey as CFString, Self.suiteName as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? Data,
           let decoded = try? JSONDecoder().decode(OmniTranslateSettings.self, from: readBack),
           abs(decoded.updatedAt - value.updatedAt) < 0.001
        {
            verifiedGlobal = true
        }

        if verifiedGlobal {
            UserDefaults.standard.removeObject(forKey: Self.localPendingKey)
            UserDefaults.standard.set(value.updatedAt, forKey: Self.lastKnownGlobalUpdatedAtKey)
            return true
        } else {
            // App sandbox blocked writing global prefs: persist locally so changes immediately apply in this app
            UserDefaults.standard.set(data, forKey: Self.localPendingKey)
            return false
        }
    }

    public static func popularModelSuggestions(for baseURL: String) -> [OmniTranslateModelInfo] {
        let lower = baseURL.lowercased()
        if lower.contains("generativelanguage.googleapis.com") || lower.contains("gemini") {
            return [
                OmniTranslateModelInfo(id: "gemini-2.5-flash", displayName: "Gemini 2.5 Flash", contextWindow: 1_048_576, supportsVision: true, supportsReasoning: true),
                OmniTranslateModelInfo(id: "gemini-2.5-pro", displayName: "Gemini 2.5 Pro", contextWindow: 1_048_576, supportsVision: true, supportsReasoning: true),
                OmniTranslateModelInfo(id: "gemini-2.0-flash", displayName: "Gemini 2.0 Flash", contextWindow: 1_048_576, supportsVision: true, supportsReasoning: false),
                OmniTranslateModelInfo(id: "gemini-2.0-flash-lite", displayName: "Gemini 2.0 Flash Lite", contextWindow: 1_048_576, supportsVision: true, supportsReasoning: false),
            ]
        }
        if lower.contains("deepseek.com") {
            return [
                OmniTranslateModelInfo(id: "deepseek-chat", displayName: "DeepSeek Chat (V3)", contextWindow: 64_000, supportsVision: false, supportsReasoning: false),
                OmniTranslateModelInfo(id: "deepseek-reasoner", displayName: "DeepSeek Reasoner (R1)", contextWindow: 64_000, supportsVision: false, supportsReasoning: true),
            ]
        }
        if lower.contains("anthropic.com") {
            return [
                OmniTranslateModelInfo(id: "claude-sonnet-4-20250514", displayName: "Claude Sonnet 4", contextWindow: 200_000, supportsVision: true, supportsReasoning: true),
                OmniTranslateModelInfo(id: "claude-3-5-haiku-20241022", displayName: "Claude 3.5 Haiku", contextWindow: 200_000, supportsVision: true, supportsReasoning: false),
            ]
        }
        if lower.contains("groq.com") {
            return [
                OmniTranslateModelInfo(id: "llama-3.3-70b-versatile", displayName: "Llama 3.3 70B", contextWindow: 128_000, supportsVision: false),
                OmniTranslateModelInfo(id: "llama-3.1-8b-instant", displayName: "Llama 3.1 8B Instant", contextWindow: 128_000, supportsVision: false),
                OmniTranslateModelInfo(id: "meta-llama/llama-4-scout-17b-16e-instruct", displayName: "Llama 4 Scout 17B", contextWindow: 128_000, supportsVision: true),
            ]
        }
        if lower.contains("openrouter.ai") {
            return [
                OmniTranslateModelInfo(id: "google/gemini-2.0-flash-001", displayName: "Gemini 2.0 Flash", contextWindow: 1_048_576, supportsVision: true),
                OmniTranslateModelInfo(id: "openai/gpt-4o-mini", displayName: "GPT-4o Mini", contextWindow: 128_000, supportsVision: true),
                OmniTranslateModelInfo(id: "deepseek/deepseek-chat-v3-0324", displayName: "DeepSeek V3", contextWindow: 64_000, supportsVision: false),
                OmniTranslateModelInfo(id: "anthropic/claude-3.5-haiku", displayName: "Claude 3.5 Haiku", contextWindow: 200_000, supportsVision: true),
            ]
        }
        if lower.contains("x.ai") {
            return [
                OmniTranslateModelInfo(id: "grok-3-mini-fast", displayName: "Grok 3 Mini Fast", contextWindow: 128_000, supportsVision: false),
                OmniTranslateModelInfo(id: "grok-2-vision-1212", displayName: "Grok 2 Vision", contextWindow: 32_000, supportsVision: true),
            ]
        }
        return [
            OmniTranslateModelInfo(id: "gpt-4o-mini", displayName: "GPT-4o Mini (Fast)", contextWindow: 128_000, supportsVision: true, supportsReasoning: false),
            OmniTranslateModelInfo(id: "gpt-4.1-mini", displayName: "GPT-4.1 Mini", contextWindow: 1_047_576, supportsVision: true, supportsReasoning: false),
            OmniTranslateModelInfo(id: "gpt-4o", displayName: "GPT-4o", contextWindow: 128_000, supportsVision: true, supportsReasoning: false),
            OmniTranslateModelInfo(id: "gpt-4.1-nano", displayName: "GPT-4.1 Nano", contextWindow: 1_047_576, supportsVision: true, supportsReasoning: false),
            OmniTranslateModelInfo(id: "o4-mini", displayName: "o4-mini", contextWindow: 200_000, supportsVision: true, supportsReasoning: true),
        ]
    }

    private func registerDarwinObserver() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, obs, _, _, _ in
                guard let obs else { return }
                let cfg = Unmanaged<OmniTranslateConfig>.fromOpaque(obs).takeUnretainedValue()
                cfg.reload()
            },
            Self.darwinSettingsChangedName as CFString,
            nil,
            .deliverImmediately
        )
    }

    public static func stripThinkingTags(from raw: String) -> String {
        var result = raw
        let patterns = [
            "<think>[\\s\\S]*?</think>",
            "<reasoning>[\\s\\S]*?</reasoning>",
            "<thought>[\\s\\S]*?</thought>",
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(location: 0, length: result.utf16.count),
                    withTemplate: ""
                )
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Color Hex Helpers

public extension UIColor {
    convenience init?(otHex: String) {
        var clean = otHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#") { clean.removeFirst() }
        guard clean.count == 6 || clean.count == 8, let val = UInt64(clean, radix: 16) else {
            return nil
        }
        if clean.count == 6 {
            let r = CGFloat((val >> 16) & 0xFF) / 255.0
            let g = CGFloat((val >> 8) & 0xFF) / 255.0
            let b = CGFloat(val & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: 1.0)
        } else {
            let r = CGFloat((val >> 24) & 0xFF) / 255.0
            let g = CGFloat((val >> 16) & 0xFF) / 255.0
            let b = CGFloat((val >> 8) & 0xFF) / 255.0
            let a = CGFloat(val & 0xFF) / 255.0
            self.init(red: r, green: g, blue: b, alpha: a)
        }
    }

    var otHexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        if !getRed(&r, green: &g, blue: &b, alpha: &a) {
            var w: CGFloat = 0
            getWhite(&w, alpha: &a)
            r = w; g = w; b = w
        }
        let ri = Int(max(0, min(255, round(r * 255))))
        let gi = Int(max(0, min(255, round(g * 255))))
        let bi = Int(max(0, min(255, round(b * 255))))
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}
