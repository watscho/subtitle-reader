import Foundation

@main
struct GameProfilesTests {
    static func main() throws {
        let suite = "profiles.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        var firstLaunch = GameWorkspace.load(from: defaults)
        let starter = firstLaunch.active
        precondition(firstLaunch.profiles.count == 1 && starter.name == "GTA VI" && starter.recognitionPreset == "GTA VI")
        precondition(starter.mode == .game && starter.prioritizeCast && starter.remotePlay,
                     "A fresh GTA VI profile should be ready for PS Remote Play")
        precondition(starter.settings.russianVoiceID == SubtitleSpeaker.voxFemaleRU.rawValue)
        precondition(starter.settings.englishVoiceID == SubtitleSpeaker.voxMale.rawValue)
        precondition(starter.settings.voxSpeed == 1.15 && starter.settings.volume == 1.3)
        let starterCharacters = firstLaunch.characters.roster(for: starter.rosterKey).characters
        precondition(starterCharacters.filter { $0.language == .russian && $0.status == .approved }.count == 9)
        precondition(starterCharacters.filter { $0.language == .english && $0.status == .approved }.count == 9)
        precondition(starter.capture == nil && GameWorkspace.load(from: defaults).active.id == starter.id)
        firstLaunch.active.remotePlay = false
        firstLaunch.save(to: defaults)
        precondition(!GameWorkspace.load(from: defaults).active.remotePlay)
        defaults.removePersistentDomain(forName: suite)

        let oldData = """
        {"profile":"GTA VI","games":{"GTA VI":{"ru/джейсон":{"id":"ru/джейсон","label":"Джейсон",
        "language":"ru","example":"Беги!","status":"approved","voiceID":"fish_male_ru","playback":"muted",
        "aliases":["Джейсо"]}},"Portal":{}},"defaultVoices":{"ru/male":"aidar"}}
        """
        defaults.set(Data(oldData.utf8), forKey: CharacterLibrary.storageKey)
        defaults.set(1.0, forKey: "subtitleVoiceVolume")
        defaults.set(0.98, forKey: "subtitleVoxCPM2Speed")
        defaults.set("piper-missing", forKey: "subtitleVoiceRussianSpeaker")
        defaults.set(0.0, forKey: "subtitleBackgroundVoiceVolume")
        defaults.set(false, forKey: "subtitleReaderPrioritizeGTACast")
        ReadingMode.game.save(to: defaults)
        let display = SavedRegion(displayID: "screen", displaySize: CGSize(width: 1280, height: 720),
                                  frame: CGRect(x: 100, y: 430, width: 900, height: 200))
        display.save(to: defaults)
        var world = GameWorkspace.load(from: defaults)
        let gta = world.active
        let other = world.profiles.first { $0.name == "Portal" }!
        precondition(gta.name == "GTA VI" && gta.mode == .game && gta.settings.backgroundVolume == 0)
        precondition(!gta.prioritizeCast && other.prioritizeCast)
        precondition(gta.settings.russianVoiceID == "piper-missing")
        precondition(gta.tuning(for: .qwenDesignRussian) == VoiceTuning())
        let tuned = VoiceTuning(pitch: -3, tempo: 0.8, gain: 4, direction: "Softer, with clear consonants.")
        world.active.setVoiceTuning(tuned, for: .qwenDesignRussian)
        var legacyProfile = try JSONSerialization.jsonObject(with: JSONEncoder().encode(world.active)) as! [String: Any]
        precondition(legacyProfile["missingRecordingModelID"] == nil)
        let legacyGame = try JSONDecoder().decode(GameProfile.self, from: JSONSerialization.data(withJSONObject: legacyProfile))
        precondition(legacyGame.missingRecordingModel == nil && legacyGame.tuning(for: .qwenDesignRussian) == tuned)
        legacyProfile["missingRecordingModelID"] = "future-model"
        let futureGame = try JSONDecoder().decode(GameProfile.self, from: JSONSerialization.data(withJSONObject: legacyProfile))
        precondition(futureGame.id == gta.id && futureGame.missingRecordingModel == nil)
        world.active.missingRecordingModel = .voxcpm2
        precondition(world.active.tuning(for: .qwenDesignMaleRussian) == VoiceTuning())
        precondition(tuned.pitchCents == -300 && tuned.playbackRate(base: 1.25) == 1)
        guard case .display(let saved) = gta.capture else { preconditionFailure("missing legacy crop") }
        precondition(saved == display && other.capture == nil)
        let roster = world.characters.roster(for: gta.rosterKey)
        let actor = roster.characters.first { $0.id == "ru/джейсон" }!
        precondition(roster.characters.count == 18)
        precondition(actor.voiceID == "fish_male_ru" && actor.playback == .muted && actor.aliases!.contains("Джейсо"))
        precondition(actor.voiceTunings == nil)
        let personal = VoiceTuning(pitch: 2, gain: -3, direction: "More urgent.")
        world.characters.setTuning(personal, for: .qwenDesignRussian, id: actor.id)
        precondition(actor.aliases!.contains("Джейсон Дюваль"))
        precondition(roster.characters.contains { $0.id == "en/lucia" && $0.status == .approved })
        precondition(world.characters.roster(for: other.rosterKey).characters.isEmpty)
        precondition(roster.defaultVoices["ru/male"] == "aidar")
        world.rename("Лос-Сантос")
        world.select(other.id)
        precondition(world.active.missingRecordingModel == nil)
        world.active.missingRecordingModel = .silero
        precondition(world.active.tuning(for: .qwenDesignRussian) == VoiceTuning())
        world.active.remotePlay = true
        world.active.settings.backgroundVolume = 0.37
        world.characters.setDefault(.eugene, language: .russian, gender: .male)
        let copy = world.add(world.active)
        precondition(copy.missingRecordingModel == .silero)
        precondition(copy.id != other.id && copy.rosterKey != other.rosterKey && copy.name == "Portal (2)")
        world.select(gta.id)
        precondition(world.characters.roster(for: world.active.rosterKey).defaultVoices["ru/male"] == "aidar")
        precondition(world.active.recognitionPreset == "GTA VI" && !world.active.remotePlay)
        world.save(to: defaults)
        let restored = GameWorkspace.load(from: defaults)
        precondition(restored.active.settings.volume == 1.0 && restored.active.settings.voxSpeed == 0.98)
        precondition(restored.active.missingRecordingModel == .voxcpm2)
        precondition(restored.active.id == gta.id && restored.active.name == "Лос-Сантос")
        precondition(restored.active.tuning(for: .qwenDesignRussian) == tuned)
        let transferred = try GameTransfer.export(restored.active, library: restored.characters, full: true).encode()
        guard case .fullProfile(let shared) = try GameTransfer.decode(transferred) else { preconditionFailure() }
        precondition(shared.roster.characters.first { $0.id == actor.id }?.tuning(for: .qwenDesignRussian) == personal)
        let pack = try GameTransfer.export(restored.active, library: restored.characters, full: false).encode()
        guard case .characterPack(let sharedCast) = try GameTransfer.decode(pack) else { preconditionFailure() }
        precondition(sharedCast.characters.first { $0.label == actor.label }?.entry.tuning(for: .qwenDesignRussian) == personal)
        precondition(shared.profile.missingRecordingModel == .voxcpm2)
        precondition(shared.profile.tuning(for: .qwenDesignRussian) == tuned)
        precondition(restored.profiles.first { $0.id == other.id }?.settings.backgroundVolume == 0.37)
        precondition(restored.characters.roster(for: gta.rosterKey).characters.first { $0.id == actor.id }?.playback == .muted)
        let full = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let crop = WindowRegion(selection: CGRect(x: 200, y: 500, width: 700, height: 100), in: full)!
        let window = SavedGameWindow(bundleID: "com.example.game", title: "Game", size: full.size, region: crop)
        precondition(window.matches(bundle: "com.example.game", title: "Game"))
        precondition(!window.matches(bundle: "com.example.other", title: "Game"))
        precondition(!window.matches(bundle: "com.example.game", title: "Chat"))
        precondition(window.fits(CGSize(width: 600, height: 400)))
        precondition(!window.fits(CGSize(width: 400, height: 600)))
        var restoredProfile = gta
        restoredProfile.recordCapture(.window(window), explicitlySelected: true)
        var nearlySame = window
        nearlySame.size.width += 12
        precondition(window.fits(nearlySame.size))
        restoredProfile.recordCapture(.window(nearlySame), explicitlySelected: false)
        guard case .window(let confirmed) = restoredProfile.capture else { preconditionFailure() }
        precondition(confirmed.size == window.size)
        nearlySame.size.width += 12
        precondition(!confirmed.fits(nearlySame.size))
        let encoded = try JSONEncoder().encode(GameCapture.window(window))
        guard case .window(let decoded) = try JSONDecoder().decode(GameCapture.self, from: encoded) else {
            preconditionFailure("window crop did not round-trip")
        }
        precondition(decoded.region == crop && decoded.npcRegion == nil)
        // A pre-feature window profile has no npcRegion key at all.
        let legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(window)) as! [String: Any]
        precondition(legacy["npcRegion"] == nil)
        let nameCrop = WindowRegion(selection: CGRect(x: 850, y: 680, width: 140, height: 24), in: full)!
        var withNPC = window
        withNPC.npcRegion = nameCrop
        world.active.capture = .window(withNPC)
        world.save(to: defaults)
        guard case .window(let reopened) = GameWorkspace.load(from: defaults).active.capture else {
            preconditionFailure("missing window after reopening profile")
        }
        precondition(reopened.region == crop && reopened.npcRegion == nameCrop)
        // Build 35 used the presence of the crop as the on/off switch.
        precondition(reopened.activeNPCRegion == nameCrop)
        withNPC.npcFocusEnabled = false
        let inactive = try JSONDecoder().decode(SavedGameWindow.self, from: JSONEncoder().encode(withNPC))
        precondition(inactive.npcRegion == nameCrop && inactive.activeNPCRegion == nil)
        withNPC.npcFocusEnabled = true
        precondition(withNPC.activeNPCRegion == nameCrop)
        precondition(WindowRegion.gtaNPCName.pixelRect(in: CGRect(x: 0, y: 0, width: 1800, height: 1130))
                     == CGRect(x: 1500, y: 1016, width: 230, height: 50))
        let invalid = try JSONDecoder().decode(WindowRegion.self,
                                               from: Data(#"{"fractions":[[1.1,0],[0.2,0.2]]}"#.utf8))
        withNPC.npcRegion = invalid
        precondition(!GameCapture.window(withNPC).isValid)
        print("Game profiles: GTA VI first launch, migration, independent settings, rename, copy, reopen, subtitle and NPC areas passed")
    }
}
