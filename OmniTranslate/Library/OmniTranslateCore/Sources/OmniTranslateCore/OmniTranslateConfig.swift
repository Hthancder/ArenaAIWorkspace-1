//
//  OmniTranslateConfig.swift
//  OmniTranslateCore
//

import CoreFoundation
import Foundation
import UIKit

public enum OmniTranslateProviderSource: String, Codable, CaseIterable {
    case auto = "auto"         // Prefer Custom API if apiKey/url set, else OmniAI AIGate (127.0.0.1:5540)
    case custom = "custom"     // Direct OpenAI-compatible endpoint configured in OmniTranslate Prefs
    case aigate = "aigate"     // Borrow active endpoint from OmniAI (AIGate daemon on 127.0.0.1:5540)

    public var displayName: String {
        switch self {
        case .auto: return "Auto (Custom -> OmniAI Fallback)"
        case .custom: return "Custom API Endpoint"
        case .aigate: return "OmniAI Shared Daemon (AIGate)"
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
    public var availableModels: [String]
    public var pathMode: OmniTranslatePathMode
    public var timeoutSeconds: Int
    public var customSystemPrompt: String

    public var defaultTargetLanguage: String
    public var ocrPreferredLanguages: [String]

    public var tapBubbleAction: OmniTranslateBubbleTapAction
    public var floatingBubbleEnabled: Bool
    public var twoFingerLongPressEnabled: Bool
    public var threeFingerTapEnabled: Bool
    public var statusBarDoubleTapEnabled: Bool
    public var shakeEnabled: Bool
    public var disabledBundleIDs: [String]

    public static let `default` = OmniTranslateSettings(
        enabled: true,
        providerSource: .auto,
        baseURL: "https://api.openai.com/v1",
        apiKey: "",
        model: "gpt-4o-mini",
        availableModels: ["gpt-4o-mini"],
        pathMode: .auto,
        timeoutSeconds: 30,
        customSystemPrompt: "",
        defaultTargetLanguage: "Vietnamese",
        ocrPreferredLanguages: ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"],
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
        availableModels: [String] = ["gpt-4o-mini"],
        pathMode: OmniTranslatePathMode = .auto,
        timeoutSeconds: Int = 30,
        customSystemPrompt: String = "",
        defaultTargetLanguage: String = "Vietnamese",
        ocrPreferredLanguages: [String] = ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"],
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
        self.availableModels = availableModels
        self.pathMode = pathMode
        self.timeoutSeconds = timeoutSeconds
        self.customSystemPrompt = customSystemPrompt
        self.defaultTargetLanguage = defaultTargetLanguage
        self.ocrPreferredLanguages = ocrPreferredLanguages
        self.tapBubbleAction = tapBubbleAction
        self.floatingBubbleEnabled = floatingBubbleEnabled
        self.twoFingerLongPressEnabled = twoFingerLongPressEnabled
        self.threeFingerTapEnabled = threeFingerTapEnabled
        self.statusBarDoubleTapEnabled = statusBarDoubleTapEnabled
        self.shakeEnabled = shakeEnabled
        self.disabledBundleIDs = disabledBundleIDs
    }

    enum CodingKeys: String, CodingKey {
        case enabled, providerSource, baseURL, apiKey, model, availableModels, pathMode, timeoutSeconds
        case customSystemPrompt, defaultTargetLanguage, ocrPreferredLanguages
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
        availableModels = try c.decodeIfPresent([String].self, forKey: .availableModels) ?? [model]
        pathMode = try c.decodeIfPresent(OmniTranslatePathMode.self, forKey: .pathMode) ?? .auto
        timeoutSeconds = try c.decodeIfPresent(Int.self, forKey: .timeoutSeconds) ?? 30
        customSystemPrompt = try c.decodeIfPresent(String.self, forKey: .customSystemPrompt) ?? ""
        defaultTargetLanguage = try c.decodeIfPresent(String.self, forKey: .defaultTargetLanguage) ?? "Vietnamese"
        ocrPreferredLanguages = try c.decodeIfPresent([String].self, forKey: .ocrPreferredLanguages)
            ?? ["en-US", "zh-Hans", "ja-JP", "ko-KR", "vi-VN"]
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
