import Foundation

private func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !condition() { throw DialogueDatabaseError(message) }
}

private func mustFail(_ message: String, _ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw DialogueDatabaseError(message)
}

@main
struct DialogueCachedTrackTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dialogue-tracks-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try DialogueStore(directory: root)
        let session = UUID()
        let a = String(repeating: "a", count: 64), b = String(repeating: "b", count: 64), c = String(repeating: "c", count: 64)
        let text = "A line.\nAnother line.", spoken = "Another line."
        let tuning = VoiceTuning(pitch: -2, tempo: 1.1, gain: 3, direction: "Calm")
        func track(_ key: String, route: String, catalogue: String = text, voice: SubtitleSpeaker = .qwenDesignEnglish,
                   compact: Bool = false, tuning: VoiceTuning? = nil) -> DialogueCachedTrack {
            DialogueCachedTrack(key: key, routeKey: route, catalogueText: catalogue, spokenText: spoken,
                                speaker: voice, previousDialogue: nil, compactPauses: compact, tuning: tuning,
                                originalSpeakerID: SubtitleSpeaker.qwenDesignEnglish.rawValue)
        }
        func record(_ text: String, _ language: AppLanguage, speaker: String? = nil) throws {
            try store.record(sessionID: session, occurrenceID: UUID(), date: Date(), rawText: text, finalText: text,
                             language: language, characterID: speaker)
        }
        func preferred(_ route: String? = nil) throws -> DialogueCachedTrack? {
            try store.preferredTrack(catalogueText: text, spokenText: spoken, originalSpeakerID: SubtitleSpeaker.qwenDesignEnglish.rawValue,
                                     language: .english, routeKey: route)
        }
        // A recording from another Mac remains valid when its system voice is absent here.
        let importedVoice = SubtitleSpeaker(rawValue: "macos.en:external.voice", title: "macOS · External",
                                            language: .english, backend: .macos)
        let imported = DialogueCachedTrack(key: c, routeKey: c, catalogueText: "External recording",
            spokenText: spoken, speaker: importedVoice, previousDialogue: nil, compactPauses: false,
            tuning: tuning, originalSpeakerID: importedVoice.rawValue)
        try expect(store.saveTrack(imported), "Save an imported macOS track")
        try expect(store.customTracks(forOriginalSpeaker: importedVoice.rawValue, language: .english) == [imported],
                   "Read a macOS recording without requiring its installed voice")
        try expect(MacSystemVoices.identifier(importedVoice.rawValue, language: .russian) == nil,
                   "A system voice ID must match its recording language")
        let natural = track(a, route: a)
        try expect(store.saveTrack(natural), "Capture can index a track before its history writer commits")
        try expect(!store.saveTrack(natural) && store.catalog().isEmpty, "Repeat audio writes must not create catalogue rows")
        try record(text, .english, speaker: "en/voice")
        try record(spoken, .english)
        try record(text, .russian)
        let phrases = try store.catalog()
        let first = phrases.first { $0.text == text && $0.language == .english }!
        let second = phrases.first { $0.text == spoken }!
        let russian = phrases.first { $0.language == .russian }!
        let shared = track(a, route: a, catalogue: spoken)
        try store.saveTrack(shared, for: second)
        try expect(store.cachedTrackKeys(for: phrases) == [first.id: [a], second.id: [a]], "A shared PCM must match both exact phrases and its language")
        try expect(store.history(sessionID: session, search: "Another", audio: .withAudio).map(\.phraseID) == [first.id, second.id],
                   "Audio filtering composes with search and keeps the occurrence order")
        try expect(store.history(sessionID: session, audio: .withoutAudio).map(\.phraseID) == [russian.id],
                   "Another language with the same text has its own recording status")
        let otherSession = UUID()
        for i in 0..<1005 {
            try store.record(sessionID: otherSession, occurrenceID: UUID(), date: .now,
                             rawText: text, finalText: text, language: i == 1004 ? .english : .russian, characterID: nil)
        }
        try expect(store.history(sessionID: otherSession, audio: .withAudio, limit: 1).map(\.phraseID) == [first.id] &&
                   store.history(sessionID: otherSession, audio: .withoutAudio, limit: 50, offset: 1000).count == 4,
                   "Audio filtering precedes pagination over the entire selected session")
        let allMissing = try store.historySelection(sessionID: otherSession, search: "Another", audio: .withoutAudio)
        try expect(allMissing.count == 1004 && Set(allMissing.map(\.id)).count == 1004 &&
                   allMissing.allSatisfy { $0.phraseID == russian.id },
                   "Select all covers more than the normal 1,000-row query cap and excludes recordings and other sessions")
        try expect(store.historySelection(sessionID: otherSession, search: "absent", audio: .withoutAudio).isEmpty,
                   "Select all respects the active search")
        try expect(store.historySelection(sessionID: otherSession, search: "Another", audio: .withAudio).map(\.phraseID) == [first.id] &&
                   store.historySelection(sessionID: otherSession, search: "absent", audio: .withAudio).isEmpty,
                   "Select all recorded appearances respects the session, search and recording status")
        try expect(store.sessionAudioPhrases(session: otherSession, afterID: first.id, limit: 10).map(\.id) == [russian.id],
                   "Session reconciliation visits each phrase once despite repeated occurrences")
        let removed = try store.removeHistory(.entries(session: otherSession, ids: Set(allMissing.map(\.id))))
        try expect(removed.count == 1004 && store.history(sessionID: otherSession).map(\.phraseID) == [first.id],
                   "Applying an all-pages selection preserves the other session entries")
        try store.removeHistory(.session(otherSession))
        try expect(store.catalog(audio: .withAudio).map(\.id) == [first.id, second.id], "Only indexed visible lines are returned")
        try expect(store.catalog(characterID: "en/voice", audio: .withAudio).map(\.id) == [first.id], "Audio-only queries respect character filters")
        try expect(store.catalog(limit: 1, offset: 1, audio: .withAudio).map(\.id) == [second.id], "Pagination applies after the audio filter")
        try expect(store.legacyAudioPhrases(afterID: first.id, limit: 1, recordedOnly: true).map(\.id) == [second.id], "History migration advances its cursor")
        try expect(store.legacyAudioPhrases(afterID: 0, limit: 4, recordedOnly: false).map(\.id) == [first.id], "Prepared track migration uses speaker links")
        try expect(preferred() == nil, "Natural tracks follow the profile's current settings")

        var scoped = track(b, route: a, voice: .voxFemale, tuning: tuning)
        scoped.characterID = "en/pilot"
        try expect(store.saveTrack(scoped, replacing: natural), "Save a take rendered with personal tuning")
        for owner in [nil, "en/pilot", "en/guard"] as [String?] {
            let take = try store.preferredTrack(catalogueText: text, spokenText: spoken, originalSpeakerID: natural.originalSpeakerID,
                                                language: .english, previousDialogue: nil, compactPauses: false, characterID: owner)
            try expect(take == (owner == scoped.characterID ? scoped : nil), "A personal take is used only for its character")
        }
        try store.saveTrack(natural, replacing: scoped)
        let custom = track(b, route: a, voice: .voxFemale, tuning: tuning)
        try expect(!store.saveTrack(track(b, route: b, voice: .voxFemale, tuning: tuning), for: first),
                   "A first recording cannot overwrite or duplicate a track that appeared during rendering")
        try expect(store.saveTrack(custom, replacing: natural), "Replace a route and retain its original speaker")
        try expect(store.customTracks(forOriginalSpeaker: natural.originalSpeakerID, language: .english) == [custom],
                   "Preparation can identify an edited model through the route's original speaker")
        try expect(store.customTracks(forOriginalSpeaker: custom.speaker.rawValue, language: .english).isEmpty,
                   "An edited model does not override another speaker's natural preparation")
        try expect(!store.saveTrack(natural) && preferred() == custom, "A late natural hit cannot overwrite the edited route")
        try expect(store.isTrackKeyReferenced(a) && store.isTrackKeyReferenced(b), "The other catalogue phrase still owns the original PCM")
        try mustFail("A stale editor cannot overwrite a later replacement") { try store.saveTrack(natural, replacing: natural) }
        try mustFail("A stale selection cannot delete a replacement") { try store.deleteTrack(natural) }
        let variant = track(c, route: c, compact: true)
        try store.saveTrack(variant)
        try expect(preferred() == nil && preferred(a) == custom, "A context variant needs its own exact preference")
        try expect(store.preferredTrack(catalogueText: text, spokenText: spoken, originalSpeakerID: natural.originalSpeakerID,
                                        language: .english, previousDialogue: nil, compactPauses: false) == custom,
                   "A unique edited track matching a known playback context is selected")
        try expect(store.preferredTrack(catalogueText: text, spokenText: spoken, originalSpeakerID: natural.originalSpeakerID,
                                        language: .english, previousDialogue: nil, compactPauses: true) == nil,
                   "The other context still follows profile tuning")
        try expect(store.indexedTrackKeys() == [a,b,c], "The migration inventory lists distinct physical keys")
        let samePCM = track(b, route: c, voice: .voxFemale, compact: true, tuning: VoiceTuning())
        try store.saveTrack(samePCM, replacing: variant)
        try expect(store.tracks(for: first).count == 2 && store.cachedTrackKeys(for: [first])[first.id] == [b],
                   "Two track-specific playback settings can reference one physical PCM")
        try store.deleteTrack(samePCM)
        try expect(store.isTrackKeyReferenced(b) && store.tracks(for: first) == [custom], "Per-track deletion preserves shared audio")
        try store.deleteTrack(shared)
        try expect(!store.isTrackKeyReferenced(a) && store.containsCataloguePhrase(second), "Removing the final reference keeps its catalogue line")
        try mustFail("Reject traversal in a PCM filename") { try store.saveTrack(track("../audio", route: a)) }
        try mustFail("Reject malformed natural keys") { try store.saveTrack(track(a, route: a.uppercased())) }
        try mustFail("Reject invalid tuning") { try store.saveTrack(track(a, route: a, tuning: VoiceTuning(gain: 500))) }
        try mustFail("A different language cannot be used as a manual generation target") { try store.saveTrack(natural, for: russian) }

        let backup = root.appendingPathComponent("backup")
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: false)
        let copy = backup.appendingPathComponent(DialogueStore.filename)
        try store.backup(to: copy)
        try DialogueStore.validate(database: copy)
        let restored = try DialogueStore(directory: backup)
        try expect(restored.tracks(for: first) == [custom], "Restoring a profile preserves the model and tuning")
        try DialogueDatabase(copy.path).run("UPDATE cached_tracks SET speaker='../model'")
        try mustFail("Reject invalid persisted speaker identifiers") { try DialogueStore.validate(database: copy) }
        try DialogueDatabase(copy.path).execute("DROP TABLE cached_tracks")
        try DialogueStore.validate(database: copy)
        let migrated = try DialogueStore(directory: backup)
        try expect(migrated.catalog().count == phrases.count && migrated.indexedTrackKeys().isEmpty,
                   "An old database acquires an empty track index and retains its phrases")

        try store.removeCatalogue(first)
        try expect(store.tracks(for: first).isEmpty, "The hidden line leaves the catalogue")
        try mustFail("Finishing manual generation cannot revive a deleted line") { try store.saveTrack(natural, for: first) }
        try expect(store.history(sessionID: session).count == 3 && !store.containsCataloguePhrase(first), "History survives removing a cached line")
        let event = try store.history(sessionID: session).first { $0.phraseID == first.id }!
        let fromHistory = event.audioPhrase
        try expect(store.tracks(for: fromHistory) == [custom] && fromHistory.speakers.first?.characterID == "en/voice",
                   "History keeps an edited recording and the speaker of this appearance")
        try expect(store.history(sessionID: session, audio: .withAudio).map(\.phraseID) == [first.id],
                   "The session filter includes a cached history-only phrase")
        try expect(store.catalogueSelection(search: "", characterID: nil, audio: .withAudio).ids.contains(first.id) == false,
                   "A history-only line with audio is excluded from catalogue selection")
        try store.deleteTrack(custom)
        try store.saveTrack(natural, for: fromHistory)
        try expect(store.tracks(for: fromHistory) == [natural] && !store.containsCataloguePhrase(first),
                   "Generating a recording for a history-only line keeps it out of the catalogue")
        try record(text, .english)
        // Recording the same line makes it visible again. Remove it from the catalogue before deleting either event.
        try store.removeCatalogue(first)
        let repeatEvent = try store.history(sessionID: session).last!
        try store.removeHistory(.entries(session: session, ids: [event.id]))
        try expect(store.tracks(for: repeatEvent.audioPhrase) == [natural], "A repeated line retains its shared audio")
        try mustFail("A removed history occurrence cannot delete a surviving duplicate's recording") {
            try store.deleteTrack(natural, for: fromHistory)
        }
        try mustFail("A deleted occurrence cannot finish a replacement for a surviving duplicate") {
            try store.saveTrack(custom, replacing: natural, for: fromHistory)
        }
        try store.removeHistory(.entries(session: session, ids: [repeatEvent.id]))
        try expect(!store.isTrackKeyReferenced(a), "Removing the last history-only appearance releases its track association")
        try checkCatalogueSelection(in: root.appendingPathComponent("import-only"))
        print("Dialogue cached track tests passed")
    }

    private static func checkCatalogueSelection(in directory: URL) throws {
        let store = try DialogueStore(directory: directory)
        let file = directory.appendingPathComponent("test.tsv")
        let rows = (0..<1006).map { "flight-\($0)\tLine \($0)\t" + ($0 == 1005 ? "Tower" : "Pilot") }
        try (["id\ttext\tspeaker"] + rows).joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        try store.importTSV(url: file, source: "fixture", mapping: DialogueTSVMapping(text: 1, rowID: 0, speaker: 2)) { name, language in
            language.rawValue + "/" + name.lowercased()
        }
        let missing = try store.catalogueSelection(search: "flight", characterID: "en/pilot", audio: .withoutAudio).ids
        try expect(missing.count == 1005 && store.catalog(characterID: "en/pilot", limit: 50, offset: 1000, audio: .withoutAudio).count == 5,
                   "All unrecorded matches are selectable beyond the page limit and the normal query cap")
        let key = String(repeating: "c", count: 64)
        for i in 0..<1006 where i != 1004 {
            let line = "Line \(i)"
            try store.saveTrack(DialogueCachedTrack(key: key, routeKey: key, catalogueText: line, spokenText: line,
                speaker: .emma, previousDialogue: nil, compactPauses: false, tuning: nil, originalSpeakerID: SubtitleSpeaker.emma.rawValue))
        }
        let matches = try store.catalogueSelection(search: "flight", characterID: "en/pilot", audio: .withAudio).ids
        try expect(matches.count == 1004 && Set(try store.catalogueAudioPhrases(ids: matches.sorted()[...], characterID: "en/pilot").map(\.text)) == Set((0..<1004).map { "Line \($0)" }),
                   "Catalogue selection covers all imported lines matching TSV row IDs and the character across the query cap")
        try expect(store.history().isEmpty && store.catalogueSelection(search: "flight-1004", characterID: nil, audio: .withAudio).ids.isEmpty,
                   "Catalogue selection works before the first session and excludes unrecorded lines")
        let remaining = try store.catalogueSelection(search: "flight", characterID: "en/pilot", audio: .withoutAudio).ids
        try expect(remaining == missing.subtracting(matches) && remaining.count == 1,
                   "The two filtered selections partition the matching catalogue lines")
    }
}
