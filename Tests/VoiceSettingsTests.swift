import Foundation

@main
struct VoiceSettingsTests {
    static func main() {
        let suite = "local.subtitlesreader.voice-tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        for ui in AppLanguage.allCases {
            for backend in VoiceBackend.downloadablePacks {
                let size = backend.modelSize(in: ui)!
                for enabled in [nil, 1] as [Int?] {
                    let caption = backend.packCaption(in: ui, installedLanguages: [], enabled: enabled, total: 4)
                    precondition(caption?.contains(size) == true)
                }
            }
            precondition(VoiceBackend.silero.modelSize(in: ui, languages: [.russian]) == ui.text("148 MB", "148 МБ"))
            precondition(VoiceBackend.silero.modelSize(in: ui, languages: [.english]) == ui.text("57 MB", "57 МБ"))
            precondition(VoiceBackend.silero.modelSize(in: ui, languages: [.russian, .english]) == ui.text("205 MB", "205 МБ"))
        }
        let original = VoiceSettings.load(from: defaults)
        precondition(original == VoiceSettings())
        for backend in VoiceBackend.allCases {
            let game = VoiceSpeedProfile(backend: backend, inGame: true)
            let qwen = backend == .qwen || backend == .qwenDesign
            let normal: VoiceSpeedProfile
            switch backend {
            case .voxcpm2: normal = .voxcpm2
            case .fish: normal = .fish
            default: normal = .standard
            }
            let expected: VoiceSpeedProfile = qwen ? .gameQwen : normal
            precondition(game == expected)
            precondition(original.speed(for: game) == expected.defaultSpeed)
            precondition(VoiceSpeedProfile(backend: backend, inGame: false) == normal)
        }
        defaults.set(1.38, forKey: "subtitleVoiceSpeed")
        var migrated = VoiceSettings.load(from: defaults)
        precondition(migrated.speed == 1.38 && migrated.speed(for: .gameQwen) == 1.25)
        migrated.setSpeed(1.47, for: .gameQwen)
        migrated.save(to: defaults)
        for speaker in [SubtitleSpeaker.qwenRussian, .qwenDesignRussian, .qwenDesignMaleRussian] {
            let profile = VoiceSpeedProfile(backend: speaker.backend, inGame: true)
            let restored = VoiceSettings.load(from: defaults)
            precondition(restored.speed(for: profile) == 1.47 && restored.speed == 1.38)
        }
        defaults.removePersistentDomain(forName: suite)
        precondition(original.speaker(for: .russian) == .teraF1 && original.speaker(for: .english) == .voxMale)
        precondition(original.volume == 1.3 && original.speed(for: .voxcpm2) == 1.15)
        precondition(original.speaker(for: .english, available: [.alex, .voxMale]) == .voxMale)
        defaults.set("milena", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults) == original)
        defaults.set("en_1", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults).speaker(for: .english) == .jamie)
        defaults.set("xenia", forKey: "subtitleVoiceSpeaker")
        precondition(VoiceSettings.load(from: defaults).speaker(for: .russian) == .xenia)

        var custom = VoiceSettings(speed: 1.4, volume: 1.5, russianSpeaker: .eugene)
        custom.select(.emma)
        custom.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults) == custom)
        precondition(custom.gainDecibels() > 3.5 && custom.gainDecibels() < 3.6)
        precondition(original.backgroundVolume == 0.25)
        precondition(abs(original.gainDecibels(background: true) + 9.76) < 0.05)
        custom.setBackgroundVolume(0.5)
        precondition(custom.playbackVolume(background: true) == 0.75)
        precondition(custom.playbackVolume(background: false) == 1.5)
        custom.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults).backgroundVolume == 0.5)
        custom.setBackgroundVolume(-1)
        custom.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults).playbackVolume(background: true) == 0)
        precondition(VoiceSettings.load(from: defaults).playbackVolume(background: false) == 1.5)
        custom.setBackgroundVolume(2)
        precondition(custom.playbackVolume(background: true) == 1.5)
        custom.setBackgroundVolume(.nan)
        precondition(custom.backgroundVolume == original.backgroundVolume)
        custom.setSpeed(0)
        custom.setVolume(0)
        custom.save(to: defaults)
        let restored = VoiceSettings.load(from: defaults)
        precondition(restored.speed == VoiceSettings.speedRange.lowerBound && restored.volume == 0)
        precondition(restored.speaker(for: .russian) == .eugene && restored.speaker(for: .english) == .emma)
        precondition(VoiceSettings(speed: .nan, volume: .infinity) == original)

        AppLanguage.russian.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .russian)
        precondition(VoiceSettings.load(from: defaults).speaker(for: .english) == .emma)
        AppLanguage.english.save(to: defaults)
        precondition(AppLanguage.load(from: defaults) == .english)
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .silero && $0.language == .russian }.count == 4)
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .silero && $0.language == .english }.count == 4)
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .kokoro } == [.heart, .bella])
        precondition(SubtitleSpeaker.allCases.filter { $0.backend == .qwen && $0.language == .russian } == [.qwenRussian])
        var experimental = original
        experimental.select(.qwenRussian)
        experimental.select(.heart)
        experimental.save(to: defaults)
        let restoredExperimental = VoiceSettings.load(from: defaults)
        precondition(restoredExperimental == experimental)
        precondition(restoredExperimental.speaker(for: .russian, available: [.qwenRussian, .kseniya]) == .qwenRussian)
        precondition(restoredExperimental.speaker(for: .english, available: [.heart, .alex]) == .heart)
        precondition(restoredExperimental.speaker(for: .russian, available: [.xenia, .kseniya]) == .kseniya)
        precondition(restoredExperimental.speaker(for: .english, available: [.bella, .heart]) == .heart)
        precondition(restoredExperimental.speaker(for: .english, available: [.qwenRussian]) == nil)

        experimental.select(.qwenDesignRussian)
        experimental.save(to: defaults)
        let restoredDesign = VoiceSettings.load(from: defaults)
        let packs = VoiceBackend.downloadablePacks
        precondition(Set(packs) == Set(VoiceBackend.allCases).subtracting([.macos, .piper]))
        for language in AppLanguage.allCases {
            let ranked: [VoiceBackend] = [.terattsv2, .voxcpm2, .qwenDesign, .silero, .fish, .xtts, .f5, .espeech]
                + (language == .russian ? [.qwen, .kokoro] : [.kokoro, .qwen])
            for mask in 0..<(1 << packs.count) {
                let installed = Set(packs.indices.filter { mask & (1 << $0) != 0 }.map { packs[$0] })
                let result = VoiceBackend.packOrder(installed: installed, language: language)
                precondition(result == ranked.filter(installed.contains) + ranked.filter { !installed.contains($0) })
            }
            let tips = packs.compactMap { $0.packTip?.localized(in: language) }
            precondition(Set(tips).count == packs.count && tips.allSatisfy { !$0.isEmpty })
        }
        precondition(VoiceBackend.allCases.first == .terattsv2)
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .english }.prefix(2) == [.qwenDesignEnglish, .qwenDesignMaleEnglish])
        precondition(SubtitleSpeaker.allCases.filter { $0.language == .russian }.prefix(4) == [.teraF1, .teraF2, .teraM1, .teraM5])
        precondition(original.speaker(for: .russian, available: [.kseniya, .voxFemaleRU]) == .voxFemaleRU)
        precondition(original.speaker(for: .russian, available: [.kseniya, .teraF2]) == .teraF2)
        for speaker in VoiceBackend.terattsv2.packVoices {
            precondition(speaker.language == .russian && speaker.characterGender != nil)
        }
        precondition(restoredDesign.speaker(for: .russian, available: [.qwenRussian, .qwenDesignRussian]) == .qwenDesignRussian)
        precondition(restoredDesign.speaker(for: .russian, available: [.qwenRussian]) == .qwenRussian)
        precondition(restoredDesign.speaker(for: .english) == .heart)
        let designed = SubtitleSpeaker.allCases.filter { $0.backend == .qwenDesign }
        precondition(designed == [.qwenDesignRussian, .qwenDesignMaleRussian, .qwenDesignEnglish, .qwenDesignMaleEnglish])
        for speaker in [SubtitleSpeaker.qwenDesignEnglish, .qwenDesignMaleEnglish] {
            experimental.select(speaker)
            experimental.save(to: defaults)
            let restored = VoiceSettings.load(from: defaults)
            precondition(restored.speaker(for: .english, available: designed) == speaker)
            precondition(restored.russianSpeaker == .qwenDesignRussian)
            precondition(VoiceSpeedProfile(backend: speaker.backend, inGame: true) == .gameQwen)
        }
        experimental.select(.qwenDesignMaleRussian)
        experimental.save(to: defaults)
        precondition(VoiceSettings.load(from: defaults).speaker(for: .russian, available: designed) == .qwenDesignMaleRussian)
        precondition(original.speed(for: .voxcpm2) == 1.15)
        let vox = SubtitleSpeaker.allCases.filter { $0.backend == .voxcpm2 }
        precondition(vox.filter { $0.language == .russian } == [.voxFemaleRU, .voxMaleRU])
        precondition(vox.filter { $0.language == .english } == [.voxFemale, .voxMale])
        experimental.select(.voxFemaleRU)
        experimental.select(.voxMale)
        experimental.setSpeed(1.09, for: .voxcpm2)
        experimental.save(to: defaults)
        let restoredVox = VoiceSettings.load(from: defaults)
        precondition(restoredVox.speaker(for: .russian, available: vox) == .voxFemaleRU)
        precondition(restoredVox.englishSpeaker == .voxMale && restoredVox.speed(for: .voxcpm2) == 1.09)
        experimental.select(.fishMaleRU)
        experimental.select(.fishFemaleEN)
        experimental.save(to: defaults)
        let fish = VoiceSettings.load(from: defaults)
        precondition(fish.russianSpeaker == .fishMaleRU && fish.englishSpeaker == .fishFemaleEN)
        precondition(fish.speed(for: .fish) == 1)
        for backend in [VoiceBackend.xtts, .f5, .espeech] {
            let voices = backend.packVoices
            precondition(backend.clonesReference && voices.count == 2 && voices.allSatisfy { $0.language == .russian })
            precondition(Set(voices.map(\.characterGender)) == [.female, .male])
            precondition(VoiceSpeedProfile(backend: backend, inGame: true) == .standard)
            // A slower or less accurate voice never replaces a missing choice while another one is available.
            precondition(original.speaker(for: .russian, available: voices + [.kseniya]) == .kseniya)
            for voice in voices {
                experimental.select(voice)
                experimental.save(to: defaults)
                precondition(VoiceSettings.load(from: defaults).russianSpeaker == voice)
                precondition(FileManager.default.fileExists(atPath: "Voice/VoiceSamples/\(voice.rawValue).wav"))
            }
        }
        print("Voice selection, legacy migration, interface language, and audio settings passed.")
    }
}
