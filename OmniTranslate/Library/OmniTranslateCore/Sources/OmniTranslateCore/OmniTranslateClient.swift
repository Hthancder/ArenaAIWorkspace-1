//
//  OmniTranslateClient.swift
//  OmniTranslateCore
//

import Foundation
import UIKit

public enum OmniTranslateClient {
    public struct ResolvedEndpoint {
        public let chatURL: URL?
        public let modelsURL: URL?
        public let apiKey: String
        public let model: String
        public let visionModel: String
        public let timeoutSeconds: TimeInterval
        public let isAIGate: Bool
        public let isGoogleFree: Bool
    }

    public static func resolveEndpoint(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<ResolvedEndpoint, Error>) -> Void
    ) {
        let customKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let customBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let customModel = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let customVision = settings.visionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveModel = customModel.isEmpty ? "gpt-4o-mini" : customModel
        let effectiveVision = customVision.isEmpty ? effectiveModel : customVision
        let timeout = TimeInterval(max(6, min(120, settings.timeoutSeconds)))

        switch settings.providerSource {
        case .googleFree:
            completion(.success(ResolvedEndpoint(
                chatURL: nil,
                modelsURL: nil,
                apiKey: "",
                model: "google-translate-free",
                visionModel: "google-translate-free",
                timeoutSeconds: timeout,
                isAIGate: false,
                isGoogleFree: true
            )))

        case .custom:
            guard !customBase.isEmpty else {
                completion(.failure(makeError("Base URL is empty. Configure it in Settings -> OmniTranslate.")))
                return
            }
            guard let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: settings.pathMode) else {
                completion(.failure(makeError("Invalid Base URL: \(customBase)")))
                return
            }
            completion(.success(ResolvedEndpoint(
                chatURL: chatURL,
                modelsURL: buildEndpointURL(base: customBase, suffix: "models", mode: settings.pathMode),
                apiKey: customKey,
                model: effectiveModel,
                visionModel: effectiveVision,
                timeoutSeconds: timeout,
                isAIGate: false,
                isGoogleFree: false
            )))

        case .aigate:
            checkAIGateEndpoint(timeout: timeout) { ok in
                if ok, let url = URL(string: "http://127.0.0.1:5540/v1/chat/completions") {
                    completion(.success(ResolvedEndpoint(
                        chatURL: url,
                        modelsURL: URL(string: "http://127.0.0.1:5540/v1/models"),
                        apiKey: "user_activated_token",
                        model: "user_activated_model",
                        visionModel: "user_activated_model",
                        timeoutSeconds: timeout,
                        isAIGate: true,
                        isGoogleFree: false
                    )))
                } else {
                    completion(.failure(makeError("OmniAI (AIGate) daemon not found on port 5540.")))
                }
            }

        case .auto:
            let isLocalNoKeyEndpoint = customBase.contains("127.0.0.1") || customBase.contains("localhost") || customBase.contains(":11434")
            if (!customKey.isEmpty || isLocalNoKeyEndpoint),
               !customBase.isEmpty,
               let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: settings.pathMode)
            {
                completion(.success(ResolvedEndpoint(
                    chatURL: chatURL,
                    modelsURL: buildEndpointURL(base: customBase, suffix: "models", mode: settings.pathMode),
                    apiKey: customKey,
                    model: effectiveModel,
                    visionModel: effectiveVision,
                    timeoutSeconds: timeout,
                    isAIGate: false,
                    isGoogleFree: false
                )))
                return
            }
            checkAIGateEndpoint(timeout: timeout) { ok in
                if ok, let url = URL(string: "http://127.0.0.1:5540/v1/chat/completions") {
                    completion(.success(ResolvedEndpoint(
                        chatURL: url,
                        modelsURL: URL(string: "http://127.0.0.1:5540/v1/models"),
                        apiKey: "user_activated_token",
                        model: "user_activated_model",
                        visionModel: "user_activated_model",
                        timeoutSeconds: timeout,
                        isAIGate: true,
                        isGoogleFree: false
                    )))
                } else {
                    // Seamless no-key fallback: Google Translate Free
                    completion(.success(ResolvedEndpoint(
                        chatURL: nil,
                        modelsURL: nil,
                        apiKey: "",
                        model: "google-translate-free",
                        visionModel: "google-translate-free",
                        timeoutSeconds: timeout,
                        isAIGate: false,
                        isGoogleFree: true
                    )))
                }
            }
        }
    }

    public static func buildGameSystemPrompt(
        targetLanguage: String,
        glossary: String,
        recentHistory: [(original: String, translated: String)] = [],
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        numberedBatch: Bool = true
    ) -> String {
        let lang = targetLanguage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Vietnamese"
            : targetLanguage
        let glossaryTrimmed = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        let glossaryClause = glossaryTrimmed.isEmpty
            ? ""
            : "Game context / glossary / character terms: \(glossaryTrimmed)"

        let coreInstruction: String
        switch settings.promptStyle {
        case .conciseGameUI:
            coreInstruction = """
            You are a fast, accurate real-time game & UI translator.
            Translate each line into natural, concise \(lang) so it fits cleanly over game HUD labels, buttons, menus, and dialogue boxes.
            Preserve proper names, numbers, skill names, stats, and symbols. If a line is already in \(lang), keep it unchanged.
            \(glossaryClause)
            """
        case .naturalRPG:
            coreInstruction = """
            You are a literary RPG & visual novel localizer.
            Translate each line into expressive, natural \(lang) matching character tone and narrative flow. Keep pronouns consistent across dialogue.
            Preserve skill names, stats, and formatting tags. If already in \(lang), keep it unchanged.
            \(glossaryClause)
            """
        case .mangaComic:
            coreInstruction = """
            You are a manga & comic translator.
            Translate each speech bubble into natural, punchy \(lang) preserving emotion, sound effects context, and casual/polite nuances.
            Keep translations compact so they fit cleanly inside speech bubbles.
            \(glossaryClause)
            """
        case .literalLearning:
            coreInstruction = """
            Translate accurately and faithfully into \(lang), preserving original phrasing and terminology without omitting nuance.
            \(glossaryClause)
            """
        case .custom:
            let tpl = settings.customPromptTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
            if tpl.isEmpty {
                coreInstruction = "Translate into natural \(lang). \(glossaryClause)"
            } else {
                coreInstruction = tpl
                    .replacingOccurrences(of: "{targetLanguage}", with: lang)
                    .replacingOccurrences(of: "{glossary}", with: glossaryClause)
            }
        }

        var parts = [coreInstruction.trimmingCharacters(in: .whitespacesAndNewlines)]

        let maxHist = max(0, min(6, settings.contextWindowLines))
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

    public static func chatCompletion(
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data? = nil,
        targetLanguageForFreeFallback: String? = nil,
        temperature: Double? = nil,
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        resolveEndpoint(settings: settings) { resolved in
            switch resolved {
            case let .failure(err):
                completion(.failure(err))
            case let .success(ep):
                if ep.isGoogleFree {
                    if imageJPEGData != nil {
                        completion(.failure(makeError("Vision screenshot requires a Custom AI or OmniAI endpoint (not available on Google Translate Free).")))
                        return
                    }
                    let langName = targetLanguageForFreeFallback ?? settings.defaultTargetLanguage
                    translateWithGoogleFree(userPrompt: userPrompt, targetLanguage: langName, timeout: ep.timeoutSeconds, completion: completion)
                    return
                }

                guard let chatURL = ep.chatURL else {
                    completion(.failure(makeError("Missing chat completion URL.")))
                    return
                }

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
                    "temperature": max(0.0, min(1.5, temp)),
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
        }
    }

    // MARK: - Google Translate Free (GTX) Fallback

    private static func translateWithGoogleFree(
        userPrompt: String,
        targetLanguage: String,
        timeout: TimeInterval,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let tl = googleLanguageCode(for: targetLanguage)
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: userPrompt),
        ]
        guard let url = components?.url else {
            completion(.failure(makeError("Invalid Google Translate request URL")))
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard let data, (200 ..< 300).contains(status),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
                  let segments = root.first as? [Any]
            else {
                completion(.failure(makeError("Google Translate Free HTTP \(status)")))
                return
            }
            var out = ""
            for seg in segments {
                if let pair = seg as? [Any], let translatedPiece = pair.first as? String {
                    out += translatedPiece
                }
            }
            let trimmed = out.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                completion(.failure(makeError("Google Translate returned empty response")))
            } else {
                completion(.success(trimmed))
            }
        }.resume()
    }

    private static func googleLanguageCode(for name: String) -> String {
        switch name.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "vietnamese", "vi": return "vi"
        case "english", "en": return "en"
        case "chinese", "zh", "zh-cn", "zh-hans": return "zh-CN"
        case "japanese", "ja": return "ja"
        case "korean", "ko": return "ko"
        case "thai", "th": return "th"
        case "indonesian", "id": return "id"
        case "french", "fr": return "fr"
        case "german", "de": return "de"
        case "spanish", "es": return "es"
        default: return name.count <= 5 ? name : "vi"
        }
    }

    public static func testConnection(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        let start = CFAbsoluteTimeGetCurrent()
        chatCompletion(
            systemPrompt: "Reply with exactly: OK",
            userPrompt: "OK",
            targetLanguageForFreeFallback: "English",
            temperature: 0.0,
            settings: settings
        ) { result in
            let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - start) * 1000).rounded())
            DispatchQueue.main.async {
                switch result {
                case let .success(reply):
                    let preview = String(reply.prefix(36)).replacingOccurrences(of: "\n", with: " ")
                    completion(.success("Connected (\(elapsedMs) ms): \(preview)"))
                case let .failure(err):
                    completion(.failure(err))
                }
            }
        }
    }

    public static func fetchModels(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        resolveEndpoint(settings: settings) { resolved in
            switch resolved {
            case let .failure(err):
                completion(.failure(err))
            case let .success(ep):
                if ep.isGoogleFree {
                    completion(.success(["google-translate-free"]))
                    return
                }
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
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let list = obj["data"] as? [[String: Any]]
                    else {
                        let bodyStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        completion(.failure(makeError("HTTP \(status) fetching models \(String(bodyStr.prefix(120)))")))
                        return
                    }
                    let ids = list.compactMap { $0["id"] as? String }.sorted()
                    completion(.success(ids))
                }.resume()
            }
        }
    }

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
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: min(2.5, timeout))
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

    private static func makeError(_ message: String) -> NSError {
        NSError(domain: "OmniTranslate", code: -1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
