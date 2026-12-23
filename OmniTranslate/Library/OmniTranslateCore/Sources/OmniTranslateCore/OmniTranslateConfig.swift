//
//  OmniTranslateConfig.swift
//  OmniTranslateCore
//

import Combine
import CoreFoundation
import Foundation
import UIKit

public enum OmniTranslateProviderSource: String, Codable, CaseIterable {
    case auto = "auto"             // Custom API if key set -> OmniAI AIGate -> Free Google Translate fallback
    case custom = "custom"         // Direct OpenAI-compatible endpoint
    case aigate = "aigate"         // Shared OmniAI AIGate daemon (127.0.0.1:5540)
    case googleFree = "google_free"// Free Google Translate (no API key required)

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Custom -> OmniAI -> Free)"
        case .custom: return "Custom AI Endpoint"
        case .aigate: return "OmniAI Shared Daemon"
        case .googleFree: return "Google Translate (Free, No Key)"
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
        case .custom: return "Custom Prompt"
        }
    }
}

public enum OmniTranslateOverlayStyle: String, Codable, CaseIterable {
    case seamlessInpaint = "seamless"
    case adaptiveGradient = "adaptive"
    case transparentOutline = "transparent"
    case darkGlass = "dark_glass"

    public var displayName: String {
        switch self {
        case .seamlessInpaint: return "Seamless Blend"
        case .adaptiveGradient: return "Adaptive Tint"
        case .transparentOutline: return "Transparent"
        case .darkGlass: return "Dark HUD"
        }
    }
}

public enum OmniTranslateFontWeight: String, Codable, CaseIterable {
    case regular = "regular"
    case semibold = "semibold"
    case bold = "bold"

    public var displayName: String {
        switch self {
        case .regular: return "Regular"
        case .semibold: return "Semibold"
        case .bold: return "Bold"
        }
    }

    public var uiFontWeight: UIFont.Weight {
        switch self {
        case .regular: return .regular
        case .semibold: return .semibold
        case .bold: return .bold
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
        case .ocr: return "Full-Screen OCR & In-Place"
        case .region: return "Capture Region Translate"
        case .menu: return "Quick Action Menu"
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

public struct OmniTranslateSettings: Codable, Equatable {
    public var enabled: Bool
    public var providerSource: OmniTranslateProviderSource
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var visionModel: String
    public var availableModels: [String]
    public var pathMode: OmniTranslatePathMode
    public var timeoutSeconds: Int

    // AI Parameters
    public var temperature: Double
    public var topP: Double
    public var maxTokens: Int
    public var stripThinkingTags: Bool
    public var contextWindowLines: Int

    // Prompt & Language
    public var promptStyle: OmniTranslatePromptStyle
    public var customPromptTemplate: String
    public var customSystemPrompt: String
    public var defaultTargetLanguage: String
    public var ocrPreferredLanguages: [String]
    public var ignorePhrases: [String]

    // Overlay & Game Blending
    public var defaultOverlayStyle: OmniTranslateOverlayStyle
    public var matchOriginalInkColor: Bool
    public var overlayCornerRadius: Double
    public var overlayFontWeight: OmniTranslateFontWeight
    public var dualLanguageSubtitle: Bool

    // Realtime Performance & Safety
    public var persistentCacheEnabled: Bool
    public var typewriterDebounceEnabled: Bool
    public var madThreshold: Double
    public var autoPauseOnKeyboard: Bool
    public var autoPauseOnBackground: Bool

    // Triggers & Exclusions
    public var tapBubbleAction: OmniTranslateBubbleTapAction
    public var floatingBubbleEnabled: Bool
    public var twoFingerLongPressEnabled: Bool
    public var threeFingerTapEnabled: Bool
    public var statusBarDoubleTapEnabled: Bool
    public var shakeEnabled: Bool
    public var disabledBundleIDs: [String]

    public static let defaultCustomPromptTemplate = """
    You are a real-time game & screen translator.
    Translate each numbered line naturally into {targetLanguage}.
    Keep translations concise so they fit neatly over original UI/dialogue boxes. Preserve proper names, skill names, stats, and symbols.
    {glossary}
    """

    public static let `default` = OmniTranslateSettings(
        enabled: true,
        providerSource: .auto,
        baseURL: "https://api.openai.com/v1",
        apiKey: "",
        model: "gpt-4o-mini",
        visionModel: "",
        availableModels: ["gpt-4o-mini"],
        pathMode: .auto,
        timeoutSeconds: 30,
        temperature: 0.2,
        topP: 0.95,
        maxTokens: 1024,
        stripThinkingTags: true,
        contextWindowLines: 4,
        promptStyle: .conciseGameUI,
        customPromptTemplate: defaultCustomPromptTemplate,
        customSystemPrompt: "",
        defaultTargetLanguage: "Vietnamese",
        ocrPreferredLanguages: ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"],
        ignorePhrases: ["FPS", "ms", "PING"],
        defaultOverlayStyle: .seamlessInpaint,
        matchOriginalInkColor: true,
        overlayCornerRadius: 6.0,
        overlayFontWeight: .semibold,
        dualLanguageSubtitle: false,
        persistentCacheEnabled: true,
        typewriterDebounceEnabled: true,
        madThreshold: 2.6,
        autoPauseOnKeyboard: true,
        autoPauseOnBackground: true,
        tapBubbleAction: .realtime,
        floatingBubbleEnabled: true,
        twoFingerLongPressEnabled: true,
        threeFingerTapEnabled: true,
        statusBarDoubleTapEnabled: false,
        shakeEnabled: false,
        disabledBundleIDs: []
    )

    public init(
        enabled: Bool = true,
        providerSource: OmniTranslateProviderSource = .auto,
        baseURL: String = "https://api.openai.com/v1",
        apiKey: String = "",
        model: String = "gpt-4o-mini",
        visionModel: String = "",
        availableModels: [String] = ["gpt-4o-mini"],
        pathMode: OmniTranslatePathMode = .auto,
        timeoutSeconds: Int = 30,
        temperature: Double = 0.2,
        topP: Double = 0.95,
        maxTokens: Int = 1024,
        stripThinkingTags: Bool = true,
        contextWindowLines: Int = 4,
        promptStyle: OmniTranslatePromptStyle = .conciseGameUI,
        customPromptTemplate: String = OmniTranslateSettings.defaultCustomPromptTemplate,
        customSystemPrompt: String = "",
        defaultTargetLanguage: String = "Vietnamese",
        ocrPreferredLanguages: [String] = ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"],
        ignorePhrases: [String] = ["FPS", "ms", "PING"],
        defaultOverlayStyle: OmniTranslateOverlayStyle = .seamlessInpaint,
        matchOriginalInkColor: Bool = true,
        overlayCornerRadius: Double = 6.0,
        overlayFontWeight: OmniTranslateFontWeight = .semibold,
        dualLanguageSubtitle: Bool = false,
        persistentCacheEnabled: Bool = true,
        typewriterDebounceEnabled: Bool = true,
        madThreshold: Double = 2.6,
        autoPauseOnKeyboard: Bool = true,
        autoPauseOnBackground: Bool = true,
        tapBubbleAction: OmniTranslateBubbleTapAction = .realtime,
        floatingBubbleEnabled: Bool = true,
        twoFingerLongPressEnabled: Bool = true,
        threeFingerTapEnabled: Bool = true,
        statusBarDoubleTapEnabled: Bool = false,
        shakeEnabled: Bool = false,
        disabledBundleIDs: [String] = []
    ) {
        self.enabled = enabled
        self.providerSource = providerSource
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.visionModel = visionModel
        self.availableModels = availableModels
        self.pathMode = pathMode
        self.timeoutSeconds = timeoutSeconds
        self.temperature = temperature
        self.topP = topP
        self.maxTokens = maxTokens
        self.stripThinkingTags = stripThinkingTags
        self.contextWindowLines = contextWindowLines
        self.promptStyle = promptStyle
        self.customPromptTemplate = customPromptTemplate
        self.customSystemPrompt = customSystemPrompt
        self.defaultTargetLanguage = defaultTargetLanguage
        self.ocrPreferredLanguages = ocrPreferredLanguages
        self.ignorePhrases = ignorePhrases
        self.defaultOverlayStyle = defaultOverlayStyle
        self.matchOriginalInkColor = matchOriginalInkColor
        self.overlayCornerRadius = overlayCornerRadius
        self.overlayFontWeight = overlayFontWeight
        self.dualLanguageSubtitle = dualLanguageSubtitle
        self.persistentCacheEnabled = persistentCacheEnabled
        self.typewriterDebounceEnabled = typewriterDebounceEnabled
        self.madThreshold = madThreshold
        self.autoPauseOnKeyboard = autoPauseOnKeyboard
        self.autoPauseOnBackground = autoPauseOnBackground
        self.tapBubbleAction = tapBubbleAction
        self.floatingBubbleEnabled = floatingBubbleEnabled
        self.twoFingerLongPressEnabled = twoFingerLongPressEnabled
        self.threeFingerTapEnabled = threeFingerTapEnabled
        self.statusBarDoubleTapEnabled = statusBarDoubleTapEnabled
        self.shakeEnabled = shakeEnabled
        self.disabledBundleIDs = disabledBundleIDs
    }

    enum CodingKeys: String, CodingKey {
        case enabled, providerSource, baseURL, apiKey, model, visionModel, availableModels, pathMode, timeoutSeconds
        case temperature, topP, maxTokens, stripThinkingTags, contextWindowLines
        case promptStyle, customPromptTemplate, customSystemPrompt, defaultTargetLanguage, ocrPreferredLanguages, ignorePhrases
        case defaultOverlayStyle, matchOriginalInkColor, overlayCornerRadius, overlayFontWeight, dualLanguageSubtitle
        case persistentCacheEnabled, typewriterDebounceEnabled, madThreshold, autoPauseOnKeyboard, autoPauseOnBackground
        case tapBubbleAction, floatingBubbleEnabled, twoFingerLongPressEnabled, threeFingerTapEnabled
        case statusBarDoubleTapEnabled, shakeEnabled, disabledBundleIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        providerSource = try c.decodeIfPresent(OmniTranslateProviderSource.self, forKey: .providerSource) ?? .auto
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? "https://api.openai.com/v1"
        apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? "gpt-4o-mini"
        visionModel = try c.decodeIfPresent(String.self, forKey: .visionModel) ?? ""
        availableModels = try c.decodeIfPresent([String].self, forKey: .availableModels) ?? [model]
        pathMode = try c.decodeIfPresent(OmniTranslatePathMode.self, forKey: .pathMode) ?? .auto
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 30

        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.2
        topP = try c.decodeIfPresent(Double.self, forKey: .topP) ?? 0.95
        maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 1024
        stripThinkingTags = try c.decodeIfPresent(Bool.self, forKey: .stripThinkingTags) ?? true
        contextWindowLines = try c.decodeIfPresent(Int.self, forKey: .contextWindowLines) ?? 4

        promptStyle = try c.decodeIfPresent(OmniTranslatePromptStyle.self, forKey: .promptStyle) ?? .conciseGameUI
        customPromptTemplate = try c.decodeIfPresent(String.self, forKey: .customPromptTemplate) ?? Self.defaultCustomPromptTemplate
        customSystemPrompt = try c.decodeIfPresent(String.self, forKey: .customSystemPrompt) ?? ""
        defaultTargetLanguage = try c.decodeIfPresent(String.self, forKey: .defaultTargetLanguage) ?? "Vietnamese"
        ocrPreferredLanguages = try c.decodeIfPresent([String].self, forKey: .ocrPreferredLanguages)
            ?? ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"]
        ignorePhrases = try c.decodeIfPresent([String].self, forKey: .ignorePhrases) ?? ["FPS", "ms", "PING"]

        defaultOverlayStyle = try c.decodeIfPresent(OmniTranslateOverlayStyle.self, forKey: .defaultOverlayStyle) ?? .seamlessInpaint
        matchOriginalInkColor = try c.decodeIfPresent(Bool.self, forKey: .matchOriginalInkColor) ?? true
        overlayCornerRadius = try c.decodeIfPresent(Double.self, forKey: .overlayCornerRadius) ?? 6.0
        overlayFontWeight = try c.decodeIfPresent(OmniTranslateFontWeight.self, forKey: .overlayFontWeight) ?? .semibold
        dualLanguageSubtitle = try c.decodeIfPresent(Bool.self, forKey: .dualLanguageSubtitle) ?? false

        persistentCacheEnabled = try c.decodeIfPresent(Bool.self, forKey: .persistentCacheEnabled) ?? true
        typewriterDebounceEnabled = try c.decodeIfPresent(Bool.self, forKey: .typewriterDebounceEnabled) ?? true
        madThreshold = try c.decodeIfPresent(Double.self, forKey: .madThreshold) ?? 2.6
        autoPauseOnKeyboard = try c.decodeIfPresent(Bool.self, forKey: .autoPauseOnKeyboard) ?? true
        autoPauseOnBackground = try c.decodeIfPresent(Bool.self, forKey: .autoPauseOnBackground) ?? true

        tapBubbleAction = try c.decodeIfPresent(OmniTranslateBubbleTapAction.self, forKey: .tapBubbleAction) ?? .realtime
        floatingBubbleEnabled = try c.decodeIfPresent(Bool.self, forKey: .floatingBubbleEnabled) ?? true
        twoFingerLongPressEnabled = try c.decodeIfPresent(Bool.self, forKey: .twoFingerLongPressEnabled) ?? true
        threeFingerTapEnabled = try c.decodeIfPresent(Bool.self, forKey: .threeFingerTapEnabled) ?? true
        statusBarDoubleTapEnabled = try c.decodeIfPresent(Bool.self, forKey: .statusBarDoubleTapEnabled) ?? false
        shakeEnabled = try c.decodeIfPresent(Bool.self, forKey: .shakeEnabled) ?? false
        disabledBundleIDs = try c.decodeIfPresent([String].self, forKey: .disabledBundleIDs) ?? []
    }
}

public final class OmniTranslateConfig: ObservableObject {
    public static let shared = OmniTranslateConfig()

    public static let domain = "wiki.qaq.omnitranslate"
    public static let settingsPayloadKey = "OmniTranslateSettingsJSON"
    public static let cacheClearEpochKey = "OmniTranslateCacheClearEpoch"
    public static let darwinNotifyName = "wiki.qaq.omnitranslate.configChanged"
    public static let settingsDidUpdateNotification = Notification.Name("OmniTranslateSettingsDidUpdate")

    @Published public private(set) var settings: OmniTranslateSettings

    private init() {
        settings = Self.loadFromPreferences()

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let instance = Unmanaged<OmniTranslateConfig>.fromOpaque(observer).takeUnretainedValue()
                DispatchQueue.main.async {
                    instance.reload()
                }
            },
            Self.darwinNotifyName as CFString,
            nil,
            .deliverImmediately
        )
    }

    public var isEnabledForCurrentApp: Bool {
        guard settings.enabled else { return false }
        guard let bid = Bundle.main.bundleIdentifier, !bid.isEmpty else { return true }
        return !settings.disabledBundleIDs.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(bid) == .orderedSame
        }
    }

    public var cacheClearEpoch: Int {
        CFPreferencesAppSynchronize(Self.domain as CFString)
        return (CFPreferencesCopyAppValue(Self.cacheClearEpochKey as CFString, Self.domain as CFString) as? NSNumber)?.intValue ?? 0
    }

    public func bumpCacheClearEpoch() {
        let next = cacheClearEpoch + 1
        CFPreferencesSetAppValue(Self.cacheClearEpochKey as CFString, NSNumber(value: next), Self.domain as CFString)
        CFPreferencesAppSynchronize(Self.domain as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(Self.darwinNotifyName as CFString),
            nil,
            nil,
            true
        )
    }

    public func reload() {
        let latest = Self.loadFromPreferences()
        if latest != settings {
            settings = latest
            NotificationCenter.default.post(name: Self.settingsDidUpdateNotification, object: nil)
        }
    }

    public func save(_ updated: OmniTranslateSettings) {
        settings = updated
        if let data = try? JSONEncoder().encode(updated),
           let jsonString = String(data: data, encoding: .utf8)
        {
            CFPreferencesSetAppValue(
                Self.settingsPayloadKey as CFString,
                jsonString as CFString,
                Self.domain as CFString
            )
            CFPreferencesAppSynchronize(Self.domain as CFString)
        }
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName(Self.darwinNotifyName as CFString),
            nil,
            nil,
            true
        )
        NotificationCenter.default.post(name: Self.settingsDidUpdateNotification, object: nil)
    }

    public func update(_ mutate: (inout OmniTranslateSettings) -> Void) {
        var next = settings
        mutate(&next)
        save(next)
    }

    public func toggleCurrentAppDisabled() -> Bool {
        guard let bid = Bundle.main.bundleIdentifier, !bid.isEmpty else { return false }
        var isNowDisabled = false
        update { s in
            if let idx = s.disabledBundleIDs.firstIndex(where: { $0.caseInsensitiveCompare(bid) == .orderedSame }) {
                s.disabledBundleIDs.remove(at: idx)
                isNowDisabled = false
            } else {
                s.disabledBundleIDs.append(bid)
                isNowDisabled = true
            }
        }
        return isNowDisabled
    }

    private static func loadFromPreferences() -> OmniTranslateSettings {
        CFPreferencesAppSynchronize(domain as CFString)
        if let raw = CFPreferencesCopyAppValue(settingsPayloadKey as CFString, domain as CFString) as? String,
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode(OmniTranslateSettings.self, from: data)
        {
            return decoded
        }
        return .default
    }

    public static func stripThinkingTags(from raw: String) -> String {
        var text = raw
        if let regex = try? NSRegularExpression(pattern: "(?is)<think>.*?</think>", options: []) {
            let range = NSRange(location: 0, length: text.utf16.count)
            text = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
        }
        if let openRange = text.range(of: "<think>", options: [.caseInsensitive]) {
            text = String(text[..<openRange.lowerBound])
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
