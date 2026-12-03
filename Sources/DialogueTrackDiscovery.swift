import Foundation

/// Older PCM headers contain the synthesis hash, but no text or speaker name.
/// Only a reproducible hash and a valid PCM file establish a legacy association.
@MainActor
final class DialogueTrackDiscovery {
    private var remainingByProfile: [UUID: Set<String>] = [:]
    private var completedScans: [UUID: Set<SubtitleSpeaker>] = [:]

    private func remaining(for id: UUID, files: ProfileDialogueFiles, store: DialogueStore) async throws -> Set<String> {
        if let saved = remainingByProfile[id] { return saved }
        let directory = files.audio(for: id)
        let keys = try await files.perform {
            guard FileManager.default.fileExists(atPath: directory.path) else { return Set<String>() }
            let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil,
                                                                    options: [.skipsHiddenFiles])
            let indexed = try store.indexedTrackKeys()
            return Set(urls.filter { $0.pathExtension == "pcm" }.map { $0.deletingPathExtension().lastPathComponent })
                .subtracting(indexed)
        }
        if remainingByProfile[id] == nil { remainingByProfile[id] = keys }
        return remainingByProfile[id] ?? []
    }

    func exclude(_ key: String, profileID: UUID) {
        remainingByProfile[profileID]?.remove(key)
    }

    func find(_ phrases: [DialoguePhrase], profile: GameProfile, speakers: [SubtitleSpeaker], voice: SubtitleVoice,
              files: ProfileDialogueFiles, store: DialogueStore) async throws -> Bool {
        guard !phrases.isEmpty else { return false }
        let keys = try await remaining(for: profile.id, files: files, store: store)
        guard !keys.isEmpty else { return false }
        var candidates = Set<DialogueAudioRequest>()
        let voices = Dictionary(grouping: speakers, by: \.language)
        for phrase in phrases {
            // Capture may speak just the newly displayed row; preparation always speaks the complete phrase.
            let text = phrase.text.replacingOccurrences(of: "\n", with: " ")
            let parts = phrase.text.components(separatedBy: "\n")
            var fragments: Set<String> = [text]
            fragments.formUnion(parts.filter { !$0.isEmpty })
            // Frame continuations span only a few rows. Bound work for imported multiline prose.
            if (2...8).contains(parts.count) {
                for start in parts.indices {
                    for end in start..<parts.count {
                        fragments.insert(parts[start...end].joined(separator: " "))
                    }
                }
            }
            for speaker in voices[phrase.language] ?? [] {
                let tuning = profile.tuning(for: speaker)
                for fragment in fragments {
                    for compact in [false, true] {
                        candidates.insert(DialogueAudioRequest(text: fragment, speaker: speaker, compactPauses: compact, catalogueText: phrase.text))
                        if speaker.backend.supportsVoiceDirection && (tuning.usesAutomaticDirection || !tuning.direction.isEmpty) {
                            candidates.insert(DialogueAudioRequest(text: fragment, speaker: speaker, compactPauses: compact,
                                                                  tuning: tuning, catalogueText: phrase.text))
                        }
                    }
                }
            }
        }
        try Task.checkCancellation()
        let matches = try await voice.existingCachedKeys(for: Array(candidates), in: files.audio(for: profile.id), among: keys)
        try Task.checkCancellation()
        guard !matches.isEmpty else { return false }
        let changed = try await files.perform {
            var changed = false
            for (request, key) in matches {
                let track = DialogueCachedTrack(natural: request, key: key)
                if try store.saveTrack(track) { changed = true }
            }
            return changed
        }
        remainingByProfile[profile.id]?.subtract(matches.map { $0.1 })
        return changed
    }

    func scan(profile: GameProfile, speakers: [SubtitleSpeaker], voice: SubtitleVoice, files: ProfileDialogueFiles,
              store: DialogueStore, onChange: () -> Void) async throws {
        guard completedScans[profile.id] != Set(speakers) else { return }
        for recordedOnly in [true, false] {
            var afterID: Int64 = 0
            while !(try await remaining(for: profile.id, files: files, store: store)).isEmpty {
                try Task.checkCancellation()
                let cursor = afterID
                let phrases = try await files.perform {
                    try store.legacyAudioPhrases(afterID: cursor, limit: 50, recordedOnly: recordedOnly)
                }
                guard let last = phrases.last else { break }
                if try await find(phrases, profile: profile, speakers: speakers, voice: voice, files: files, store: store) {
                    onChange()
                }
                afterID = last.id
            }
        }
        try Task.checkCancellation()
        completedScans[profile.id] = Set(speakers)
    }
}

extension DialogueCachedTrack {
    init(natural request: DialogueAudioRequest, key: String) {
        self.init(key: key, routeKey: key, catalogueText: request.catalogueText ?? request.text,
                  spokenText: request.text, speaker: request.speaker, previousDialogue: request.previousDialogue,
                  compactPauses: request.compactPauses, tuning: nil, originalSpeakerID: request.speaker.rawValue)
    }
}
