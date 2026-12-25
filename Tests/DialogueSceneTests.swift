import Foundation

private func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !condition() { throw DialogueDatabaseError(message) }
}

private func mustFail(_ message: String, _ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw DialogueDatabaseError(message)
}

@main
struct DialogueSceneTests {
    static func main() throws {
        try checkNames()
        try checkTracker()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("dialogue-scenes-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try checkStore(in: root)
        print("Dialogue scene tests passed")
    }

    private static func checkNames() throws {
        try expect(DialogueScene.name(ofRow: "story/0567/4f2a90c1") == "story/0567", "The last part of a row ID is the line")
        try expect(DialogueScene.name(ofRow: "4f2a90c1") == nil && DialogueScene.name(ofRow: "/4f2a90c1") == nil,
                   "A plain row ID names no scene")
        // Profiles prepared outside the app write the same routes.
        try expect(DialogueScene.route(for: "story/0567") == String(repeating: "0", count: 32) + "0aed6f8da2aaae75e536dff8f9c0b98d",
                   "The route of a scene must not change between versions")
        try expect(DialogueCachedTrack.isValidKey(DialogueScene.route(for: "core/0298")), "A scene route is a valid route key")
    }

    private static func checkTracker() throws {
        var tracker = DialogueSceneTracker()
        let shared = ["core/0298", "core/0300", "story/0567"]
        try expect(tracker.observe("Давай!", scenes: shared, at: 0) == [], "Nothing is known before the first unique line")
        try expect(tracker.observe("Награду, да.", scenes: ["story/0567"], at: 1) == ["story/0567"], "An earlier shared line is weak evidence")
        try expect(tracker.observe("Давай!", scenes: shared, at: 2).first == "story/0567", "A unique line settles the scene of the next one")
        try expect(tracker.observe("Меню", scenes: [], at: 3) == [], "Text from outside the subtitle file has no scene")
        try expect(tracker.observe("Ты на что пялишься?", scenes: ["core/0298"], at: 4) == ["core/0298"], "A scene can change")
        try expect(tracker.observe("Эй!", scenes: shared, at: 5) == ["core/0298", "story/0567", "core/0300"],
                   "The newest scene comes first and the previous one stays next")
        try expect(tracker.observe("Эй!", scenes: shared, at: 300) == [], "Old lines do not decide")

        tracker = DialogueSceneTracker()
        _ = tracker.observe("Что?", scenes: ["a/1", "b/1"], at: 0)
        try expect(tracker.observe("Что?", scenes: ["a/1", "b/1"], at: 1) == [], "A repeated line is not evidence for itself")
        _ = tracker.observe("Только здесь.", scenes: ["b/1"], at: 2)
        for i in 0..<30 { _ = tracker.observe("Что?", scenes: ["a/1", "b/1"], at: 3 + Double(i)) }
        try expect(tracker.observe("Что?", scenes: ["a/1", "b/1"], at: 40) == ["b/1"], "A caption read many times does not push out the others")
        for i in 0..<12 { _ = tracker.observe("Реплика \(i)", scenes: ["c/1"], at: 41 + Double(i)) }
        try expect(tracker.observe("Что?", scenes: ["a/1", "b/1"], at: 60) == [], "Only the latest lines count")
    }

    private static func checkStore(in root: URL) throws {
        let store = try DialogueStore(directory: root)
        let file = root.appendingPathComponent("test.tsv")
        try """
        id\ttext\tlanguage
        story/0567/01\tДавай!\tru
        story/0567/02\tНаграду, да.\tru
        core/0298/01\tДавай!\tru
        core/0298/02\tДавай!\tru
        core/0300/01\tДавай!\tru
        plain\tПросто строка.\tru
        """.write(to: file, atomically: true, encoding: .utf8)
        try store.importTSV(url: file, source: "fixture", mapping: DialogueTSVMapping(text: 1, language: 2, rowID: 0)) { name, _ in name }
        try expect(store.scenes(for: "Давай!", language: .russian) == ["core/0298", "core/0300", "story/0567"], "List each scene of the line once")
        try expect(store.scenes(for: "Просто строка.", language: .russian).isEmpty && store.scenes(for: "Нет такой", language: .russian).isEmpty
                   && store.scenes(for: "Давай!", language: .english).isEmpty, "Other lines have no scenes")

        func track(_ digit: String, _ route: String, imported: Bool = true) -> DialogueCachedTrack {
            DialogueCachedTrack(key: String(repeating: digit, count: 64), routeKey: route, catalogueText: "Давай!", spokenText: "Давай!",
                                speaker: .kseniya, previousDialogue: nil, compactPauses: false, tuning: VoiceTuning(),
                                originalSpeakerID: SubtitleSpeaker.kseniya.rawValue, importedFilename: imported ? digit + ".wav" : nil)
        }
        let general = track("a", DialogueCachedTrack.importRoute)
        let story = track("b", DialogueScene.route(for: "story/0567")), core = track("c", DialogueScene.route(for: "core/0298"))
        try expect(!general.isSceneRecording && story.isSceneRecording, "Tell the general recording from a scene's")
        for item in [general, story, core] { try expect(store.saveTrack(item), "Save every recording of the line") }
        func found(_ scenes: String...) throws -> [DialogueCachedTrack] {
            try store.importedTracks(for: "Давай!", language: .russian, scenes: scenes)
        }
        try expect(found() == [general], "Without a scene the general recording plays, as in earlier profiles")
        try expect(found("story/0567") == [story, general] && found("core/0298", "story/0567") == [core, story, general],
                   "The most likely scene comes first")
        try expect(found("core/0300", "core/0298") == [core, general], "A scene without a recording gives way to the next one")
        try expect(found("core/0300") == [general], "The general recording covers the scenes without their own")
        try expect(store.importedTrack(for: "Давай!", language: .russian) == general, "The general lookup is unchanged")

        // A recording made by a voice must stay the only candidate for the lookups that never guess between takes.
        let generated = track("d", String(repeating: "d", count: 64), imported: false)
        try expect(store.soleFullRecording(for: "Давай!", language: .russian, characterID: nil) == nil, "Scene recordings are not generated takes")
        let phrase = try store.catalog(search: "Давай!").first { $0.text == "Давай!" }!
        try expect(store.saveTrack(generated, for: phrase), "Imported recordings do not block the first generated one")
        try expect(store.soleFullRecording(for: "Давай!", language: .russian, characterID: nil) == generated, "Find the generated take alone")
        try expect(store.libraryRecordings(for: "Давай!", language: .russian, characterID: nil, preferredVoice: "") == [generated],
                   "List the generated take alone")
        try expect(store.preferredTrack(catalogueText: "Давай!", spokenText: "Давай!", originalSpeakerID: SubtitleSpeaker.kseniya.rawValue,
                                        language: .russian) == generated, "Prefer among generated takes only")
        try expect(Set(store.customTracks(forOriginalSpeaker: "other", language: .russian).map(\.key)) == Set([general, story, core].map(\.key)),
                   "Batch preparation sees every imported recording")

        let copy = root.appendingPathComponent("copy.sqlite")
        try store.backup(to: copy)
        try expect(DialogueStore.validate(database: copy).count == 4, "A profile with scene recordings passes validation")
        try DialogueDatabase(copy.path).run("UPDATE cached_tracks SET route_key=? WHERE pcm_key=?",
                                            [.text(String(repeating: "e", count: 64)), .text(story.key)])
        try mustFail("An imported recording outside the reserved routes is rejected") { try DialogueStore.validate(database: copy) }

        try store.deleteTrack(general)
        try expect(found("story/0567") == [story] && found("core/0300").count == 1 && found().count == 1,
                   "A scene's recording is better than none")
    }
}
