//
//  OmniTranslateClient.swift
//  OmniTranslateCore
//

import Foundation
import UIKit

public enum OmniTranslateClient {
    public struct ResolvedEndpoint {
        public let chatURL: URL
        public let modelsURL: URL?
        public let apiKey: String
        public let model: String
        public let timeoutSeconds: TimeInterval
        public let isAIGate: Bool
    }

    public static func resolveEndpoint(
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<ResolvedEndpoint, Error>) -> Void
    ) {
        let customKey = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let customBase = settings.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let customModel = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeout = TimeInterval(max(8, min(120, settings.timeoutSeconds)))

        switch settings.providerSource {
        case .custom:
            if customBase.isEmpty {
                completion(.failure(makeError("OmniTranslate Base URL is empty. Configure it in Settings -> OmniTranslate.")))
                return
            }
            guard let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: settings.pathMode) else {
                completion(.failure(makeError("Invalid Base URL: \(customBase)")))
                return
            }
            let modelsURL = buildEndpointURL(base: customBase, suffix: "models", mode: settings.pathMode)
            completion(.success(ResolvedEndpoint(
                chatURL: chatURL,
                modelsURL: modelsURL,
                apiKey: customKey,
                model: customModel.isEmpty ? "gpt-4o-mini" : customModel,
                timeoutSeconds: timeout,
                isAIGate: false
            )))

        case .aigate:
            checkAIGateEndpoint(timeout: timeout) { ok in
                if ok, let url = URL(string: "http://127.0.0.1:5540/v1/chat/completions") {
                    completion(.success(ResolvedEndpoint(
                        chatURL: url,
                        modelsURL: URL(string: "http://127.0.0.1:5540/v1/models"),
                        apiKey: "user_activated_token",
                        model: "user_activated_model",
                        timeoutSeconds: timeout,
                        isAIGate: true
                    )))
                } else {
                    completion(.failure(makeError("OmniAI (AIGate) daemon is not running on port 5540. Switch Provider Mode to Custom API in Settings -> OmniTranslate.")))
                }
            }

        case .auto:
            if !customKey.isEmpty,
               !customBase.isEmpty,
               let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: settings.pathMode)
            {
                let modelsURL = buildEndpointURL(base: customBase, suffix: "models", mode: settings.pathMode)
                completion(.success(ResolvedEndpoint(
                    chatURL: chatURL,
                    modelsURL: modelsURL,
                    apiKey: customKey,
                    model: customModel.isEmpty ? "gpt-4o-mini" : customModel,
                    timeoutSeconds: timeout,
                    isAIGate: false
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
                        timeoutSeconds: timeout,
                        isAIGate: true
                    )))
                } else if !customBase.isEmpty,
                          let chatURL = buildEndpointURL(base: customBase, suffix: "chat/completions", mode: settings.pathMode),
                          !customBase.contains("api.openai.com") || !customKey.isEmpty
                {
                    completion(.success(ResolvedEndpoint(
                        chatURL: chatURL,
                        modelsURL: buildEndpointURL(base: customBase, suffix: "models", mode: settings.pathMode),
                        apiKey: customKey,
                        model: customModel.isEmpty ? "gpt-4o-mini" : customModel,
                        timeoutSeconds: timeout,
                        isAIGate: false
                    )))
                } else {
                    completion(.failure(makeError("No API Key configured. Open Settings -> OmniTranslate to enter your API key or enable OmniAI.")))
                }
            }
        }
    }

    public static func chatCompletion(
        systemPrompt: String,
        userPrompt: String,
        imageJPEGData: Data? = nil,
        temperature: Double = 0.15,
        settings: OmniTranslateSettings = OmniTranslateConfig.shared.settings,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        resolveEndpoint(settings: settings) { resolved in
            switch resolved {
            case let .failure(err):
                completion(.failure(err))
            case let .success(ep):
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

                let extraSys = settings.customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                let finalSystem = extraSys.isEmpty ? systemPrompt : "\(systemPrompt)\n\nAdditional preference:\n\(extraSys)"

                let payload: [String: Any] = [
                    "model": ep.model,
                    "temperature": temperature,
                    "stream": false,
                    "messages": [
                        ["role": "system", "content": finalSystem],
                        userMessage,
                    ],
                ]

                guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
                    completion(.failure(makeError("Failed to encode JSON payload")))
                    return
                }

                var req = URLRequest(url: ep.chatURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: ep.timeoutSeconds)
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
                    let cleaned = OmniTranslateConfig.stripThinkingTags(from: extracted)
                    if cleaned.isEmpty {
                        completion(.failure(makeError("Model returned empty content")))
                    } else {
                        completion(.success(cleaned))
                    }
                }.resume()
            }
        }
    }

    public static func fetchModels(
        settings: OmniTranslateSettings,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        resolveEndpoint(settings: settings) { resolved in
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
        // Check if path already ends with a version segment like /v1, /v2, /v4, /openai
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
