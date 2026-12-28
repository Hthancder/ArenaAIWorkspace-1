//
//  OmniTranslateClient.swift
//  OmniTranslateCore
//

import CommonCrypto
import Foundation
import UIKit

public struct VisionScreenDetection {
    public let normalizedRect: CGRect // 0..1 in window coordinates
    public let originalText: String
    public let translatedText: String
}

public struct CloudOCRLine {
    public let text: String
    public let rectInWindow: CGRect
    public let confidence: Float

    public init(text: String, rectInWindow: CGRect, confidence: Float = 0.95) {
        self.text = text
        self.rectInWindow = rectInWindow
        self.confidence = confidence
    }
}

public enum OmniTranslateClient {
    public struct ResolvedEndpoint {
        public let engine: OmniTranslateEngineKind
        public let chatURL: URL?
        public let modelsURL: URL?
        public let apiKey: String
        public let model: String
        public let visionModel: String
        public let fallbackModels: [String]
        public let extraHeader: String
        public let timeoutSeconds: TimeInterval
        public let isAIGate: Bool
    }

    // Cached Microsoft Edge free translator JWT, Baidu OCR token & AIGate availability probe
    private static var cachedEdgeToken: String?
    private static var cachedEdgeTokenExpiresAt: Date = .distantPast
    private static var cachedBaiduToken: (apiKey: String, token: String, expiresAt: Date)?
    private static var cachedAIGateProbe: (ok: Bool, expiresAt: Date)?
    private static let tokenLock = NSLock()

    // Ephemeral HTTP session: avoids disk URLCache/cookie I/O while keeping HTTP/2 connection pooling active
    private static let apiSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForResource = 120
        return URLSession(configuration: cfg)
    }()

    // MARK: - Endpoint Resolution

    public static func resolveEndpoint(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        overrideProfile: OmniTranslateProviderProfile? = nil,
        overrideEngine: OmniTranslateEngineKind? = nil,
        completion: @escaping (Result<ResolvedEndpoint, Error>) -> Void
    ) {
        let engine = overrideEngine ?? settings.engineKind
        let prof = overrideProfile ?? settings.activeProfile

        let rawKey = (prof?.apiKey ?? settings.apiKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let customKey: String = {
            if rawKey.lowercased().hasPrefix("bearer ") {
                return String(rawKey.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return rawKey
        }()
        let customBase = (prof?.baseURL ?? settings.baseURL).trimmingCharacters(in: .whitespacesAndNewlines)
        let customModel = (prof?.model ?? settings.model).trimmingCharacters(in: .whitespacesAndNewlines)
        let customVision = (prof?.visionModel ?? settings.visionModel).trimmingCharacters(in: .whitespacesAndNewlines)
        let customFallbacks = (overrideProfile != nil ? overrideProfile?.fallbackModels : nil) ?? prof?.fallbackModels ?? settings.fallbackModels
        let extraHeader = (prof?.organizationOrExtraHeader ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pathMode = prof?.pathMode ?? settings.pathMode

        let effectiveModel = customModel.isEmpty ? "gpt-4o-mini" : customModel
        let effectiveVision = customVision.isEmpty ? effectiveModel : customVision
        let timeout = TimeInterval(max(5, min(180, settings.timeoutSeconds)))

        switch engine {
        case .googleFree, .googleWeb, .microsoftBing, .deepl, .yandex, .youdao, .tencent, .offlinePack:
            completion(.success(ResolvedEndpoint(
                engine: engine,
                chatURL: nil,
                modelsURL: nil,
                apiKey: "",
                model: engine.shortName,
                visionModel: engine.shortName,
                fallbackModels: [],
                extraHeader: "",
                timeoutSeconds: timeout,
                isAIGate: false
            )))

        case .customAIProfile:
            guard !customBase.isEmpty else {
                completion(.failure(makeError("Base URL is empty. Configure an AI Profile in Settings -> OmniTranslate.")))
                return
            }
            guard let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: pathMode) else {
                completion(.failure(makeError("Invalid Base URL: \(customBase)")))
                return
            }
            completion(.success(ResolvedEndpoint(
                engine: .customAIProfile,
                chatURL: chatURL,
                modelsURL: buildEndpointURL(base: customBase, suffix: "models", mode: pathMode),
                apiKey: customKey,
                model: effectiveModel,
                visionModel: effectiveVision,
                fallbackModels: customFallbacks,
                extraHeader: extraHeader,
                timeoutSeconds: timeout,
                isAIGate: false
            )))

        case .aigate:
            checkAIGateEndpoint(timeout: timeout) { ok in
                if ok, let url = URL(string: "http://127.0.0.1:5540/v1/chat/completions") {
                    completion(.success(ResolvedEndpoint(
                        engine: .aigate,
                        chatURL: url,
                        modelsURL: URL(string: "http://127.0.0.1:5540/v1/models"),
                        apiKey: "user_activated_token",
                        model: "user_activated_model",
                        visionModel: "user_activated_model",
                        fallbackModels: [],
                        extraHeader: "",
                        timeoutSeconds: timeout,
                        isAIGate: true
                    )))
                } else {
                    completion(.failure(makeError("OmniAI (AIGate) daemon not found on port 5540.")))
                }
            }

        case .auto:
            let isLocalNoKey = customBase.contains("127.0.0.1") || customBase.contains("localhost") || customBase.contains(":11434") || customBase.contains(":1234")
            if !OfflineTranslationManager.shared.isNetworkAvailable && !isLocalNoKey {
                completion(.success(ResolvedEndpoint(
                    engine: .offlinePack,
                    chatURL: nil,
                    modelsURL: nil,
                    apiKey: "",
                    model: "offline-pack",
                    visionModel: "offline-pack",
                    fallbackModels: [],
                    extraHeader: "",
                    timeoutSeconds: timeout,
                    isAIGate: false
                )))
                return
            }
            if (!customKey.isEmpty || isLocalNoKey),
               !customBase.isEmpty,
               let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: pathMode)
            {
                completion(.success(ResolvedEndpoint(
                    engine: .customAIProfile,
                    chatURL: chatURL,
                    modelsURL: buildEndpointURL(base: customBase, suffix: "models", mode: pathMode),
                    apiKey: customKey,
                    model: effectiveModel,
                    visionModel: effectiveVision,
                    fallbackModels: customFallbacks,
                    extraHeader: extraHeader,
                    timeoutSeconds: timeout,
                    isAIGate: false
                )))
                return
            }

            checkAIGateEndpoint(timeout: timeout) { ok in
                if ok, let url = URL(string: "http://127.0.0.1:5540/v1/chat/completions") {
                    completion(.success(ResolvedEndpoint(
                        engine: .aigate,
                        chatURL: url,
                        modelsURL: URL(string: "http://127.0.0.1:5540/v1/models"),
                        apiKey: "user_activated_token",
                        model: "user_activated_model",
                        visionModel: "user_activated_model",
                        fallbackModels: [],
                        extraHeader: "",
                        timeoutSeconds: timeout,
                        isAIGate: true
                    )))
                } else {
                    completion(.success(ResolvedEndpoint(
                        engine: .googleFree,
                        chatURL: nil,
                        modelsURL: nil,
                        apiKey: "",
                        model: "google-translate-free",
                        visionModel: "google-translate-free",
                        fallbackModels: [],
                        extraHeader: "",
                        timeoutSeconds: timeout,
                        isAIGate: false
                    )))
                }
            }
        }
    }

    // MARK: - Prompt & Glossary Builder

    public static func buildGameSystemPrompt(
        targetLanguage: String,
        glossary: String,
        recentHistory: [(original: String, translated: String)] = [],
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        numberedBatch: Bool = true
    ) -> String {
        let lang = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Vietnamese"
            : targetLanguage

        var combinedTerms: [String] = []
        for entry in settings.globalGlossary where entry.enabled {
            let line = entry.formattedPromptLine
            if !line.isEmpty { combinedTerms.append(line) }
        }
        let runtimeGlossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        if !runtimeGlossary.isEmpty {
            combinedTerms.append(runtimeGlossary)
        }
        let glossaryBlock = combinedTerms.isEmpty
            ? ""
            : "Glossary / Dictionary (follow these exact translations and terms):\n" + combinedTerms.joined(separator: "\n")

        let coreInstruction: String
        switch settings.promptStyle {
        case .conciseGameUI:
            coreInstruction = """
            You are a fast, accurate real-time game & UI translator.
            Translate each line into natural, concise \(lang) so it fits cleanly over game HUD labels, buttons, menus, and dialogue boxes.
            Preserve proper names, numbers, skill names, stats, and symbols. If a line is already in \(lang), keep it unchanged.
            \(glossaryBlock)
            """
        case .naturalRPG:
            coreInstruction = """
            You are a literary RPG & visual novel localizer.
            Translate each line into expressive, natural \(lang) matching character tone and narrative flow. Keep pronouns consistent across dialogue.
            Preserve skill names, stats, and formatting tags. If already in \(lang), keep it unchanged.
            \(glossaryBlock)
            """
        case .mangaComic:
            coreInstruction = """
            You are a manga & comic translator.
            Translate each speech bubble into natural, punchy \(lang) preserving emotion, sound effects context, and casual/polite nuances.
            Keep translations compact so they fit cleanly inside speech bubbles.
            \(glossaryBlock)
            """
        case .literalLearning:
            coreInstruction = """
            Translate accurately and faithfully into \(lang), preserving original phrasing and terminology without omitting nuance.
            \(glossaryBlock)
            """
        case .custom:
            let tpl = settings.customPromptTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if tpl.isEmpty {
                coreInstruction = "Translate into natural \(lang).\n\(glossaryBlock)"
            } else {
                coreInstruction = tpl
                    .replacingOccurrences(of: "{targetLanguage}", with: lang)
                    .replacingOccurrences(of: "{glossary}", with: glossaryBlock)
            }
        }

        var parts = [coreInstruction.trimmingCharacters(in: .whitespacesAndNewlines)]

        let maxHist = max(0, min(10, settings.contextWindowLines))
        if maxHist > 0 && !recentHistory.isEmpty {
            let slice = recentHistory.suffix(maxHist)
            let histText = slice.map { "- \"\($0.original)\" -> \"\($0.translated)\"" }.joined(separator: "\n")
            parts.append("Recent dialogue context (for pronoun & tone continuity, DO NOT re-output these):\n\(histText)")
        }

        let extraSys = settings.customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !extraSys.isEmpty {
            parts.append("Additional user instructions:\n\(extraSys)")
        }

        if numberedBatch {
            parts.append("""
            CRITICAL OUTPUT FORMAT:
            Return ONLY the translated lines using the EXACT same [1], [2], ... numbering on separate lines, with no extra commentary.
            """)
        }

        return parts.joined(separator: "\n\n")
    }

    // MARK: - Chat / Translate Completion (with Automatic Fallback Engine)

    public static func chatCompletion(
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data? = nil,
        targetLanguageForFreeFallback: String? = nil,
        temperature: Double? = nil,
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        overrideProfile: OmniTranslateProviderProfile? = nil,
        overrideEngine: OmniTranslateEngineKind? = nil,
        allowFallback: Bool = true,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        resolveEndpoint(settings: settings, overrideProfile: overrideProfile, overrideEngine: overrideEngine) { resolved in
            switch resolved {
            case let .failure(err):
                if allowFallback, imageJPEGData == nil, let fb = settings.fallbackEngine.asEngineKind {
                    let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                    executeNonAIEngine(fb, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                } else {
                    completion(.failure(err))
                }

            case let .success(ep):
                switch ep.engine {
                case .googleFree, .googleWeb, .microsoftBing, .deepl, .yandex, .youdao, .tencent, .offlinePack:
                    if imageJPEGData != nil {
                        completion(.failure(makeError("\(ep.engine.shortName) does not support Vision image input. Switch to an AI Profile with Vision support.")))
                        return
                    }
                    let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                    executeNonAIEngine(ep.engine, userPrompt: userPrompt, targetLanguage: lang, settings: settings) { res in
                        if case .failure = res, allowFallback {
                            if let fb = settings.fallbackEngine.asEngineKind, fb != ep.engine {
                                executeNonAIEngine(fb, userPrompt: userPrompt, targetLanguage: lang, settings: settings) { fbRes in
                                    if case .failure = fbRes,
                                       ep.engine != .offlinePack,
                                       fb != .offlinePack,
                                       OfflineTranslationManager.shared.hasPack(forTargetLanguage: lang)
                                    {
                                        executeNonAIEngine(.offlinePack, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                    } else {
                                        completion(fbRes)
                                    }
                                }
                                return
                            }
                            if ep.engine != .offlinePack && OfflineTranslationManager.shared.hasPack(forTargetLanguage: lang) {
                                executeNonAIEngine(.offlinePack, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                return
                            }
                        }
                        completion(res)
                    }

                case .customAIProfile, .aigate, .auto:
                    guard let chatURL = ep.chatURL else {
                        completion(.failure(makeError("Missing chat completion URL.")))
                        return
                    }
                    let primaryModel = imageJPEGData != nil ? ep.visionModel : ep.model
                    var modelChain: [String] = [primaryModel]
                    if allowFallback {
                        for m in ep.fallbackModels {
                            let trimmed = m.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty, !modelChain.contains(trimmed) {
                                modelChain.append(trimmed)
                            }
                        }
                    }

                    executeOpenAICompatModelChain(
                        ep: ep,
                        chatURL: chatURL,
                        models: modelChain,
                        systemPrompt: systemPrompt,
                        userPrompt: userPrompt,
                        imageJPEGData: imageJPEGData,
                        temperature: temperature,
                        settings: settings
                    ) { res in
                        switch res {
                        case .success(let output):
                            if imageJPEGData == nil, let lang = targetLanguageForFreeFallback, !lang.isEmpty {
                                Self.harvestOfflineMemory(userPrompt: userPrompt, translatedOutput: output, targetLanguage: lang)
                            }
                            completion(res)
                        case let .failure(primaryErr):
                            // Try secondary AI Profile if configured
                            if allowFallback, overrideProfile == nil, let fbProfile = settings.fallbackProfile {
                                resolveEndpoint(settings: settings, overrideProfile: fbProfile, overrideEngine: .customAIProfile) { fbRes in
                                    if case let .success(fbEp) = fbRes, let fbChatURL = fbEp.chatURL {
                                        let fbPrimary = imageJPEGData != nil ? fbEp.visionModel : fbEp.model
                                        var fbChain = [fbPrimary]
                                        for m in fbEp.fallbackModels {
                                            let trimmed = m.trimmingCharacters(in: .whitespacesAndNewlines)
                                            if !trimmed.isEmpty, !fbChain.contains(trimmed) {
                                                fbChain.append(trimmed)
                                            }
                                        }
                                        executeOpenAICompatModelChain(
                                            ep: fbEp,
                                            chatURL: fbChatURL,
                                            models: fbChain,
                                            systemPrompt: systemPrompt,
                                            userPrompt: userPrompt,
                                            imageJPEGData: imageJPEGData,
                                            temperature: temperature,
                                            settings: settings
                                        ) { fbAIResult in
                                            if case .success = fbAIResult {
                                                completion(fbAIResult)
                                            } else if imageJPEGData == nil, let fbNonAI = settings.fallbackEngine.asEngineKind {
                                                let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                                                executeNonAIEngine(fbNonAI, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                            } else {
                                                completion(fbAIResult)
                                            }
                                        }
                                    } else if imageJPEGData == nil, let fbNonAI = settings.fallbackEngine.asEngineKind {
                                        let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                                        executeNonAIEngine(fbNonAI, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                    } else {
                                        completion(.failure(primaryErr))
                                    }
                                }
                                return
                            }

                            if allowFallback, imageJPEGData == nil {
                                let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                                if let fb = settings.fallbackEngine.asEngineKind {
                                    executeNonAIEngine(fb, userPrompt: userPrompt, targetLanguage: lang, settings: settings) { fbRes in
                                        if case .failure = fbRes,
                                           fb != .offlinePack,
                                           OfflineTranslationManager.shared.hasPack(forTargetLanguage: lang)
                                        {
                                            executeNonAIEngine(.offlinePack, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                        } else {
                                            completion(fbRes)
                                        }
                                    }
                                    return
                                }
                                if OfflineTranslationManager.shared.hasPack(forTargetLanguage: lang) {
                                    executeNonAIEngine(.offlinePack, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                                    return
                                }
                            }
                            completion(.failure(primaryErr))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Direct Vision AI Screen Reader & Translator (Replaces Apple Vision OCR)

    public static func visionTranslateScreen(
        imageJPEGData: Data,
        targetLanguage: String,
        glossary: String,
        recentHistory: [(original: String, translated: String)] = [],
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        completion: @escaping (Result<[VisionScreenDetection], Error>) -> Void
    ) {
        let lang = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Vietnamese" : targetLanguage
        let basePrompt = buildGameSystemPrompt(
            targetLanguage: lang,
            glossary: glossary,
            recentHistory: recentHistory,
            settings: settings,
            numberedBatch: false
        )

        let visionSystem = """
        \(basePrompt)

        DIRECT VISION OCR + TRANSLATION TASK:
        Read all meaningful foreign UI text, dialogue, signs, or speech bubbles in the attached screen image and translate them into \(lang).
        Ignore tiny decorative icons, watermarks, or pure HUD numbers if irrelevant.
        Return ONLY a valid JSON array where each element has:
        {"box":[ymin,xmin,ymax,xmax],"orig":"source text","trans":"translated text"}
        Coordinates in "box" MUST be integers from 0 to 1000 relative to the image height/width.
        Do not wrap in explanations. Return [] if no readable foreign text exists.
        """

        chatCompletion(
            systemPrompt: visionSystem,
            userPrompt: "Detect and translate all visible foreign text into \(lang) as JSON.",
            imageJPEGData: imageJPEGData,
            targetLanguageForFreeFallback: lang,
            settings: settings,
            allowFallback: true
        ) { result in
            switch result {
            case let .failure(err):
                completion(.failure(err))
            case let .success(raw):
                let stripped = Self.stripVisionJSONWrappers(raw)
                let parsed = parseVisionDetectionsJSON(stripped)
                if !parsed.isEmpty {
                    completion(.success(parsed))
                } else {
                    if stripped == "[]" || stripped.isEmpty {
                        completion(.success([]))
                    } else {
                        // Graceful fallback if the vision model replied plain text instead of JSON boxes
                        let fallback = VisionScreenDetection(
                            normalizedRect: CGRect(x: 0.08, y: 0.72, width: 0.84, height: 0.18),
                            originalText: "(Vision AI)",
                            translatedText: stripped
                        )
                        completion(.success([fallback]))
                    }
                }
            }
        }
    }

    private static func stripVisionJSONWrappers(_ raw: String) -> String {
        var text = OmniTranslateConfig.stripThinkingTags(from: raw)
        if text.hasPrefix("```") {
            if let nl = text.firstIndex(of: "\n") {
                text = String(text[text.index(after: nl)...])
            }
            if text.hasSuffix("```") {
                text = String(text.dropLast(3))
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseVisionDetectionsJSON(_ raw: String) -> [VisionScreenDetection] {
        var text = stripVisionJSONWrappers(raw)
        if let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start <= end {
            text = String(text[start ... end])
        }
        guard let data = text.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
        else { return [] }

        var out: [VisionScreenDetection] = []
        for item in arr {
            guard let trans = (item["trans"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trans.isEmpty
            else { continue }
            let orig = ((item["orig"] as? String) ?? trans).trimmingCharacters(in: .whitespacesAndNewlines)
            if let box = item["box"] as? [Any], box.count == 4 {
                let nums = box.compactMap { v -> Double? in
                    if let d = v as? Double { return d }
                    if let i = v as? Int { return Double(i) }
                    if let n = v as? NSNumber { return n.doubleValue }
                    return nil
                }
                if nums.count == 4 {
                    let scale = nums.max() ?? 0 > 1.5 ? 1000.0 : 1.0
                    let ymin = max(0, min(1, nums[0] / scale))
                    let xmin = max(0, min(1, nums[1] / scale))
                    let ymax = max(ymin + 0.015, min(1, nums[2] / scale))
                    let xmax = max(xmin + 0.02, min(1, nums[3] / scale))
                    out.append(VisionScreenDetection(
                        normalizedRect: CGRect(x: xmin, y: ymin, width: xmax - xmin, height: ymax - ymin),
                        originalText: orig,
                        translatedText: trans
                    ))
                    continue
                }
            }
            out.append(VisionScreenDetection(
                normalizedRect: CGRect(x: 0.08, y: 0.72, width: 0.84, height: 0.18),
                originalText: orig,
                translatedText: trans
            ))
        }
        return out
    }

    // MARK: - OpenAI-Compatible Execution (Model Chain + HTTP 400 Auto-Recovery)

    private static func executeOpenAICompatModelChain(
        ep: ResolvedEndpoint,
        chatURL: URL,
        models: [String],
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data?,
        temperature: Double?,
        settings: OmniTranslateSettings,
        index: Int = 0,
        lastError: Error? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        guard index < models.count else {
            completion(.failure(lastError ?? makeError("All AI models failed.")))
            return
        }
        let candidateModel = models[index]
        executeOpenAICompatChat(
            ep: ep,
            chatURL: chatURL,
            modelName: candidateModel,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            imageJPEGData: imageJPEGData,
            temperature: temperature,
            settings: settings,
            useMinimalPayload: false,
            mergeSystemIntoUser: false
        ) { res in
            switch res {
            case .success:
                completion(res)
            case let .failure(err):
                if index + 1 < models.count {
                    executeOpenAICompatModelChain(
                        ep: ep,
                        chatURL: chatURL,
                        models: models,
                        systemPrompt: systemPrompt,
                        userPrompt: userPrompt,
                        imageJPEGData: imageJPEGData,
                        temperature: temperature,
                        settings: settings,
                        index: index + 1,
                        lastError: err,
                        completion: completion
                    )
                } else {
                    completion(.failure(err))
                }
            }
        }
    }

    private static func isReasoningStyleModel(_ modelName: String) -> Bool {
        let lower = modelName.lowercased()
        let base = lower.split(separator: "/").last.map(String.init) ?? lower
        return base.hasPrefix("o1") || base.hasPrefix("o3") || base.hasPrefix("o4") || base.hasPrefix("gpt-5") || base.contains("deepseek-reasoner")
    }

    private static func executeOpenAICompatChat(
        ep: ResolvedEndpoint,
        chatURL: URL,
        modelName: String? = nil,
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data?,
        temperature: Double?,
        settings: OmniTranslateSettings,
        useMinimalPayload: Bool = false,
        mergeSystemIntoUser: Bool = false,
        retryCount: Int = 0,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let activeModel = (modelName ?? (imageJPEGData != nil ? ep.visionModel : ep.model))
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let effectiveUserText: String = {
            if mergeSystemIntoUser && !systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "\(systemPrompt)\n\n\(userPrompt)"
            }
            return userPrompt
        }()

        var userMessage: [String: Any]
        if let imageJPEGData {
            let b64 = imageJPEGData.base64EncodedString()
            userMessage = [
                "role": "user",
                "content": [
                    ["type": "text", "text": effectiveUserText],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]],
                ],
            ]
        } else {
            userMessage = [
                "role": "user",
                "content": effectiveUserText,
            ]
        }

        let messages: [[String: Any]]
        if mergeSystemIntoUser || systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            messages = [userMessage]
        } else {
            messages = [
                ["role": "system", "content": systemPrompt],
                userMessage,
            ]
        }

        var payload: [String: Any] = [
            "model": activeModel.isEmpty ? "gpt-4o-mini" : activeModel,
            "messages": messages,
            "stream": false,
        ]

        if !useMinimalPayload {
            let isReasoning = isReasoningStyleModel(activeModel)
            if !isReasoning {
                let temp = temperature ?? settings.temperature
                payload["temperature"] = max(0.0, min(2.0, temp))
                if settings.topP > 0.0 && settings.topP < 0.999 {
                    payload["top_p"] = settings.topP
                }
                if abs(settings.frequencyPenalty) > 0.001 {
                    payload["frequency_penalty"] = settings.frequencyPenalty
                }
                if abs(settings.presencePenalty) > 0.001 {
                    payload["presence_penalty"] = settings.presencePenalty
                }
                if settings.maxTokens >= 64 {
                    payload["max_tokens"] = settings.maxTokens
                }
            } else {
                if settings.maxTokens >= 64 {
                    payload["max_completion_tokens"] = max(512, settings.maxTokens)
                }
            }

            if settings.useSeed && !isReasoning {
                payload["seed"] = settings.seedValue
            }

            let hostLower = chatURL.host?.lowercased() ?? ""
            if settings.thinkingEnabled && settings.thinkingEffort != .off {
                if isReasoning || hostLower.contains("openrouter.ai") || hostLower.contains("googleapis.com") || hostLower.contains("openai.com") {
                    payload["reasoning_effort"] = settings.thinkingEffort.rawValue
                }
            } else if !settings.thinkingEnabled && settings.thinkingEffort == .off {
                // Only send enable_thinking on DashScope/Qwen native servers to avoid HTTP 400 on standard OpenAI proxies
                if hostLower.contains("dashscope") && activeModel.lowercased().contains("qwen3") {
                    payload["enable_thinking"] = false
                }
            }
        }

        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            completion(.failure(makeError("Failed to encode JSON payload")))
            return
        }

        var req = URLRequest(url: chatURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: ep.timeoutSeconds)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !ep.apiKey.isEmpty {
            req.setValue("Bearer \(ep.apiKey)", forHTTPHeaderField: "Authorization")
        }
        if !ep.extraHeader.isEmpty {
            let parts = ep.extraHeader.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
                req.setValue(parts[1], forHTTPHeaderField: parts[0])
            }
        }
        req.httpBody = bodyData

        apiSession.dataTask(with: req) { data, response, error in
            if let error {
                let nsErr = error as NSError
                if retryCount == 0 && nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorNetworkConnectionLost {
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.35) {
                        executeOpenAICompatChat(
                            ep: ep,
                            chatURL: chatURL,
                            modelName: activeModel,
                            systemPrompt: systemPrompt,
                            userPrompt: userPrompt,
                            imageJPEGData: imageJPEGData,
                            temperature: temperature,
                            settings: settings,
                            useMinimalPayload: useMinimalPayload,
                            mergeSystemIntoUser: mergeSystemIntoUser,
                            retryCount: 1,
                            completion: completion
                        )
                    }
                    return
                }
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, !data.isEmpty else {
                completion(.failure(makeError("Empty response (HTTP \(status))")))
                return
            }
            guard (200 ..< 300).contains(status) else {
                let snippet = String(data: data, encoding: .utf8) ?? "HTTP \(status)"
                // Brief single retry for transient rate limits / gateway blips (429 / 502 / 503 / 504)
                if retryCount == 0 && (status == 429 || status == 502 || status == 503 || status == 504) {
                    let retryAfterHeader = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
                    let delay = min(2.2, max(0.5, Double(retryAfterHeader ?? "") ?? 0.65))
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) {
                        executeOpenAICompatChat(
                            ep: ep,
                            chatURL: chatURL,
                            modelName: activeModel,
                            systemPrompt: systemPrompt,
                            userPrompt: userPrompt,
                            imageJPEGData: imageJPEGData,
                            temperature: temperature,
                            settings: settings,
                            useMinimalPayload: useMinimalPayload,
                            mergeSystemIntoUser: mergeSystemIntoUser,
                            retryCount: 1,
                            completion: completion
                        )
                    }
                    return
                }
                // Automatic recovery from HTTP 400 / 422 syntax or unsupported parameter errors
                if status == 400 || status == 422 {
                    if !useMinimalPayload {
                        executeOpenAICompatChat(
                            ep: ep,
                            chatURL: chatURL,
                            modelName: activeModel,
                            systemPrompt: systemPrompt,
                            userPrompt: userPrompt,
                            imageJPEGData: imageJPEGData,
                            temperature: temperature,
                            settings: settings,
                            useMinimalPayload: true,
                            mergeSystemIntoUser: false,
                            retryCount: retryCount,
                            completion: completion
                        )
                        return
                    }
                    let lowerErr = snippet.lowercased()
                    if !mergeSystemIntoUser && (lowerErr.contains("system") || lowerErr.contains("developer") || lowerErr.contains("role")) {
                        executeOpenAICompatChat(
                            ep: ep,
                            chatURL: chatURL,
                            modelName: activeModel,
                            systemPrompt: systemPrompt,
                            userPrompt: userPrompt,
                            imageJPEGData: imageJPEGData,
                            temperature: temperature,
                            settings: settings,
                            useMinimalPayload: true,
                            mergeSystemIntoUser: true,
                            retryCount: retryCount,
                            completion: completion
                        )
                        return
                    }
                }
                completion(.failure(makeError("HTTP \(status) [\(activeModel)]: \(String(snippet.prefix(240)))")))
                return
            }
            guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(.failure(makeError("Invalid JSON response")))
                return
            }
            if let errDict = obj["error"] as? [String: Any], let msg = errDict["message"] as? String {
                completion(.failure(makeError(msg)))
                return
            }
            let extracted = extractMessageContent(from: obj)
            let cleaned = settings.stripThinkingTags
                ? OmniTranslateConfig.stripThinkingTags(from: extracted)
                : extracted.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty {
                completion(.failure(makeError("Model \(activeModel) returned empty content")))
            } else {
                completion(.success(cleaned))
            }
        }.resume()
    }

    // MARK: - Built-in Non-AI Translation Engines (Google GTX/Web, Microsoft/Bing, DeepL, Yandex, Youdao, Tencent)

    private static func executeNonAIEngine(
        _ engine: OmniTranslateEngineKind,
        userPrompt: String,
        targetLanguage: String,
        settings: OmniTranslateSettings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let timeout = TimeInterval(max(5, min(120, settings.timeoutSeconds)))
        let (items, isNumbered) = unpackNumberedBatch(userPrompt)
        guard !items.isEmpty else {
            completion(.failure(makeError("Empty text to translate")))
            return
        }

        let finish: (Result<[String], Error>) -> Void = { res in
            switch res {
            case let .failure(err):
                completion(.failure(err))
            case let .success(translatedItems):
                if engine != .offlinePack {
                    let pairs = zip(items, translatedItems).filter { $0.0 != "Hello" }.map { ($0, $1) }
                    if !pairs.isEmpty {
                        OfflineTranslationManager.shared.recordTranslations(pairs, targetLanguage: targetLanguage)
                    }
                }
                if isNumbered {
                    let formatted = translatedItems.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
                    completion(.success(formatted))
                } else {
                    completion(.success(translatedItems.joined(separator: "\n")))
                }
            }
        }

        switch engine {
        case .offlinePack:
            finish(OfflineTranslationManager.shared.translateBatch(items: items, targetLanguage: targetLanguage))
        case .googleFree:
            translateGoogleGTXBatch(items: items, targetLang: targetLanguage, timeout: timeout, completion: finish)
        case .googleWeb:
            translateGoogleWebBatch(items: items, targetLang: targetLanguage, timeout: timeout, completion: finish)
        case .microsoftBing:
            translateMicrosoftEdgeBatch(items: items, targetLang: targetLanguage, timeout: timeout, completion: finish)
        case .deepl:
            translateDeepLBatch(items: items, targetLang: targetLanguage, apiKey: settings.deeplAPIKey, customURL: settings.deeplCustomURL, timeout: timeout, completion: finish)
        case .yandex:
            translateYandexBatch(items: items, targetLang: targetLanguage, apiKey: settings.yandexAPIKey, timeout: timeout, completion: finish)
        case .youdao:
            translateYoudaoBatch(items: items, targetLang: targetLanguage, appKey: settings.youdaoAppKey, appSecret: settings.youdaoAppSecret, timeout: timeout, completion: finish)
        case .tencent:
            translateTencentBatch(items: items, targetLang: targetLanguage, timeout: timeout, completion: finish)
        default:
            translateGoogleGTXBatch(items: items, targetLang: targetLanguage, timeout: timeout, completion: finish)
        }
    }

    private static func harvestOfflineMemory(userPrompt: String, translatedOutput: String, targetLanguage: String) {
        let (items, isNumbered) = unpackNumberedBatch(userPrompt)
        guard !items.isEmpty, items != ["Hello"] else { return }
        if isNumbered {
            let parsed = parseNumberedLines(translatedOutput, expectedCount: items.count)
            let pairs: [(String, String)] = items.enumerated().compactMap { idx, src in
                guard let tr = parsed[idx], !tr.isEmpty else { return nil }
                return (src, tr)
            }
            if !pairs.isEmpty {
                OfflineTranslationManager.shared.recordTranslations(pairs, targetLanguage: targetLanguage)
            }
        } else if items.count == 1 {
            let tr = translatedOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tr.isEmpty {
                OfflineTranslationManager.shared.recordTranslations([(items[0], tr)], targetLanguage: targetLanguage)
            }
        }
    }

    private static func unpackNumberedBatch(_ raw: String) -> ([String], Bool) {
        let lines = raw.components(separatedBy: .newlines)
        var items: [String] = []
        var sawNumbered = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasPrefix("["),
               let close = trimmed.firstIndex(of: "]"),
               let _ = Int(trimmed[trimmed.index(after: trimmed.startIndex) ..< close])
            {
                sawNumbered = true
                let body = trimmed[trimmed.index(after: close)...].trimmingCharacters(in: .whitespaces)
                items.append(body)
            } else if sawNumbered, !items.isEmpty {
                items[items.count - 1] += " " + trimmed
            } else {
                items.append(trimmed)
            }
        }
        if !sawNumbered {
            return ([raw.trimmingCharacters(in: .whitespacesAndNewlines)], false)
        }
        return (items, true)
    }

    // 1. Google Translate GTX (Free)
    private static func translateGoogleGTXBatch(
        items: [String],
        targetLang: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let joined = items.joined(separator: "\n===OTSEP===\n")
        let tl = languageCode(for: targetLang, provider: .google)
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Google GTX URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        req.httpBody = formURLEncodedBody([("q", joined)])

        apiSession.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let sentences = arr.first as? [Any]
            else {
                completion(.failure(makeError("Google GTX HTTP \(status)")))
                return
            }
            let combined = sentences.compactMap { ($0 as? [Any])?.first as? String }.joined()
            completion(.success(splitSeparatedResult(combined, expectedCount: items.count)))
        }.resume()
    }

    // 2. Google Translate Web (clients5 mobile web endpoint)
    private static func translateGoogleWebBatch(
        items: [String],
        targetLang: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let tl = languageCode(for: targetLang, provider: .google)
        var comps = URLComponents(string: "https://clients5.google.com/translate_a/t")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Google Web URL")))
            return
        }
        let pairs = items.map { ("q", $0) }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = formURLEncodedBody(pairs)

        apiSession.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let json = try? JSONSerialization.jsonObject(with: data)
            else {
                completion(.failure(makeError("Google Web HTTP \(status)")))
                return
            }
            if let strList = json as? [String], !strList.isEmpty {
                completion(.success(strList))
                return
            }
            if let nested = json as? [[Any]] {
                let parsed = nested.compactMap { $0.first as? String }
                if !parsed.isEmpty {
                    completion(.success(parsed))
                    return
                }
            }
            completion(.failure(makeError("Google Web unexpected payload")))
        }.resume()
    }

    // 3. Microsoft / Bing Translator (Edge free anonymous JWT)
    private static func translateMicrosoftEdgeBatch(
        items: [String],
        targetLang: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        fetchEdgeTranslatorToken(timeout: timeout) { tokenResult in
            switch tokenResult {
            case let .failure(err):
                completion(.failure(err))
            case let .success(token):
                let toCode = languageCode(for: targetLang, provider: .microsoft)
                var comps = URLComponents(string: "https://api-edge.cognitive.microsofttranslator.com/translate")
                comps?.queryItems = [
                    URLQueryItem(name: "api-version", value: "3.0"),
                    URLQueryItem(name: "to", value: toCode),
                ]
                guard let url = comps?.url else {
                    completion(.failure(makeError("Invalid Microsoft Translate URL")))
                    return
                }
                let bodyObj = items.map { ["Text": $0] }
                guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else {
                    completion(.failure(makeError("Encode error")))
                    return
                }
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
                req.httpMethod = "POST"
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.httpBody = bodyData

                apiSession.dataTask(with: req) { data, response, error in
                    if let error {
                        completion(.failure(error))
                        return
                    }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if status == 401 {
                        tokenLock.lock()
                        cachedEdgeToken = nil
                        cachedEdgeTokenExpiresAt = .distantPast
                        tokenLock.unlock()
                    }
                    guard let data, (200 ..< 300).contains(status),
                          let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
                    else {
                        completion(.failure(makeError("Bing/Microsoft HTTP \(status)")))
                        return
                    }
                    let outs = arr.compactMap { entry -> String? in
                        let translations = entry["translations"] as? [[String: Any]]
                        return translations?.first?["text"] as? String
                    }
                    if outs.count == items.count {
                        completion(.success(outs))
                    } else if !outs.isEmpty {
                        completion(.success(outs))
                    } else {
                        completion(.failure(makeError("Microsoft Translator returned empty result")))
                    }
                }.resume()
            }
        }
    }

    private static func fetchEdgeTranslatorToken(timeout: TimeInterval, completion: @escaping (Result<String, Error>) -> Void) {
        tokenLock.lock()
        if let tok = cachedEdgeToken, cachedEdgeTokenExpiresAt > Date().addingTimeInterval(25) {
            tokenLock.unlock()
            completion(.success(tok))
            return
        }
        tokenLock.unlock()

        guard let url = URL(string: "https://edge.microsoft.com/translate/auth") else {
            completion(.failure(makeError("Invalid Edge auth URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        apiSession.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let token = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !token.isEmpty
            else {
                completion(.failure(makeError("Failed to obtain Edge Bing auth token (HTTP \(status))")))
                return
            }
            tokenLock.lock()
            cachedEdgeToken = token
            cachedEdgeTokenExpiresAt = Date().addingTimeInterval(420)
            tokenLock.unlock()
            completion(.success(token))
        }.resume()
    }

    // 4. DeepL (Official API Free/Pro OR DeepLX custom endpoint)
    private static func translateDeepLBatch(
        items: [String],
        targetLang: String,
        apiKey: String,
        customURL: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let deeplX = customURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetCode = languageCode(for: targetLang, provider: .deepl)

        if !deeplX.isEmpty, let url = URL(string: deeplX) {
            let joined = items.joined(separator: "\n===OTSEP===\n")
            let body: [String: Any] = ["text": joined, "source_lang": "auto", "target_lang": targetCode]
            guard let data = try? JSONSerialization.data(withJSONObject: body) else {
                completion(.failure(makeError("DeepLX JSON encode error")))
                return
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if !key.isEmpty {
                req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
            req.httpBody = data
            apiSession.dataTask(with: req) { respData, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let respData, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
                      let outText = obj["data"] as? String
                else {
                    completion(.failure(makeError("DeepLX HTTP \(status)")))
                    return
                }
                completion(.success(splitSeparatedResult(outText, expectedCount: items.count)))
            }.resume()
            return
        }

        guard !key.isEmpty else {
            completion(.failure(makeError("DeepL requires an API Key or a DeepLX endpoint URL in Settings -> Providers.")))
            return
        }
        let host = key.hasSuffix(":fx") ? "https://api-free.deepl.com/v2/translate" : "https://api.deepl.com/v2/translate"
        guard let url = URL(string: host) else {
            completion(.failure(makeError("Invalid DeepL URL")))
            return
        }
        let body: [String: Any] = [
            "text": items,
            "target_lang": targetCode,
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            completion(.failure(makeError("DeepL JSON encode error")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("DeepL-Auth-Key \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = bodyData

        apiSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let translations = obj["translations"] as? [[String: Any]]
            else {
                let msg = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                completion(.failure(makeError("DeepL HTTP \(status) \(String(msg.prefix(120)))")))
                return
            }
            let outs = translations.compactMap { $0["text"] as? String }
            completion(.success(outs))
        }.resume()
    }

    // 5. Yandex Translate (Cloud API Key OR Web Widget endpoint)
    private static func translateYandexBatch(
        items: [String],
        targetLang: String,
        apiKey: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let code = languageCode(for: targetLang, provider: .yandex)
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if !key.isEmpty, let url = URL(string: "https://translate.api.cloud.yandex.net/translate/v2/translate") {
            let body: [String: Any] = [
                "targetLanguageCode": code,
                "texts": items,
            ]
            guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
                completion(.failure(makeError("Yandex encode error")))
                return
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Api-Key \(key)", forHTTPHeaderField: "Authorization")
            req.httpBody = bodyData
            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = obj["translations"] as? [[String: Any]]
                else {
                    completion(.failure(makeError("Yandex Cloud HTTP \(status)")))
                    return
                }
                completion(.success(list.compactMap { $0["text"] as? String }))
            }.resume()
            return
        }

        // Free Web endpoint
        let joined = items.joined(separator: "\n===OTSEP===\n")
        var comps = URLComponents(string: "https://translate.yandex.net/api/v1/tr.json/translate")
        comps?.queryItems = [
            URLQueryItem(name: "id", value: UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16) + "-0-0"),
            URLQueryItem(name: "srv", value: "tr-text"),
            URLQueryItem(name: "lang", value: code),
            URLQueryItem(name: "reason", value: "auto"),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Yandex Web URL")))
            return
        }
        var formComps = URLComponents()
        formComps.queryItems = [URLQueryItem(name: "text", value: joined)]
        let formBody = (formComps.percentEncodedQuery ?? "").data(using: .utf8)

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = formBody

        apiSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let textArr = obj["text"] as? [String]
            else {
                completion(.failure(makeError("Yandex Web HTTP \(status)")))
                return
            }
            completion(.success(splitSeparatedResult(textArr.joined(separator: "\n"), expectedCount: items.count)))
        }.resume()
    }

    // 6. Youdao Translate (OpenAPI SHA-256 OR Web endpoint)
    private static func translateYoudaoBatch(
        items: [String],
        targetLang: String,
        appKey: String,
        appSecret: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        let joined = items.joined(separator: "\n===OTSEP===\n")
        let toCode = languageCode(for: targetLang, provider: .youdao)
        let key = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = appSecret.trimmingCharacters(in: .whitespacesAndNewlines)

        if !key.isEmpty, !secret.isEmpty, let url = URL(string: "https://openapi.youdao.com/api") {
            let salt = UUID().uuidString
            let curtime = String(Int(Date().timeIntervalSince1970))
            let input: String
            if joined.count <= 20 {
                input = joined
            } else {
                input = "\(joined.prefix(10))\(joined.count)\(joined.suffix(10))"
            }
            let sign = sha256Hex("\(key)\(input)\(salt)\(curtime)\(secret)")
            var form = URLComponents()
            form.queryItems = [
                URLQueryItem(name: "q", value: joined),
                URLQueryItem(name: "from", value: "auto"),
                URLQueryItem(name: "to", value: toCode),
                URLQueryItem(name: "appKey", value: key),
                URLQueryItem(name: "salt", value: salt),
                URLQueryItem(name: "sign", value: sign),
                URLQueryItem(name: "signType", value: "v3"),
                URLQueryItem(name: "curtime", value: curtime),
            ]
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = (form.percentEncodedQuery ?? "").data(using: .utf8)

            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    completion(.failure(makeError("Youdao OpenAPI HTTP \(status)")))
                    return
                }
                if let errCode = obj["errorCode"] as? String, errCode != "0" {
                    completion(.failure(makeError("Youdao OpenAPI errorCode \(errCode)")))
                    return
                }
                guard let trans = obj["translation"] as? [String] else {
                    completion(.failure(makeError("Youdao OpenAPI HTTP \(status)")))
                    return
                }
                completion(.success(splitSeparatedResult(trans.joined(separator: "\n"), expectedCount: items.count)))
            }.resume()
            return
        }

        // Free Youdao Web JSON endpoint (only supports Chinese <-> English/Japanese/Korean)
        let toCodeNorm = toCode.lowercased()
        guard toCodeNorm == "en" || toCodeNorm.hasPrefix("zh") else {
            completion(.failure(makeError("Youdao Free Web only supports Chinese/English without AppKey. Configure AppKey or use Google/Bing.")))
            return
        }
        let webType = (toCodeNorm == "en") ? "ZH_CN2EN" : "AUTO"
        guard let url = URL(string: "https://fanyi.youdao.com/translate") else {
            completion(.failure(makeError("Invalid Youdao Web URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = formURLEncodedBody([
            ("doctype", "json"),
            ("type", webType),
            ("i", joined),
        ])

        apiSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let rows = obj["translateResult"] as? [[[String: Any]]]
            else {
                completion(.failure(makeError("Youdao Web HTTP \(status)")))
                return
            }
            let combined = rows.map { segs in
                segs.compactMap { $0["tgt"] as? String }.joined()
            }.joined(separator: "\n")
            completion(.success(splitSeparatedResult(combined, expectedCount: items.count)))
        }.resume()
    }

    // 7. Tencent Transmart (Free Web Endpoint)
    private static func translateTencentBatch(
        items: [String],
        targetLang: String,
        timeout: TimeInterval,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        guard let url = URL(string: "https://transmart.qq.com/api/imt") else {
            completion(.failure(makeError("Invalid Tencent URL")))
            return
        }
        let targetCode = languageCode(for: targetLang, provider: .tencent)
        let body: [String: Any] = [
            "header": [
                "fn": "auto_translation",
                "client_key": "browser-chrome-120.0.0-Mac-\(UUID().uuidString.prefix(8))",
            ],
            "type": "plain",
            "model_category": "normal",
            "source": [
                "lang": "auto",
                "text_list": items,
            ],
            "target": [
                "lang": targetCode,
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else {
            completion(.failure(makeError("Tencent JSON encode error")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.httpBody = bodyData

        apiSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let autoList = obj["auto_translation"] as? [String]
            else {
                completion(.failure(makeError("Tencent Transmart HTTP \(status)")))
                return
            }
            completion(.success(autoList))
        }.resume()
    }

    private static let numberedLineRegex = try? NSRegularExpression(
        pattern: #"^\s*\**\s*(?:\[(\d+)\]|(\d+)[\.\)])\s*\**\s*:?\s*(.*)$"#,
        options: []
    )

    public static func parseNumberedLines(_ raw: String, expectedCount: Int) -> [Int: String] {
        var result: [Int: String] = [:]
        var currentIdx: Int?
        let regex = Self.numberedLineRegex

        for line in raw.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("```") else { continue }
            let nsLine = trimmed as NSString
            if let regex,
               let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsLine.length))
            {
                let g1 = match.range(at: 1)
                let g2 = match.range(at: 2)
                let numStr: String? = g1.location != NSNotFound
                    ? nsLine.substring(with: g1)
                    : (g2.location != NSNotFound ? nsLine.substring(with: g2) : nil)
                if let numStr, let num = Int(numStr), num >= 1, num <= expectedCount {
                    currentIdx = num - 1
                    let afterRange = match.range(at: 3)
                    let after = afterRange.location != NSNotFound ? nsLine.substring(with: afterRange).trimmingCharacters(in: .whitespaces) : ""
                    if !after.isEmpty {
                        result[num - 1] = after
                    }
                    continue
                }
            }
            if let idx = currentIdx {
                result[idx] = (result[idx].map { $0 + "\n" } ?? "") + trimmed
            }
        }
        if result.isEmpty && expectedCount == 1 {
            let fallback = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !fallback.isEmpty { result[0] = fallback }
        }
        return result
    }

    public static func joinLinesForTranslation(_ raw: String) -> String {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard lines.count > 1 else { return lines.first ?? "" }
        @inline(__always)
        func isCJK(_ s: UnicodeScalar?) -> Bool {
            guard let v = s?.value else { return false }
            return (0x4E00 ... 0x9FFF).contains(v)
                || (0x3040 ... 0x30FF).contains(v)
                || (0xAC00 ... 0xD7AF).contains(v)
                || (0x3000 ... 0x303F).contains(v)
                || (0xFF00 ... 0xFFEF).contains(v)
        }
        var out = lines[0]
        for next in lines.dropFirst() {
            let joinNoSpace = isCJK(out.unicodeScalars.last) && isCJK(next.unicodeScalars.first)
            out += (joinNoSpace ? "" : " ") + next
        }
        return out
    }

    private static func splitSeparatedResult(_ combined: String, expectedCount: Int) -> [String] {
        guard expectedCount > 1 else {
            return [combined.trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        if let regex = try? NSRegularExpression(pattern: #"={2,}\s*O\s*T\s*S\s*E\s*P\s*={2,}"#, options: [.caseInsensitive]) {
            let normalized = regex.stringByReplacingMatches(
                in: combined,
                range: NSRange(location: 0, length: combined.utf16.count),
                withTemplate: "===OTSEP==="
            )
            let parts = normalized
                .components(separatedBy: "===OTSEP===")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if parts.count == expectedCount {
                return parts
            }
            if parts.count > 1 {
                return Array(parts.prefix(expectedCount))
            }
        }
        let lines = combined.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.uppercased().contains("OTSEP") }
        if lines.count == expectedCount {
            return lines
        }
        if lines.count > 1 {
            return Array(lines.prefix(expectedCount))
        }
        return [combined.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    // MARK: - Language Code Mapping

    private enum LanguageProvider {
        case google, microsoft, deepl, yandex, youdao, tencent
    }

    private static func languageCode(for name: String, provider: LanguageProvider) -> String {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch provider {
        case .deepl:
            switch lower {
            case "vietnamese", "vi": return "VI"
            case "english", "en": return "EN"
            case "chinese", "zh", "zh-cn", "zh-hans": return "ZH-HANS"
            case "japanese", "ja": return "JA"
            case "korean", "ko": return "KO"
            case "french", "fr": return "FR"
            case "german", "de": return "DE"
            case "spanish", "es": return "ES"
            case "russian", "ru": return "RU"
            case "portuguese", "pt": return "PT-BR"
            case "indonesian", "id": return "ID"
            default: return "EN"
            }
        case .microsoft:
            switch lower {
            case "vietnamese", "vi": return "vi"
            case "english", "en": return "en"
            case "chinese", "zh", "zh-cn", "zh-hans": return "zh-Hans"
            case "japanese", "ja": return "ja"
            case "korean", "ko": return "ko"
            case "thai", "th": return "th"
            case "indonesian", "id": return "id"
            case "french", "fr": return "fr"
            case "german", "de": return "de"
            case "spanish", "es": return "es"
            case "russian", "ru": return "ru"
            case "portuguese", "pt": return "pt"
            default: return "vi"
            }
        case .youdao:
            switch lower {
            case "vietnamese", "vi": return "vi"
            case "english", "en": return "en"
            case "chinese", "zh", "zh-cn", "zh-hans": return "zh-CHS"
            case "japanese", "ja": return "ja"
            case "korean", "ko": return "ko"
            case "french", "fr": return "fr"
            case "german", "de": return "de"
            case "spanish", "es": return "es"
            case "russian", "ru": return "ru"
            case "portuguese", "pt": return "pt"
            default: return "en"
            }
        case .tencent:
            switch lower {
            case "vietnamese", "vi": return "vi"
            case "english", "en": return "en"
            case "chinese", "zh", "zh-cn", "zh-hans": return "zh"
            case "japanese", "ja": return "ja"
            case "korean", "ko": return "ko"
            case "thai", "th": return "th"
            case "indonesian", "id": return "id"
            case "french", "fr": return "fr"
            case "german", "de": return "de"
            case "spanish", "es": return "es"
            case "russian", "ru": return "ru"
            case "portuguese", "pt": return "pt"
            default: return "en"
            }
        case .google, .yandex:
            switch lower {
            case "vietnamese", "vi": return "vi"
            case "english", "en": return "en"
            case "chinese", "zh", "zh-cn", "zh-hans": return provider == .yandex ? "zh" : "zh-CN"
            case "japanese", "ja": return "ja"
            case "korean", "ko": return "ko"
            case "thai", "th": return "th"
            case "indonesian", "id": return "id"
            case "french", "fr": return "fr"
            case "german", "de": return "de"
            case "spanish", "es": return "es"
            case "russian", "ru": return "ru"
            case "portuguese", "pt": return "pt"
            default: return "vi"
            }
        }
    }

    // MARK: - Test Connection & Fetch Rich Model Metadata

    public static func testConnection(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        overrideProfile: OmniTranslateProviderProfile? = nil,
        overrideEngine: OmniTranslateEngineKind? = nil,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let start = CFAbsoluteTimeGetCurrent()
        chatCompletion(
            systemPrompt: "Reply with exactly: OK",
            userPrompt: "Hello",
            targetLanguageForFreeFallback: settings.defaultTargetLanguage,
            temperature: 0.0,
            settings: settings,
            overrideProfile: overrideProfile,
            overrideEngine: overrideEngine,
            allowFallback: false
        ) { result in
            let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded())
            DispatchQueue.main.async {
                switch result {
                case let .success(reply):
                    let preview = String(reply.prefix(38)).replacingOccurrences(of: "\n", with: " ")
                    completion(.success("OK (\(elapsedMs) ms): \(preview)"))
                case let .failure(err):
                    completion(.failure(err))
                }
            }
        }
    }

    public static func fetchModels(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        profile: OmniTranslateProviderProfile? = nil,
        completion: @escaping (Result<[OmniTranslateModelInfo], Error>) -> Void
    ) {
        resolveEndpoint(settings: settings, overrideProfile: profile, overrideEngine: .customAIProfile) { resolved in
            switch resolved {
            case let .failure(err):
                completion(.failure(err))
            case let .success(ep):
                guard let url = ep.modelsURL else {
                    completion(.failure(makeError("Invalid models URL")))
                    return
                }
                var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 15)
                req.httpMethod = "GET"
                if !ep.apiKey.isEmpty {
                    req.setValue("Bearer \(ep.apiKey)", forHTTPHeaderField: "Authorization")
                }
                if !ep.extraHeader.isEmpty {
                    let parts = ep.extraHeader.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                    if parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty {
                        req.setValue(parts[1], forHTTPHeaderField: parts[0])
                    }
                }
                apiSession.dataTask(with: req) { data, response, error in
                    if let error {
                        completion(.failure(error))
                        return
                    }
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    guard let data, (200 ..< 300).contains(status),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                    else {
                        let bodyStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        completion(.failure(makeError("HTTP \(status) fetching models \(String(bodyStr.prefix(120)))")))
                        return
                    }

                    // Support OpenAI/OpenRouter "data" array AND Ollama "models" array
                    let list = (obj["data"] as? [[String: Any]]) ?? (obj["models"] as? [[String: Any]]) ?? []
                    let infos: [OmniTranslateModelInfo] = list.compactMap { item in
                        guard let id = (item["id"] as? String) ?? (item["name"] as? String), !id.isEmpty else { return nil }
                        let displayName = item["name"] as? String
                        let ownedBy = item["owned_by"] as? String

                        var ctxWindow = (item["context_length"] as? Int) ?? (item["context_window"] as? Int)
                        if ctxWindow == nil, let topProv = item["top_provider"] as? [String: Any] {
                            ctxWindow = topProv["context_length"] as? Int
                        }
                        let maxOut = (item["top_provider"] as? [String: Any])?["max_completion_tokens"] as? Int

                        var supportsVision: Bool?
                        if let arch = item["architecture"] as? [String: Any],
                           let inputs = arch["input_modalities"] as? [String]
                        {
                            supportsVision = inputs.contains { $0.lowercased() == "image" }
                        } else if let caps = item["capabilities"] as? [String: Any],
                                  let vis = caps["vision"] as? Bool
                        {
                            supportsVision = vis
                        } else if let modality = (item["architecture"] as? [String: Any])?["modality"] as? String {
                            if modality.lowercased().contains("image") { supportsVision = true }
                        }

                        var supportsReasoning: Bool?
                        if let supportedParams = item["supported_parameters"] as? [String] {
                            if supportedParams.contains(where: { $0.lowercased().contains("reasoning") || $0.lowercased().contains("include_reasoning") }) {
                                supportsReasoning = true
                            }
                        } else if let caps = item["capabilities"] as? [String: Any],
                                  let think = caps["thinking"] as? Bool
                        {
                            supportsReasoning = think
                        }

                        return OmniTranslateModelInfo(
                            id: id,
                            displayName: displayName,
                            contextWindow: ctxWindow,
                            supportsVision: supportsVision,
                            supportsReasoning: supportsReasoning,
                            maxOutputTokens: maxOut,
                            ownedBy: ownedBy
                        )
                    }.sorted { $0.id.localizedCaseInsensitiveCompare($1.id) == .orderedAscending }

                    if infos.isEmpty {
                        completion(.failure(makeError("Endpoint returned 0 models.")))
                    } else {
                        completion(.success(infos))
                    }
                }.resume()
            }
        }
    }

    // MARK: - Helpers

    private static func extractMessageContent(from obj: [String: Any]) -> String {
        if let choices = obj["choices"] as? [[String: Any]], let first = choices.first {
            if let msg = first["message"] as? [String: Any] {
                if let str = msg["content"] as? String, !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return str
                }
                if let arr = msg["content"] as? [[String: Any]] {
                    let parts = arr.compactMap { $0["text"] as? String }
                    if !parts.isEmpty { return parts.joined() }
                }
            }
            if let text = first["text"] as? String, !text.isEmpty {
                return text
            }
        }
        if let outputText = obj["output_text"] as? String, !outputText.isEmpty {
            return outputText
        }
        return ""
    }

    private static func checkAIGateEndpoint(timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        let now = Date()
        tokenLock.lock()
        let cached = cachedAIGateProbe
        tokenLock.unlock()
        if let cached, cached.expiresAt > now {
            completion(cached.ok)
            return
        }

        guard let url = URL(string: "http://127.0.0.1:5540/metrics?query=status") else {
            completion(false)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: min(2.0, timeout))
        req.httpMethod = "GET"
        apiSession.dataTask(with: req) { data, response, error in
            let ok = error == nil && ((response as? HTTPURLResponse)?.statusCode ?? 0) == 200 && (data?.isEmpty == false)
            tokenLock.lock()
            cachedAIGateProbe = (ok, Date().addingTimeInterval(ok ? 4.0 : 8.0))
            tokenLock.unlock()
            completion(ok)
        }.resume()
    }

    public static func buildEndpointURL(base: String, suffix: String, mode: OmniTranslatePathMode) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            let isLocal = trimmed.hasPrefix("127.0.0.1") || trimmed.hasPrefix("localhost") || trimmed.hasPrefix("192.168.") || trimmed.hasPrefix("10.")
            trimmed = (isLocal ? "http://" : "https://") + trimmed
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if mode == .raw {
            if trimmed.hasSuffix("/\(suffix)") {
                return URL(string: trimmed)
            }
            return URL(string: "\(trimmed)/\(suffix)")
        }
        if trimmed.hasSuffix("/\(suffix)") {
            return URL(string: trimmed)
        }
        if suffix == "models", trimmed.hasSuffix("/chat/completions") {
            let stripped = String(trimmed.dropLast("/chat/completions".count))
            return URL(string: "\(stripped)/models")
        }
        if suffix == "chat/completions", trimmed.hasSuffix("/models") {
            let stripped = String(trimmed.dropLast("/models".count))
            return URL(string: "\(stripped)/chat/completions")
        }
        if let url = URL(string: trimmed) {
            let host = url.host?.lowercased() ?? ""
            let last = url.lastPathComponent.lowercased()
            // Normalize Gemini base URL when user entered .../v1beta or .../v1 without /openai
            if host.contains("generativelanguage.googleapis.com") && (last == "v1beta" || last == "v1") {
                return URL(string: "\(trimmed)/openai/\(suffix)")
            }
            let hasVersion = (last.hasPrefix("v") && last.dropFirst().allSatisfy(\.isNumber))
                || last == "openai"
                || last == "v1beta"
                || last == "v1alpha"
                || last == "v2beta"
                || last == "compatible-mode"
            if hasVersion {
                return URL(string: "\(trimmed)/\(suffix)")
            }
        }
        return URL(string: "\(trimmed)/v1/\(suffix)")
    }

    private static func sha256Hex(_ input: String) -> String {
        let data = Data(input.utf8)
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { ptr in
            _ = CC_SHA256(ptr.baseAddress, CC_LONG(data.count), &digest)
        }
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func formURLEncodedBody(_ pairs: [(String, String)]) -> Data? {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let parts = pairs.compactMap { k, v -> String? in
            guard let ek = k.addingPercentEncoding(withAllowedCharacters: allowed),
                  let ev = v.addingPercentEncoding(withAllowedCharacters: allowed)
            else { return nil }
            return "\(ek)=\(ev)"
        }
        return parts.joined(separator: "&").data(using: .utf8)
    }

    private static func makeError(_ message: String) -> NSError {
        NSError(domain: "OmniTranslate", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - Cloud OCR Providers (Google Vision, Azure Read, OCR.space, Baidu, Youdao)

    public static func performCloudOCR(
        cgImage: CGImage,
        sliceWindowRect: CGRect,
        engine: OmniTranslateOCREngine,
        preferredLanguages: [String],
        settings: OmniTranslateSettings,
        completion: @escaping (Result<[CloudOCRLine], Error>) -> Void
    ) {
        var preparedOpt = prepareOCRJPEG(from: cgImage, maxDimension: 1600, quality: 0.85)
        if engine == .ocrSpace, let cur = preparedOpt, cur.jpegData.count > 700_000 {
            if let medium = prepareOCRJPEG(from: cgImage, maxDimension: 1200, quality: 0.62) {
                preparedOpt = medium
                if medium.jpegData.count > 700_000,
                   let compact = prepareOCRJPEG(from: cgImage, maxDimension: 960, quality: 0.50)
                {
                    preparedOpt = compact
                }
            }
        }
        guard let prepared = preparedOpt else {
            completion(.failure(makeError("Failed to encode image for OCR")))
            return
        }
        let timeout = TimeInterval(max(6, min(60, settings.timeoutSeconds)))
        let imgW = CGFloat(prepared.pixelWidth)
        let imgH = CGFloat(prepared.pixelHeight)

        @inline(__always)
        func toWindowRect(pxX: CGFloat, pxY: CGFloat, pxW: CGFloat, pxH: CGFloat) -> CGRect {
            let sx = sliceWindowRect.width / max(1, imgW)
            let sy = sliceWindowRect.height / max(1, imgH)
            return CGRect(
                x: sliceWindowRect.minX + pxX * sx,
                y: sliceWindowRect.minY + pxY * sy,
                width: max(12, pxW * sx),
                height: max(12, pxH * sy)
            )
        }

        switch engine {
        case .googleCloudVision:
            let key = settings.googleVisionAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty,
                  let encodedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let url = URL(string: "https://vision.googleapis.com/v1/images:annotate?key=\(encodedKey)")
            else {
                completion(.failure(makeError("Google Cloud Vision API Key is empty.")))
                return
            }
            var imageContext: [String: Any] = [:]
            let hints = preferredLanguages.prefix(4).map { String($0.prefix(2)) }
            if !hints.isEmpty { imageContext["languageHints"] = hints }

            var requestDict: [String: Any] = [
                "image": ["content": prepared.jpegData.base64EncodedString()],
                "features": [["type": "DOCUMENT_TEXT_DETECTION"]],
            ]
            if !imageContext.isEmpty { requestDict["imageContext"] = imageContext }

            guard let body = try? JSONSerialization.data(withJSONObject: ["requests": [requestDict]]) else {
                completion(.failure(makeError("Failed to encode Google Vision request")))
                return
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body

            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let responses = obj["responses"] as? [[String: Any]],
                      let first = responses.first
                else {
                    let snippet = data.flatMap { String(data: $0, encoding: .utf8) } ?? "HTTP \(status)"
                    completion(.failure(makeError("Google Vision OCR error: \(String(snippet.prefix(160)))")))
                    return
                }
                if let errObj = first["error"] as? [String: Any], let msg = errObj["message"] as? String {
                    completion(.failure(makeError("Google Vision OCR: \(msg)")))
                    return
                }

                var lines: [CloudOCRLine] = []
                if let full = first["fullTextAnnotation"] as? [String: Any],
                   let pages = full["pages"] as? [[String: Any]]
                {
                    for page in pages {
                        for block in (page["blocks"] as? [[String: Any]] ?? []) {
                            for para in (block["paragraphs"] as? [[String: Any]] ?? []) {
                                let words = para["words"] as? [[String: Any]] ?? []
                                var currentWords: [(text: String, rect: CGRect)] = []
                                var prevEndY: CGFloat?
                                var prevLineH: CGFloat = 14

                                func flushLine() {
                                    guard !currentWords.isEmpty else { return }
                                    let joined = joinTokensForOCR(currentWords.map(\.text)).trimmingCharacters(in: .whitespacesAndNewlines)
                                    var union = currentWords[0].rect
                                    for w in currentWords.dropFirst() { union = union.union(w.rect) }
                                    if !joined.isEmpty {
                                        lines.append(CloudOCRLine(text: joined, rectInWindow: union, confidence: 0.96))
                                    }
                                    currentWords.removeAll()
                                }

                                for word in words {
                                    let syms = word["symbols"] as? [[String: Any]] ?? []
                                    let wordText = syms.compactMap { $0["text"] as? String }.joined()
                                    guard !wordText.isEmpty else { continue }
                                    let rect = rectFromGoogleVertices(word["boundingBox"] as? [String: Any], converter: toWindowRect) ?? sliceWindowRect

                                    if let pMidY = prevEndY, abs(rect.midY - pMidY) > max(8, prevLineH * 0.6) {
                                        flushLine()
                                    }
                                    currentWords.append((wordText, rect))
                                    prevEndY = rect.midY
                                    prevLineH = rect.height
                                }
                                flushLine()
                            }
                        }
                    }
                } else if let textAnnotations = first["textAnnotations"] as? [[String: Any]], textAnnotations.count > 1 {
                    for ann in textAnnotations.dropFirst() {
                        guard let txt = (ann["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !txt.isEmpty,
                              let rect = rectFromGoogleVertices(ann["boundingPoly"] as? [String: Any], converter: toWindowRect)
                        else { continue }
                        lines.append(CloudOCRLine(text: txt, rectInWindow: rect, confidence: 0.92))
                    }
                }
                completion(.success(lines))
            }.resume()

        case .azureVision:
            var ep = settings.azureVisionEndpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = settings.azureVisionAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ep.isEmpty, !key.isEmpty else {
                completion(.failure(makeError("Azure AI Vision Endpoint or API Key is empty.")))
                return
            }
            if !ep.contains("://") { ep = "https://\(ep)" }
            while ep.hasSuffix("/") { ep.removeLast() }
            guard let url = URL(string: "\(ep)/computervision/imageanalysis:analyze?api-version=2024-02-01&features=read") else {
                completion(.failure(makeError("Invalid Azure Vision Endpoint URL.")))
                return
            }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue(key, forHTTPHeaderField: "Ocp-Apim-Subscription-Key")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.httpBody = prepared.jpegData

            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    let snippet = data.flatMap { String(data: $0, encoding: .utf8) } ?? "HTTP \(status)"
                    completion(.failure(makeError("Azure Vision OCR error: \(String(snippet.prefix(160)))")))
                    return
                }
                var lines: [CloudOCRLine] = []
                if let readResult = obj["readResult"] as? [String: Any],
                   let blocks = readResult["blocks"] as? [[String: Any]]
                {
                    for blk in blocks {
                        for line in (blk["lines"] as? [[String: Any]] ?? []) {
                            guard let text = (line["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !text.isEmpty
                            else { continue }
                            let poly = line["boundingPolygon"] as? [[String: Any]] ?? []
                            var minX = CGFloat.greatestFiniteMagnitude
                            var minY = CGFloat.greatestFiniteMagnitude
                            var maxX: CGFloat = 0
                            var maxY: CGFloat = 0
                            for pt in poly {
                                let x = CGFloat((pt["x"] as? NSNumber)?.doubleValue ?? 0)
                                let y = CGFloat((pt["y"] as? NSNumber)?.doubleValue ?? 0)
                                minX = min(minX, x); minY = min(minY, y)
                                maxX = max(maxX, x); maxY = max(maxY, y)
                            }
                            let rect = maxX > minX ? toWindowRect(pxX: minX, pxY: minY, pxW: maxX - minX, pxH: maxY - minY) : sliceWindowRect
                            lines.append(CloudOCRLine(text: text, rectInWindow: rect, confidence: 0.96))
                        }
                    }
                }
                completion(.success(lines))
            }.resume()

        case .ocrSpace:
            let key = settings.ocrSpaceAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveKey = key.isEmpty ? "helloworld" : key
            guard let url = URL(string: "https://api.ocr.space/parse/image") else {
                completion(.failure(makeError("Invalid OCR.space URL")))
                return
            }
            let engineNum = [1, 2, 3, 5].contains(settings.ocrSpaceEngine) ? settings.ocrSpaceEngine : 2
            let langParam = ocrSpaceLanguageCode(from: preferredLanguages, engine: engineNum)
            let b64 = "data:image/jpeg;base64,\(prepared.jpegData.base64EncodedString())"
            let bodyPairs: [(String, String)] = [
                ("base64Image", b64),
                ("OCREngine", String(engineNum)),
                ("isOverlayRequired", "true"),
                ("scale", "true"),
                ("detectOrientation", "true"),
                ("language", langParam),
            ]
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue(effectiveKey, forHTTPHeaderField: "apikey")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = formURLEncodedBody(bodyPairs)

            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    completion(.failure(makeError("OCR.space HTTP \(status)")))
                    return
                }
                if let isErr = obj["IsErroredOnProcessing"] as? Bool, isErr {
                    let msgs = (obj["ErrorMessage"] as? [String])?.joined(separator: "; ") ?? "OCR.space failed"
                    completion(.failure(makeError(msgs)))
                    return
                }
                var lines: [CloudOCRLine] = []
                if let results = obj["ParsedResults"] as? [[String: Any]], let first = results.first {
                    if let overlay = first["TextOverlay"] as? [String: Any],
                       let overlayLines = overlay["Lines"] as? [[String: Any]],
                       !overlayLines.isEmpty
                    {
                        for lineObj in overlayLines {
                            let lineText = (lineObj["LineText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                            guard !lineText.isEmpty else { continue }
                            let words = lineObj["Words"] as? [[String: Any]] ?? []
                            if !words.isEmpty {
                                var minX = CGFloat.greatestFiniteMagnitude
                                var minY = CGFloat.greatestFiniteMagnitude
                                var maxX: CGFloat = 0
                                var maxY: CGFloat = 0
                                for w in words {
                                    let l = CGFloat((w["Left"] as? NSNumber)?.doubleValue ?? 0)
                                    let t = CGFloat((w["Top"] as? NSNumber)?.doubleValue ?? 0)
                                    let wd = CGFloat((w["Width"] as? NSNumber)?.doubleValue ?? 0)
                                    let ht = CGFloat((w["Height"] as? NSNumber)?.doubleValue ?? 0)
                                    minX = min(minX, l); minY = min(minY, t)
                                    maxX = max(maxX, l + wd); maxY = max(maxY, t + ht)
                                }
                                let rect = toWindowRect(pxX: minX, pxY: minY, pxW: max(12, maxX - minX), pxH: max(12, maxY - minY))
                                lines.append(CloudOCRLine(text: lineText, rectInWindow: rect, confidence: 0.90))
                            } else {
                                let top = CGFloat((lineObj["MinTop"] as? NSNumber)?.doubleValue ?? 0)
                                let h = CGFloat((lineObj["MaxHeight"] as? NSNumber)?.doubleValue ?? 20)
                                let rect = toWindowRect(pxX: 0, pxY: top, pxW: imgW, pxH: max(12, h))
                                lines.append(CloudOCRLine(text: lineText, rectInWindow: rect, confidence: 0.85))
                            }
                        }
                    } else if let parsedText = (first["ParsedText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !parsedText.isEmpty
                    {
                        lines.append(CloudOCRLine(text: parsedText, rectInWindow: sliceWindowRect, confidence: 0.85))
                    }
                }
                completion(.success(lines))
            }.resume()

        case .baiduOCR:
            let ak = settings.baiduOCRAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let sk = settings.baiduOCRSecretKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ak.isEmpty, !sk.isEmpty else {
                completion(.failure(makeError("Baidu OCR API Key or Secret Key is empty.")))
                return
            }
            fetchBaiduAccessToken(apiKey: ak, secretKey: sk, timeout: timeout) { tokenRes in
                switch tokenRes {
                case let .failure(err):
                    completion(.failure(err))
                case let .success(token):
                    guard let encodedTok = token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                          let url = URL(string: "https://aip.baidubce.com/rest/2.0/ocr/v1/general?access_token=\(encodedTok)")
                    else {
                        completion(.failure(makeError("Invalid Baidu OCR URL")))
                        return
                    }
                    let b64 = prepared.jpegData.base64EncodedString()
                    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
                    req.httpMethod = "POST"
                    req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                    req.httpBody = formURLEncodedBody([
                        ("image", b64),
                        ("language_type", "AUTO"),
                        ("detect_direction", "true"),
                        ("vertexes_location", "false"),
                    ])

                    apiSession.dataTask(with: req) { data, response, error in
                        if let error { completion(.failure(error)); return }
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        guard let data, (200 ..< 300).contains(status),
                              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                        else {
                            completion(.failure(makeError("Baidu OCR HTTP \(status)")))
                            return
                        }
                        if let errMsg = obj["error_msg"] as? String {
                            completion(.failure(makeError("Baidu OCR: \(errMsg)")))
                            return
                        }
                        let results = obj["words_result"] as? [[String: Any]] ?? []
                        var lines: [CloudOCRLine] = []
                        for item in results {
                            guard let text = (item["words"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !text.isEmpty
                            else { continue }
                            if let loc = item["location"] as? [String: Any] {
                                let l = CGFloat((loc["left"] as? NSNumber)?.doubleValue ?? 0)
                                let t = CGFloat((loc["top"] as? NSNumber)?.doubleValue ?? 0)
                                let w = CGFloat((loc["width"] as? NSNumber)?.doubleValue ?? Double(imgW))
                                let h = CGFloat((loc["height"] as? NSNumber)?.doubleValue ?? 20)
                                lines.append(CloudOCRLine(text: text, rectInWindow: toWindowRect(pxX: l, pxY: t, pxW: w, pxH: h), confidence: 0.94))
                            } else {
                                lines.append(CloudOCRLine(text: text, rectInWindow: sliceWindowRect, confidence: 0.90))
                            }
                        }
                        completion(.success(lines))
                    }.resume()
                }
            }

        case .youdaoOCR:
            let rawKey = settings.youdaoOCRAppKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let rawSec = settings.youdaoOCRAppSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = rawKey.isEmpty ? settings.youdaoAppKey.trimmingCharacters(in: .whitespacesAndNewlines) : rawKey
            let secret = rawSec.isEmpty ? settings.youdaoAppSecret.trimmingCharacters(in: .whitespacesAndNewlines) : rawSec
            guard !key.isEmpty, !secret.isEmpty, let url = URL(string: "https://openapi.youdao.com/ocrapi") else {
                completion(.failure(makeError("Youdao OCR AppKey or AppSecret is empty.")))
                return
            }
            let b64 = prepared.jpegData.base64EncodedString()
            let salt = UUID().uuidString
            let curtime = String(Int(Date().timeIntervalSince1970))
            let signInput = b64.count <= 20 ? b64 : "\(b64.prefix(10))\(b64.count)\(b64.suffix(10))"
            let sign = sha256Hex("\(key)\(signInput)\(salt)\(curtime)\(secret)")

            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = formURLEncodedBody([
                ("img", b64),
                ("langType", "auto"),
                ("detectType", "10012"),
                ("imageType", "1"),
                ("appKey", key),
                ("salt", salt),
                ("sign", sign),
                ("signType", "v3"),
                ("curtime", curtime),
                ("docType", "json"),
            ])

            apiSession.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                else {
                    completion(.failure(makeError("Youdao OCR HTTP \(status)")))
                    return
                }
                if let errCode = obj["errorCode"] as? String, errCode != "0" {
                    completion(.failure(makeError("Youdao OCR errorCode \(errCode)")))
                    return
                }
                var lines: [CloudOCRLine] = []
                if let resObj = obj["Result"] as? [String: Any],
                   let regions = resObj["regions"] as? [[String: Any]]
                {
                    for region in regions {
                        for line in (region["lines"] as? [[String: Any]] ?? []) {
                            guard let text = (line["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                                  !text.isEmpty
                            else { continue }
                            if let bbox = line["boundingBox"] as? String {
                                let nums = bbox.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                                if nums.count >= 8 {
                                    let xs = [nums[0], nums[2], nums[4], nums[6]]
                                    let ys = [nums[1], nums[3], nums[5], nums[7]]
                                    let minX = CGFloat(xs.min() ?? 0)
                                    let maxX = CGFloat(xs.max() ?? Double(imgW))
                                    let minY = CGFloat(ys.min() ?? 0)
                                    let maxY = CGFloat(ys.max() ?? Double(imgH))
                                    lines.append(CloudOCRLine(text: text, rectInWindow: toWindowRect(pxX: minX, pxY: minY, pxW: max(12, maxX - minX), pxH: max(12, maxY - minY)), confidence: 0.92))
                                    continue
                                }
                            }
                            lines.append(CloudOCRLine(text: text, rectInWindow: sliceWindowRect, confidence: 0.90))
                        }
                    }
                }
                completion(.success(lines))
            }.resume()

        default:
            completion(.failure(makeError("\(engine.shortName) runs on-device via ScreenTextScanner.")))
        }
    }

    public static func testOCREngine(
        engine: OmniTranslateOCREngine,
        settings: OmniTranslateSettings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        if !engine.isCloudEngine {
            completion(.success("\(engine.displayName) is ready on-device (no API key required)."))
            return
        }
        // Render a crisp synthetic test card in memory to verify the Cloud OCR endpoint end-to-end
        let size = CGSize(width: 320, height: 100)
        let img = UIGraphicsImageRenderer(size: size).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 28, weight: .bold),
                .foregroundColor: UIColor.black,
            ]
            ("OmniTranslate OCR 123" as NSString).draw(at: CGPoint(x: 20, y: 32), withAttributes: attrs)
        }
        guard let cg = img.cgImage else {
            completion(.failure(makeError("Failed to create test OCR image")))
            return
        }
        performCloudOCR(
            cgImage: cg,
            sliceWindowRect: CGRect(origin: .zero, size: size),
            engine: engine,
            preferredLanguages: settings.ocrPreferredLanguages,
            settings: settings
        ) { res in
            switch res {
            case let .success(lines):
                let joined = lines.map(\.text).joined(separator: " ")
                if joined.isEmpty {
                    completion(.success("Connected to \(engine.shortName) (0 lines returned on sample)."))
                } else {
                    completion(.success("OK (\(engine.shortName)): \"\(joined)\""))
                }
            case let .failure(err):
                completion(.failure(err))
            }
        }
    }

    private static func prepareOCRJPEG(from cgImage: CGImage, maxDimension: CGFloat, quality: CGFloat) -> (jpegData: Data, pixelWidth: Int, pixelHeight: Int)? {
        let origW = CGFloat(cgImage.width)
        let origH = CGFloat(cgImage.height)
        guard origW >= 2, origH >= 2 else { return nil }
        let scale = min(1.0, maxDimension / max(origW, origH))
        let targetW = max(2, Int(round(origW * scale)))
        let targetH = max(2, Int(round(origH * scale)))
        let uiImg: UIImage
        if scale < 0.99 {
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1.0
            fmt.opaque = true
            uiImg = UIGraphicsImageRenderer(size: CGSize(width: targetW, height: targetH), format: fmt).image { _ in
                UIImage(cgImage: cgImage).draw(in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            }
        } else {
            uiImg = UIImage(cgImage: cgImage)
        }
        guard let data = uiImg.jpegData(compressionQuality: quality) else { return nil }
        return (data, targetW, targetH)
    }

    private static func joinTokensForOCR(_ tokens: [String]) -> String {
        guard let first = tokens.first else { return "" }
        @inline(__always)
        func isCJK(_ s: UnicodeScalar?) -> Bool {
            guard let v = s?.value else { return false }
            return (0x4E00 ... 0x9FFF).contains(v)
                || (0x3040 ... 0x30FF).contains(v)
                || (0xAC00 ... 0xD7AF).contains(v)
                || (0x3000 ... 0x303F).contains(v)
                || (0xFF00 ... 0xFFEF).contains(v)
        }
        var out = first
        for tok in tokens.dropFirst() where !tok.isEmpty {
            let noSpace = isCJK(out.unicodeScalars.last) && isCJK(tok.unicodeScalars.first)
            out += (noSpace ? "" : " ") + tok
        }
        return out
    }

    private static func rectFromGoogleVertices(_ poly: [String: Any]?, converter: (CGFloat, CGFloat, CGFloat, CGFloat) -> CGRect) -> CGRect? {
        guard let verts = poly?["vertices"] as? [[String: Any]], !verts.isEmpty else { return nil }
        var minX = CGFloat.greatestFiniteMagnitude
        var minY = CGFloat.greatestFiniteMagnitude
        var maxX: CGFloat = 0
        var maxY: CGFloat = 0
        for v in verts {
            let x = CGFloat((v["x"] as? NSNumber)?.doubleValue ?? 0)
            let y = CGFloat((v["y"] as? NSNumber)?.doubleValue ?? 0)
            minX = min(minX, x); minY = min(minY, y)
            maxX = max(maxX, x); maxY = max(maxY, y)
        }
        guard maxX > minX, maxY > minY else { return nil }
        return converter(minX, minY, maxX - minX, maxY - minY)
    }

    private static func ocrSpaceLanguageCode(from langs: [String], engine: Int) -> String {
        if engine == 2 || engine == 3 {
            return "auto"
        }
        let first = (langs.first ?? "eng").lowercased()
        if first.hasPrefix("ja") { return "jpn" }
        if first.hasPrefix("zh-hant") || first.hasPrefix("zh-tw") || first.hasPrefix("zh-hk") { return "cht" }
        if first.hasPrefix("zh") { return "chs" }
        if first.hasPrefix("ko") { return "kor" }
        if first.hasPrefix("vi") { return "vie" }
        if first.hasPrefix("fr") { return "fre" }
        if first.hasPrefix("de") { return "ger" }
        if first.hasPrefix("es") { return "spa" }
        if first.hasPrefix("ru") { return "rus" }
        if first.hasPrefix("th") { return "tha" }
        return "eng"
    }

    private static func fetchBaiduAccessToken(
        apiKey: String,
        secretKey: String,
        timeout: TimeInterval,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        tokenLock.lock()
        if let cached = cachedBaiduToken, cached.apiKey == apiKey, cached.expiresAt > Date().addingTimeInterval(60) {
            tokenLock.unlock()
            completion(.success(cached.token))
            return
        }
        tokenLock.unlock()

        var comps = URLComponents(string: "https://aip.baidubce.com/oauth/2.0/token")
        comps?.queryItems = [
            URLQueryItem(name: "grant_type", value: "client_credentials"),
            URLQueryItem(name: "client_id", value: apiKey),
            URLQueryItem(name: "client_secret", value: secretKey),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Baidu OAuth URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        apiSession.dataTask(with: req) { data, response, error in
            if let error { completion(.failure(error)); return }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tok = obj["access_token"] as? String, !tok.isEmpty
            else {
                completion(.failure(makeError("Baidu OAuth HTTP \(status)")))
                return
            }
            let ttl = (obj["expires_in"] as? TimeInterval) ?? 2592000
            tokenLock.lock()
            cachedBaiduToken = (apiKey, tok, Date().addingTimeInterval(ttl))
            tokenLock.unlock()
            completion(.success(tok))
        }.resume()
    }
}
