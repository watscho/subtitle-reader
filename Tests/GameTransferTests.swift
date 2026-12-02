import Foundation

@main
struct GameTransferTests {
    static func main() throws {
        let suite = "GameTransferTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var library = CharacterLibrary()
        let jason = CharacterDialogue.parse("Джейсон: Это локальный диалог.")!
        let alex = CharacterDialogue.parse("Саша: Хорошо.")!
        let short = CharacterDialogue.parse("Джес: Хорошо.")!
        [jason, alex, short].forEach { _ = library.discover($0) }
        let jasonID = library.entry(for: jason)!.id
        let alexID = library.entry(for: alex)!.id
        precondition(library.merge(library.entry(for: short)!.id, into: jasonID))
        let voices: [SubtitleSpeaker] = [.xenia, .kseniya, .aidar]
        library.setDefault(.kseniya, language: .russian, gender: .female)
        precondition(library.voice(for: alex, available: voices, fallback: .xenia) == .xenia)
        library.setGender(.female, id: alexID)
        precondition(library.voice(for: alex, available: voices, fallback: .xenia) == .kseniya)
        library.assign(.aidar, id: jasonID)
        library.setGender(.female, id: jasonID)
        library.setPlayback(.muted, id: jasonID)
        var filters = CharacterFilters(gender: .female, assignment: .assigned, playback: .muted, search: "Джес")
        let currentRoster = library.roster(for: library.profile)
        precondition(currentRoster.characters.filter { filters.matches($0, library: library) }.map(\.id) == [jasonID])
        filters.gender = .unknown
        precondition(!currentRoster.characters.contains { filters.matches($0, library: library) })
        library.setPlayback(.foreground, id: jasonID)
        precondition(library.voice(for: jason, available: voices, fallback: nil) == .aidar)
        library.save(to: defaults)
        library = CharacterLibrary.load(from: defaults)
        precondition(library.entry(for: jason)?.gender == .female)
        var workspace = GameWorkspace.load(from: defaults)
        var profile = workspace.active
        profile.settings.backgroundVolume = 0
        profile.rule = SpeakerRule(format: .dash)
        profile.remotePlay = true
        profile.capture = .display(SavedRegion(displayID: "Private Display", displaySize: CGSize(width: 1000, height: 800),
                                              frame: CGRect(x: 0, y: 0, width: 800, height: 300)))
        workspace.active = profile
        let data = try GameTransfer.export(profile, library: library, full: false).encode()
        let json = String(decoding: data, as: UTF8.self)
        for excluded in ["Это локальный диалог", "Private Display", "backgroundVolume", "remotePlay", "example", "defaultVoices"] {
            precondition(!json.contains(excluded))
        }
        guard case .characterPack(var pack) = try GameTransfer.decode(data) else { fatalError() }
        precondition(pack.rule == profile.rule)
        let missingID = "unavailable-local-model"
        var newcomer = GameCharacter(id: "", label: "Кит", language: .russian, example: "",
                                     voiceID: missingID, aliases: ["Китт", "Джес"])
        pack.characters.append(SharedCharacter(newcomer))
        let updated = GameCharacter(id: jasonID, label: "Джейсон", language: .russian, example: "", status: .blocked,
                                    voiceID: missingID, playback: .muted, aliases: ["Джсон"], gender: .male)
        pack.characters.removeAll { $0.label == "Джейсон" }
        pack.characters.append(SharedCharacter(updated))
        func review(_ choices: [String: String] = [:]) -> RosterImportPlan {
            RosterImportPlan(existing: library.roster(for: library.profile), incoming: pack.characters.map(\.entry),
                             preset: "GTA VI", choices: choices)
        }
        let plan = review()
        precondition(plan.added.count == 1 && plan.conflicts.count == 1 && plan.roster == nil)
        let conflict = plan.conflicts[0]
        precondition(conflict.spelling == "Джес" && Set(conflict.owners) == [jasonID, "ru/кит"])
        let local = review([conflict.id: jasonID]).roster!
        precondition(local.characters.first { $0.id == jasonID }!.aliases!.contains("Джес"))
        let roster = review([conflict.id: "ru/кит"]).roster!
        library.installRoster(roster, for: profile.rosterKey)
        let preserved = library.entry(for: jason)!
        precondition(preserved.voiceID == "aidar" && preserved.gender == .female && preserved.status == .approved)
        precondition(preserved.playback == .foreground && preserved.example == jason.text)
        precondition(library.entry(for: short)?.label == "Кит" && library.entry(for: short)?.voiceID == missingID)
        precondition(library.voice(for: short, available: voices, fallback: .xenia) == .xenia)
        let repeated = RosterImportPlan(existing: library.roster(for: profile.rosterKey), incoming: pack.characters.map(\.entry), preset: "GTA VI")
        precondition(repeated.added.isEmpty && repeated.conflicts.isEmpty)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let before = try encoder.encode(roster)
        let after = try encoder.encode(repeated.roster!)
        precondition(before == after)
        // A pack calls the same character Лусия and lists our local primary name Луси.
        var inverse = CharacterLibrary()
        let lucy = CharacterDialogue.parse("Луси: Пора.")!
        let roxy = CharacterDialogue.parse("Рокси: Пока.")!
        inverse.discover(lucy)
        inverse.discover(roxy)
        let lucyID = inverse.entry(for: lucy)!.id
        let roxyID = inverse.entry(for: roxy)!.id
        inverse.setPlayback(.muted, id: lucyID)
        var transferred = GameCharacter(id: "", label: "Лусия", language: .russian, example: "", aliases: ["Луси"])
        func inverseReview(_ choices: [String: String] = [:]) -> RosterImportPlan {
            RosterImportPlan(existing: inverse.roster(for: inverse.profile), incoming: [transferred], preset: "GTA VI", choices: choices)
        }
        let unique = inverseReview()
        precondition(unique.added.isEmpty && unique.conflicts.isEmpty)
        let same = unique.roster!.characters.first { $0.id == lucyID }!
        precondition(same.label == "Луси" && same.playback == .muted && same.aliases == ["Лусия"])
        transferred.aliases = ["Луси", "Рокси"]
        let ambiguous = inverseReview()
        precondition(ambiguous.conflicts.count == 1 && ambiguous.roster == nil)
        let identity = ambiguous.conflicts[0]
        precondition(Set(identity.owners) == [lucyID, roxyID])
        let matched = inverseReview([identity.id: lucyID])
        let alias = matched.conflicts.first { $0.spelling == "Рокси" }!
        precondition(matched.roster == nil)
        // The user explicitly chooses Луси even for the alias matching Рокси's primary name.
        let resolved = inverseReview([identity.id: lucyID, alias.id: lucyID]).roster!
        inverse.installRoster(resolved, for: inverse.profile)
        precondition(inverse.games[inverse.profile]?[roxyID] != nil)
        precondition(inverse.entry(for: roxy)?.id == lucyID && !inverse.canSpeak(roxy))
        let aliasReplay = inverseReview()
        precondition(aliasReplay.conflicts.allSatisfy { $0.previous != nil } && aliasReplay.added.isEmpty)
        let changedChoice = inverseReview([alias.id: roxyID]).roster!
        precondition(changedChoice.characters.first { $0.id == lucyID }?.aliases?.contains("Рокси") == false)
        let resolvedData = try encoder.encode(resolved)
        let repeatedData = try encoder.encode(aliasReplay.roster!)
        precondition(resolvedData == repeatedData)
        inverse.discover(CharacterDialogue.parse("Брайан: Привет.")!)
        precondition(inverseReview().roster?.characters.count == 3)
        let brianID = inverse.entry(for: CharacterDialogue.parse("Брайан: Привет.")!)!.id
        precondition(inverse.merge(roxyID, into: brianID))
        precondition(inverse.entry(for: roxy)?.id == brianID)
        precondition(inverse.speakerAliases()[.russian]?["рокси"] == "Брайан")
        let localAlex = GameCharacter(id: "en/alex", label: "Alex", language: .english, example: "")
        let sam = GameCharacter(id: "", label: "Sam", language: .english, example: "", playback: .muted, aliases: ["Alex"])
        let pat = GameCharacter(id: "", label: "Pat", language: .english, example: "", voiceID: "en_2", aliases: ["Alex"])
        let localCast = CharacterRoster(characters: [localAlex], defaultVoices: [:])
        let conflicting = RosterImportPlan(existing: localCast, incoming: [sam, pat], preset: "Generic")
        precondition(conflicting.roster == nil && conflicting.added.count == 2)
        let conflictID = conflicting.conflicts.first!.id
        let separate = RosterImportPlan(existing: localCast, incoming: [sam, pat], preset: "Generic",
                                       choices: [conflictID: "en/alex"]).roster!
        precondition(separate.characters.count == 3)
        precondition(separate.characters.first { $0.id == "en/sam" }?.playback == .muted)
        precondition(separate.characters.first { $0.id == "en/pat" }?.voiceID == "en_2")
        let full = try GameTransfer.export(profile, library: library, full: true).encode()
        guard case .fullProfile(let copy) = try GameTransfer.decode(full) else { fatalError() }
        precondition(copy.profile.settings.backgroundVolume == 0 && copy.profile.remotePlay)
        let newGame = workspace.add(copy.profile)
        precondition(newGame.id != profile.id && newGame.name != profile.name && newGame.rosterKey != profile.rosterKey)
        workspace.characters.installRoster(copy.roster, for: newGame.rosterKey)
        workspace.select(newGame.id)
        precondition(workspace.characters.defaultVoiceID(.female, language: .russian) == "kseniya")
        precondition(workspace.characters.entry(for: short)?.voiceID == missingID)
        var crowd = CharacterDialogue.parse("Тусовщик: Давай!")!
        precondition(workspace.characters.canSpeak(crowd, backgroundEnabled: false))
        crowd.isNPCInteraction = false
        precondition(workspace.characters.isBackgroundRole(crowd))
        let legacyAlias = CharacterDialogue.parse("Дрейкуан: Стой.")!
        workspace.characters.discover(legacyAlias)
        precondition(workspace.characters.entry(for: legacyAlias)?.label == "Дре'куан")
        workspace.characters.setDefault(.xenia, language: .russian, gender: .female)
        workspace.select(profile.id)
        precondition(workspace.characters.defaultVoiceID(.female, language: .russian) == "kseniya")
        precondition(workspace.active.settings.backgroundVolume == 0)
        workspace.save(to: defaults)
        workspace = GameWorkspace.load(from: defaults)
        precondition(workspace.profiles.count == 2 && workspace.active.id == profile.id)
        var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        object["version"] = 2
        let unknown = try JSONSerialization.data(withJSONObject: object)
        precondition((try? GameTransfer.decode(unknown)) == nil)
        precondition((try? GameTransfer.decode(Data("{".utf8))) == nil)
        pack.rule = SpeakerRule(format: .custom, pattern: "(")
        let badRule = try GameTransfer.characterPack(pack).encode()
        precondition((try? GameTransfer.decode(badRule)) == nil)
        newcomer.aliases = ["\n"]
        let badCharacter = try GameTransfer.characterPack(CharacterPack(characters: [SharedCharacter(newcomer)], rule: SpeakerRule())).encode()
        precondition((try? GameTransfer.decode(badCharacter)) == nil)
        print("Character filtering, manual routing, local-first pack merge, conflict resolution, versioned exports and full copies passed.")
    }
}
