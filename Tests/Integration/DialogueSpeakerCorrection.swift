import AppKit
import Combine
import Foundation
@testable import ReaderCore

@main
struct DialogueSpeakerCorrectionCheck {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let suite = "DialogueSpeakerCorrection-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appendingPathComponent(suite)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }

        let voice = SubtitleVoice(processes: [:])
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice, bundledCatalogue: nil)
        reader.setReadingMode(.game)
        reader.setVolume(0)
        let gameID = reader.activeGame.id
        let store = try reader.dialogueStore(for: gameID)
        let text = "Ну, пахнет лучше, чем у Буби."
        let clippedText = "Возьми мне «Текилу санрайз»."
        let audio = reader.dialogueFiles.audio(for: gameID)
        try FileManager.default.createDirectory(at: audio, withIntermediateDirectories: true)
        for (digit, fixture) in [("a", text), ("b", clippedText), ("c", "усия: " + clippedText)] {
            let key = String(repeating: digit, count: 64)
            let track = DialogueCachedTrack(key: key, routeKey: DialogueCachedTrack.importRoute, catalogueText: fixture,
                                            spokenText: fixture, speaker: .kseniya, previousDialogue: nil, compactPauses: true,
                                            tuning: VoiceTuning(), originalSpeakerID: SubtitleSpeaker.kseniya.rawValue,
                                            importedFilename: "fixture.wav")
            let saved = try store.saveTrack(track)
            precondition(saved)
            let writer = try DialogueAudioFile.Writer(audio.appendingPathComponent(key + ".pcm"))
            try writer.append(Data(repeating: 0, count: 48_000 * 2), rate: 48_000)
            try writer.finish()
        }

        var completed: [UUID] = []
        let observation = reader.$queue.sink { queue in
            if let id = queue.lastCompleted?.occurrenceID, completed.last != id { completed.append(id) }
        }
        defer { observation.cancel() }

        var gate = SubtitleGate(characterProfile: "GTA VI", characterAliases: reader.characters.speakerAliases())
        func show(_ label: String, line: String? = nil) {
            for _ in 0..<2 {
                let frame = gate.readFrame(label + ": " + (line ?? text), detectSpeakers: true, remotePlay: true)
                reader.receive(frame, at: ProcessInfo.processInfo.systemUptime)
            }
        }
        func history() throws -> [DialogueOccurrence] {
            reader.dialogueFiles.writes.sync {}
            return try store.history()
        }
        func awaitPlayback() async throws {
            let deadline = ContinuousClock.now + .seconds(8)
            while (voice.isSpeaking || reader.queue.hasPending) && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            precondition(!voice.isSpeaking && !reader.queue.hasPending)
        }

        show("Лусил")
        let original = try history().first!
        precondition(original.rawSpeaker == "Лусил")
        show("Лусия")
        show("Лусил") // A later OCR glitch must not undo the confirmed correction.
        let corrected = try history()
        guard corrected.count == 1, corrected[0].id == original.id, corrected[0].date == original.date,
              corrected[0].order == original.order, corrected[0].phraseID == original.phraseID,
              corrected[0].rawSpeaker == "Лусия", corrected[0].characterID != original.characterID,
              corrected[0].rawCaption == "Лусия: " + text else {
            throw BilingualText("Expected one original occurrence with the corrected speaker. Found \(corrected.map(\.rawSpeaker)).",
                                "Ожидалась одна исходная запись с уточнённым именем.")
        }
        try await awaitPlayback()
        precondition(completed == [original.id], "Expected exactly one completed automatic playback")

        show("Джейсон")
        try await awaitPlayback()
        let changed = try history()
        precondition(changed.count == 2 && changed.first?.rawSpeaker == "Джейсон")
        precondition(completed == [original.id, changed[0].id], "A different speaker must still get a separate playback")

        for _ in 0..<5 {
            reader.receive(gate.readFrame("", detectSpeakers: true, remotePlay: true), at: ProcessInfo.processInfo.systemUptime)
        }
        show("Лусия")
        try await awaitPlayback()
        let repeated = try history()
        precondition(repeated.count == 3 && repeated[0].rawSpeaker == "Лусия" && completed.last == repeated[0].id)

        for (first, second) in [("Лусия", "усия"), ("усия", "Лусия")] {
            for _ in 0..<5 {
                reader.receive(gate.readFrame("", detectSpeakers: true, remotePlay: true), at: ProcessInfo.processInfo.systemUptime)
            }
            let before = try history().count
            let completedBefore = completed.count
            show(first, line: clippedText)
            let initial = try history().first!
            show(second, line: clippedText)
            try await awaitPlayback()
            let after = try history()
            guard after.count == before + 1, after.first?.id == initial.id,
                  after.first?.rawSpeaker == "Лусия", after.first?.finalText == clippedText,
                  Array(completed.dropFirst(completedBefore)) == [initial.id] else {
                throw BilingualText("Expected one Lucia occurrence and one playback for \(first) → \(second). Found \(after.count - before) rows and \(completed.count - completedBefore) playbacks.",
                                    "Ожидалась одна запись Лусии и одно воспроизведение.")
            }
        }
        reader.setLibraryOnly(true)
        let savedLine = "Готовая дорожка из библиотеки."
        let missingLine = "Для этой фразы ещё нет записи."
        for (digit, routeDigit) in [("d", "1"), ("e", "2")] {
            let key = String(repeating: digit, count: 64)
            let track = DialogueCachedTrack(key: key, routeKey: String(repeating: routeDigit, count: 64),
                                            catalogueText: savedLine, spokenText: savedLine, speaker: .kseniya,
                                            previousDialogue: nil, compactPauses: true, tuning: VoiceTuning(),
                                            originalSpeakerID: SubtitleSpeaker.kseniya.rawValue)
            let saved = try store.saveTrack(track)
            precondition(saved)
            let writer = try DialogueAudioFile.Writer(audio.appendingPathComponent(key + ".pcm"))
            try writer.append(Data(repeating: 0, count: 48_000 * 2), rate: 48_000)
            try writer.finish()
        }
        let playedBefore = completed.count
        show("Лусия", line: missingLine)
        show("Лусия", line: savedLine)
        try await awaitPlayback()
        let libraryHistory = try history()
        precondition(libraryHistory.contains { $0.finalText == missingLine })
        precondition(Array(completed.dropFirst(playedBefore)) == [libraryHistory.first!.id])
        let reopened = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, voice: voice, bundledCatalogue: nil)
        precondition(reopened.activeGame.libraryOnly == true)
        print("Speaker correction updated one history record and played once. A new speaker and a new appearance played separately.")
        print("A clipped Lucia label played once and kept one history record in both directions.")
        print("Library mode played a saved synthesis take, skipped missing audio, and persisted.")
    }
}
