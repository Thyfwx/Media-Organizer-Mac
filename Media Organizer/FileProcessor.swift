//
//  FileProcessor.swift
//  Media Organizer
//

import Foundation
import AVFoundation

struct ProcessResult {
    let url: URL
    /// Set when the file was renamed or moved but Finder tags could not be written.
    let tagWarning: String?
    /// The file's Finder tags before anything changed, for Undo.
    let originalTags: [String]
    /// The category folder this rename made, so Undo can remove it again if it ends up empty.
    var createdFolder: URL?
    /// The untouched original of a song whose tags were rewritten, so Undo can put the exact file back.
    var originalBackup: URL?
    /// Size and modified date of the rewritten song, so Undo can tell if it was changed since.
    var exportedSignature: String?
}

struct UndoError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct BackupError: LocalizedError {
    let reason: String
    var errorDescription: String? { "The undo copy couldn't be saved, so this file was left as it was. \(reason)" }
}

struct SourceChangedError: LocalizedError {
    var errorDescription: String? { "This file was changed by another app while its tags were being written, so it was left as it is." }
}

actor FileProcessor {

    static let shared = FileProcessor()

    func renameFile(at url: URL, to newName: String) {
        Task {
            // Default organization (no folders, apply tags)
            _ = try? await process(file: url, with: FileMetadata(proposedName: newName, category: "Organized", artist: nil, title: nil, album: nil), createFolders: false, applyTags: true)
        }
    }

    // UPGRADED: Now accepts user settings and returns the final URL for our History Log!
    func process(file url: URL, with metadata: FileMetadata, createFolders: Bool, applyTags: Bool) async throws -> ProcessResult {
        // Keep the extension exactly as it was (IMG_1.JPG stays .JPG), and add none when the file had none.
        let ext = url.pathExtension
        let dotExt = ext.isEmpty ? "" : ".\(ext)"
        // Re-export a media file only when there are music tags to write; anything else is a plain rename,
        // so a video keeps its recording date, title and every other tag untouched.
        let hasTagsToWrite = metadata.artist != nil || metadata.title != nil || metadata.album != nil
        // A symbolic link is only renamed: writing tags would need a copy of the file it points to.
        let isLink = (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
        let isMedia = ["mp4", "m4a", "mov"].contains(ext.lowercased()) && hasTagsToWrite && !isLink

        let safeName = Self.safeFileName(metadata.proposedName, fallback: url.deletingPathExtension().lastPathComponent)
        let safeCategory = Self.folderName(forCategory: metadata.category)

        // Read before any move: a media export writes a fresh file with no tags.
        let originalTags = (try? url.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []

        let baseDirectory = url.deletingLastPathComponent()
        
        // Respect the user's setting to create subfolders or not
        let finalDirectory: URL
        var createdFolder: URL?
        // A rename that fails takes the folder it made with it, as long as that folder is empty.
        var renamed = false
        defer { if !renamed, let folder = createdFolder { Self.removeIfEmpty(folder) } }
        if createFolders {
            finalDirectory = baseDirectory.appendingPathComponent(safeCategory)
            if !FileManager.default.fileExists(atPath: finalDirectory.path) {
                try FileManager.default.createDirectory(at: finalDirectory, withIntermediateDirectories: true)
                createdFolder = finalDirectory
            }
        } else {
            finalDirectory = baseDirectory
        }
        
        var finalURL = finalDirectory.appendingPathComponent("\(safeName)\(dotExt)")

        // Name taken by another file: add (1), (2), and so on. The file's own name (even with different
        // letter case, which macOS treats as the same name) is not a clash.
        let isOwnName = finalURL.standardizedFileURL.path.caseInsensitiveCompare(url.standardizedFileURL.path) == .orderedSame
        if FileManager.default.fileExists(atPath: finalURL.path) && !isOwnName {
            var counter = 1
            while FileManager.default.fileExists(atPath: finalDirectory.appendingPathComponent("\(safeName) (\(counter))\(dotExt)").path) {
                counter += 1
            }
            finalURL = finalDirectory.appendingPathComponent("\(safeName) (\(counter))\(dotExt)")
        }

        var originalBackup: URL?
        if isMedia {
            originalBackup = try await applyMetadataAndMove(sourceURL: url, destinationURL: finalURL, metadata: metadata)
        } else if url != finalURL {
            // In-place rename (same directory)?  Use URLResourceValues.name which
            // goes through POSIX rename on the security-scoped file descriptor —
            // this works in sandbox WITHOUT needing parent-folder access (which
            // FileManager.moveItem requires and we don't have for ~/Desktop etc).
            let sameDir = (finalURL.deletingLastPathComponent().standardizedFileURL.path ==
                           url.deletingLastPathComponent().standardizedFileURL.path)
            if sameDir {
                var mutableURL = url
                var values = URLResourceValues()
                values.name = finalURL.lastPathComponent
                try mutableURL.setResourceValues(values)
                // finalURL already names the renamed file. Don't swap in mutableURL: tagging
                // through it failed with error -43 (file not found).
            } else {
                // Cross-directory move — needs explicit destination-folder access.
                // Falls back to moveItem; will fail with sandbox error if no access.
                try FileManager.default.moveItem(at: url, to: finalURL)
            }
        }
        
        renamed = true

        // NEW FEATURE: Apply Native macOS Finder Tags!
        var tagWarning: String?
        // A media export writes a fresh file, so its old tags must be restored even when new tags are off.
        if applyTags || (isMedia && !originalTags.isEmpty) {
            // Keep the file's existing Finder tags, then add the category and keywords (deduped).
            var allTags: [String] = []
            let currentTags = (try? finalURL.resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? []
            let addedTags = applyTags ? [safeCategory] + (metadata.tags ?? []) : []
            for tag in originalTags + currentTags + addedTags {
                let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty && !allTags.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                    allTags.append(clean)
                }
            }
            do {
                // URLResourceValues.tagNames is read-only; NSURL's setter is the one that writes tags.
                try (finalURL as NSURL).setResourceValue(allTags, forKey: .tagNamesKey)
            } catch {
                tagWarning = error.localizedDescription
            }
        }

        return ProcessResult(url: finalURL, tagWarning: tagWarning, originalTags: originalTags,
                             createdFolder: createdFolder, originalBackup: originalBackup,
                             exportedSignature: originalBackup == nil ? nil : Self.signature(of: finalURL))
    }

    /// Puts one renamed file back: its old name, its old folder and its old Finder tags. Refuses rather
    /// than overwrite anything, so a file made since the rename is never lost. A song whose tags were
    /// rewritten gets its untouched original back, and a category folder the rename made is removed
    /// once it is empty again.
    func undo(_ record: ProcessedFileRecord) throws {
        let fm = FileManager.default
        let current = record.finalURL
        let original = record.originalURL
        guard fm.fileExists(atPath: current.path) else {
            throw UndoError(message: "\(current.lastPathComponent) is no longer where it was renamed to.")
        }
        let sameFile = current.standardizedFileURL.path.caseInsensitiveCompare(original.standardizedFileURL.path) == .orderedSame
        if !sameFile && fm.fileExists(atPath: original.path) {
            throw UndoError(message: "A file named \(original.lastPathComponent) is already back in that folder.")
        }
        defer { if let folder = record.createdFolder { Self.removeIfEmpty(folder) } }

        if let backup = record.originalBackup, fm.fileExists(atPath: backup.path) {
            if record.exportedSignature != nil, Self.signature(of: current) == record.exportedSignature {
                // Untouched since the rename: the saved original goes back first, then the rewritten
                // copy goes to the Trash (never deleted outright).
                if sameFile {
                    _ = try fm.replaceItemAt(original, withItemAt: backup)
                } else {
                    try fm.moveItem(at: backup, to: original)
                    try? fm.trashItem(at: current, resultingItemURL: nil)
                }
                return
            }
            // Changed since the rename: keep those changes and only put the name back.
        }

        if current.standardizedFileURL.path != original.standardizedFileURL.path {
            let sameDir = current.deletingLastPathComponent().standardizedFileURL.path == original.deletingLastPathComponent().standardizedFileURL.path
            if sameDir {
                var mutable = current
                var values = URLResourceValues()
                values.name = original.lastPathComponent
                try mutable.setResourceValues(values)
            } else {
                try fm.moveItem(at: current, to: original)
            }
        }
        if record.originalTags.isEmpty {
            // Remove the tag entry instead of writing an empty list, so the file is exactly as before.
            removexattr(original.path, "com.apple.metadata:_kMDItemUserTags", 0)
        } else {
            try? (original as NSURL).setResourceValue(record.originalTags, forKey: .tagNamesKey)
        }
        // Only now that the name is back, so a failed Undo never loses the saved original.
        if let backup = record.originalBackup { Self.discard(backup) }
    }

    /// Where untouched originals of retagged songs wait until the batch can no longer be undone.
    static var undoStore: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Media Organizer/Undo", isDirectory: true)
    }

    /// Deletes saved originals that no record still needs. Only touches files inside undoStore.
    static func clearUndoStore(keeping keep: [URL] = []) {
        let fm = FileManager.default
        let keepPaths = Set(keep.map(\.standardizedFileURL.path))
        guard let items = try? fm.contentsOfDirectory(at: undoStore, includingPropertiesForKeys: nil) else { return }
        for item in items where !keepPaths.contains(item.standardizedFileURL.path) {
            discard(item)
        }
    }

    /// Deletes one saved original. A copy keeps the lock and the access rules of its file, and either can
    /// block deleting it, so clear both first. Never follows a link, so only the copy itself is changed.
    private static func discard(_ backup: URL) {
        lchflags(backup.path, 0)
        if let noRules = acl_init(0) {
            acl_set_link_np(backup.path, ACL_TYPE_EXTENDED, noRules)
            acl_free(UnsafeMutableRawPointer(noRules))
        }
        try? FileManager.default.removeItem(at: backup)
    }

    /// Removes a folder only when nothing but Finder's .DS_Store is left in it.
    /// rmdir refuses a folder that is not empty, so a file that arrives meanwhile is never removed.
    private static func removeIfEmpty(_ folder: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: folder.path),
              items.allSatisfy({ $0 == ".DS_Store" }) else { return }
        if items.contains(".DS_Store") { try? fm.removeItem(at: folder.appendingPathComponent(".DS_Store")) }
        rmdir(folder.path)
    }

    private static func signature(of url: URL) -> String? {
        // A fresh URL, because a URL keeps the values it read before and would miss a later change.
        let fresh = URL(fileURLWithPath: url.path)
        guard let values = try? fresh.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
              let size = values.fileSize, let modified = values.contentModificationDate else { return nil }
        return "\(size)-\(modified.timeIntervalSince1970)"
    }

    /// True when both point at the same file on disk, including names that differ only in letter case.
    private static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        if a.standardizedFileURL.path.caseInsensitiveCompare(b.standardizedFileURL.path) == .orderedSame { return true }
        guard let idA = try? a.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
              let idB = try? b.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier else { return false }
        return idA.isEqual(idB)
    }
    
    /// Writes the tags into a fresh copy at destinationURL. Returns where the untouched original was saved for Undo.
    private func applyMetadataAndMove(sourceURL: URL, destinationURL: URL, metadata: FileMetadata) async throws -> URL? {
        let asset = AVURLAsset(url: sourceURL)
        
        var metadataItems: [AVMetadataItem] = []
        
        func createItem(identifier: AVMetadataIdentifier, value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            return item
        }
        
        // Start from every tag the file already has (recording date, location, encoder and so on),
        // then replace only the ones being changed. Without this the export wrote just these few and
        // dropped the rest, including the date the video was recorded.
        var replaced: Set<AVMetadataKey> = []
        if let artist = metadata.artist { metadataItems.append(createItem(identifier: .commonIdentifierArtist, value: artist)); replaced.insert(.commonKeyArtist) }
        if let title = metadata.title { metadataItems.append(createItem(identifier: .commonIdentifierTitle, value: title)); replaced.insert(.commonKeyTitle) }
        if let album = metadata.album { metadataItems.append(createItem(identifier: .commonIdentifierAlbumName, value: album)); replaced.insert(.commonKeyAlbumName) }
        let existing = (try? await asset.load(.metadata)) ?? []
        metadataItems += existing.filter { item in
            guard let key = item.commonKey else { return true }
            return !replaced.contains(key)
        }
        let originalDates = try? FileManager.default.attributesOfItem(atPath: sourceURL.path)
        
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(sourceURL.pathExtension)
        // No-op after a successful move; cleans up if the export or swap throws.
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let outputFileType: AVFileType
        switch sourceURL.pathExtension.lowercased() {
        case "m4a": outputFileType = .m4a
        case "mov": outputFileType = .mov
        default: outputFileType = .mp4
        }
        
        // Keep an untouched copy of the original for Undo before anything changes. If it can't be saved
        // (a full disk, for example), stop here so the original is never replaced without a way back.
        let fm = FileManager.default
        let backup = Self.undoStore.appendingPathComponent(UUID().uuidString).appendingPathExtension(sourceURL.pathExtension)
        let inPlace = Self.isSameFile(sourceURL, destinationURL)
        let sourceBefore = Self.signature(of: sourceURL)
        do {
            try fm.createDirectory(at: Self.undoStore, withIntermediateDirectories: true)
            try fm.copyItem(at: sourceURL, to: backup)
        } catch {
            Self.discard(backup)
            throw BackupError(reason: error.localizedDescription)
        }
        var finished = false
        defer { if !finished { Self.discard(backup) } }

        // Modern macOS 15.0+ Async Export API
        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw URLError(.cannotCreateFile)
        }
        exportSession.metadata = metadataItems
        exportSession.outputURL = tempURL
        exportSession.outputFileType = outputFileType
        
        try await exportSession.export(to: tempURL, as: outputFileType)
        
        // Another app may have saved a newer version during the export. Never replace or delete that one.
        guard let sourceBefore, Self.signature(of: sourceURL) == sourceBefore else { throw SourceChangedError() }

        if inPlace {
            // Atomic swap: the original stays intact if the replacement fails.
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            // Fails rather than overwrite a file that took this name during the export.
            try fm.moveItem(at: tempURL, to: destinationURL)
            let placed = Self.signature(of: destinationURL)
            do {
                try fm.removeItem(at: sourceURL)
            } catch where fm.fileExists(atPath: sourceURL.path) {
                // The original can't be moved out of the way: take the new copy back out.
                if placed != nil, Self.signature(of: destinationURL) == placed { try? fm.removeItem(at: destinationURL) }
                throw error
            } catch {
                // The original is already gone, so the new file and the undo copy are all that's left. Keep both.
            }
        }
        finished = true

        // The export is a new file: give it back the original's created and modified dates.
        if let created = originalDates?[.creationDate], let modified = originalDates?[.modificationDate] {
            try? FileManager.default.setAttributes([.creationDate: created, .modificationDate: modified], ofItemAtPath: destinationURL.path)
        }

        return backup
    }

    /// The folder a file goes into when "Organize into new folders" is on. Review shows this same name.
    static func folderName(forCategory category: String) -> String {
        safeFileName(category, fallback: "Organized")
    }

    /// Turns a suggested name into one macOS accepts: no slashes or colons, no leading dot (that would hide
    /// the file), no control characters, at most 200 characters. Falls back when nothing usable is left.
    static func safeFileName(_ name: String, fallback: String) -> String {
        var clean = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .components(separatedBy: .controlCharacters).joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasPrefix(".") { clean.removeFirst() }
        clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.count > 200 { clean = String(clean.prefix(200)).trimmingCharacters(in: .whitespacesAndNewlines) }
        return clean.isEmpty ? fallback : clean
    }
}
