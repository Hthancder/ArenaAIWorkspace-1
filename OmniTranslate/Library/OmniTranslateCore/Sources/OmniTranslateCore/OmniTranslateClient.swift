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

public enum OmniTranslateClient {
    public struct ResolvedEndpoint {
        public let engine: OmniTranslateEngineKind
        public let chatURL: URL?
        public let modelsURL: URL?
        public let apiKey: String
        public let model: String
        public let visionModel: String
        public let timeoutSeconds: TimeInterval
        public let isAIGate: Bool
    }

    // Cached Microsoft Edge free translator JWT
    private static var cachedEdgeToken: String?
    private static var cachedEdgeTokenExpiresAt: Date = .distantPast
    private static let tokenLock = NSLock()

    // MARK: - Endpoint Resolution

    public static func resolveEndpoint(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.effectiveSettings(),
        overrideProfile: OmniTranslateProviderProfile? = nil,
        overrideEngine: OmniTranslateEngineKind? = nil,
        completion: @escaping (Result<ResolvedEndpoint, Error>) -> Void
    ) {
        let engine = overrideEngine ?? settings.engineKind
        let prof = overrideProfile ?? settings.activeProfile

        let customKey = (prof?.apiKey ?? settings.apiKey).trimmingCharacters(in: .whitespacesAndNewlines)
        let customBase = (prof?.baseURL ?? settings.baseURL).trimmingCharacters(in: .whitespacesAndNewlines)
        let customModel = (prof?.model ?? settings.model).trimmingCharacters(in: .whitespacesAndNewlines)
        let customVision = (prof?.visionModel ?? settings.visionModel).trimmingCharacters(in: .whitespacesAndNewlines)
        let pathMode = prof?.pathMode ?? settings.pathMode

        let effectiveModel = customModel.isEmpty ? "gpt-4o-mini" : customModel
        let effectiveVision = customVision.isEmpty ? effectiveModel : customVision
        let timeout = TimeInterval(max(5, min(180, settings.timeoutSeconds)))

        switch engine {
        case .googleFree, .googleWeb, .microsoftBing, .deepl, .yandex, .youdao, .tencent:
            completion(.success(ResolvedEndpoint(
                engine: engine,
                chatURL: nil,
                modelsURL: nil,
                apiKey: "",
                model: engine.shortName,
                visionModel: engine.shortName,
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
                        timeoutSeconds: timeout,
                        isAIGate: true
                    )))
                } else {
                    completion(.failure(makeError("OmniAI (AIGate) daemon not found on port 5540.")))
                }
            }

        case .auto:
            let isLocalNoKey = customBase.contains("127.0.0.1") || customBase.contains("localhost") || customBase.contains(":11434") || customBase.contains(":1234")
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
                case .googleFree, .googleWeb, .microsoftBing, .deepl, .yandex, .youdao, .tencent:
                    if imageJPEGData != nil {
                        completion(.failure(makeError("\(ep.engine.shortName) does not support Vision image input. Switch to an AI Profile with Vision support.")))
                        return
                    }
                    let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                    executeNonAIEngine(ep.engine, userPrompt: userPrompt, targetLanguage: lang, settings: settings) { res in
                        if case .failure = res, allowFallback, let fb = settings.fallbackEngine.asEngineKind, fb != ep.engine {
                            executeNonAIEngine(fb, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                        } else {
                            completion(res)
                        }
                    }

                case .customAIProfile, .aigate, .auto:
                    guard let chatURL = ep.chatURL else {
                        completion(.failure(makeError("Missing chat completion URL.")))
                        return
                    }
                    executeOpenAICompatChat(
                        ep: ep,
                        chatURL: chatURL,
                        systemPrompt: systemPrompt,
                        userPrompt: userPrompt,
                        imageJPEGData: imageJPEGData,
                        temperature: temperature,
                        settings: settings
                    ) { res in
                        if case .failure = res, allowFallback, imageJPEGData == nil, let fb = settings.fallbackEngine.asEngineKind {
                            let lang = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                            executeNonAIEngine(fb, userPrompt: userPrompt, targetLanguage: lang, settings: settings, completion: completion)
                        } else {
                            completion(res)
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
            allowFallback: false
        ) { result in
            switch result {
            case let .failure(err):
                completion(.failure(err))
            case let .success(raw):
                let parsed = parseVisionDetectionsJSON(raw)
                if !parsed.isEmpty {
                    completion(.success(parsed))
                } else {
                    let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    if clean == "[]" || clean.isEmpty {
                        completion(.success([]))
                    } else {
                        // Graceful fallback if the vision model replied plain text instead of JSON boxes
                        let fallback = VisionScreenDetection(
                            normalizedRect: CGRect(x: 0.08, y: 0.72, width: 0.84, height: 0.18),
                            originalText: "(Vision AI)",
                            translatedText: clean
                        )
                        completion(.success([fallback]))
                    }
                }
            }
        }
    }

    private static func parseVisionDetectionsJSON(_ raw: String) -> [VisionScreenDetection] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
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

    // MARK: - OpenAI-Compatible Execution (with Seed, Thinking & Penalties)

    private static func executeOpenAICompatChat(
        ep: ResolvedEndpoint,
        chatURL: URL,
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data?,
        temperature: Double?,
        settings: OmniTranslateSettings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        var userMessage: [String: Any]
        if let imageJPEGData {
            let b64 = imageJPEGData.base64EncodedString()
            userMessage = [
                "role": "user",
                "content": [
                    ["type": "text", "text": userPrompt],
                    ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]],
                ],
            ]
        } else {
            userMessage = [
                "role": "user",
                "content": userPrompt,
            ]
        }

        let activeModel = imageJPEGData != nil ? ep.visionModel : ep.model
        let temp = temperature ?? settings.temperature
        var payload: [String: Any] = [
            "model": activeModel,
            "temperature": max(0.0, min(2.0, temp)),
            "stream": false,
            "messages": [
                ["role": "system", "content": systemPrompt],
                userMessage,
            ],
        ]
        if settings.topP > 0.0 && settings.topP < 1.0 {
            payload["top_p"] = settings.topP
        }
        if settings.maxTokens >= 64 {
            payload["max_tokens"] = settings.maxTokens
        }
        if settings.useSeed {
            payload["seed"] = settings.seedValue
        }
        if abs(settings.frequencyPenalty) > 0.001 {
            payload["frequency_penalty"] = settings.frequencyPenalty
        }
        if abs(settings.presencePenalty) > 0.001 {
            payload["presence_penalty"] = settings.presencePenalty
        }
        if settings.thinkingEnabled && settings.thinkingEffort != .off {
            payload["reasoning_effort"] = settings.thinkingEffort.rawValue
        } else if !settings.thinkingEnabled && settings.thinkingEffort == .off {
            // Hints compatible with reasoning/hybrid servers when thinking is disabled
            if activeModel.lowercased().contains("qwen3") {
                payload["enable_thinking"] = false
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
        req.httpBody = bodyData

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error {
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
                completion(.failure(makeError("HTTP \(status): \(String(snippet.prefix(240)))")))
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
                completion(.failure(makeError("Model returned empty content")))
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
                if isNumbered {
                    let formatted = translatedItems.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
                    completion(.success(formatted))
                } else {
                    completion(.success(translatedItems.joined(separator: "\n")))
                }
            }
        }

        switch engine {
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
            URLQueryItem(name: "q", value: joined),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Google GTX URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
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
        var qItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
        ]
        for item in items {
            qItems.append(URLQueryItem(name: "q", value: item))
        }
        comps?.queryItems = qItems
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Google Web URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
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

                URLSession.shared.dataTask(with: req) { data, response, error in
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
        URLSession.shared.dataTask(with: req) { data, response, error in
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
            URLSession.shared.dataTask(with: req) { respData, response, error in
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

        URLSession.shared.dataTask(with: req) { data, response, error in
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
            URLSession.shared.dataTask(with: req) { data, response, error in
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

        URLSession.shared.dataTask(with: req) { data, response, error in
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

            URLSession.shared.dataTask(with: req) { data, response, error in
                if let error { completion(.failure(error)); return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data, (200 ..< 300).contains(status),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let trans = obj["translation"] as? [String]
                else {
                    completion(.failure(makeError("Youdao OpenAPI HTTP \(status)")))
                    return
                }
                completion(.success(splitSeparatedResult(trans.joined(separator: "\n"), expectedCount: items.count)))
            }.resume()
            return
        }

        // Free Youdao Web JSON endpoint
        var comps = URLComponents(string: "https://fanyi.youdao.com/translate")
        comps?.queryItems = [
            URLQueryItem(name: "doctype", value: "json"),
            URLQueryItem(name: "type", value: "AUTO"),
            URLQueryItem(name: "i", value: joined),
        ]
        guard let url = comps?.url else {
            completion(.failure(makeError("Invalid Youdao Web URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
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

        URLSession.shared.dataTask(with: req) { data, response, error in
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

    private static func splitSeparatedResult(_ combined: String, expectedCount: Int) -> [String] {
        guard expectedCount > 1 else {
            return [combined.trimmingCharacters(in: .whitespacesAndNewlines)]
        }
        let parts = combined
            .components(separatedBy: "===OTSEP===")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        if parts.count == expectedCount {
            return parts
        }
        let lines = combined.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.contains("OTSEP") }
        if lines.count == expectedCount {
            return lines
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
                URLSession.shared.dataTask(with: req) { data, response, error in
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
        guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first else {
            return ""
        }
        if let msg = first["message"] as? [String: Any] {
            if let str = msg["content"] as? String {
                return str
            }
            if let arr = msg["content"] as? [[String: Any]] {
                let parts = arr.compactMap { $0["text"] as? String }
                if !parts.isEmpty { return parts.joined() }
            }
        }
        if let text = first["text"] as? String {
            return text
        }
        return ""
    }

    private static func checkAIGateEndpoint(timeout: TimeInterval, completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "http://127.0.0.1:5540/metrics?query=status") else {
            completion(false)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: min(2.0, timeout))
        req.httpMethod = "GET"
        URLSession.shared.dataTask(with: req) { data, response, error in
            let ok = error == nil && ((response as? HTTPURLResponse)?.statusCode ?? 0) == 200 && (data?.isEmpty == false)
            completion(ok)
        }.resume()
    }

    public static func buildEndpointURL(base: String, suffix: String, mode: OmniTranslatePathMode) -> URL? {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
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
        if let url = URL(string: trimmed) {
            let last = url.lastPathComponent.lowercased()
            let hasVersion = (last.hasPrefix("v") && last.dropFirst().allSatisfy(\.isNumber)) || last == "openai"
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

    private static func makeError(_ message: String) -> NSError {
        NSError(domain: "OmniTranslate", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
