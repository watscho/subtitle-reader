import Foundation

private func expect(_ value: @autoclosure () throws -> Bool, _ why: String) throws {
    if try !value() { throw DialogueDatabaseError("Check failed: " + why) }
}

private func mustFail(_ why: String, _ operation: () throws -> Void) throws {
    do { try operation() } catch { return }
    throw DialogueDatabaseError("Expected failure: " + why)
}

@main
struct DialogueStoreTests {
    static func main() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dialogue-store-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("A"), second = root.appendingPathComponent("B")
        let store = try DialogueStore(directory: first)
        let other = try DialogueStore(directory: second)
        let tsv = root.appendingPathComponent("test.tsv")
        let header = "ID\tlang\tcategory\tspeaker\ttext\n"
        let lines = """
            aa\ten\tdialogue\tCaptain\tCross the northern bridge.
            bb\ten\tdialogue\tScout\tCross the northern bridge.
            aa\tru\tdialogue\tКапитан\tПереходи северный мост.
            zz\ten\tmenu\t\tSettings
            xx\ten\tdialogue\t\tGo!
            """
        func write(_ text: String) throws { try Data(text.utf8).write(to: tsv) }
        try write("\u{feff}" + header + lines)
        let preview = try DialogueTSV.preview(url: tsv)
        let mapping = preview.mapping
        try expect(mapping.text == 4 && mapping.rowID == 0 && mapping.allowedCategories == ["dialogue"], "preview recognises mapped columns")
        func resolve(_ label: String, _ language: AppLanguage) -> String? {
            language.rawValue + "/" + label.lowercased()
        }
        try expect(store.importTSV(url: tsv, source: "script", mapping: mapping, resolveSpeaker: resolve) == 4, "category selection")
        let pending = try DialogueStore(directory: first).pendingRoster()
        let oldBatches = Set(pending.map(\.batchID))
        try expect(pending.count == 3 && oldBatches.count == 1, "pending roster survives process reopen")
        try expect(other.pendingRoster().isEmpty, "pending names stay in their profile")
        try expect(store.sessions().isEmpty, "no invented history")
        try expect(other.catalog().isEmpty, "separate profile")
        var catalog = try store.catalog()
        try expect(catalog.count == 3, "deduplicated phrases")
        let en = catalog.first { $0.language == .english && $0.text != "Go!" }!
        try expect(en.speakers.count == 2 && en.sources.count == 2 && en.speakers.allSatisfy { $0.imported && !$0.manual && $0.count == 0 },
                   "distinct source row IDs and imported links")
        try store.link(phraseID: en.id, characterID: "en/guide", source: en.sources.first { $0.rowID == "aa" }!)
        try store.link(phraseID: en.id, characterID: "en/scout")
        let raw = "Cross the northemn bridge."
        try expect(store.correctedText(raw, language: .english) == en.text, "one fuzzy edit")
        try expect(store.correctedText(raw, language: .russian) == raw, "language boundary")
        try expect(store.correctedText("Gi!", language: .english) == "Gi!", "short and uncertain")
        try expect(store.correctedText("the northern bridge.", language: .english) == "the northern bridge.", "complete line required")

        let now = Date(), session = UUID(), one = UUID(), two = UUID(), three = UUID()
        func record(_ id: UUID, _ rawText: String, _ final: String, _ speaker: String?) throws {
            try store.record(sessionID: session, occurrenceID: id, date: now, rawText: rawText, finalText: final,
                             language: .english, characterID: speaker, rawSpeaker: speaker == nil ? nil : "Scout",
                             rawCaption: speaker == nil ? nil : "[Scout] " + rawText)
        }
        try record(one, "Cross the", "Cross the", "en/scout")
        try record(two, raw, en.text, nil)
        try record(one, raw, en.text, "en/scout")
        var events = try store.history(sessionID: session)
        try expect(events.count == 2 && events.map(\.id) == [one,two] && events.map(\.order) == [1,2], "extension and event order")
        try expect(events[0].corrected && events[0].rawText == raw && events[0].rawCaption == "[Scout] " + raw, "original caption")
        try expect(events[1].characterID == nil && Set(events[1].suggestions) == ["en/captain","en/scout","en/guide"], "unknown speaker remained unknown")
        try record(three, en.text, en.text, nil)
        try store.assign(occurrenceIDs: [two,three], characterID: "en/guide")
        try record(three, en.text, en.text, "en/scout")
        try expect(store.characterCounts()["en/guide"]?.occurrences == 2, "manual assignment survives late capture")
        try store.assign(occurrenceIDs: [two], characterID: nil)
        try expect(store.characterCounts()["en/guide"]?.occurrences == 1, "cleared assignment recalculates counts")
        try expect(store.catalog(characterID: "en/guide").count == 1, "character catalogue")
        try store.mergeCharacter("en/guide", into: "en/scout")
        let counts = try store.characterCounts()
        try expect(counts["en/guide"] == nil && counts["en/scout"]?.occurrences == 2 && counts["en/scout"]?.phrases == 1, "merge counts")
        try store.assign(occurrenceIDs: [three], characterID: "en/guide")
        try expect(store.history(sessionID: session).last?.characterID == "en/scout", "a late assignment uses the merged ID")
        try store.link(phraseID: en.id, characterID: "en/guide")
        try mustFail("cross-language occurrence assignment") { try store.assign(occurrenceIDs: [one,two], characterID: "ru/скаут") }
        try mustFail("cross-language manual link") { try store.link(phraseID: en.id, characterID: "ru/скаут") }
        try mustFail("cross-language character merge") { try store.mergeCharacter("en/scout", into: "ru/скаут") }
        try expect(store.preparationPhrases(characterID: "en/scout").count == 1, "distinct preparation phrases")
        try expect(store.history(sessionID: session, limit: 1, offset: 1).first?.id == two, "history paging")
        try expect(store.catalog(search: "сЕВЕРНЫЙ").count == 1, "Cyrillic insensitive search")

        try write(header + lines)
        try expect(store.importTSV(url: tsv, source: "script", mapping: mapping, resolveSpeaker: resolve) == 4, "duplicate import")
        try store.acknowledgeRoster(batchIDs: oldBatches)
        let current = try store.pendingRoster()
        try expect(current.count == 3 && !oldBatches.contains(current[0].batchID), "old acknowledgement cannot drop reimported names")
        try store.acknowledgeRoster(batchIDs: Set(current.map(\.batchID)))
        try expect(store.pendingRoster().isEmpty, "acknowledgement drains delta")
        try store.remapImportedSpeaker(source: "script", rawSpeaker: "Scout", language: .english, to: "en/captain")
        let remapped = try store.catalog(search: en.text)[0]
        try expect(remapped.speakers.contains { $0.characterID == "en/scout" && !$0.imported && $0.manual && $0.count == 2 }, "source remapping preserves manual pins and sightings")
        try expect(store.sessions().first?.count == 3, "import preserves encounters")
        try write(header + lines + "\naa\ten\tdialogue\tScout\tConflict.")
        try mustFail("conflicting duplicate source IDs") {
            try store.importTSV(url: tsv, source: "script", mapping: mapping, resolveSpeaker: resolve)
        }
        try expect(store.catalog().count == 3, "no partial import")
        try write(header + "cancel\ten\tdialogue\tInterrupted\tUnexpected line.")
        let cancelled = Task.detached {
            try store.importTSV(url: tsv, source: "script", mapping: mapping) { label, language in
                withUnsafeCurrentTask { $0?.cancel() }
                return language.rawValue + "/" + label
            }
        }
        do {
            _ = try await cancelled.value
            throw DialogueDatabaseError("Cancelled TSV import committed")
        } catch is CancellationError {}
        try expect(store.catalog(search: "Unexpected line.").isEmpty && store.pendingRoster().isEmpty,
                   "cancellation rolls back catalogue, source links and roster delta")
        let changed = "Cross the western bridge."
        try write(header + "aa\ten\tdialogue\tCommander\t" + changed)
        try store.importTSV(url: tsv, source: "script", mapping: mapping) { label, language in
            // A capture on another connection can still read and write while the import is in progress.
            try expect(try store.correctedText(raw, language: .english) == en.text, "live old snapshot")
            try record(UUID(), "Look up.", "Look up.", nil)
            return resolve(label,language)
        }
        catalog = try store.catalog()
        let revised = catalog.first { $0.text == changed }!
        try expect(revised.speakers.contains { $0.characterID == "en/scout" && $0.manual && $0.count == 0 }, "source-linked manual assignment follows stable ID")
        try expect(catalog.first { $0.text == en.text }?.sources.isEmpty == true, "history keeps retired text")
        try expect(store.correctedText(raw, language: .english) == raw, "retired TSV no longer matches")

        try write("line\n\"He said \"\"go\"\".\nNext\tline.\"\r\nLast line\r\nLast line")
        let secondMapping = try DialogueTSV.preview(url: tsv).mapping
        try expect(other.importTSV(url: tsv, source: "separate", mapping: secondMapping) == 3, "quoted TSV and synthetic IDs")
        try expect(other.catalog().contains { $0.text == "He said \"go\".\nNext\tline." }, "multiline and escaped quote")
        try expect(other.catalog().first { $0.text == "Last line" }?.sources.count == 2, "identical rows keep source identity")
        try write("line\n\"unterminated")
        try mustFail("broken quoting") { _ = try other.importTSV(url: tsv, source: "separate", mapping: secondMapping) }
        try expect(other.catalog().count == 2, "failed replacement is atomic")
        try write(header + "a\ten\tdialogue\t\tCross the northern bridge.\nb\ten\tdialogue\t\tCross the northenn bridge.")
        _ = try other.importTSV(url: tsv, source: "ambiguous", mapping: mapping)
        try expect(other.correctedText("Cross the northetn bridge.", language: .english) == "Cross the northetn bridge.", "ambiguous match rejected")

        let languageMapping = DialogueTSVMapping(text: 1, language: 0)
        let twoLanguages = "lang\ttext\nen\tLights are turning\nru\tNights are burping\nru\tЛампы горят красивы\nen\tРампы горят красиво!"
        try write(twoLanguages)
        try other.importTSV(url: tsv, source: "runners-up", mapping: languageMapping)
        try expect(other.correctedText("Lights are burning", language: .english) == "Lights are turning",
                   "a foreign-language runner-up cannot veto the English correction")
        try expect(other.correctedText("Лампы горят красиво", language: .russian) == "Лампы горят красивы",
                   "a foreign-language runner-up cannot veto the Russian correction")
        try write(twoLanguages + "\nen\tNights are burping\nru\tХЛампы горят красив")
        try other.importTSV(url: tsv, source: "runners-up", mapping: languageMapping)
        try expect(other.correctedText("Lights are burning", language: .english) == "Lights are burning",
                   "runner-up with both boundary anchors changed vetoes unique nearest")
        try expect(other.correctedText("Лампы горят красиво", language: .russian) == "Лампы горят красиво",
                   "two edge indels shift the surviving Russian anchor")
        try write("lang\ttext\nen\t👩‍🔬Fans keep turning\nen\t🚦Fans keep runniny")
        try other.importTSV(url: tsv, source: "unicode edges", mapping: languageMapping)
        try expect(other.correctedText("👩‍🔬Fans keep running", language: .english) == "👩‍🔬Fans keep running",
                   "multi-scalar grapheme at the edge cannot hide a competing reading")

        try write("text\nХорошо.\nНет!\nТолько так?\nВерсия 105.\nПодожди — скоро приду…")
        let russianMapping = DialogueTSVMapping(text: 0, fixedLanguage: .russian)
        _ = try other.importTSV(url: tsv, source: "type", mapping: russianMapping)
        try expect(other.correctedText("Хорошо.*", language: .russian) == "Хорошо.", "terminal OCR star")
        try expect(other.correctedText("Нет!*", language: .russian) == "Нет!*", "short general text")
        try expect(other.correctedText("Только так!", language: .russian) == "Только так!", "question and exclamation remain distinct")
        try expect(other.correctedText("Версия 106.", language: .russian) == "Версия 106.", "preserve digits")
        try expect(other.correctedText("Подожди–скоро приду...", language: .russian) == "Подожди — скоро приду…", "dash spacing and ellipsis")
        try write("text\nПодожди - скоро приду...\nХорошо.*")
        _ = try other.importTSV(url: tsv, source: "second type", mapping: russianMapping)
        try expect(other.correctedText("Подожди–скоро приду...", language: .russian) == "Подожди–скоро приду...", "ambiguous typography preserves OCR")
        try expect(other.correctedText("Хорошо.*", language: .russian) == "Хорошо.*", "verbatim imported reading survives alternate typography")

        let raceCaption = "Джей и Бриттни... Мы едем на позицию с видом на трассу. Вломитесь оттуда."
        let raceOCR = "Джей и Бриттни..\nМы едем на позицию с видом на трассу. Вломитесь оттуда."
        try write("text\n" + raceCaption + "\nДержись в районе 20… Там ждут.")
        _ = try other.importTSV(url: tsv, source: "short ellipsis", mapping: russianMapping)
        try expect(other.correctedText(raceOCR, language: .russian) == raceCaption,
                   "a dropped ellipsis dot and line break match the imported caption")
        try expect(other.correctedText("Держись в районе 20.. Там ждут.", language: .russian) == "Держись в районе 20.. Там ждут.",
                   "a dot following a number stays as read")
        try write("text\nДжей и Бриттни… Мы едем на позицию с видом на трассу. Вломитесь оттуда.")
        _ = try other.importTSV(url: tsv, source: "ellipsis alternative", mapping: russianMapping)
        try expect(other.correctedText(raceOCR, language: .russian) == raceOCR,
                   "two imported spellings veto the correction")
        let literalRaceCaption = raceCaption.replacingOccurrences(of: "...", with: "..")
        try write("text\n" + literalRaceCaption)
        _ = try other.importTSV(url: tsv, source: "literal ellipsis", mapping: russianMapping)
        try expect(other.correctedText(raceOCR, language: .russian) == literalRaceCaption,
                   "the exact imported two-dot wording wins")

        try write("text\nОх, неудача.\nОх, неудача.\nОх, да!\nВерсия 1,5.\nШаг 1, 2 выполнен.\nОй, стой, погоди!")
        _ = try other.importTSV(url: tsv, source: "punctuation", mapping: russianMapping)
        try expect(other.correctedText("Ох. неудача.", language: .russian) == "Ох, неудача.",
                   "a unique comma variant corrects Lucia's OCR, even with duplicate TSV rows")
        try expect(other.correctedText("Ох. да!", language: .russian) == "Ох, да!",
                   "a punctuation correction can match a short full utterance")
        try expect(other.correctedText("Версия 1.5.", language: .russian) == "Версия 1.5.",
                   "a decimal point is distinct from a comma")
        try expect(other.correctedText("Шаг 1. 2 выполнен.", language: .russian) == "Шаг 1. 2 выполнен.",
                   "punctuation following a number stays as read")
        try expect(other.correctedText("Ой. стой. погоди!", language: .russian) == "Ой, стой, погоди!",
                   "both marks can differ in the only full-text variant")
        try write("text\nОй. стой, погоди!")
        _ = try other.importTSV(url: tsv, source: "punctuation alternative", mapping: russianMapping)
        try expect(other.correctedText("Ой. стой. погоди!", language: .russian) == "Ой. стой. погоди!",
                   "a second punctuation variant vetoes correction")
        try expect(other.correctedText("Ой. стой, погоди!", language: .russian) == "Ой. стой, погоди!",
                   "an exact imported reading still wins")

        try write("id\tru\ten\nshared\tМоре спокойно.\tThe sea is calm.")
        let wideRU = DialogueTSVMapping(text: 1, fixedLanguage: .russian, rowID: 0)
        let wideEN = DialogueTSVMapping(text: 2, fixedLanguage: .english, rowID: 0)
        try other.importTSV(url: tsv, source: "wide", mapping: wideRU)
        try other.importTSV(url: tsv, source: "wide", mapping: wideEN)
        let wide = try other.catalog(search: "shared")
        try expect(wide.count == 2 && Set(wide.map(\.language)) == [.english,.russian], "separate translations of the same source ID")
        try write("id\tru\ten\nshared\tМоре тихое.\tThe sea is calm.")
        try other.importTSV(url: tsv, source: "wide", mapping: wideRU)
        try expect(Set(other.catalog(search: "shared").map(\.text)) == ["Море тихое.", "The sea is calm."], "fixed-language replacement keeps the other translation")

        let copy = root.appendingPathComponent("copy")
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        let snapshot = copy.appendingPathComponent(DialogueStore.filename)
        try store.backup(to: snapshot)
        try DialogueStore.validate(database: snapshot, characters: ["en/scout": .english,"en/commander": .english])
        try mustFail("missing roster character") { try DialogueStore.validate(database: snapshot, characters: [:]) }
        try mustFail("roster language mismatch") { try DialogueStore.validate(database: snapshot, characters: ["en/scout": .russian]) }
        try expect(try FileManager.default.contentsOfDirectory(atPath: copy.path) == [DialogueStore.filename], "standalone snapshot")
        try DialogueDatabase(snapshot.path).execute("DROP INDEX middle_phrase; DROP INDEX punctuation_phrase; DROP TABLE catalogue_state")
        try DialogueStore.validate(database: snapshot)
        let reopened = try DialogueStore(directory: copy)
        let indexes = try DialogueDatabase(snapshot.path, readOnly: true).query("""
            SELECT name FROM sqlite_schema WHERE name IN ('middle_phrase', 'punctuation_phrase') ORDER BY name
            """) { $0.string(0) }
        try expect(indexes == ["middle_phrase", "punctuation_phrase"], "older snapshot acquires both derived lookup indexes")
        events = try reopened.history(sessionID: session)
        try expect(events.count == 4 && events[0].rawCaption == "[Scout] " + raw && events[1].characterID == nil, "reopened events")
        try expect(reopened.catalog().count == catalog.count && reopened.characterCounts()["en/scout"]?.occurrences == 2, "reopened catalog and counts")
        let secondSession = UUID(), extraID = UUID()
        try reopened.record(sessionID: secondSession, occurrenceID: extraID, date: now, rawText: "New encounter.",
                            finalText: "New encounter.", language: .english, characterID: "en/scout")
        let chosen = try reopened.catalog(search: en.text)[0]
        try reopened.removeCatalogue(chosen)
        try mustFail("stale catalogue selection cannot delete a replacement") { try reopened.removeCatalogue(chosen) }
        try expect(reopened.catalog(search: en.text).isEmpty && reopened.history(sessionID: session).count == 4,
                   "removing a catalogue line preserves session entries")
        try mustFail("cannot link a removed catalogue line") { try reopened.link(phraseID: chosen.id, characterID: "en/scout") }
        try expect(Set(reopened.removeHistory(.entries(session: session, ids: [one,two,extraID]))) == [one,two],
                   "only selected occurrences in the chosen session are deleted")
        try reopened.removeHistory(.session(session))
        try expect(reopened.sessions().map(\.id) == [secondSession] && reopened.catalog(search: "Look up.").count == 1,
                   "deleting a session retains its visible catalogue-only lines")
        try expect(reopened.catalog(search: en.text).isEmpty, "deleting history does not restore a deleted line")
        try reopened.removeCatalogue()
        try expect(reopened.catalog().isEmpty && reopened.history().map(\.id) == [extraID], "bulk catalogue removal keeps the other session")
        try expect(reopened.characterCounts()["en/scout"]?.phrases == 0 && reopened.preparationPhrases(characterID: "en/scout").isEmpty,
                   "removed catalogue lines leave character counts and preparation")
        try reopened.record(sessionID: secondSession, occurrenceID: extraID, date: now, rawText: "New encounter.",
                            finalText: "New encounter.", language: .english, characterID: "en/scout")
        try expect(reopened.catalog().isEmpty, "continuing the same occurrence keeps the catalogue deletion")
        try reopened.record(sessionID: secondSession, occurrenceID: extraID, date: now, rawText: "New encounter. Stay here.",
                            finalText: "New encounter. Stay here.", language: .english, characterID: "en/scout")
        try expect(reopened.catalog().isEmpty && reopened.history().first?.finalText == "New encounter. Stay here.",
                   "an OCR extension updates the recorded history of a removed line")
        try reopened.record(sessionID: secondSession, occurrenceID: UUID(), date: now, rawText: "New encounter.",
                            finalText: "New encounter.", language: .english, characterID: "en/scout")
        try expect(reopened.catalog().count == 1, "a new encounter collects the phrase again")
        try reopened.removeCatalogue()
        try write("text\nNew encounter.")
        _ = try reopened.importTSV(url: tsv, source: "again", mapping: DialogueTSVMapping(text: 0, fixedLanguage: .english))
        try expect(reopened.catalog().first?.sources.first?.source == "again", "explicit import restores a deleted catalogue entry")
        try expect(try store.history(sessionID: session).count == 4 && other.catalog().count > 1, "independent profiles are unchanged")
        try DialogueStore.validate(database: snapshot)
        let unrelated = root.appendingPathComponent("unknown.sqlite")
        try DialogueDatabase(unrelated.path).execute("CREATE TABLE unrelated(a INTEGER)")
        try mustFail("wrong application database") { try DialogueStore.validate(database: unrelated) }
        try DialogueDatabase(snapshot.path).execute("CREATE TRIGGER foreign_trigger AFTER INSERT ON phrases BEGIN SELECT 1; END")
        try mustFail("unexpected schema") { try DialogueStore.validate(database: snapshot) }
        print("Dialogue store tests passed.")
    }
}
