import Foundation

struct DialogueTrackTarget: Identifiable, Sendable {
    struct ID: Hashable {
        let phraseID: Int64
        let routeKey: String
    }

    let phrase: DialoguePhrase
    let track: DialogueCachedTrack
    var id: ID { ID(phraseID: phrase.id, routeKey: track.routeKey) }

    func voice(for model: VoiceBackend, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let original = (available + SubtitleSpeaker.allCases).first { $0.rawValue == track.originalSpeakerID }
        return model.voice(for: phrase.language, preferred: track.speaker, gender: original?.characterGender, available: available)
    }
}

extension VoiceBackend {
    func voice(for language: AppLanguage, preferred: SubtitleSpeaker?, gender: CharacterGender?, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let voices = available.filter { $0.backend == self && $0.language == language }
        if let preferred, let same = voices.first(where: { $0.rawValue == preferred.rawValue }) { return same }
        if let gender = preferred?.characterGender ?? gender, let match = voices.first(where: { $0.characterGender == gender }) { return match }
        return voices.first
    }
}

enum DialogueTrackOperation {
    case regenerate(VoiceBackend)
    case delete

    var status: BilingualText {
        switch self {
        case .regenerate: BilingualText("Regenerating tracks", "Пересоздание дорожек")
        case .delete: BilingualText("Deleting tracks", "Удаление дорожек")
        }
    }
}

enum DialogueTrackSelection: Sendable {
    case history([HistoryRecordingEntry])
    case catalogue(CatalogueLineSelection, characterID: String?)

    var languages: Set<AppLanguage> {
        switch self {
        case .catalogue(let lines, _): return lines.languages
        case .history(let entries): return Set(entries.lazy.map(\.language))
        }
    }

    func phrases(in store: DialogueStore) throws -> [DialoguePhrase] {
        switch self {
        case .catalogue(let lines, let character):
            return try store.catalogueAudioPhrases(ids: lines.ids.sorted()[...], characterID: character)
        case .history(let entries):
            var seen = Set<Int64>()
            return entries.sorted { $0.order < $1.order }.compactMap { entry in
                seen.insert(entry.phraseID).inserted ? entry.audioPhrase : nil
            }
        }
    }
}

extension Reader {
    func trackTargets(_ selection: DialogueTrackSelection, profileID: UUID) async throws -> [DialogueTrackTarget] {
        let store = try dialogueStore(for: profileID)
        let directory = dialogueFiles.audio(for: profileID)
        let (targets, missing) = try await dialogueFiles.perform {
            let phrases = try selection.phrases(in: store)
            let (tracks, removed) = try store.availableTracks(for: phrases, in: directory)
            let targets = phrases.flatMap { phrase in
                (tracks[phrase.id] ?? []).map { DialogueTrackTarget(phrase: phrase, track: $0) }
            }
            return (targets, removed)
        }
        if missing { dialogueLibraryDidChange(profileID: profileID) }
        return targets
    }

    func prepareMissingAudio(_ selection: DialogueTrackSelection, model: VoiceBackend? = nil, profileID: UUID,
                             progress: @MainActor (Int, Int) -> Void) async throws -> BilingualText {
        if let model {
            let missing = selection.languages.filter { language in
                !availableSpeakers(for: language).contains { $0.backend == model }
            }
            if !missing.isEmpty { throw Self.unavailableRecordingVoice(model, languages: missing) }
        }
        switch selection {
        case .history(let entries):
            let unique = Dictionary(entries.map { ($0.phraseID, $0) }, uniquingKeysWith: { first, next in
                if (first.characterID == nil) != (next.characterID == nil) { return first.characterID == nil ? next : first }
                return first.order < next.order ? first : next
            }).values.sorted { $0.order < $1.order }
            return try await recordMissing(count: unique.count, model: model, profileID: profileID, progress: progress) { range in
                unique[range].map(\.audioPhrase)
            }
        case .catalogue(let lines, let character):
            let store = try dialogueStore(for: profileID)
            let ordered = await Task.detached(priority: .userInitiated) { lines.ids.sorted() }.value
            return try await recordMissing(count: ordered.count, model: model, profileID: profileID, progress: progress) { range in
                try await self.dialogueFiles.perform {
                    try store.catalogueAudioPhrases(ids: ordered[range], characterID: character)
                }
            }
        }
    }

    private func recordMissing(count: Int, model: VoiceBackend?, profileID: UUID, progress: @MainActor (Int, Int) -> Void,
                               phrases: (Range<Int>) async throws -> [DialoguePhrase]) async throws -> BilingualText {
        var created = 0, skipped = 0, failed = 0, unavailable = 0
        var firstError: BilingualText?
        progress(0, count)
        for start in stride(from: 0, to: count, by: 64) {
            try Task.checkCancellation()
            try checkTrackAction(profileID: profileID)
            let range = start..<min(start + 64, count)
            let batch = try await phrases(range)
            unavailable += range.count - batch.count
            for (index, phrase) in batch.enumerated() {
                try Task.checkCancellation()
                try checkTrackAction(profileID: profileID)
                do {
                    if try await recordFirstTrack(for: phrase, model: model, profileID: profileID) { created += 1 }
                    else { skipped += 1 }
                } catch {
                    if Task.isCancelled || error is CancellationError || activeGame.id != profileID { throw CancellationError() }
                    failed += 1
                    if firstError == nil { firstError = BilingualText(dialogueError(error, ui: .english), dialogueError(error, ui: .russian)) }
                }
                progress(start + index + 1, count)
            }
            if range.count != batch.count { progress(range.upperBound, count) }
        }
        var en = "Recordings created · \(created)", ru = "Создано дорожек · \(created)"
        if skipped > 0 { en += " · Already recorded · \(skipped)"; ru += " · Уже озвучено · \(skipped)" }
        if unavailable > 0 { en += " · No longer in selection · \(unavailable)"; ru += " · Больше не в выборке · \(unavailable)" }
        if let firstError {
            en += " · Failed · \(failed). " + firstError.english
            ru += " · Ошибок · \(failed). " + firstError.russian
        }
        return BilingualText(en, ru)
    }

    private func recordFirstTrack(for phrase: DialoguePhrase, model: VoiceBackend?, profileID: UUID) async throws -> Bool {
        let audio = try await cachedAudio(for: [phrase], profileID: profileID)
        if audio[phrase.id]?.isEmpty == false { return false }
        let available = availableSpeakers(for: phrase.language)
        let preferred = defaultTrackSpeaker(for: phrase, available: available)
        let voice: SubtitleSpeaker
        if let model {
            let game = activeGame.rosterKey
            let cast = phrase.speakers
            let character = cast.count == 1 ? characters.games[game]?[cast[0].characterID] : nil
            let gender = character.flatMap { characters.effectiveGender($0, in: game) }
            guard let match = model.voice(for: phrase.language, preferred: preferred, gender: gender, available: available) else {
                throw Self.unavailableRecordingVoice(model, languages: [phrase.language])
            }
            voice = match
        } else if let preferred {
            voice = preferred
        } else {
            let lang = phrase.language.rawValue.uppercased()
            throw BilingualText("Install a voice for \(lang).", "Установи голос для языка \(lang).")
        }
        do {
            try await generateCachedAudio(for: phrase, replacing: nil, speaker: voice,
                                          tuning: trackTuning(for: voice, phrase: phrase), profileID: profileID)
        } catch {
            try Task.checkCancellation()
            if error is CancellationError || activeGame.id != profileID { throw CancellationError() }
            // A recording can arrive after the existence check and before publication.
            let current = try await cachedAudio(for: [phrase], profileID: profileID)
            if current[phrase.id]?.isEmpty == false { return false }
            throw error
        }
        return true
    }

    static func unavailableRecordingVoice(_ model: VoiceBackend, languages: Set<AppLanguage>) -> BilingualText {
        let names = languages.map { $0.rawValue.uppercased() }.sorted().joined(separator: ", ")
        return BilingualText("No installed \(model.title) voice for \(names).", "У модели \(model.title) нет установленного голоса для \(names).")
    }

    func editTracks(_ targets: [DialogueTrackTarget], operation: DialogueTrackOperation, profileID: UUID,
                           progress: @MainActor (Int, Int) -> Void) async throws -> BilingualText {
        try checkTrackAction(profileID: profileID)
        var available: [SubtitleSpeaker] = []
        if case .regenerate = operation {
            available = AppLanguage.allCases.flatMap { availableSpeakers(for: $0) }
        }
        var completed = 0, failed = 0
        var firstError: BilingualText?
        progress(0, targets.count)
        for (index, target) in targets.enumerated() {
            try Task.checkCancellation()
            try checkTrackAction(profileID: profileID)
            do {
                switch operation {
                case .delete:
                    try await deleteCachedAudio(target.track, for: target.phrase, profileID: profileID)
                case .regenerate(let model):
                    guard let speaker = target.voice(for: model, available: available) else {
                        let lang = target.phrase.language.rawValue.uppercased()
                        throw BilingualText("No installed \(model.title) voice for \(lang).",
                                            "У модели \(model.title) нет установленного голоса для \(lang).")
                    }
                    var tuning = target.track.tuning ?? trackTuning(for: target.track.speaker, phrase: target.phrase)
                    tuning.normalizeDirection(for: model)
                    try await generateCachedAudio(for: target.phrase, replacing: target.track, speaker: speaker,
                                                  tuning: tuning, profileID: profileID)
                }
                completed += 1
            } catch {
                if Task.isCancelled || error is CancellationError || activeGame.id != profileID { throw CancellationError() }
                failed += 1
                if firstError == nil {
                    firstError = BilingualText(dialogueError(error, ui: .english), dialogueError(error, ui: .russian))
                }
            }
            progress(index + 1, targets.count)
        }
        let result: BilingualText
        switch operation {
        case .delete: result = BilingualText("Tracks deleted · \(completed)", "Удалено дорожек · \(completed)")
        case .regenerate: result = BilingualText("Tracks regenerated · \(completed)", "Пересоздано дорожек · \(completed)")
        }
        guard let firstError else { return result }
        return BilingualText(result.english + " · Failed · \(failed). " + firstError.english,
                             result.russian + " · Ошибок · \(failed). " + firstError.russian)
    }
}
