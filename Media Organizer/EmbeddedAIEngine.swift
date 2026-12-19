//
//  EmbeddedAIEngine.swift
//  Media Organizer
//
//  AI engine for file naming/categorization.
//  Primary: Apple Intelligence (FoundationModels.framework) on macOS 26+
//  Fallback: hand-rolled heuristic (Apple's native Vision + NaturalLanguage style
//  keyword matching) for unsupported devices / AI disabled / EU / errors.
//

import Foundation
import Vision
import NaturalLanguage
import FoundationModels

actor EmbeddedAIEngine {
    static let shared = EmbeddedAIEngine()

    /// Re-enabled — the crash that previously took down Apple Intelligence calls
    /// turned out to share its signature with a QLThumbnailGenerator double-resume
    /// bug (now fixed). On devices where Apple Intelligence is available, real
    /// LLM naming runs; everywhere else the heuristic fallback handles it.
    /// Apple Intelligence is always tried first when this engine is selected; keyword rules only cover failures.
    private nonisolated var appleIntelligenceEnabled: Bool {
        true
    }

    /// Returns a JSON string matching `FileMetadata`'s shape.
    /// Throws when Apple Intelligence is unavailable or declines the file (its safety guardrails can),
    /// so LLMService can fall back to keyword naming and tell the user why.
    func generateResponse(systemPrompt: String, userPrompt: String) async throws -> String {
        if appleIntelligenceEnabled, #available(macOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return try await runAppleIntelligence(systemPrompt: systemPrompt, userPrompt: userPrompt)
            case .unavailable(let reason):
                throw ModelClientError(message: "Apple Intelligence isn't available (\(reason)).")
            }
        }
        return try await runHeuristicFallback(systemPrompt: systemPrompt,
                                              userPrompt: userPrompt)
    }

    /// Keyword-rule answer only, for callers whose AI reply couldn't be used.
    func generateHeuristicResponse(systemPrompt: String, userPrompt: String) async throws -> String {
        try await runHeuristicFallback(systemPrompt: systemPrompt, userPrompt: userPrompt)
    }

    // MARK: - Apple Intelligence path

    @available(macOS 26.0, *)
    private func runAppleIntelligence(systemPrompt: String, userPrompt: String) async throws -> String {
        print("🍎 Apple Intelligence: creating session (prompt=\(systemPrompt.count)ch, user=\(userPrompt.count)ch)…")
        let started = Date()

        // Plain text response (no @Generable). The macro-generated schema code
        // appears to have queue affinity that crashes the actor's executor.
        // The model returns JSON text per the prompt; LLMService.decodeMetadata
        // already handles JSON parsing (including markdown-wrapped output).
        print("🍎 Apple Intelligence: invoking respond on MainActor…")
        let rawText = try await Self.callFoundationModels(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt
        )

        let elapsed = Date().timeIntervalSince(started)
        print("✅ Apple Intelligence raw (\(String(format: "%.2f", elapsed))s): \(rawText.prefix(200))…")
        return rawText
    }

    @available(macOS 26.0, *)
    @MainActor
    private static func callFoundationModels(systemPrompt: String, userPrompt: String) async throws -> String {
        let session = LanguageModelSession(instructions: systemPrompt)
        // Low temperature so the same file gets the same name each time it is analyzed.
        let options = GenerationOptions(temperature: 0.2)
        let response = try await session.respond(to: userPrompt, options: options)
        return response.content
    }

    // MARK: - Heuristic fallback (preserved original logic)

    private func runHeuristicFallback(systemPrompt: String, userPrompt: String) async throws -> String {
        print("🤖 Heuristic Fallback: running native pattern matching…")

        await Task.yield()
        try await Task.sleep(nanoseconds: 300_000_000)

        // --- Parse the user prompt sections ---
        let lines = userPrompt.components(separatedBy: "\n")
        var rawFilename = ""
        var content = ""
        for line in lines {
            if line.contains("Raw Filename: ") {
                rawFilename = line.replacingOccurrences(of: "- Raw Filename: ", with: "")
            }
        }
        // The snippet spans many lines (OCR, labels, EXIF), so take everything after its marker.
        if let marker = userPrompt.range(of: "- Content Snippet: ") {
            content = String(userPrompt[marker.upperBound...])
        }

        let lowerContent = content.lowercased()
        let lowerFilename = rawFilename.lowercased()

        // --- Extract Vision fields from the forensic DNA block ---
        // Content has lines like "- OCR Detected Text: ...", "- Visual DNA Labels: ...",
        // "- Faces Detected: 2 people", "- Animals Detected: Dog, Cat", "- Barcode/QR Payload: ...",
        // "- Meta Clues: Camera: ..., Captured: ..., Dimensions: ..."
        let ocrText = extractField(after: "ocr detected text:", in: content, lowered: lowerContent)
        let visionLabels: [String] = extractField(after: "visual dna labels:", in: content, lowered: lowerContent)
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).capitalized }
            .filter { !$0.isEmpty }
        let facesField = extractField(after: "faces detected:", in: content, lowered: lowerContent)
        let faceCount = Int(facesField.components(separatedBy: " ").first ?? "0") ?? 0
        let animals: [String] = extractField(after: "animals detected:", in: content, lowered: lowerContent)
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespaces).capitalized }
            .filter { !$0.isEmpty }
        let barcode = extractField(after: "barcode/qr payload:", in: content, lowered: lowerContent)
        let metaClues = extractField(after: "meta clues:", in: content, lowered: lowerContent)
        let camera = parseMetaValue("Camera:", from: metaClues)
        let captured = parseMetaValue("Captured:", from: metaClues)

        // --- Start with the raw filename stem ---
        var proposedName = rawFilename.components(separatedBy: ".").first ?? rawFilename
        var category = "Organized"

        // --- 1. Named subjects (characters/brands/products) ---
        let entities: [(String, String)] = [
            ("hello kitty", "Hello Kitty"), ("kuromi", "Kuromi"), ("mymelody", "My Melody"), ("cinnamoroll", "Cinnamoroll"),
            ("goku", "Goku"), ("vegeta", "Vegeta"), ("naruto", "Naruto"), ("luffy", "Luffy"), ("pikachu", "Pikachu"),
            ("lightning mcqueen", "Lightning McQueen"), ("mater", "Tow Mater"),
            ("porsche", "Porsche"), ("ferrari", "Ferrari"), ("lamborghini", "Lamborghini"), ("mustang", "Mustang"), ("tesla", "Tesla"),
            ("pizza", "Pizza"), ("burger", "Burger"), ("sushi", "Sushi"), ("pasta", "Pasta"),
            ("amazon", "Amazon"), ("apple", "Apple"), ("nike", "Nike")
        ]
        var detectedSubject = ""
        // PDFs, text and CSV arrive as raw text. A brand or character word inside a paragraph says nothing
        // about the file ("Tesla" in a resume), so those are only matched against the file name.
        let isPlainDocument = !lowerContent.contains("image forensics dna")
            && !lowerContent.contains("media metadata")
            && !lowerContent.contains("no specific content")
            && !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        for (key, val) in entities {
            if containsWholeWord(key, in: isPlainDocument ? "" : lowerContent) || containsWholeWord(key, in: lowerFilename) {
                detectedSubject = val
                category = "Characters"
                break
            }
        }

        // --- 2. File-type categorization (more specific wins) ---
        if lowerContent.contains("animated gif") || lowerFilename.contains(".gif") {
            category = "GIFs"
            if detectedSubject.isEmpty { detectedSubject = "Animated GIF" }
        }
        if lowerFilename.contains("screenshot") {
            category = "Screenshots"
        }
        if !barcode.isEmpty {
            category = "Documents"
        }
        if !animals.isEmpty {
            category = "Animals"
            if detectedSubject.isEmpty { detectedSubject = animals.first ?? "" }
        }
        // OCR-heavy looking like a receipt → Finance
        let lowerOCR = ocrText.lowercased()
        if !ocrText.isEmpty && (lowerOCR.contains("$") || lowerOCR.contains("total") || lowerOCR.contains("receipt") || lowerOCR.contains("invoice")) {
            category = "Finance"
        }

        // --- 3. Build proposed name from the pieces ---
        var nameParts: [String] = []
        if !detectedSubject.isEmpty {
            nameParts.append(detectedSubject)
        }
        if !ocrText.isEmpty {
            let cleaned = ocrText.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                                 .trimmingCharacters(in: .whitespacesAndNewlines)
            nameParts.append(String(cleaned.prefix(40)))
        } else if !animals.isEmpty {
            nameParts.append("Photo")
        } else if faceCount > 0 {
            nameParts.append(faceCount == 1 ? "Portrait" : "\(faceCount) People")
            if category == "Organized" { category = "People" }
        } else if !visionLabels.isEmpty {
            nameParts.append(visionLabels.prefix(2).joined(separator: " "))
        }

        if !nameParts.isEmpty {
            proposedName = nameParts.joined(separator: " - ")
        }

        // A plain document with nothing else to go on is named from its first few words.
        if isPlainDocument, nameParts.isEmpty {
            let opening = content.split(whereSeparator: { $0.isWhitespace }).prefix(6).joined(separator: " ")
            if !opening.isEmpty {
                proposedName = opening
                if category == "Organized" { category = "Documents" }
            }
        }

        // --- 4. Final clean-up ---
        proposedName = proposedName
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Title-case only if we built the name from scratch (preserve OCR original case)
        if ocrText.isEmpty {
            proposedName = proposedName.capitalized
        }

        if proposedName.isEmpty {
            proposedName = rawFilename.components(separatedBy: ".").first ?? "Untitled"
        }

        // The Renaming Rule from Settings is applied afterwards by NameStyler, for every engine alike.
        if proposedName.count > 80 { proposedName = String(proposedName.prefix(77)) + "…" }

        // --- 5. Build tags (each becomes a Finder tag via FileProcessor) ---
        var tagDraft: [String] = []
        if !detectedSubject.isEmpty { tagDraft.append(detectedSubject) }
        for animal in animals.prefix(2) { tagDraft.append(animal) }
        for label in visionLabels.prefix(4) { tagDraft.append(label) }
        if faceCount > 0 { tagDraft.append(faceCount == 1 ? "Portrait" : "Group") }
        if !camera.isEmpty { tagDraft.append(camera) }
        if !captured.isEmpty {
            let year = captured.prefix(4)
            if year.count == 4, Int(year) != nil { tagDraft.append(String(year)) }
        }
        if category != "Organized" { tagDraft.append(category) }
        if !barcode.isEmpty { tagDraft.append("Barcode") }

        // De-dupe (case-insensitive), drop blanks, cap at 8
        var tags: [String] = []
        for t in tagDraft {
            let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            if !tags.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                tags.append(clean)
            }
            if tags.count >= 8 { break }
        }

        // --- 6. Build a Spotlight description ---
        var descParts: [String] = []
        if !detectedSubject.isEmpty {
            descParts.append(detectedSubject)
        } else if !animals.isEmpty {
            descParts.append(animals.joined(separator: " and "))
        } else if !visionLabels.isEmpty {
            descParts.append(visionLabels.prefix(3).joined(separator: ", "))
        }
        if faceCount > 0 {
            descParts.append("\(faceCount) \(faceCount == 1 ? "person" : "people") detected")
        }
        if !ocrText.isEmpty {
            descParts.append("text: \"\(String(ocrText.prefix(80)))\"")
        }
        if !camera.isEmpty {
            descParts.append("shot on \(camera)")
        }
        let description: String = descParts.isEmpty
            ? "A \(category.lowercased()) file."
            : descParts.joined(separator: ". ")

        print("✅ Heuristic → \(proposedName) [\(category)] tags=\(tags.joined(separator: ","))")

        // --- 7. Encode as proper JSON (handles escaping) ---
        let metadata = FileMetadata(
            proposedName: proposedName,
            category: category,
            artist: nil, title: nil, album: nil,
            tags: tags.isEmpty ? nil : tags,
            description: description
        )
        let data = try JSONEncoder().encode(metadata)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// True when `word` appears in `text` as its own word, so "mater" doesn't match "material".
    private func containsWholeWord(_ word: String, in text: String) -> Bool {
        let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}\\p{N}])"
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Pull the rest-of-line that follows `key` (case-insensitive) in `content`.
    private func extractField(after key: String, in content: String, lowered: String) -> String {
        guard let range = lowered.range(of: key) else { return "" }
        let offset = lowered.distance(from: lowered.startIndex, to: range.upperBound)
        let startIndex = content.index(content.startIndex, offsetBy: offset)
        let restOfLine = content[startIndex...].components(separatedBy: "\n").first ?? ""
        return restOfLine.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Pull a value out of "Camera: X. Captured: Y. Dimensions: Z." style text.
    private func parseMetaValue(_ key: String, from meta: String) -> String {
        guard let range = meta.range(of: key) else { return "" }
        let tail = meta[range.upperBound...]
        let end = tail.firstIndex(where: { $0 == "." || $0 == "," }) ?? tail.endIndex
        return String(tail[..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// (FileNamingResponse / @Generable struct removed — Apple Intelligence now
//  returns plain JSON text per the system prompt instructions. The Generable
//  macro's schema infrastructure had queue affinity that crashed our actor.)
