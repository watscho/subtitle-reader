import Foundation

@main
struct GameProfilesTests {
    static func main() throws {
        let suite = "profiles.test." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let oldData = """
        {"profile":"GTA VI","games":{"GTA VI":{"ru/джейсон":{"id":"ru/джейсон","label":"Джейсон",
        "language":"ru","example":"Беги!","status":"approved","voiceID":"fish_male_ru","playback":"muted",
        "aliases":["Джейсо"]}},"Portal":{}},"defaultVoices":{"ru/male":"aidar"}}
        """
        defaults.set(Data(oldData.utf8), forKey: CharacterLibrary.storageKey)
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
        guard case .display(let saved) = gta.capture else { preconditionFailure("missing legacy crop") }
        precondition(saved == display && other.capture == nil)
        let roster = world.characters.roster(for: gta.rosterKey)
        let actor = roster.characters.first { $0.id == "ru/джейсон" }!
        precondition(roster.characters.count == 18)
        precondition(actor.voiceID == "fish_male_ru" && actor.playback == .muted && actor.aliases!.contains("Джейсо"))
        precondition(actor.aliases!.contains("Джейсон Дюваль"))
        precondition(roster.characters.contains { $0.id == "en/lucia" && $0.status == .approved })
        precondition(world.characters.roster(for: other.rosterKey).characters.isEmpty)
        precondition(roster.defaultVoices["ru/male"] == "aidar")
        world.rename("Лос-Сантос")
        world.select(other.id)
        world.active.remotePlay = true
        world.active.settings.backgroundVolume = 0.37
        world.characters.setDefault(.eugene, language: .russian, gender: .male)
        let copy = world.add(world.active)
        precondition(copy.id != other.id && copy.rosterKey != other.rosterKey && copy.name == "Portal (2)")
        world.select(gta.id)
        precondition(world.characters.roster(for: world.active.rosterKey).defaultVoices["ru/male"] == "aidar")
        precondition(world.active.recognitionPreset == "GTA VI" && !world.active.remotePlay)
        world.save(to: defaults)
        let restored = GameWorkspace.load(from: defaults)
        precondition(restored.active.id == gta.id && restored.active.name == "Лос-Сантос")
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
        precondition(decoded.region == crop)
        print("Game profiles: migration, independent settings, rename, copy, reopen, capture geometry passed")
    }
}
