//
//  Models.swift
//  Media Organizer
//

import Foundation
import AppKit
import Security
import UserNotifications

// MARK: - CONFIG MODELS
public struct LLMConfig: Sendable {
    public var engineType: LLMEngineType
    public var endpoint: URL
    public var apiKey: String
    public var model: String
    public var namingTemplate: String
    public var customInstructions: String
    public var provider: CloudProvider

    public init(engineType: LLMEngineType, endpoint: URL, apiKey: String, model: String, namingTemplate: String, customInstructions: String, provider: CloudProvider = .openAI) {
        self.provider = provider
        self.engineType = engineType
        self.endpoint = endpoint
        self.apiKey = apiKey
        self.model = model
        self.namingTemplate = namingTemplate
        self.customInstructions = customInstructions
    }
}

public enum LLMEngineType: String, Codable, Sendable, CaseIterable {
    case appleIntelligence
    case ollama
    case lmStudio
    case cloud

    var displayName: String {
        switch self {
        case .appleIntelligence: return "Apple Intelligence"
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .cloud: return "Cloud"
        }
    }

    var summary: String {
        switch self {
        case .appleIntelligence: return "On this Mac, private, no setup"
        case .ollama: return "A model you run on this Mac"
        case .lmStudio: return "A model you run in LM Studio"
        case .cloud: return "Your own API key"
        }
    }
}

public enum CloudProvider: String, Codable, Sendable, CaseIterable {
    case openAI = "openai"
    case anthropic
    case gemini
    case groq
    case openRouter = "openrouter"
    case mistral
    case xAI = "xai"
    case deepSeek = "deepseek"
    case together
    case fireworks
    case cerebras
    case cohere
    case custom

    var displayName: String {
        switch self {
        case .openAI: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .gemini: return "Google Gemini"
        case .groq: return "Groq"
        case .openRouter: return "OpenRouter"
        case .mistral: return "Mistral"
        case .xAI: return "xAI (Grok)"
        case .deepSeek: return "DeepSeek"
        case .together: return "Together AI"
        case .fireworks: return "Fireworks AI"
        case .cerebras: return "Cerebras"
        case .cohere: return "Cohere"
        case .custom: return "Custom (OpenAI compatible)"
        }
    }

    /// API base including the version path. Custom reads the address saved in Settings.
    var baseURL: URL {
        switch self {
        case .openAI: return URL(string: "https://api.openai.com/v1")!
        case .anthropic: return URL(string: "https://api.anthropic.com/v1")!
        case .gemini: return URL(string: "https://generativelanguage.googleapis.com/v1beta")!
        case .groq: return URL(string: "https://api.groq.com/openai/v1")!
        case .openRouter: return URL(string: "https://openrouter.ai/api/v1")!
        case .mistral: return URL(string: "https://api.mistral.ai/v1")!
        case .xAI: return URL(string: "https://api.x.ai/v1")!
        case .deepSeek: return URL(string: "https://api.deepseek.com/v1")!
        case .together: return URL(string: "https://api.together.xyz/v1")!
        case .fireworks: return URL(string: "https://api.fireworks.ai/inference/v1")!
        case .cerebras: return URL(string: "https://api.cerebras.ai/v1")!
        case .cohere: return URL(string: "https://api.cohere.ai/compatibility/v1")!
        case .custom:
            var text = (UserDefaults.standard.string(forKey: "customCloudURL") ?? "").trimmingCharacters(in: .whitespaces)
            while text.hasSuffix("/") { text.removeLast() }
            return URL(string: text) ?? URL(string: "https://example.invalid/v1")!
        }
    }

    /// How the provider menu is grouped, so thirteen names don't read as one long list.
    static let menuGroups: [(title: String, providers: [CloudProvider])] = [
        ("Popular", [.openAI, .anthropic, .gemini]),
        ("Fast and low cost", [.groq, .mistral, .deepSeek, .together, .fireworks, .cerebras]),
        ("More", [.openRouter, .xAI, .cohere]),
        ("Your own", [.custom])
    ]

    /// Providers whose servers accept response_format json_object. The rest get a JSON-only prompt instead.
    var supportsJSONMode: Bool {
        switch self {
        case .openAI, .groq, .mistral, .xAI, .deepSeek: return true
        default: return false
        }
    }

    /// Words that mark the small, fast, low cost models. Naming a file needs no more than that.
    var recommendedWords: [String] {
        switch self {
        case .openAI: return ["nano", "mini"]
        case .anthropic: return ["haiku"]
        case .gemini: return ["flash-lite", "flash"]
        case .groq: return ["instant", "8b"]
        case .openRouter: return ["haiku", "mini", "flash"]
        case .mistral: return ["small", "ministral"]
        case .xAI: return ["mini"]
        case .deepSeek: return ["chat"]
        case .together, .fireworks, .cerebras: return ["8b", "instruct"]
        case .cohere: return ["light", "r7b"]
        case .custom: return []
        }
    }

    /// Picks a sensible default from a model list: the newest of the cheap, fast family if there is one.
    func recommendedModel(from models: [String]) -> String? {
        for word in recommendedWords {
            let matches = models.filter { $0.lowercased().contains(word) }
            if let best = matches.max() { return best }
        }
        return nil
    }
}

// MARK: - Keychain (API keys never go in UserDefaults)
enum KeychainStore {
    private static let service = "com.thyfwxit.Media-Organizer"

    static func read(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    /// Saves, replaces or (for an empty value) removes the key. Only call this from an explicit edit,
    /// never from code that merely loads or switches the selection.
    /// Returns false when the Keychain refused, so Settings can say the key was not saved.
    @discardableResult
    static func write(_ value: String, account: String) -> Bool {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        guard !value.isEmpty else {
            let status = SecItemDelete(base as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        let data = Data(value.utf8)
        let status = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            add[kSecValueData as String] = data
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }
}

// MARK: - Saved engine choice (Settings writes these keys, naming reads them)
enum EngineSettings {
    static var engine: LLMEngineType {
        LLMEngineType(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .appleIntelligence
    }

    static var provider: CloudProvider {
        CloudProvider(rawValue: UserDefaults.standard.string(forKey: "cloudProvider") ?? "") ?? .openAI
    }

    static func keychainAccount(for provider: CloudProvider) -> String { "cloudKey.\(provider.rawValue)" }

    /// Local servers are stored as a host like http://localhost:11434; the API lives under /v1.
    static func localBase(_ text: String, fallback: String) -> URL {
        var cleaned = text.trimmingCharacters(in: .whitespaces)
        while cleaned.hasSuffix("/") { cleaned.removeLast() }
        var url = URL(string: cleaned) ?? URL(string: fallback)!
        if !url.path.hasSuffix("/v1") { url.append(path: "v1") }
        return url
    }

    /// True when the address points at this Mac, so "nothing leaves your Mac" is accurate.
    static func isLoopback(_ text: String) -> Bool {
        let host = URL(string: text.trimmingCharacters(in: .whitespaces))?.host()?.lowercased() ?? ""
        return host == "localhost" || host == "127.0.0.1" || host == "::1"
    }

    static func modelKey(for engine: LLMEngineType, provider: CloudProvider) -> String {
        switch engine {
        case .appleIntelligence: return "appleModel"
        case .ollama: return "ollamaModel"
        case .lmStudio: return "lmStudioModel"
        case .cloud: return "cloudModel.\(provider.rawValue)"
        }
    }

    static func config(namingTemplate: String, customInstructions: String) -> LLMConfig {
        let defaults = UserDefaults.standard
        let engine = self.engine
        let provider = self.provider
        let endpoint: URL
        switch engine {
        case .appleIntelligence: endpoint = URL(string: "http://localhost")!
        case .ollama: endpoint = localBase(defaults.string(forKey: "ollamaURL") ?? "", fallback: "http://localhost:11434")
        case .lmStudio: endpoint = localBase(defaults.string(forKey: "lmStudioURL") ?? "", fallback: "http://localhost:1234")
        case .cloud: endpoint = provider.baseURL
        }
        return LLMConfig(
            engineType: engine,
            endpoint: endpoint,
            apiKey: engine == .cloud ? KeychainStore.read(account: keychainAccount(for: provider)) : "",
            model: defaults.string(forKey: modelKey(for: engine, provider: provider)) ?? "",
            namingTemplate: namingTemplate,
            customInstructions: customInstructions,
            provider: provider
        )
    }

    /// Short text for the badge in the main window.
    static var badgeLabel: String {
        switch engine {
        case .appleIntelligence: return "APPLE INTELLIGENCE"
        case .ollama: return "OLLAMA"
        case .lmStudio: return "LM STUDIO"
        case .cloud: return provider.displayName.uppercased()
        }
    }
}

/// One source for the version shown in the About panel and Settings: the project's MARKETING_VERSION.
enum AppInfo {
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.2.1"
    static let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    static let repository = URL(string: "https://github.com/Thyfwx/Media-Organizer-Mac")!

    /// A new GitHub issue with the app and macOS versions filled in. Nothing else about the Mac or its
    /// files is included, and nothing is sent until the person presses Submit on GitHub.
    static var reportProblemURL: URL {
        let body = """
        **What happened?**


        **What did you expect to happen?**


        **Steps to make it happen again**
        1.

        ---
        Media Organizer \(version) Alpha (build \(build))
        \(ProcessInfo.processInfo.operatingSystemVersionString)
        """
        var components = URLComponents(url: repository.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "body", value: body)]
        return components.url ?? repository
    }
}

// MARK: - UI MODELS (Main Actor Isolated)
@MainActor
public struct ProposedChange: Identifiable {
    public let id = UUID()
    public let originalURL: URL
    public var proposedName: String
    public var category: String
    public var artist: String?
    public var title: String?
    public var album: String?
    public var tags: [String]?
    public var thumbnail: NSImage?
    /// Unticked in review: the file is left exactly as it is.
    public var isIncluded = true
    /// Why the AI didn't name this file (keyword fallback or a failed analysis), shown as a mark in review.
    public var fallbackReason: String?
    /// Set when this file is a byte for byte copy of an earlier file in the batch ("folder/name").
    public var duplicateOf: String?

    public var toMetadata: FileMetadata {
        FileMetadata(proposedName: proposedName, category: category, artist: artist, title: title, album: album, tags: tags)
    }

    public init(originalURL: URL, proposedName: String, category: String, artist: String?, title: String?, album: String?, tags: [String]? = nil, thumbnail: NSImage?, fallbackReason: String? = nil) {
        self.originalURL = originalURL
        self.proposedName = proposedName
        self.category = category
        self.artist = artist
        self.title = title
        self.album = album
        self.tags = tags
        self.thumbnail = thumbnail
        self.fallbackReason = fallbackReason
    }
}

@MainActor
public struct ProcessedFileRecord: Identifiable {
    public let id = UUID()
    public let dateProcessed: Date
    public let originalURL: URL
    public let originalName: String
    public let finalURL: URL
    public let category: String
    public let summary: String?
    /// Finder tags before the rename, so Undo can put them back.
    public let originalTags: [String]
    /// A category folder the rename made, removed again by Undo when empty.
    public var createdFolder: URL?
    /// The untouched original of a retagged song, put back by Undo.
    public var originalBackup: URL?
    /// Size and modified date of the retagged song right after Apply.
    public var exportedSignature: String?

    public init(dateProcessed: Date = Date(), originalURL: URL, originalName: String, finalURL: URL, category: String, summary: String?, originalTags: [String] = []) {
        self.dateProcessed = dateProcessed
        self.originalURL = originalURL
        self.originalName = originalName
        self.finalURL = finalURL
        self.category = category
        self.summary = summary
        self.originalTags = originalTags
    }
}

/// The finish sound and the notification, shared by the main window and the Settings test buttons.
enum CompletionAlert {
    /// The standard macOS alert sounds, so every Mac has them.
    static let sounds = ["Glass", "Ping", "Pop", "Tink", "Hero", "Submarine", "Funk", "Blow", "Bottle", "Frog", "Morse", "Purr", "Basso", "Sosumi"]
    static let defaultSound = "Glass"

    static func playSound() {
        let name = UserDefaults.standard.string(forKey: "completionSound") ?? defaultSound
        play(name)
    }

    static func play(_ name: String) {
        NSSound(named: NSSound.Name(sounds.contains(name) ? name : defaultSound))?.play()
    }

    /// Asks for permission the first time, then posts one banner. `completion` gets false if the user declined.
    nonisolated static func postNotification(body: String, completion: (@Sendable (Bool) -> Void)? = nil) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { granted, _ in
            guard granted else { completion?(false); return }
            let content = UNMutableNotificationContent()
            content.title = "Media Organizer"
            content.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
                completion?(error == nil)
            }
        }
    }
}
