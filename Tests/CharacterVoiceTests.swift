import Foundation

@main
struct CharacterVoiceTests {
    private static func checkPriorityReplies() {
        var roster = CharacterLibrary()
        let lucia = CharacterDialogue.parse("Лусия: Пора!")!
        var tourists = CharacterDialogue.parse("Туристы: Пора!")!
        tourists.isNPCInteraction = true
        _ = roster.discover(lucia)
        _ = roster.discover(tourists)
        precondition(roster.isPriorityReply(lucia))
        precondition(roster.playback(for: tourists) == .foreground && !roster.isPriorityReply(tourists))
        let group = roster.entry(for: tourists)!.id
        roster.setPlayback(.foreground, id: group)
        precondition(roster.isPriorityReply(tourists))
        roster.setStatus(.blocked, id: group)
        precondition(!roster.isPriorityReply(tourists))
        roster.setStatus(.approved, id: group)
        roster.setPlayback(.muted, id: group)
        precondition(!roster.isPriorityReply(tourists))
        roster.setPlayback(.background, id: roster.entry(for: lucia)!.id)
        precondition(!roster.isPriorityReply(lucia))
        roster.selectProfile("Generic")
        precondition(!roster.isPriorityReply(lucia))
    }

    static func main() {
        checkPriorityReplies()
        checkVoiceOptions()
        var gate = SubtitleGate()
        let jason = "Джейсон: Испугался."
        let locals = "Местные жители: Привет. Чего надо?"
        let frame = jason + "\n" + locals
        func confirm(_ text: String, highlighted: String? = nil) -> [SubtitleLine] {
            _ = gate.readFrame(text, highlightedObjective: highlighted, detectSpeakers: true)
            let second = gate.readFrame(text, highlightedObjective: highlighted, detectSpeakers: true).subtitles
            return second + gate.readFrame(text, highlightedObjective: highlighted, detectSpeakers: true).subtitles
        }
        let hesitation = confirm("Джейсон: Э-э-9... Чего?")
        precondition(hesitation.map(\.text) == ["Э-э-э... Чего?"], "Correct the OCR digit before speaking Jason's line")
        precondition(hesitation.first?.speakerLabel == "Джейсон")
        precondition(confirm("Джейсон: Я, э‑э‑9… вижу 9 машин.").first?.text == "Я, э‑э‑э… вижу 9 машин.")
        let numbers = "Э-э, 9 машин. Код Э-9. Э-э-90... Точно 9?"
        precondition(confirm("Джейсон: " + numbers).first?.text == numbers)
        let pair = confirm(frame, highlighted: locals)
        precondition(pair.map(\.text) == ["Испугался.", "Привет. Чего надо?"])
        precondition(pair.map(\.speakerLabel) == ["Джейсон", "Местные жители"])
        precondition(!pair.contains(where: \.isObjective))
        precondition(confirm(locals).isEmpty)
        let expanded = confirm(locals + "\nЛусия: Беги!")
        precondition(expanded.map(\.text) == ["Беги!"])
        var scene = SubtitleScene()
        _ = scene.observe(pair[0], at: 1)
        precondition(scene.observe(expanded[0], at: 2).previousDialogue == nil)
        precondition(scene.observe(expanded[0], at: 3).previousDialogue == "Беги!")
        let sameWords = confirm("Джейсон: Беги!\nЛусия: Беги!")
        precondition(sameWords.map(\.speakerLabel) == ["Джейсон"])
        let note = confirm("«Братья Гуардиа»: [По-испански] Почему они еще живы? Давай.")[0]
        precondition(CharacterDialogue.parse("«Братья Гуардиа»: [По-испански) Давай.")?.text == "Давай.")
        precondition(note.text == "Почему они еще живы? Давай.")
        precondition(CharacterNames.infer(note.speakerLabel!, profile: "GTA VI") == .male)
        precondition(confirm("Работники: Эй! Стоять!")[0].text == "Эй! Стоять!")
        let wrapped = confirm("Baird (on radio): Let's go\nbefore they return.")[0]
        precondition(wrapped.speakerLabel == "Baird" && wrapped.text == "Let's go\nbefore they return.")
        let objective = "Цель: Доберитесь до машины."
        let mission = confirm("Джейсон: Пора.\n" + objective, highlighted: objective)
        precondition(mission.count == 2 && mission[1].isObjective && mission[1].speakerLabel == nil)
        for text in ["Привет, Джейсон!", "Цель: Беги!", "01:30", "Mission: Find Jason", "Я думаю: пора.", "He said: Go."] {
            precondition(CharacterDialogue.parse(text) == nil)
        }
        var movie = SubtitleGate()
        _ = movie.readFrame(frame)
        precondition(movie.readFrame(frame).subtitles.first?.text == frame)

        let voices: [SubtitleSpeaker] = [.fishMaleRU, .aidar, .qwenDesignRussian, .qwenDesignMaleRussian]
        var library = CharacterLibrary()
        let fallback = SubtitleSpeaker.qwenDesignRussian
        var line = pair[0]
        line.characterProfile = library.profile
        let lucia = expanded[0]
        precondition(library.discover(line) && library.discover(lucia) && library.discover(pair[1]))
        precondition(!library.discover(CharacterDialogue.parse("ДЖЕЙСОН: Сюда!")!))
        precondition(library.voice(for: line, available: voices, fallback: fallback) == .qwenDesignMaleRussian,
                     "Auto must prefer VoiceDesign even when another compatible voice is listed first")
        precondition(library.voice(for: lucia, available: voices, fallback: nil) == .qwenDesignRussian)
        precondition(library.voice(for: pair[1], available: voices, fallback: fallback) == fallback)
        for name in ["Alex", "Саша", "Работники", "Местные жители", "Unlisted"] {
            precondition(CharacterNames.infer(name, profile: "GTA VI") == nil)
        }
        precondition(CharacterNames.infer("Местный житель", profile: "GTA VI") == .male)
        precondition(CharacterNames.infer("Местная жительница", profile: "GTA VI") == .female)
        precondition(CharacterNames.infer("Jessica", profile: "Other") == .female)
        library.setDefault(.aidar, language: .russian, gender: .male)
        precondition(library.voice(for: line, available: voices, fallback: nil) == .aidar)
        let id = library.entry(for: line)!.id
        library.assign(.fishMaleRU, id: id)
        precondition(library.entry(for: line)?.status == .approved)
        precondition(library.voice(for: line, available: voices, fallback: nil) == .fishMaleRU)
        precondition(library.voice(for: line, available: [.aidar], fallback: nil) == .aidar)
        library.setStatus(.blocked, id: id)
        precondition(!library.discover(line))
        precondition(library.voice(for: line, available: voices, fallback: fallback) == fallback)
        library.setPlayback(.muted, id: id)
        precondition(library.canSpeak(line))
        precondition(library.voice(for: line, available: voices, fallback: fallback) == fallback)

        let suite = "CharacterVoiceTests-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        testBulkPlayback(defaults: defaults)
        testNPCInteraction()
        library.save(to: defaults)
        library = CharacterLibrary.load(from: defaults)
        precondition(library.entry(for: line)?.status == .blocked)
        library.setStatus(.pending, id: id)
        precondition(!library.canSpeak(line))
        library.setPlayback(.automatic, id: id)
        precondition(library.voice(for: line, available: voices, fallback: nil) == .fishMaleRU)
        library.selectProfile("Other")
        precondition(library.games["Other"]?.isEmpty == true)
        precondition(library.entry(for: CharacterDialogue.parse(jason)!) == nil)
        var queue = SubtitleQueue(mode: .game)
        queue.append(line, at: 0)
        queue.didFinish(queue.next(at: 0)!)
        precondition(queue.requestReplay())
        let replay = queue.next(at: 0)!.subtitle
        precondition(library.voice(for: replay, available: voices, fallback: nil) == .fishMaleRU)
        let oldRecords = [
            GameCharacter(id: "ru/дре куан", label: "Дре куан", language: .russian, example: "Сюда.",
                          status: .approved, voiceID: SubtitleSpeaker.aidar.rawValue),
            GameCharacter(id: "ru/дрекуан", label: "Дрекуан", language: .russian, example: "Стой.")
        ]
        let encoded = try! JSONEncoder().encode(Dictionary(uniqueKeysWithValues: oldRecords.map { ($0.id, $0) }))
        let oldGame = try! JSONSerialization.jsonObject(with: encoded)
        let oldPreferences: [String: Any] = ["profile": "GTA VI", "games": ["GTA VI": oldGame, "Other": oldGame],
                                            "defaultVoices": [:]]
        defaults.set(try! JSONSerialization.data(withJSONObject: oldPreferences), forKey: CharacterLibrary.storageKey)
        var migrated = CharacterLibrary.load(from: defaults)
        let parking = CharacterDialogue.parse("Дре'куан: У входа.")!
        precondition(migrated.games["GTA VI"]?.count == 1, "Merge existing GTA aliases")
        precondition(migrated.voice(for: parking, available: voices, fallback: fallback) == .aidar)
        migrated.setStatus(.blocked, id: migrated.entry(for: parking)!.id)
        migrated.save(to: defaults)
        let restored = CharacterLibrary.load(from: defaults)
        precondition(restored.entry(for: CharacterDialogue.parse("Дре куан: У входа.")!)?.status == .blocked)
        precondition(restored.games["Other"]?.count == 2)
        var crowdLibrary = CharacterLibrary()
        let crowd = CharacterDialogue.parse("Тусовщик: Давай!")!
        let lead = CharacterDialogue.parse("Лусия: Пойдём.")!
        crowdLibrary.discover(crowd)
        crowdLibrary.discover(lead)
        func queued(_ mode: ReadingMode, _ now: Double, prioritize: Bool) -> [String] {
            var q = SubtitleQueue(mode: mode)
            q.append(crowd, at: 0)
            q.append(SubtitleLine(text: "Следуйте за Рокси.", isObjective: true)!, at: 1)
            q.append(lead, at: 2)
            var output: [String] = []
            while let item = q.next(at: now, backgroundRole: prioritize ? crowdLibrary.isBackgroundRole : nil) {
                output.append(item.subtitle.text)
            }
            precondition(q.pendingSeconds == 0)
            return output
        }
        let allLines = ["Давай!", "Следуйте за Рокси.", "Пойдём."]
        let freshLines = Array(allLines.dropFirst())
        precondition(queued(.game, 4, prioritize: true) == freshLines,
                     "Apply the Game deadline even with cast priority enabled")
        precondition(queued(.game, 2, prioritize: true) == allLines)
        precondition(queued(.game, 4, prioritize: false) == freshLines)
        precondition(queued(.movie, 4, prioritize: true) == allLines)
        crowdLibrary.setStatus(.approved, id: crowdLibrary.entry(for: crowd)!.id)
        precondition(queued(.game, 2, prioritize: true) == allLines)
        let crowdID = crowdLibrary.entry(for: crowd)!.id
        crowdLibrary.assign(.aidar, id: crowdID)
        crowdLibrary.setPlayback(.background, id: crowdID)
        crowdLibrary.save(to: defaults)
        crowdLibrary = CharacterLibrary.load(from: defaults)
        precondition(crowdLibrary.isBackgroundRole(crowd))
        precondition(crowdLibrary.voice(for: crowd, available: voices, fallback: fallback) == .aidar)
        precondition(queued(.game, 4, prioritize: true) == freshLines)

        var late = SubtitleQueue(mode: .game)
        late.append(lead, at: 0)
        for i in 1...4 { late.append(crowd, at: Double(i)) }
        for _ in 1...3 {
            precondition(late.next(at: 4, backgroundRole: crowdLibrary.isBackgroundRole)?.subtitle == crowd)
        }
        precondition(!late.hasPending && late.pendingSeconds == 0)

        var quiet = SubtitleQueue(mode: .game)
        quiet.append(lead, at: 1.2)
        quiet.append(crowd, at: 1.5)
        quiet.observeDialogue(false, at: 2)
        quiet.expireSilentDialogue(at: 4, backgroundRole: crowdLibrary.isBackgroundRole)
        precondition(quiet.next(at: 4)?.subtitle == lead && !quiet.hasPending)

        var muted = SubtitleQueue(mode: .game)
        muted.append(crowd, at: 1)
        muted.didFinish(muted.next(at: 1)!)
        precondition(muted.requestReplay())
        muted.append(crowd, at: 2)
        muted.append(lead, at: 2)
        crowdLibrary.setPlayback(.muted, id: crowdID)
        crowdLibrary.save(to: defaults)
        crowdLibrary = CharacterLibrary.load(from: defaults)
        precondition(!crowdLibrary.canSpeak(crowd))
        precondition(crowdLibrary.voice(for: crowd, available: voices, fallback: fallback) == nil)
        muted.discard { !crowdLibrary.canSpeak($0) }
        precondition(muted.next(at: 2)?.subtitle == lead)
        precondition(!muted.hasPending && muted.pendingSeconds == 0)
        crowdLibrary.setPlayback(.automatic, id: crowdID)
        precondition(crowdLibrary.canSpeak(crowd) && !crowdLibrary.isBackgroundRole(crowd))
        precondition(crowdLibrary.voice(for: crowd, available: voices, fallback: fallback) == .aidar)

        let local = CharacterDialogue.parse("Местный житель: Эй!")!
        let missionObjective = SubtitleLine(text: "Следуйте за Рокси.", isObjective: true)!
        crowdLibrary.setPlayback(.background, id: crowdID)
        var settings = VoiceSettings()
        func canSpeak(_ line: SubtitleLine) -> Bool {
            crowdLibrary.canSpeak(line, backgroundEnabled: settings.backgroundVolume > 0)
        }
        var silentBackground = SubtitleQueue(mode: .game)
        silentBackground.append(crowd, at: 0)
        silentBackground.didFinish(silentBackground.next(at: 0)!)
        precondition(silentBackground.requestReplay())
        silentBackground.append(crowd, at: 1)
        silentBackground.append(lead, at: 1)
        settings.setBackgroundVolume(0)
        silentBackground.discard { !canSpeak($0) }
        for line in [local, crowd, missionObjective] where canSpeak(line) {
            silentBackground.append(line, at: 2)
        }
        precondition(silentBackground.count == 3)
        precondition(silentBackground.next(at: 2)?.subtitle == lead)
        precondition(silentBackground.next(at: 2)?.subtitle == local)
        precondition(silentBackground.next(at: 2)?.subtitle == missionObjective)
        precondition(!silentBackground.hasPending && silentBackground.pendingSeconds == 0)
        settings.setBackgroundVolume(0.01)
        precondition(canSpeak(crowd) && canSpeak(local) && !silentBackground.hasPending)

        var merged = CharacterLibrary()
        let short = CharacterDialogue.parse("Джейсо: Пойдём.")!
        let shorter = CharacterDialogue.parse("Джей: Пойдём.")!
        let full = CharacterDialogue.parse("Джейсон: Пойдём.")!
        let english = CharacterDialogue.parse("Jason: Let's go.")!
        for line in [short, shorter, full, english] { precondition(merged.discover(line)) }
        let shortID = merged.entry(for: short)!.id
        let fullID = merged.entry(for: full)!.id
        let englishID = merged.entry(for: english)!.id
        merged.assign(.aidar, id: fullID)
        merged.setPlayback(.background, id: fullID)
        precondition(!merged.merge(shortID, into: englishID))
        precondition(!merged.merge(fullID, into: fullID))
        let shorterID = merged.entry(for: shorter)!.id
        precondition(merged.merge(shorterID, into: shortID))

        var live = SubtitleGate(characterAliases: merged.speakerAliases())
        _ = live.readFrame("Джейсо: Пойдём.", detectSpeakers: true)
        precondition(live.readFrame("Джейсо: Пойдём.", detectSpeakers: true).subtitles.first?.speakerLabel == "Джейсо")
        precondition(merged.merge(shortID, into: fullID))
        live.updateCharacterAliases(merged.speakerAliases())
        for name in ["Джейсон", "Джейсо", "джей"] {
            for _ in 0..<2 {
                precondition(live.readFrame(name + ": Пойдём.", detectSpeakers: true).subtitles.isEmpty)
            }
        }
        _ = live.readFrame("джейсо: Ты со мной?", detectSpeakers: true)
        precondition(live.readFrame("Джейсон: Ты со мной?", detectSpeakers: true).subtitles.first?.speakerLabel == "Джейсон")

        merged.save(to: defaults)
        merged = CharacterLibrary.load(from: defaults)
        precondition(merged.games[merged.profile]?.count == 2)
        for alias in [short, shorter] {
            precondition(!merged.discover(alias))
            precondition(merged.entry(for: alias)?.id == fullID)
            precondition(merged.isBackgroundRole(alias))
            precondition(merged.voice(for: alias, available: voices, fallback: fallback) == .aidar)
        }
        merged.selectProfile("Other")
        precondition(merged.speakerAliases().isEmpty && merged.discover(short))
        precondition(merged.entry(for: short)?.label == "Джейсо")

        print("GTA labels, voice routing, game profiles, persistence and replay passed.")
    }

    static func testNPCInteraction() {
        var cast = CharacterLibrary()
        var resident = CharacterDialogue.parse("Местные жители: Мы с тобой знакомы?")!
        _ = cast.discover(resident)
        let id = cast.entry(for: resident)!.id
        cast.assign(.aidar, id: id)
        precondition(!cast.isBackgroundRole(resident)) // Profile without a target region.
        resident.isNPCInteraction = false
        precondition(cast.isBackgroundRole(resident))
        precondition(!cast.canSpeak(resident, backgroundEnabled: false))
        var reply = resident
        reply.isNPCInteraction = true
        var queue = SubtitleQueue(mode: .game)
        queue.append(reply, at: 0)
        let queued = queue.next(at: 1)!.subtitle
        precondition(cast.canSpeak(queued, backgroundEnabled: false))
        precondition(!cast.isBackgroundRole(queued) && cast.isBackgroundRole(resident))
        precondition(cast.voice(for: queued, available: [.aidar], fallback: nil) == .aidar)
        cast.setPlayback(.background, id: id)
        precondition(!cast.isBackgroundRole(reply) && cast.isBackgroundRole(resident))
        cast.setPlayback(.muted, id: id)
        precondition(!cast.canSpeak(reply))
        var lucia = CharacterDialogue.parse("Лусия: Привет!")!
        lucia.isNPCInteraction = false
        precondition(!cast.isBackgroundRole(lucia))
        var vendor = CharacterDialogue.parse("Продавец: Сувениры!")!
        vendor.isNPCInteraction = false
        precondition(cast.isBackgroundRole(vendor))
        _ = cast.discover(vendor)
        cast.setPlayback(.foreground, id: cast.entry(for: vendor)!.id)
        precondition(!cast.isBackgroundRole(vendor))
    }

    static func testBulkPlayback(defaults: UserDefaults) {
        let jason = GameCharacter(id: "ru/джейсон", label: "Джейсон", language: .russian, example: "Сюда.",
                                  status: .approved, voiceID: SubtitleSpeaker.aidar.rawValue,
                                  aliases: ["Джей"], gender: .male)
        let lucia = GameCharacter(id: "ru/лусия", label: "Лусия", language: .russian, example: "Пора.",
                                  status: .approved, voiceID: SubtitleSpeaker.xenia.rawValue, playback: .muted,
                                  aliases: ["Лу"], gender: .female)
        let roxy = GameCharacter(id: "ru/рокси", label: "Рокси", language: .russian, example: "Беги.",
                                 status: .approved, playback: .background)
        let ignored = GameCharacter(id: "ru/шум", label: "Шум", language: .russian, example: "", status: .blocked)
        let english = GameCharacter(id: "en/jason", label: "Jason", language: .english, example: "Go.")
        let roster = CharacterRoster(characters: [jason, lucia, roxy, ignored, english], defaultVoices: [:])
        var library = CharacterLibrary()
        let game = library.profile
        library.installRoster(roster, for: game)
        library.installRoster(roster, for: "Other")
        let name = CharacterFilters(characterID: lucia.id)
        precondition(name.matches(lucia, library: library) && !name.matches(jason, library: library))
        var expected = library.games
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let targets: Set<String> = [jason.id, lucia.id, ignored.id, "missing"]
        let line = CharacterDialogue.parse("Джейсон: Сюда.")!
        let modes: [(GameCharacter.Playback, GameCharacter.Playback?)] = [
            (.foreground, .foreground), (.background, .background), (.muted, .muted), (.automatic, nil)
        ]
        for (mode, storedValue) in modes {
            precondition(library.setPlayback(mode, ids: targets))
            expected[game]?[jason.id]?.playback = storedValue
            expected[game]?[lucia.id]?.playback = storedValue
            precondition(!library.setPlayback(mode, ids: targets))
            precondition(!library.setPlayback(.foreground, ids: []))
            library.save(to: defaults)
            library = CharacterLibrary.load(from: defaults)
            precondition(try! encoder.encode(library.games) == encoder.encode(expected),
                         "Only playback on the two selected characters in the active game may change")
            precondition(library.canSpeak(line) == (mode != .muted))
            precondition(library.canSpeak(line, backgroundEnabled: false) == (mode == .automatic || mode == .foreground))
        }
    }

    private static func checkVoiceOptions() {
        let custom = SubtitleSpeaker(rawValue: "custom", title: "Custom", language: .russian, backend: .piper)
        let voices: [SubtitleSpeaker] = [.voxFemaleRU, .voxMaleRU, .qwenDesignRussian, .qwenDesignMaleRussian,
                                         .heart, .qwenDesignEnglish, custom]
        var library = CharacterLibrary()
        let game = library.profile
        let andy = GameCharacter(id: "ru/энди", label: "Энди", language: .russian, example: "",
                                 status: .approved, voiceID: SubtitleSpeaker.voxMaleRU.rawValue)
        library.installRoster(CharacterRoster(characters: [andy], defaultVoices: [:]), for: game)

        library.setGender(.female, id: andy.id)
        let female = library.games[game]![andy.id]!
        precondition(library.voice(for: female, in: game, available: voices, fallback: nil) == .voxMaleRU,
                     "An explicit assignment overrides automatic gender selection")
        library.assign(nil, id: andy.id)
        let automatic = library.games[game]![andy.id]!
        precondition(library.voice(for: automatic, in: game, available: voices, fallback: nil) == .voxFemaleRU)
        precondition(library.automaticVoice(.female, language: .english, available: voices) == .qwenDesignEnglish)
        precondition(library.automaticVoice(.female, language: .russian, available: [.voxFemaleRU]) == .voxFemaleRU)

        precondition(library.automaticVoice(.male, language: .english, available: SubtitleSpeaker.allCases) == .voxMale)
        precondition(library.automaticVoice(.male, language: .russian, available: SubtitleSpeaker.allCases) == .teraM1)
        precondition(library.automaticVoice(.female, language: .russian, available: SubtitleSpeaker.allCases) == .teraF1)
        library.setDefault(.voxFemaleRU, language: .russian, gender: .female)
        precondition(library.voice(for: automatic, in: game, available: voices, fallback: nil) == .voxFemaleRU)
        library.assign(.qwenDesignRussian, id: andy.id)
        let personal = library.games[game]![andy.id]!
        precondition(library.voice(for: personal, in: game, available: voices, fallback: nil) == .qwenDesignRussian)

        library.assign(custom, id: andy.id)
        let customOwner = library.games[game]![andy.id]!
        precondition(library.voice(for: customOwner, in: game, available: voices, fallback: nil) == custom)
    }
}
