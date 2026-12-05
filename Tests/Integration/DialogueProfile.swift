import Foundation
import CryptoKit
@testable import ReaderCore

/// Exercises the application's normal frame, roster, TSV and transfer entry points in a fresh library.
@main
struct DialogueProfileCheck {
    @MainActor static func main() async throws {
        if let app = ProcessInfo.processInfo.environment["SUBTITLE_READER_TEST_RELEASE_APP"] {
            try await checkDistributedCatalogue(in: URL(fileURLWithPath: app, isDirectory: true))
            return
        }
        let suite = "DialogueProfile-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
        try checkRecordingChoices(in: root)
        try await checkGTAArchive(in: root)
        try await checkBundledCatalogue(in: root)
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root)
        let gameID = reader.activeGame.id
        let store = try reader.dialogueStore(for: gameID)
        let file = root.appendingPathComponent("two-speakers.tsv")
        // Simulate process termination after SQLite commits explicit speakers but before defaults are saved.
        try "text\tspeaker\nSee you soon.\tPilot\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try store.importTSV(url: file, source: "recovery", mapping: DialogueTSVMapping(text: 0, speaker: 1)) { _, _ in "en/pilot" }
        let relaunch = Reader(defaults: defaults, warmVoices: false, libraryRoot: root)
        _ = try relaunch.dialogueStore(for: gameID)
        let pending = try store.pendingRoster()
        precondition(relaunch.characters.games[relaunch.activeGame.rosterKey]?["en/pilot"]?.label == "Pilot" && pending.isEmpty)
        // Continue with the recovered roster in this instance too.
        _ = try reader.ensureDialogueCharacter(named: "Pilot", language: .english, profileID: gameID)
        let sentence = "The road is closed tonight."
        try ("speaker\tline\tlang\nLucia\t" + sentence + "\ten\nJason\t" + sentence +
             "\ten\nЛусия\tДорога закрыта.\tru\n").write(to: file, atomically: true, encoding: .utf8)
        let mapping = DialogueTSVMapping(text: 1, language: 2, speaker: 0)
        let imported = try await reader.importDialogueTSV(url: file, source: "fixture", mapping: mapping, profileID: gameID)
        let before = try store.history()
        precondition(imported == 3 && before.isEmpty)
        let jason = try reader.ensureDialogueCharacter(named: "Jason Duval", language: .english, profileID: gameID)
        let lucia = try reader.ensureDialogueCharacter(named: "Lucia", language: .english, profileID: gameID)
        reader.setCharacterPlayback(.muted, id: jason)

        var gate = SubtitleGate(characterAliases: reader.characters.speakerAliases())
        var time = 0.0
        func show(_ caption: String, objective: String? = nil, repetitions: Int = 3) {
            for _ in 0..<repetitions {
                time += 0.2
                let frame = gate.readFrame(caption, highlightedObjective: objective, detectSpeakers: true, readNPCName: { "Lucia L2" })
                reader.receive(frame, at: time)
            }
        }
        show("Jason: The roxd is", repetitions: 4)
        show("Jason: The roxd is\nclosed tonight.", repetitions: 6)
        show("", repetitions: 6)
        show("The roxd is closed tonight.")
        show("Reach the station.", objective: "Reach the station.")
        reader.repeatLastSubtitle()
        reader.stop(prepareForNextStart: false)
        reader.dialogueFiles.writes.sync {}
        let events = try store.history().sorted { $0.order < $1.order }
        precondition(events.count == 2, "Unexpected events: \(events.map(\.finalText))")
        precondition(events[0].finalText == sentence && events[0].characterID == jason)
        precondition(events[0].rawCaption == "Jason: The roxd is\nclosed tonight." && events[0].corrected)
        precondition(events[1].finalText == sentence && events[1].characterID == nil)
        precondition(Set(events[1].suggestions) == [lucia, jason])

        let target = try reader.ensureDialogueCharacter(named: "Visitor", language: .english, profileID: gameID)
        reader.mergeCharacter(jason, into: target)
        let counts = try store.characterCounts()
        precondition(counts[target]?.occurrences == 1 && counts[lucia]?.occurrences == 0 && counts[jason] == nil)
        let audioURL = reader.dialogueFiles.audio(for: gameID).appendingPathComponent(String(repeating: "a", count: 64) + ".pcm")
        let audio = try DialogueAudioFile.Writer(audioURL)
        let slab = Data(repeating: 3, count: 1_048_576)
        for _ in 0..<17 { try audio.append(slab, rate: 24_000) }
        try audio.finish()
        let editedKey = String(repeating: "b", count: 64)
        let edited = DialogueCachedTrack(key: editedKey, routeKey: String(repeating: "c", count: 64),
                                        catalogueText: sentence, spokenText: sentence, speaker: .voxFemale,
                                        previousDialogue: nil, compactPauses: true, tuning: VoiceTuning(gain: 2),
                                        originalSpeakerID: SubtitleSpeaker.qwenDesignEnglish.rawValue)
        try store.saveTrack(edited)
        let editedURL = reader.dialogueFiles.audio(for: gameID).appendingPathComponent(editedKey + ".pcm")
        let editedAudio = try DialogueAudioFile.Writer(editedURL)
        try editedAudio.append(Data(repeating: 7, count: 480), rate: 24_000)
        try editedAudio.finish()
        let shared = root.appendingPathComponent("Selected.srpack")
        var screenGame = reader.activeGame
        let frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let region = WindowRegion(selection: CGRect(x: 200, y: 500, width: 700, height: 100), in: frame)!
        screenGame.capture = .window(SavedGameWindow(bundleID: "private.app", title: "Private window", size: frame.size, region: region))
        screenGame.remotePlay = true
        let cast = reader.characters.roster(for: screenGame.rosterKey)
        let sanitized = try ProfileExportOptions().transfer(game: screenGame, roster: cast).encode()
        precondition(sanitized.range(of: Data("Private window".utf8)) == nil)
        let complete = try ProfileExportOptions.full.transfer(game: screenGame, roster: cast).encode()
        precondition(complete.range(of: Data("Private window".utf8)) != nil)
        for mask in 0..<16 {
            let options = ProfileExportOptions(characters: mask & 1 != 0, recordings: mask & 2 != 0,
                                               catalogue: mask & 4 != 0, history: mask & 8 != 0, screen: true)
            try await reader.exportGamePackage(profileID: gameID, options: options, to: shared)
            let preview = try ImportDocument(url: shared, destination: gameID)
            guard case .fullProfile(let copy) = preview.file, let folder = preview.packageURL else { fatalError() }
            precondition(copy.roster.characters.isEmpty == !options.characters)
            precondition(preview.counts?.history == (options.history ? 2 : 0))
            precondition(preview.counts?.recordings == (options.recordings ? 1 : 0))
            let files = try fm.contentsOfDirectory(atPath: folder.appending(path: "audio").path)
            if !options.recordings { precondition(files.isEmpty) }
            if !options.history {
                let bytes = try Data(contentsOf: shared)
                precondition(bytes.range(of: Data("The roxd".utf8)) == nil)
                precondition(copy.roster.characters.allSatisfy { $0.example.isEmpty })
                if !options.catalogue {
                    precondition(preview.counts?.lines == (options.recordings ? 1 : 0))
                    precondition(bytes.range(of: Data("See you soon.".utf8)) == nil)
                }
            }
        }
        print("PASS selective profile export, 16 data combinations, OCR bytes, audio and window privacy")
        let archive = root.appendingPathComponent("Game.srpack")
        try await reader.exportGamePackage(profileID: gameID, to: archive)
        try await reader.exportGamePackage(profileID: gameID, to: archive)
        let portable = try ImportDocument(url: archive, destination: gameID)
        precondition(portable.counts?.history == 2 && portable.counts?.recordings == 1)
        guard case .fullProfile(let portableCopy) = portable.file, let contents = portable.packageURL else {
            fatalError("Missing portable profile")
        }
        let otherSuite = UUID().uuidString
        let otherDefaults = UserDefaults(suiteName: otherSuite)!
        defer { otherDefaults.removePersistentDomain(forName: otherSuite) }
        let recipient = Reader(defaults: otherDefaults, warmVoices: false, libraryRoot: root.appending(path: "recipient"),
                               voice: SubtitleVoice(processes: [:]), bundledCatalogue: nil)
        let originalID = recipient.activeGame.id
        try await recipient.importGamePackage(from: contents, transfer: portable.file, roster: portableCopy.roster,
                                              destination: originalID, readyProfileID: "fixture-ready-profile")
        let importedID = recipient.activeGame.id
        precondition(importedID != originalID && recipient.gameProfiles.count == 2)
        precondition(GameWorkspace.load(from: otherDefaults).active.readyProfileID == "fixture-ready-profile")
        do {
            try await recipient.importGamePackage(from: contents, transfer: portable.file, roster: portableCopy.roster,
                                                  destination: importedID, readyProfileID: "fixture-ready-profile")
            fatalError("Created a second ready-made profile")
        } catch is CancellationError {}
        precondition(recipient.activeGame.id == importedID && recipient.gameProfiles.count == 2)
        let received = try recipient.dialogueStore(for: importedID)
        let receivedTracks = try received.tracks(for: received.catalog(search: sentence)[0])
        let receivedHistory = try received.history()
        precondition(receivedTracks.contains(edited) && receivedHistory.count == events.count)
        try DialogueAudioFile.validate(recipient.dialogueFiles.audio(for: importedID).appendingPathComponent(audioURL.lastPathComponent))
        let unique = try received.soleFullRecording(for: sentence, language: .english, characterID: nil)
        precondition(unique == edited)
        recipient.setVolume(0)
        let receivedLine = SubtitleLine(text: sentence)!
        recipient.receive(SubtitleFrame(hasDialogue: true, subtitles: [receivedLine]), at: ProcessInfo.processInfo.systemUptime)
        let limit = ContinuousClock.now + .seconds(5)
        while !recipient.canReplaySubtitle && ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(30)) }
        precondition(recipient.queue.lastCompleted?.text == sentence, "Transferred voice did not play without models: \(recipient.status) · \(recipient.subtitle) · \(String(describing: recipient.queue.lastCompleted))")
        let exported = root.appending(path: "received.wav")
        try await recipient.exportAudio(edited, profileID: importedID, to: exported)
        precondition(fm.fileExists(atPath: exported.path))
        // Merge into an inactive profile without replacing any existing recording, even on a PCM key collision.
        let local = try recipient.dialogueStore(for: originalID)
        let localText = "My own dialogue."
        try local.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: localText, finalText: localText,
                         language: .english, characterID: nil)
        let localTrack = DialogueCachedTrack(key: edited.key, routeKey: edited.routeKey, catalogueText: localText,
                                             spokenText: localText, speaker: edited.speaker, previousDialogue: nil,
                                             compactPauses: false, tuning: nil, originalSpeakerID: edited.originalSpeakerID)
        let localURL = recipient.dialogueFiles.audio(for: originalID).appending(path: edited.key + ".pcm")
        let localWriter = try DialogueAudioFile.Writer(localURL)
        try localWriter.append(Data(repeating: 42, count: 320), rate: 24_000)
        try localWriter.finish()
        try local.saveTrack(localTrack)
        let originalBytes = try Data(contentsOf: localURL)
        let game = recipient.gameProfiles.first { $0.id == originalID }!
        func mergePlan() -> RosterImportPlan {
            RosterImportPlan(existing: recipient.characters.roster(for: game.rosterKey),
                             incoming: portableCopy.roster.characters, preset: game.recognitionPreset)
        }
        // A failed index insert after copying the PCM must roll back the new rows and audio together.
        let failing = try DialogueDatabase(local.file.path)
        try failing.execute("""
            CREATE TRIGGER reject_test_track BEFORE INSERT ON cached_tracks
            BEGIN SELECT RAISE(ABORT, 'forced test failure'); END
            """)
        do {
            _ = try await recipient.mergeGameProfile(portable, into: originalID, options: ProfileExportOptions(),
                                                     reading: false, plan: mergePlan())
            fatalError("Expected an aborted merge")
        } catch let error as DialogueDatabaseError {
            precondition(error.details.contains("forced test failure"))
        }
        try failing.execute("DROP TRIGGER reject_test_track")
        let rollbackFiles = try fm.contentsOfDirectory(atPath: localURL.deletingLastPathComponent().path)
        let rollbackLines = try local.catalog()
        let rollbackBytes = try Data(contentsOf: localURL)
        precondition(rollbackFiles == [localURL.lastPathComponent] && rollbackLines.count == 1 && rollbackBytes == originalBytes)
        print("PASS aborted merge rolled back new files and database rows")
        let firstMerge = try await recipient.mergeGameProfile(portable, into: originalID, options: ProfileExportOptions(),
                                                               reading: false, plan: mergePlan())
        let newTracks = try local.tracks(for: local.catalog(search: sentence)[0])
        let originalHistory = try local.history()
        let retainedBytes = try Data(contentsOf: localURL)
        precondition(firstMerge == 0 && originalHistory.count == 1 && retainedBytes == originalBytes)
        precondition(newTracks.count == 1 && newTracks[0].key != edited.key && recipient.activeGame.id == importedID)
        let newURL = recipient.dialogueFiles.audio(for: originalID).appending(path: newTracks[0].key + ".pcm")
        let receivedBytes = try DialogueAudioFile.Reader(newURL).next()!
        let expectedBytes = try DialogueAudioFile.Reader(editedURL).next()!
        precondition(receivedBytes.data == expectedBytes.data && receivedBytes.rate == expectedBytes.rate && recipient.gameProfiles.count == 2)
        for _ in 0..<2 {
            let skipped = try await recipient.mergeGameProfile(portable, into: originalID, options: .full,
                                                               reading: false, plan: mergePlan())
            let after = try local.history()
            let tracks = try local.tracks(for: local.catalog(search: sentence)[0])
            precondition(skipped == 1 && after.count == 3 && tracks == newTracks)
        }
        let originalTracks = try local.tracks(for: local.catalog(search: localText)[0])
        precondition(originalTracks == [localTrack])
        let copyOptions = ProfileExportOptions(characters: false, recordings: false, catalogue: true)
        try await recipient.importGamePackage(from: contents, transfer: portable.file,
                                              roster: CharacterRoster(characters: [], defaultVoices: [:]),
                                              destination: importedID, options: copyOptions, reading: false)
        let textOnly = try recipient.dialogueStore(for: recipient.activeGame.id)
        let textLines = try textOnly.catalog()
        let textHistory = try textOnly.history()
        let textKeys = try textOnly.indexedTrackKeys()
        precondition(textLines.count >= 3 && textLines.allSatisfy { $0.speakers.isEmpty } && textHistory.isEmpty && textKeys.isEmpty)
        print("PASS selective new profile, inactive merge, PCM collision, local audio preservation, repeat import and history")
        let damaged = try FileHandle(forWritingTo: archive)
        try damaged.seek(toOffset: 30)
        try damaged.write(contentsOf: Data([0xff]))
        try damaged.close()
        do {
            _ = try ImportDocument(url: archive, destination: originalID)
            fatalError("Damaged profile accepted")
        } catch {}
        print("PASS single-file profile, overwrite, checksum, separate library, recordings without models and history")
        let bundle = root.appendingPathComponent("Game.srprofile")
        try await reader.exportGamePackage(profileID: gameID, to: bundle)
        // Replacing an existing package must publish a complete snapshot.
        try await reader.exportGamePackage(profileID: gameID, to: bundle)
        let manifest = try GameProfilePackage.manifest(at: bundle)
        guard case .fullProfile(let copy) = manifest else { fatalError("Missing profile") }
        var stale = copy
        stale.roster.characters.removeAll { $0.id == target }
        let stray = root.appendingPathComponent("snapshot.sqlite")
        try store.backup(to: stray)
        do {
            try GameProfilePackage.export(.fullProfile(stale), snapshot: stray, audio: reader.dialogueFiles.audio(for: gameID), to: bundle)
            fatalError("Export accepted a database with an incomplete character roster")
        } catch { }
        try await reader.importGamePackage(from: bundle, transfer: manifest, roster: copy.roster, destination: gameID)
        let copyID = reader.activeGame.id
        precondition(copyID != gameID)
        let restored = try reader.dialogueStore(for: copyID)
        let restoredPhrase = try restored.catalog(search: sentence)[0]
        let restoredTracks = try restored.tracks(for: restoredPhrase)
        precondition(restoredTracks.contains(edited))
        let restoredEvents = try restored.history()
        precondition(Set(restoredEvents.map(\.id)) == Set(events.map(\.id)))
        let copiedCounts = try restored.characterCounts()
        precondition(copiedCounts[target]?.occurrences == 1)
        var partial = SubtitleLine(text: "closed tonight.")!
        partial.fullDialogue = "The roxd is\nclosed tonight."
        partial.precedingRow = "The roxd is"
        precondition(partial.speechAfterCorrection(sentence) == "closed tonight.")
        try DialogueAudioFile.validate(reader.dialogueFiles.audio(for: copyID).appendingPathComponent(audioURL.lastPathComponent))
        let sourceAudio = bundle.appendingPathComponent("audio").appendingPathComponent(audioURL.lastPathComponent)
        let packagedEdited = bundle.appendingPathComponent("audio").appendingPathComponent(editedURL.lastPathComponent)
        try fm.removeItem(at: packagedEdited)
        do {
            try await reader.importGamePackage(from: bundle, transfer: manifest, roster: copy.roster, destination: copyID)
            fatalError("A package missing an indexed audio track was accepted")
        } catch { }
        try fm.copyItem(at: editedURL, to: packagedEdited)
        try fm.removeItem(at: editedURL)
        do {
            try GameProfilePackage.export(manifest, snapshot: stray, audio: reader.dialogueFiles.audio(for: gameID), to: bundle)
            fatalError("Export accepted a missing indexed audio track")
        } catch { }
        try fm.copyItem(at: packagedEdited, to: editedURL)
        try Data([0, 0]).write(to: sourceAudio)
        let profileCount = reader.gameProfiles.count
        do {
            try await reader.importGamePackage(from: bundle, transfer: manifest, roster: copy.roster, destination: copyID)
            fatalError("Corrupt PCM accepted")
        } catch { }
        precondition(reader.activeGame.id == copyID && reader.gameProfiles.count == profileCount)
        let copiedHistory = try restored.history()
        var last = SubtitleLine(text: "Last frame from the old profile.")!
        last.speakerLabel = "Visitor"
        reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [last]), at: time + 1)
        reader.createGame("Another game")
        reader.dialogueFiles.writes.sync {}
        let oldHistory = try restored.history()
        precondition(oldHistory.count == copiedHistory.count + 1)
        let otherID = reader.activeGame.id
        let other = try reader.dialogueStore(for: otherID)
        let empty = try other.history()
        let independent = try other.correctedText("The roxd is closed tonight.", language: .english)
        precondition(empty.isEmpty && independent != sentence)
        try "text\nAn unsigned line.\n".write(to: file, atomically: true, encoding: .utf8)
        _ = try await reader.importDialogueTSV(url: file, source: "unsigned", mapping: DialogueTSVMapping(text: 0), profileID: otherID)
        let nothingToSync = try await reader.syncCharactersFromTSV(profileID: otherID)
        precondition(nothingToSync.found == 0 && nothingToSync.shown == 0)
        try await checkActiveSessionRemoval(reader, store: other)
        reader.selectGame(gameID)
        let afterRestart = Reader(defaults: defaults, warmVoices: false, libraryRoot: root)
        let reopened = try afterRestart.dialogueStore(for: afterRestart.activeGame.id).history()
        precondition(afterRestart.activeGame.id == gameID && reopened.count == 2)
        try await checkImportedVoiceDefaults(afterRestart, file: file)
        try await checkRosterTools(afterRestart, defaults: defaults, root: root)
        print("PASS per-profile OCR, continuation, TSV correction, muted and unknown speakers, alias merge, >16 MiB transfer, corrupt recovery and restart")
    }

    private static func checkRecordingChoices(in root: URL) throws {
        let here = root.appending(path: "local-choices")
        let there = root.appending(path: "incoming-choices")
        let local = try DialogueStore(directory: here)
        let incoming = try DialogueStore(directory: there)
        let sentences = ["Keep this.", "Replace this."]
        func add(_ store: DialogueStore, text: String, key: String, route: String, sample: UInt8) throws {
            let track = DialogueCachedTrack(key: String(repeating: key, count: 64), routeKey: String(repeating: route, count: 64),
                                            catalogueText: text, spokenText: text, speaker: .alex, previousDialogue: nil,
                                            compactPauses: false, tuning: nil, originalSpeakerID: SubtitleSpeaker.alex.rawValue)
            let url = store.file.deletingLastPathComponent().appending(path: "audio/" + track.key + ".pcm")
            if !FileManager.default.fileExists(atPath: url.path) {
                let writer = try DialogueAudioFile.Writer(url)
                try writer.append(Data(repeating: sample, count: 480), rate: 24_000)
                try writer.finish()
            }
            try store.saveTrack(track)
        }
        for store in [local, incoming] {
            for text in sentences {
                try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: text, finalText: text,
                                 language: .english, characterID: nil)
            }
        }
        try add(local, text: sentences[0], key: "a", route: "1", sample: 1)
        try add(local, text: sentences[1], key: "a", route: "1", sample: 1)
        try add(local, text: sentences[1], key: "b", route: "2", sample: 2)
        try add(incoming, text: sentences[0], key: "c", route: "1", sample: 3)
        try add(incoming, text: sentences[1], key: "d", route: "1", sample: 4)
        try add(incoming, text: sentences[1], key: "e", route: "2", sample: 5)
        let matches = try DialogueStore.recordingConflicts(local: here, package: there)
        precondition(matches.count == 2 && matches[1].local.count == 2 && matches[1].incoming.count == 2)
        let db = try DialogueDatabase(local.file.path)
        try db.execute("CREATE TRIGGER deny BEFORE INSERT ON cached_tracks BEGIN SELECT RAISE(ABORT,'rollback'); END")
        do {
            _ = try local.mergeProfile(from: there, characterIDs: [:], replacing: matches)
            fatalError("Failed replacement must roll back")
        } catch let error as DialogueDatabaseError { precondition(error.details.contains("rollback")) }
        try db.execute("DROP TRIGGER deny")
        func check(_ letters: Set<String>) throws {
            let keys = try local.indexedTrackKeys()
            let urls = try FileManager.default.contentsOfDirectory(at: here.appending(path: "audio"), includingPropertiesForKeys: nil)
            precondition(keys == Set(letters.map { String(repeating: $0, count: 64) }) && urls.count == keys.count)
            for url in urls { try DialogueAudioFile.validate(url) }
        }
        try check(["a", "b"])
        let skipped = try local.mergeProfile(from: there, characterIDs: [:], replacing: [matches[1]])
        precondition(skipped == 1)
        try check(["a", "d", "e"])
        do {
            _ = try local.mergeProfile(from: there, characterIDs: [:], replacing: matches)
            fatalError("Stale choices must be rejected")
        } catch is BilingualText {}
        try check(["a", "d", "e"])
        let all = try DialogueStore.recordingConflicts(local: here, package: there)
        let remaining = try local.mergeProfile(from: there, characterIDs: [:], replacing: all)
        precondition(remaining == 0)
        try check(["c", "d", "e"])
        print("PASS recording comparison, mixed and bulk replacement, shared files, stale selection and rollback")
    }

    @MainActor private static func checkActiveSessionRemoval(_ reader: Reader, store: DialogueStore) async throws {
        let profile = reader.activeGame.id
        let first = UUID(), second = UUID(), third = UUID()
        func capture(_ id: UUID, _ text: String) {
            var line = SubtitleLine(text: text)!
            line.occurrenceID = id
            reader.receive(SubtitleFrame(hasDialogue: true, subtitles: [line]), at: ProcessInfo.processInfo.systemUptime)
        }
        capture(first, "Come closer.")
        capture(second, "I can see you.")
        reader.dialogueFiles.writes.sync {}
        let session = try store.sessions()[0].id
        try await reader.removeHistory(.entries(session: session, ids: [first]), profileID: profile)
        capture(first, "Come closer. Over here.")
        reader.dialogueFiles.writes.sync {}
        let kept = try store.history(sessionID: session)
        precondition(kept.map(\.id) == [second])
        try await reader.removeHistory(.session(session), profileID: profile)
        capture(second, "I can see you now.")
        capture(third, "We have arrived.")
        reader.dialogueFiles.writes.sync {}
        let rows = try store.history()
        precondition(rows.map(\.id) == [third] && rows[0].sessionID != session)
    }

    @MainActor private static func checkGTAArchive(in root: URL) async throws {
        let suite = "DialogueZIP-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = root.appending(path: "gta6-text-lang-main")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let english = folder.appending(path: "en-US.tsv")
        let russian = folder.appending(path: "ru-RU.tsv")
        let header = "id\tcategory\ttext\n"
        let before = "See you soon."
        try (header + "test\tdialogue\t~sl:0.0~\(before)~sl:0.8~Good luck.\nname\tspeaker_name\tAndy\n")
            .write(to: english, atomically: true, encoding: .utf8)
        try (header + "test\tdialogue\t~s~До встречи.\nname\tspeaker_name\tЭнди\nmenu\tui\tМеню\n")
            .write(to: russian, atomically: true, encoding: .utf8)
        let archive = root.appending(path: "user-selected.zip")
        let zipper = Process()
        zipper.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zipper.arguments = ["-c", "-k", "--keepParent", folder.path, archive.path]
        try zipper.run()
        zipper.waitUntilExit()
        precondition(zipper.terminationStatus == 0)
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root.appending(path: "archive-data"))
        let game = reader.activeGame
        let result = try await reader.importGTADialogue(at: archive, profileID: game.id)
        let store = try reader.dialogueStore(for: game.id)
        let catalogue = try store.catalog()
        precondition(result.rows == [.english: 2, .russian: 1] && catalogue.count == 3)
        precondition(catalogue.contains { $0.text == before && $0.sources.first?.rowID == "test" })
        precondition(catalogue.contains { $0.text == "Good luck." && $0.sources.first?.rowID == "test#card-2" })
        precondition(catalogue.contains { $0.text == "До встречи." && $0.language == .russian })
        precondition(reader.characters.entry(named: "Andy", language: .english, in: game.rosterKey) != nil
            && reader.characters.entry(named: "Энди", language: .russian, in: game.rosterKey) != nil)
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: before, finalText: before,
                         language: .english, characterID: nil)
        let phrasesBefore = try store.catalog().map(\.id)
        _ = try await reader.importGTADialogue(at: folder, profileID: game.id)
        let phrasesAfter = try store.catalog().map(\.id)
        precondition(phrasesBefore == phrasesAfter)

        try (header + "test\tdialogue\tWould replace the English phrase.\n").write(to: english, atomically: true, encoding: .utf8)
        try "invalid\theader\n".write(to: russian, atomically: true, encoding: .utf8)
        do {
            _ = try await reader.importGTADialogue(at: folder, profileID: game.id)
            fatalError("Imported a malformed bilingual source")
        } catch { }
        let existing = try store.catalog().map(\.id)
        let history = try store.history()
        precondition(existing == phrasesBefore && history.count == 1)
        print("PASS GTA VI archive and folder import, both languages and names, safe repeat and rollback")
    }

    @MainActor private static func checkBundledCatalogue(in root: URL) async throws {
        let suite = "BundledCatalogue-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let package = root.appending(path: "Starter.srprofile")
        let seed = try DialogueStore(directory: package)
        let source = package.appending(path: "seed.tsv")
        let line = "Looks like rain."
        try "id\ttext\nline\t\(line)\n".write(to: source, atomically: true, encoding: .utf8)
        _ = try seed.importTSV(url: source, source: "bundle", mapping: DialogueTSVMapping(text: 1, rowID: 0)) { _, _ in nil }
        let workspace = GameWorkspace.load(from: defaults)
        var library = workspace.characters
        let game = workspace.active
        let andy = try library.ensureCharacter(named: "Andy", language: .english, in: game.rosterKey)
        let rows = try seed.catalog()
        let row = DialogueSpeakerSource(source: "bundle", rowID: "line", language: .english, phrase: rows[0].id)
        _ = try seed.refreshSpeakerOverlays(explorer: nil, history: [.init(row: row, owner: andy, name: "Andy")],
                                             historySource: DialogueStore.bundledHistoryOverlay)
        let metadata = #"{"version":1,"source":"bundle","names":[{"key":"ANDY","language":"en","name":"Andy"}],"explorer":[]}"#
        try metadata.write(to: package.appending(path: DialogueSpeakerDirectory.filename), atomically: true, encoding: .utf8)
        let snapshot = root.appending(path: "standalone.sqlite")
        try seed.backup(to: snapshot)
        let standalone = root.appending(path: "Standalone.srprofile")
        try FileManager.default.createDirectory(at: standalone, withIntermediateDirectories: false)
        try FileManager.default.moveItem(at: snapshot, to: standalone.appending(path: DialogueStore.filename))
        try FileManager.default.copyItem(at: package.appending(path: DialogueSpeakerDirectory.filename),
                                         to: standalone.appending(path: DialogueSpeakerDirectory.filename))
        try GameTransfer.export(game, library: library, full: true).encode().write(to: standalone.appending(path: "profile.json"))

        let location = root.appending(path: "clean")
        let existing = Reader(defaults: defaults, warmVoices: false, libraryRoot: location, bundledCatalogue: standalone)
        let existingRows = try existing.dialogueStore(for: game.id).catalog()
        precondition(existing.activeGame.id == game.id && existingRows.isEmpty)
        defaults.removePersistentDomain(forName: suite)
        let clean = Reader(defaults: defaults, warmVoices: false, libraryRoot: location, bundledCatalogue: standalone)
        let id = clean.activeGame.id
        let store = try clean.dialogueStore(for: id)
        let history = try store.history()
        let lines = try store.catalog(characterID: andy)
        precondition(id != game.id && lines.map(\.text) == [line] && history.isEmpty)
        precondition(clean.characters.entry(named: "Andy", language: .english, in: clean.activeGame.rosterKey)?.id == andy)
        precondition(!FileManager.default.fileExists(atPath: clean.dialogueFiles.audio(for: id).path))
        _ = try await clean.syncCharactersFromTSV(profileID: id)
        clean.setCharacterPlayback(.muted, id: andy)
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: line, finalText: line,
                         language: .english, characterID: andy)
        let reopened = Reader(defaults: defaults, warmVoices: false, libraryRoot: location, bundledCatalogue: standalone)
        let reopenedStore = try reopened.dialogueStore(for: id)
        let reopenedLines = try reopenedStore.catalog(characterID: andy)
        let reopenedHistory = try reopenedStore.history()
        precondition(reopened.activeGame.id == id && reopenedLines.map(\.text) == [line] && reopenedHistory.count == 1)
        precondition(reopened.characters.games[reopened.activeGame.rosterKey]?[andy]?.playback == .muted)
        print("PASS bundled GTA library on fresh setup, confirmed links survive sync, existing profiles and later history preserved")
    }

    @MainActor private static func checkDistributedCatalogue(in app: URL) async throws {
        guard let package = Bundle(url: app)?.url(forResource: "GTA VI", withExtension: "srprofile"),
              let directory = try DialogueSpeakerDirectory.load(from: package.appending(path: DialogueSpeakerDirectory.filename))
        else { throw DialogueDatabaseError("Missing catalogue in distributed application") }
        let suite = "ReleasedGTA-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = URL.temporaryDirectory.appending(path: suite)
        defer { defaults.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(at: root) }
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root, bundledCatalogue: package)
        let game = reader.activeGame
        let roster = reader.characters
        precondition(game.name == "GTA VI" && game.capture == nil && game.remotePlay)
        for language in AppLanguage.allCases {
            let names = directory.names.filter { $0.language == language }
            precondition(names.count == 109 && names.allSatisfy {
                roster.entry(named: $0.name, language: language, in: game.rosterKey)?.isHidden == false
            })
        }
        let store = try reader.dialogueStore(for: game.id)
        let corrected = try store.correctedText("Ох. неудача.", language: .russian)
        let history = try store.history()
        let sessions = try store.sessions()
        let counts = try store.characterCounts()
        let andy = roster.entry(named: "Энди", language: .russian, in: game.rosterKey)!.id
        precondition(corrected == "Ох, неудача." && history.isEmpty && sessions.isEmpty)
        precondition(counts[andy]?.phrases == 39 && counts[andy]?.occurrences == 0)
        precondition(!FileManager.default.fileExists(atPath: reader.dialogueFiles.audio(for: game.id).path))
        let result = try await reader.syncCharactersFromTSV(profileID: game.id)
        let afterSync = try store.characterCounts()
        precondition(result.explorer == directory.explorer.count && result.history == 0 && afterSync[andy]?.phrases == 39)
        print("PASS installed GTA VI: both 109-name rosters, TSV OCR correction, Andy’s 39 lines, empty history and audio, identical links after sync")
    }

    @MainActor private static func checkRosterTools(_ reader: Reader, defaults: UserDefaults, root: URL) async throws {
        let game = reader.activeGame
        let store = try reader.dialogueStore(for: game.id)
        let cache = reader.dialogueFiles.audio(for: game.id)
        let pcm = try FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)
        precondition(!pcm.isEmpty)
        let priorHistory = try store.history()
        let priorSourceIDs = try store.importedCharacterIDs()
        let ignored = try reader.ensureDialogueCharacter(named: "Ложное имя", language: .russian, profileID: game.id)
        reader.setCharacterStatus(.blocked, id: ignored)
        reader.setCharacterGender(.male, id: ignored)
        let names = reader.characters.roster(for: game.rosterKey).characters
        precondition(Set(names.map(\.status)) == Set(GameCharacter.Status.allCases))
        precondition(Set(names.map(\.language)) == Set(AppLanguage.allCases))
        precondition(reader.resetCharacterSettings(profileID: game.id) > 0)
        let reopened = Reader(defaults: defaults, warmVoices: false, libraryRoot: root)
        let reset = reopened.characters.roster(for: game.rosterKey).characters
        precondition(reset.map(\.id) == names.map(\.id) && reset.map(\.status) == names.map(\.status) && reset.allSatisfy {
            !$0.isHidden && $0.voiceID == nil && $0.gender == nil && $0.playback == nil
        })
        let tsv = root.appending(path: "speaker-evidence.tsv")
        let sample = "time-to-leave"
        let phrase = "Leaving before sunrise."
        let historyID = "andy-cafe"
        let historyText = "Кафе открыто с утра."
        let conflictID = "other"
        let conflictText = "Take some time to rest."
        try ("id\tlanguage\ttext\n\(sample)\ten\t\(phrase)\n\(historyID)\tru\t\(historyText)\n\(conflictID)\ten\t\(conflictText)\n")
            .write(to: tsv, atomically: true, encoding: .utf8)
        _ = try await reopened.importDialogueTSV(url: tsv, source: "Evidence", mapping: DialogueTSVMapping(
            text: 2, language: 1, rowID: 0), profileID: game.id)
        let andy = try reopened.ensureDialogueCharacter(named: "Энди", language: .russian, profileID: game.id)
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: historyText, finalText: historyText,
                         language: .russian, characterID: andy, rawSpeaker: "Энди")
        try store.record(sessionID: UUID(), occurrenceID: UUID(), date: .now, rawText: conflictText, finalText: conflictText,
                         language: .english, characterID: "en/visitor", rawSpeaker: "Unclear")
        func hash(_ text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }
        let document: [String: Any] = [
            "version": 1, "source": "Evidence",
            "names": [["key": "J", "language": "en", "name": "Visitor"], ["key": "A", "language": "ru", "name": "Энди"],
                      ["key": "N", "language": "en", "name": "Parker"]],
            "explorer": [
                ["rowID": sample, "language": "en", "key": "N", "sha256": hash(phrase)],
                ["rowID": conflictID, "language": "en", "key": "N", "sha256": hash(conflictText)],
                ["rowID": sample, "language": "en", "key": "J", "sha256": hash("Changed text")]
            ]
        ]
        let metadata = reopened.dialogueFiles.directory(for: game.id).appendingPathComponent(DialogueSpeakerDirectory.filename)
        try JSONSerialization.data(withJSONObject: document).write(to: metadata)
        let synced = try await reopened.syncCharactersFromTSV(profileID: game.id)
        precondition(synced.found == priorSourceIDs.union(["en/parker","ru/энди","en/visitor"]).count)
        precondition(synced.shown == 1 && synced.explorer == 1 && synced.history == 1)
        let explorerRows = try store.catalog(characterID: "en/parker")
        precondition(explorerRows.map(\.text) == [phrase] && explorerRows[0].sources.contains { $0.source == DialogueStore.explorerOverlay })
        let historyRows = try store.catalog(characterID: andy)
        precondition(historyRows.map(\.text) == [historyText] && historyRows[0].sources.contains { $0.source == DialogueStore.historyOverlay })
        let second = try await reopened.syncCharactersFromTSV(profileID: game.id)
        precondition(second.shown == 0 && second.explorer == 1 && second.history == 1)

        let englishNames = reopened.characters.roster(for: game.rosterKey).characters.filter { $0.language == .english && !$0.isHidden }
        let russianNames = reopened.characters.roster(for: game.rosterKey).characters.filter { $0.language == .russian && !$0.isHidden }
        let scoped = try await reopened.syncCharactersFromTSV(profileID: game.id, language: .russian)
        precondition(scoped.explorer == 0 && scoped.history == 1)
        let retainedExplorer = try store.catalog(characterID: "en/parker")
        precondition(retainedExplorer.contains { $0.sources.contains { $0.source == DialogueStore.explorerOverlay } })
        _ = try reopened.removeAllCharacters(profileID: game.id, language: .russian)
        let scopedEN = try await reopened.syncCharactersFromTSV(profileID: game.id, language: .english)
        precondition(scopedEN.shown == 0 && scopedEN.explorer == 1 && scopedEN.history == 0)
        precondition(englishNames.allSatisfy { reopened.characters.games[game.rosterKey]?[$0.id]?.isHidden == false })
        precondition(russianNames.allSatisfy { reopened.characters.games[game.rosterKey]?[$0.id]?.isHidden == true })
        let retainedHistory = try store.catalog(characterID: andy)
        precondition(retainedHistory.contains { $0.sources.contains { $0.source == DialogueStore.historyOverlay } })
        let restoredRU = try await reopened.syncCharactersFromTSV(profileID: game.id, language: .russian)
        precondition(restoredRU.shown > 0 && restoredRU.history == 1)

        let snapshot = root.appending(path: "with-directory.srprofile")
        try await reopened.exportGamePackage(profileID: game.id, to: snapshot)
        let transfer = try GameProfilePackage.manifest(at: snapshot)
        guard case .fullProfile(let copy) = transfer else { preconditionFailure() }
        try await reopened.importGamePackage(from: snapshot, transfer: transfer, roster: copy.roster, destination: game.id)
        let moved = try await reopened.syncCharactersFromTSV(profileID: reopened.activeGame.id)
        precondition(moved.explorer == 1 && moved.history == 1)
        let afterSync = try store.history()
        precondition(afterSync.filter { event in priorHistory.contains { $0.id == event.id } }.map(\.id) == priorHistory.map(\.id))
        for audio in pcm { try DialogueAudioFile.validate(audio) }
        try "id\tlanguage\ttext\n\(sample)\ten\tA changed source.\n".write(to: tsv, atomically: true, encoding: .utf8)
        _ = try await reopened.importDialogueTSV(url: tsv, source: "Evidence", mapping: DialogueTSVMapping(
            text: 2, language: 1, rowID: 0), profileID: reopened.activeGame.id)
        let restoredStore = try reopened.dialogueStore(for: reopened.activeGame.id)
        let obsolete = try restoredStore.catalog(characterID: "en/parker")
        precondition(obsolete.isEmpty)
        print("PASS reset keeps names and states, Explorer and history links are verified and repeatable, package retains directory and source changes retire old links")
    }

    @MainActor private static func checkImportedVoiceDefaults(_ reader: Reader, file: URL) async throws {
        let game = reader.activeGame
        let tsv = """
            text\tspeaker
            Пойдём вместе.\tЛусия Каминос
            Хорошая погода.\tМестная жительница
            """
        try tsv.write(to: file, atomically: true, encoding: .utf8)
        let mapping = DialogueTSVMapping(text: 0, fixedLanguage: .russian, speaker: 1)
        let count = try await reader.importDialogueTSV(url: file, source: "cast and NPC", mapping: mapping, profileID: game.id)
        precondition(count == 2)
        let store = try reader.dialogueStore(for: game.id)
        let mainLine = try store.catalog(search: "Пойдём вместе.").first
        let npcLine = try store.catalog(search: "Хорошая погода.").first
        precondition(mainLine?.speakers.first?.characterID == "ru/лусия")
        precondition(npcLine?.speakers.first?.characterID == "ru/местная жительница")

        let library = reader.characters
        let voices: [SubtitleSpeaker] = [.voxFemaleRU, .qwenDesignRussian]
        for (caption, expected) in [("Лусия Каминос: Пойдём вместе.", GameCharacter.Playback.foreground),
                                    ("Местная жительница: Хорошая погода.", .background)] {
            var line = CharacterDialogue.parse(caption)!
            line.isNPCInteraction = false
            let character = library.entry(for: line)
            precondition(character != nil && character?.playback == nil && character?.voiceID == nil)
            precondition(library.playback(for: line) == expected)
            precondition(library.voice(for: line, available: voices, fallback: nil) == .voxFemaleRU)
        }
        reader.assignCharacterVoice(.voxFemaleRU, id: "ru/лусия")
        reader.setCharacterPlayback(.muted, id: "ru/лусия")
        _ = try await reader.importDialogueTSV(url: file, source: "cast and NPC", mapping: mapping, profileID: game.id)
        let lucia = reader.characters.entry(named: "Лусия Каминос", language: .russian, in: game.rosterKey)
        precondition(lucia?.voiceID == SubtitleSpeaker.voxFemaleRU.rawValue && lucia?.playback == .muted)
        print("PASS TSV aliases use the game's automatic cast volume and VoxCPM2 defaults")
    }
}
