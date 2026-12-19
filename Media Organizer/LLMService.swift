//
//  LLMService.swift
//  Media Organizer
//

import Foundation

// MARK: - THE MAIN AI ROUTER
actor LLMService {

    static let shared = LLMService(config: LLMConfig(engineType: .appleIntelligence, endpoint: URL(string: "http://localhost")!, apiKey: "", model: "", namingTemplate: "Descriptive Name", customInstructions: ""))

    func getSuggestedName(for url: URL, contentPreview: String?) async -> String {
        do {
            let metadata = try await analyzeFile(name: url.deletingPathExtension().lastPathComponent, contentPreview: contentPreview)
            return metadata.proposedName
        } catch {
            return url.deletingPathExtension().lastPathComponent
        }
    }

    var config: LLMConfig

    init(config: LLMConfig) {
        self.config = config
    }

    func analyzeFile(name: String, contentPreview: String?) async throws -> FileMetadata {
        print("🔍 LLMService: Analyzing '\(name)' using \(config.engineType.displayName)...")

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let todayDate = formatter.string(from: Date())

        let systemPrompt = """
        You name files. Input: filename + forensic metadata (OCR, Vision labels, EXIF, audio tags). Output: clean, descriptive name + category + tags.

        RULES:
        - proposedName: "[Subject] - [Detail] - [Context]" format. Title Case. Max 80 chars. No extension. Strip junk (hex, timestamps, "final", "copy", "IMG_", "Screenshot ...").
        - category: ONE of — Characters, Vehicles, Nature, Food, Architecture, Documents, Finance, Music, Videos, GIFs, Screenshots, Photos, Art, Memes, Sports, Animals, People, Misc.
        - tags: 3–7 short keywords.
        - description: 1 factual sentence.
        - artist/title/album: only for music. Null otherwise.
        - Never copy section headers or field labels from the input into a name (for example MEDIA METADATA, IMAGE FORENSICS DNA, OCR Detected Text, Duration). For a recording with no tags, use its file name plus what you know, such as its length.

        EXAMPLES (invented files, only to show the shape of an answer; never reuse their words):

        IN: "IMG_0001.jpg" + Vision: horse, field, fence, sunset
        OUT: {"proposedName": "Brown Horse - Standing by Fence - Sunset", "category": "Animals", "tags": ["Horse", "Field", "Sunset"], "description": "A brown horse standing by a fence at sunset.", "artist": null, "title": null, "album": null}

        IN: "Screenshot 0000.png" + OCR: "Receipt Corner Bakery Total $12.40 May 2"
        OUT: {"proposedName": "Corner Bakery Receipt - May 2 - $12.40", "category": "Finance", "tags": ["Receipt", "Bakery"], "description": "Corner Bakery receipt for $12.40.", "artist": null, "title": null, "album": null}

        IN: "audio_0.m4a" + ID3: Artist=Example Band, Album=Sample Album, Title=Demo Song
        OUT: {"proposedName": "Example Band - Demo Song - Sample Album", "category": "Music", "tags": ["Example Band", "Sample Album"], "description": "Demo Song by Example Band.", "artist": "Example Band", "title": "Demo Song", "album": "Sample Album"}

        Use ONLY what appears in the input. If the input has no artist, title or album, leave them null and name the file from what it contains.

        NAMING TEMPLATE: "\(config.namingTemplate)"
        USER INSTRUCTIONS: \(config.customInstructions.isEmpty ? "(none)" : config.customInstructions)
        (Date: \(todayDate))

        OUTPUT: Valid JSON only, one object, with exactly these keys (use null for artist, title, album when not music):
        {"proposedName": "...", "category": "...", "tags": ["..."], "description": "...", "artist": null, "title": null, "album": null}
        """

        // Cap content at 2500 chars so we never blow past the model's context window.
        let trimmedContent = (contentPreview ?? "No content preview available.").prefix(2500)
        let userPrompt = "FILE TO ORGANIZE:\n- Raw Filename: \(name)\n- Content Snippet: \(trimmedContent)"

        do {
            var decoded = try await requestMetadata(systemPrompt: systemPrompt, userPrompt: userPrompt)
            decoded.proposedName = NameStyler.trimFiller(decoded.proposedName)
            // Song tags are kept only when the file really has them (its "- artist: ..." lines), so a
            // made up artist is never written into the file or the name.
            let details = String(trimmedContent) + "\n"
            func verified(_ key: String, _ value: String?) -> String? {
                guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
                return details.range(of: "- \(key): \(value)\n", options: .caseInsensitive) != nil ? value : nil
            }
            decoded.artist = verified("artist", decoded.artist)
            decoded.title = verified("title", decoded.title)
            decoded.album = verified("albumName", decoded.album)
            // A song with real tags is always "Artist - Title - Album".
            if decoded.category == "Music", let artist = decoded.artist, let title = decoded.title {
                decoded.proposedName = ([artist, title] + (decoded.album.map { [$0] } ?? [])).joined(separator: " - ")
            }
            decoded.proposedName = NameStyler.apply(template: config.namingTemplate, category: decoded.category, name: decoded.proposedName)
            return decoded
        } catch {
            // The engine failed, declined the file, or answered in a shape we can't read: use quick
            // keyword naming so the file still gets a sensible name, and tell the caller why.
            let reason = redact(error.localizedDescription)
            print("⚠️ LLMService: \(config.engineType.displayName) failed (\(reason)). Using keyword naming.")
            let fallback = try await EmbeddedAIEngine.shared.generateHeuristicResponse(systemPrompt: systemPrompt, userPrompt: userPrompt)
            var metadata = try decodeMetadata(fromJSON: fallback)
            metadata.proposedName = NameStyler.trimFiller(metadata.proposedName)
            metadata.proposedName = NameStyler.apply(template: config.namingTemplate, category: metadata.category, name: metadata.proposedName)
            metadata.fallbackReason = "\(config.engineType.displayName) didn't answer: \(reason)"
            return metadata
        }
    }

    /// Provider error bodies can echo parts of a request; never let the saved key reach a log or the screen.
    private func redact(_ text: String) -> String {
        guard config.apiKey.count >= 8 else { return text }
        return text.replacingOccurrences(of: config.apiKey, with: "***")
    }

    /// Asks the engine, and if the reply isn't the JSON the app needs, asks once more with a stricter reminder.
    /// A failed request (network, key, declined file) is not retried, so a broken setup can't double a bill.
    private func requestMetadata(systemPrompt: String, userPrompt: String) async throws -> FileMetadata {
        var lastReply = ""
        // Cloud requests are billed, so they get one try. Local and on-device engines are free to retry.
        let attempts = config.engineType == .cloud ? 1 : 2
        for attempt in 0..<attempts {
            let prompt = attempt == 0 ? userPrompt : userPrompt + "\n\nYour last answer could not be parsed. Reply with the JSON object only, no other text."
            lastReply = try await generate(systemPrompt: systemPrompt, userPrompt: prompt)
            if let decoded = try? decodeMetadata(fromJSON: lastReply),
               !decoded.proposedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return decoded
            }
        }
        throw ModelClientError(message: "The reply wasn't the JSON the app needs. It began: \"\(lastReply.prefix(80))\"")
    }

    private func generate(systemPrompt: String, userPrompt: String) async throws -> String {
        switch config.engineType {
        case .appleIntelligence:
            return try await EmbeddedAIEngine.shared.generateResponse(systemPrompt: systemPrompt, userPrompt: userPrompt)
        case .ollama, .lmStudio, .cloud:
            return try await ModelClient.complete(config: config, system: systemPrompt, user: userPrompt)
        }
    }

    // MARK: - DECODER
    private nonisolated func decodeMetadata(fromJSON json: String) throws -> FileMetadata {
        // Strip any markdown wrapping the LLM may have added around the JSON.
        var cleaned = json.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```json") {
            cleaned = cleaned.replacingOccurrences(of: "```json", with: "")
                             .replacingOccurrences(of: "```", with: "")
        } else if cleaned.hasPrefix("```") {
            cleaned = cleaned.replacingOccurrences(of: "```", with: "")
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        // Some models prefix prose before the JSON — find the first '{' and last '}'.
        if let firstBrace = cleaned.firstIndex(of: "{"),
           let lastBrace = cleaned.lastIndex(of: "}"),
           firstBrace < lastBrace {
            cleaned = String(cleaned[firstBrace...lastBrace])
        }

        guard let data = cleaned.data(using: .utf8) else { throw URLError(.cannotParseResponse) }
        return try JSONDecoder().decode(FileMetadata.self, from: data)
    }
}

// MARK: - NAMING RULES

/// Applies the Renaming Rule from Settings the same way for every engine, so it never depends on a model
/// remembering the instruction. Safe to run twice: a name that already follows the rule is left alone.
enum NameStyler {
    /// Whole parts that add nothing to a name, such as "Mountain Landscape - Outdoor - Sunset".
    static let fillerParts: Set<String> = ["outdoor", "outdoors", "indoor", "scene", "outdoor scene", "item", "items",
                                           "image", "picture", "photo", "file", "document", "misc", "miscellaneous", "untitled"]

    /// Drops filler parts after the first, and turns label underscores ("Sunset_sunrise") into spaces.
    static func trimFiller(_ name: String) -> String {
        let parts = name.replacingOccurrences(of: "_", with: " ")
            .components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = parts.first else { return name }
        let kept = [first] + parts.dropFirst().filter { !fillerParts.contains($0.lowercased()) }
        return kept.joined(separator: " - ")
    }

    static func apply(template: String, category: String, name: String, date: Date = Date()) -> String {
        var result = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if template.hasPrefix("YYYY-MM-DD") {
            if result.range(of: #"^\d{4}-\d{2}-\d{2}"#, options: .regularExpression) == nil {
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyy-MM-dd"
                result = "\(formatter.string(from: date)) - \(result)"
            }
        } else if template.hasPrefix("Category -") {
            if !result.lowercased().hasPrefix("\(category.lowercased()) - ") { result = "\(category) - \(result)" }
        } else if template.hasPrefix("Concise") {
            if result.count > 40 { result = String(result.prefix(40)).trimmingCharacters(in: .whitespaces) }
        } else if template.hasPrefix("SEO") {
            result = result.lowercased()
                .replacingOccurrences(of: "[^a-z0-9]+", with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        }
        return result.isEmpty ? name : result
    }
}

// MARK: - NETWORK MODELS (Ollama, LM Studio, cloud providers)

struct ModelClientError: LocalizedError {
    let message: String
    /// True when the model ran out of output tokens before it said anything.
    var truncated = false
    var errorDescription: String? { message }
}

enum ModelClient {

    /// Three wire formats cover every engine: OpenAI style, Anthropic, and Gemini.
    private enum Flavor {
        case openAI(key: String?, jsonMode: Bool, tokenParam: String)
        case anthropic(key: String)
        case gemini(key: String)
    }

    private static func flavor(engine: LLMEngineType, provider: CloudProvider, apiKey: String) -> Flavor {
        switch engine {
        case .appleIntelligence, .ollama, .lmStudio:
            return .openAI(key: nil, jsonMode: false, tokenParam: "max_tokens")
        case .cloud:
            switch provider {
            case .anthropic: return .anthropic(key: apiKey)
            case .gemini: return .gemini(key: apiKey)
            default:
                // OpenAI itself wants max_completion_tokens; every other compatible server takes max_tokens.
                return .openAI(key: apiKey.isEmpty ? nil : apiKey,
                               jsonMode: provider.supportsJSONMode,
                               tokenParam: provider == .openAI ? "max_completion_tokens" : "max_tokens")
            }
        }
    }

    /// Naming answers are a few lines of JSON. The cap keeps a stuck or chatty model from running up a bill,
    /// with extra room for OpenAI and Gemini models that spend hidden "thinking" tokens inside the same limit.
    static func namingTokenCap(for config: LLMConfig) -> Int {
        guard config.engineType == .cloud else { return 600 }
        return (config.provider == .openAI || config.provider == .gemini) ? 1500 : 600
    }

    /// A custom address can be anything. Away from this Mac it must be https, so an API key never travels in the clear.
    private static func requireSecureTransport(_ base: URL, engine: LLMEngineType, provider: CloudProvider) throws {
        guard engine == .cloud, provider == .custom, base.scheme?.lowercased() == "http" else { return }
        let host = base.host()?.lowercased() ?? ""
        if !["localhost", "127.0.0.1", "::1"].contains(host) {
            throw ModelClientError(message: "A custom server on another machine must use https, so your key isn't sent in the clear.")
        }
    }

    // MARK: Chat

    static func complete(config: LLMConfig, system: String, user: String, maxTokens: Int? = nil) async throws -> String {
        guard !config.model.isEmpty else { throw ModelClientError(message: "No model is selected in Settings.") }
        if config.engineType == .cloud && config.apiKey.isEmpty && config.provider != .custom {
            throw ModelClientError(message: "No API key is saved for \(config.provider.displayName).")
        }
        try requireSecureTransport(config.endpoint, engine: config.engineType, provider: config.provider)
        let cap = maxTokens ?? namingTokenCap(for: config)

        var request: URLRequest
        let body: [String: Any]
        let flavor = flavor(engine: config.engineType, provider: config.provider, apiKey: config.apiKey)

        switch flavor {
        case .openAI(let key, let jsonMode, let tokenParam):
            request = URLRequest(url: config.endpoint.appending(path: "chat/completions"))
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
            var payload: [String: Any] = [
                "model": config.model,
                tokenParam: cap,
                "messages": [["role": "system", "content": system], ["role": "user", "content": user]]
            ]
            if jsonMode { payload["response_format"] = ["type": "json_object"] }
            body = payload
        case .anthropic(let key):
            request = URLRequest(url: config.endpoint.appending(path: "messages"))
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = [
                "model": config.model,
                "max_tokens": cap,
                "system": system,
                "messages": [["role": "user", "content": user]]
            ]
        case .gemini(let key):
            request = URLRequest(url: config.endpoint.appending(path: "models/\(config.model):generateContent"))
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            body = [
                "systemInstruction": ["parts": [["text": system]]],
                "contents": [["role": "user", "parts": [["text": user]]]],
                "generationConfig": ["responseMimeType": "application/json", "maxOutputTokens": cap]
            ]
        }

        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data = try await send(request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        let text: String?
        let ranOutOfRoom: Bool
        switch flavor {
        case .openAI:
            let choice = (json?["choices"] as? [[String: Any]])?.first
            text = (choice?["message"] as? [String: Any])?["content"] as? String
            ranOutOfRoom = choice?["finish_reason"] as? String == "length"
        case .anthropic:
            // Newer Claude models put a "thinking" block before the answer; only "text" blocks are the answer.
            let blocks = (json?["content"] as? [[String: Any]]) ?? []
            text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            ranOutOfRoom = json?["stop_reason"] as? String == "max_tokens"
        case .gemini:
            // Gemini thinking models mark their reasoning parts with thought: true; skip those.
            let candidate = (json?["candidates"] as? [[String: Any]])?.first
            let parts = ((candidate?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
            text = parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
            ranOutOfRoom = candidate?["finishReason"] as? String == "MAX_TOKENS"
        }
        // A reasoning model can spend its whole token limit thinking and leave nothing to say.
        // Say so plainly instead of retrying, since every retry would be billed again.
        if ranOutOfRoom && (text ?? "").isEmpty {
            throw ModelClientError(message: "\(config.model) used all \(cap) output tokens before answering. It is probably a reasoning model; pick a smaller non-reasoning model for naming.", truncated: true)
        }
        guard let text, !text.isEmpty else { throw ModelClientError(message: "The model returned an empty answer.") }
        return text
    }

    // MARK: Models list

    /// Asks the server which models it has, so Settings can offer a picker instead of a text field.
    static func listModels(engine: LLMEngineType, base: URL, provider: CloudProvider, apiKey: String) async throws -> [String] {
        if engine == .cloud && apiKey.isEmpty && provider != .custom { throw ModelClientError(message: "Paste an API key first.") }
        try requireSecureTransport(base, engine: engine, provider: provider)

        var request = URLRequest(url: base.appending(path: "models"))
        request.timeoutInterval = 20
        let flavor = flavor(engine: engine, provider: provider, apiKey: apiKey)

        switch flavor {
        case .openAI(let key, _, _):
            if let key { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        case .anthropic(let key):
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            request.url = base.appending(path: "models").appending(queryItems: [URLQueryItem(name: "limit", value: "100")])
        case .gemini(let key):
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            request.url = base.appending(path: "models").appending(queryItems: [URLQueryItem(name: "pageSize", value: "200")])
        }

        let data = try await send(request)
        let parsed = try JSONSerialization.jsonObject(with: data)
        let json = parsed as? [String: Any]

        var names: [String]
        switch flavor {
        case .gemini:
            names = (json?["models"] as? [[String: Any]] ?? []).compactMap { model in
                let methods = model["supportedGenerationMethods"] as? [String] ?? []
                guard methods.contains("generateContent"), let name = model["name"] as? String else { return nil }
                return name.replacingOccurrences(of: "models/", with: "")
            }
        default:
            // Most servers answer {"data": [...]}; Together AI answers with a bare array and a type per model.
            let entries = (json?["data"] as? [[String: Any]]) ?? (parsed as? [[String: Any]]) ?? []
            names = entries.compactMap { entry in
                // Anthropic labels every entry "model", Together labels chat models "chat" or "language"; skip image, embedding and the rest.
                if let type = entry["type"] as? String, !["model", "chat", "language"].contains(type) { return nil }
                return entry["id"] as? String
            }
        }

        if engine == .cloud && provider == .openAI {
            let skip = ["embedding", "tts", "whisper", "dall-e", "moderation", "image", "audio", "realtime", "transcribe", "search"]
            names = names.filter { id in !skip.contains(where: { id.contains($0) }) }
        }
        // Embedding and speech models can't write a name; keep them out of every picker.
        let notChat = ["embed", "whisper", "guard", "tts", "playai"]
        if engine != .cloud || provider == .groq {
            names = names.filter { id in !notChat.contains(where: { id.lowercased().contains($0) }) }
        }
        return names.sorted()
    }

    // MARK: Test

    /// Sends one tiny request through the same path naming uses. Returns a short success note.
    static func test(config: LLMConfig) async throws -> String {
        // The word JSON must appear in the prompt, or OpenAI and Groq reject their JSON mode.
        // Capped at 128 tokens, so a test costs a fraction of a cent even on a large model.
        do {
            let reply = try await complete(config: config, system: "Reply with this JSON object and nothing else: {\"status\": \"OK\"}", user: "ping", maxTokens: 128)
            return "Connected to \(config.model). It replied: \(reply.prefix(40))"
        } catch let error as ModelClientError where error.truncated {
            // The server and key work; this model just thinks too long for a 128 token test.
            return "Connected, but \(config.model) is a reasoning model and used the whole test limit thinking. Pick a smaller model for naming."
        }
    }

    // MARK: HTTP

    private static func send(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cannotConnectToHost || error.code == .cannotFindHost {
            throw ModelClientError(message: "Couldn't reach \(request.url?.host() ?? "the server"). Is it running?")
        }
        guard let http = response as? HTTPURLResponse else { throw ModelClientError(message: "No response from the server.") }
        guard (200..<300).contains(http.statusCode) else {
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let nested = (object?["error"] as? [String: Any])?["message"] as? String
            let detail = nested ?? (object?["error"] as? String) ?? String(data: data.prefix(160), encoding: .utf8) ?? ""
            throw ModelClientError(message: "HTTP \(http.statusCode). \(detail)")
        }
        return data
    }
}
