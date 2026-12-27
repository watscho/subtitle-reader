import Foundation

enum VoiceBackend: String, CaseIterable {
    case terattsv2
    case qwenDesign = "qwen-design"
    case voxcpm2
    case fish = "fish-s2-pro"
    case silero, kokoro, qwen
    case xtts = "xtts-v2"
    case f5 = "f5-tts-ru"
    case espeech
    case piper, macos

    static let downloadablePacks: [Self] = [.terattsv2, .voxcpm2, .qwenDesign, .silero, .fish, .xtts, .f5, .espeech, .qwen, .kokoro]

    static func packOrder(installed: Set<Self>, language: AppLanguage) -> [Self] {
        // Keep the recommendation order within each installation group.
        let otherLanguage: Self = language == .russian ? .kokoro : .qwen
        let ranked = downloadablePacks.filter { $0 != otherLanguage } + [otherLanguage]
        return ranked.filter(installed.contains) + ranked.filter { !installed.contains($0) }
    }

    var packTip: BilingualText? {
        switch self {
        case .terattsv2:
            BilingualText("Four Russian voices with automatic word stress. Choose a female or male voice for each character.",
                          "Четыре русских голоса с автоматической расстановкой ударений. Для каждого персонажа можно выбрать женский или мужской голос.")
        case .voxcpm2:
            BilingualText("For conversations and cutscenes. Let the voice follow the mood of each line or describe the delivery yourself.",
                          "Для диалогов и сюжетных сцен. Интонация подбирается по тексту, но её можно задать и своими словами.")
        case .qwenDesign:
            BilingualText("For fast exchanges between characters. Give each voice a style, from calm conversation to stern commands.",
                          "Для сцен, где персонажи быстро обмениваются репликами. Каждому голосу можно задать свою манеру речи.")
        case .silero:
            BilingualText("For fast gameplay with frequent subtitles. Speech starts quickly. Preview the eight voices and keep the ones you like.",
                          "Для динамичных игр с частыми субтитрами. Быстро начинает говорить. Можно послушать восемь голосов и выбрать нужные.")
        case .fish:
            BilingualText("For preparing character dialogue in advance. Streams longer lines in chunks and needs 6.7 GB for the model.",
                          "Подходит, если хочешь заранее озвучить диалоги. Длинные фразы читает по частям. Модель занимает 6,7 ГБ.")
        case .xtts:
            BilingualText("For live Russian dialogue. Speech starts quickly and plays while the rest of the line is generated. It can mispronounce rare words. Non-commercial use only.",
                          "Для русских диалогов прямо во время игры. Быстро начинает говорить и дочитывает реплику на ходу. В редких словах может ошибиться. Только для некоммерческого использования.")
        case .f5:
            BilingualText("For recording Russian lines in advance. Reads clearly and places word stress automatically. Each phrase takes a few seconds to prepare. Non-commercial use only.",
                          "Для озвучки русских реплик заранее. Читает разборчиво и сам расставляет ударения. Каждую фразу готовит несколько секунд. Только для некоммерческого использования.")
        case .espeech:
            BilingualText("Another option for recording Russian lines in advance. Works like F5-TTS with a different delivery, so compare their samples before downloading.",
                          "Ещё один вариант для озвучки русских реплик заранее. Работает как F5-TTS, но звучит иначе. Сравни их примеры до загрузки.")
        case .qwen:
            BilingualText("For Russian narration with one female voice. The delivery changes for calm, tense or sharp lines.",
                          "Для чтения русского текста одним женским голосом. В зависимости от реплики голос звучит спокойно, напряжённо или резко.")
        case .kokoro:
            BilingualText("For English subtitles and narration. Choose between two female voices.",
                          "Для английских субтитров и закадрового текста. На выбор два женских голоса.")
        case .piper, .macos: nil
        }
    }

    /// PyTorch voices that follow a bundled reference clip.
    var clonesReference: Bool { self == .xtts || self == .f5 || self == .espeech }

    var supportsVoiceDirection: Bool { self == .qwenDesign || self == .voxcpm2 }

    var title: String {
        switch self {
        case .silero: "Silero"
        case .terattsv2: "TeraTTSv2"
        case .kokoro: "Kokoro"
        case .qwen: "Qwen"
        case .qwenDesign: "VoiceDesign 1.7B"
        case .voxcpm2: "VoxCPM2"
        case .fish: "Fish Audio S2 Pro"
        case .xtts: "XTTS-v2"
        case .f5: "F5-TTS Russian"
        case .espeech: "ESpeech"
        case .piper: "Piper"
        case .macos: "macOS"
        }
    }

    // Rounded decimal sizes of the pinned model files, excluding Python and runtime dependencies.
    func modelSize(in ui: AppLanguage, languages: Set<AppLanguage> = []) -> String? {
        switch self {
        case .silero:
            let mb = languages == [.russian] ? 148 : languages == [.english] ? 57 : 205
            return String(mb) + ui.text(" MB", " МБ")
        case .terattsv2: return ui.text("915 MB", "915 МБ")
        case .kokoro: return ui.text("121 MB", "121 МБ")
        case .qwen: return ui.text("2 GB", "2 ГБ")
        case .qwenDesign, .voxcpm2: return ui.text("2.3 GB", "2,3 ГБ")
        case .fish: return ui.text("6.7 GB", "6,7 ГБ")
        case .xtts, .f5: return ui.text("1.9 GB", "1,9 ГБ")
        case .espeech: return ui.text("3.3 GB", "3,3 ГБ")
        case .piper, .macos: return nil
        }
    }

    func packCaption(in ui: AppLanguage, installedLanguages: Set<AppLanguage>, enabled: Int?, total: Int) -> String? {
        guard let size = modelSize(in: ui, languages: installedLanguages) else { return nil }
        let voices: String
        if let enabled, enabled != total {
            voices = ui.text("Voices enabled", "Выбрано голосов") + " · \(enabled)/\(total)"
        } else {
            switch self {
            case .silero:
                if installedLanguages == [.russian] { voices = ui.text("4 Russian voices", "4 русских голоса") }
                else if installedLanguages == [.english] { voices = ui.text("4 English voices", "4 английских голоса") }
                else { voices = ui.text("4 Russian · 4 English", "4 русских · 4 английских") }
            case .terattsv2: voices = ui.text("4 Russian voices", "4 русских голоса")
            case .kokoro: voices = ui.text("2 English voices", "2 английских голоса")
            case .qwen: voices = ui.text("1 Russian voice", "1 русский голос")
            case .xtts, .f5, .espeech: voices = ui.text("2 Russian voices", "2 русских голоса")
            default: voices = ui.text("2 Russian · 2 English", "2 русских · 2 английских")
            }
        }
        return voices + " · " + ui.text(size + " model", "модель " + size)
    }
}

struct VoiceTuning: Codable, Equatable, Sendable {
    static let pitchRange = -6.0...6.0
    static let tempoRange = 0.75...1.25
    static let gainRange = -12.0...6.0
    static let directionLimit = 360
    static let previewLimit = 400

    var pitch = 0.0
    var tempo = 1.0
    var gain = 0.0
    var direction = ""
    // Older builds omitted the flag for both an unset direction and a saved prompt.
    // An explicitly cleared prompt is stored as false from build 62 onward.
    private(set) var automaticDirection: Bool? = nil
    var usesAutomaticDirection: Bool { direction.isEmpty && automaticDirection != false }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.pitch == rhs.pitch && lhs.tempo == rhs.tempo && lhs.gain == rhs.gain
            && lhs.direction == rhs.direction && lhs.usesAutomaticDirection == rhs.usesAutomaticDirection
    }

    mutating func selectAutomaticDirection() {
        direction = ""
        automaticDirection = true
    }

    mutating func setManualDirection(_ text: String) {
        direction = String(text.prefix(Self.directionLimit))
        automaticDirection = direction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? false : nil
    }

    mutating func normalizeDirection(for backend: VoiceBackend) {
        guard backend.supportsVoiceDirection else {
            direction = ""
            automaticDirection = nil
            return
        }
        if !usesAutomaticDirection { setManualDirection(Self.modelDirection(direction, for: backend) ?? "") }
    }

    var isValid: Bool {
        Self.pitchRange.contains(pitch) && Self.tempoRange.contains(tempo) && Self.gainRange.contains(gain)
            && direction.count <= Self.directionLimit && !direction.contains("\0")
    }

    var pitchCents: Float { Float(pitch * 100) }

    func playbackRate(base: Double) -> Double { min(2, base * tempo) }

    static func modelDirection(_ text: String?, for backend: VoiceBackend) -> String? {
        guard backend.supportsVoiceDirection, let text, text.count <= directionLimit, !text.contains("\0") else { return nil }
        let normalized = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return normalized.isEmpty ? nil : normalized
    }
}

struct SubtitleSpeaker: Hashable {
    let rawValue: String
    let title: String
    let language: AppLanguage
    let backend: VoiceBackend

    static let teraF1 = Self(rawValue: "tera_ru_f1", title: "TeraTTSv2 · Женский 1 (ru_f1)", language: .russian, backend: .terattsv2)
    static let teraF2 = Self(rawValue: "tera_ru_f2", title: "TeraTTSv2 · Женский 2 (ru_f2)", language: .russian, backend: .terattsv2)
    static let teraM1 = Self(rawValue: "tera_ru_m1", title: "TeraTTSv2 · Мужской 1 (ru_m1)", language: .russian, backend: .terattsv2)
    static let teraM5 = Self(rawValue: "tera_ru_m5", title: "TeraTTSv2 · Мужской 2 (ru_m5)", language: .russian, backend: .terattsv2)
    static let kseniya = Self(rawValue: "kseniya", title: "Silero · Женский 1 (RU)", language: .russian, backend: .silero)
    static let xenia = Self(rawValue: "xenia", title: "Silero · Женский 2 (RU)", language: .russian, backend: .silero)
    static let aidar = Self(rawValue: "aidar", title: "Silero · Мужской 1 (RU)", language: .russian, backend: .silero)
    static let eugene = Self(rawValue: "eugene", title: "Silero · Мужской 2 (RU)", language: .russian, backend: .silero)
    static let alex = Self(rawValue: "en_0", title: "Silero · Female 1 (EN)", language: .english, backend: .silero)
    static let jamie = Self(rawValue: "en_1", title: "Silero · Male 1 (EN)", language: .english, backend: .silero)
    static let emma = Self(rawValue: "en_18", title: "Silero · Female 2 (EN)", language: .english, backend: .silero)
    static let ryan = Self(rawValue: "en_2", title: "Silero · Male 2 (EN)", language: .english, backend: .silero)
    static let heart = Self(rawValue: "af_heart", title: "Kokoro · Female 1 (EN)", language: .english, backend: .kokoro)
    static let bella = Self(rawValue: "af_bella", title: "Kokoro · Female 2 (EN)", language: .english, backend: .kokoro)
    static let qwenRussian = Self(rawValue: "qwen_ru", title: "Qwen · Женский (RU)", language: .russian, backend: .qwen)
    static let qwenDesignRussian = Self(rawValue: "qwen_design_ru", title: "VoiceDesign 1.7B · Женский (RU)",
                                        language: .russian, backend: .qwenDesign)
    static let qwenDesignMaleRussian = Self(rawValue: "qwen_design_male_ru", title: "VoiceDesign 1.7B · Мужской (RU)",
                                            language: .russian, backend: .qwenDesign)
    static let qwenDesignEnglish = Self(rawValue: "qwen_design_en", title: "VoiceDesign 1.7B · Female (EN)",
                                        language: .english, backend: .qwenDesign)
    static let qwenDesignMaleEnglish = Self(rawValue: "qwen_design_male_en", title: "VoiceDesign 1.7B · Male (EN)",
                                            language: .english, backend: .qwenDesign)

    static let voxFemaleRU = Self(rawValue: "voxcpm2_female_ru", title: "VoxCPM2 · Женский (RU)", language: .russian, backend: .voxcpm2)
    static let voxMaleRU = Self(rawValue: "voxcpm2_male_ru", title: "VoxCPM2 · Мужской (RU)", language: .russian, backend: .voxcpm2)
    static let voxFemale = Self(rawValue: "voxcpm2_female_en", title: "VoxCPM2 · Female (EN)", language: .english, backend: .voxcpm2)
    static let voxMale = Self(rawValue: "voxcpm2_male_en", title: "VoxCPM2 · Male (EN)", language: .english, backend: .voxcpm2)

    static let fishFemaleRU = Self(rawValue: "fish_female_ru", title: "Fish S2 Pro · Женский (RU)", language: .russian, backend: .fish)
    static let fishMaleRU = Self(rawValue: "fish_male_ru", title: "Fish S2 Pro · Мужской (RU)", language: .russian, backend: .fish)
    static let fishFemaleEN = Self(rawValue: "fish_female_en", title: "Fish S2 Pro · Female (EN)", language: .english, backend: .fish)
    static let fishMaleEN = Self(rawValue: "fish_male_en", title: "Fish S2 Pro · Male (EN)", language: .english, backend: .fish)

    static let xttsFemaleRU = Self(rawValue: "xtts_female_ru", title: "XTTS-v2 · Женский (RU)", language: .russian, backend: .xtts)
    static let xttsMaleRU = Self(rawValue: "xtts_male_ru", title: "XTTS-v2 · Мужской (RU)", language: .russian, backend: .xtts)
    static let f5FemaleRU = Self(rawValue: "f5_female_ru", title: "F5-TTS · Женский (RU)", language: .russian, backend: .f5)
    static let f5MaleRU = Self(rawValue: "f5_male_ru", title: "F5-TTS · Мужской (RU)", language: .russian, backend: .f5)
    static let espeechFemaleRU = Self(rawValue: "espeech_female_ru", title: "ESpeech · Женский (RU)", language: .russian, backend: .espeech)
    static let espeechMaleRU = Self(rawValue: "espeech_male_ru", title: "ESpeech · Мужской (RU)", language: .russian, backend: .espeech)

    var naturalPlaybackRate: Double {
        // Match the tempo of the two unaccelerated English VoxCPM2 listening samples.
        switch self {
        case .voxFemale: 0.82825
        case .voxMale: 0.74354
        default: 1
        }
    }

    static let allCases: [Self] = [.teraF1, .teraF2, .teraM1, .teraM5,
                                   .qwenDesignRussian, .qwenDesignMaleRussian, .qwenDesignEnglish, .qwenDesignMaleEnglish,
                                   .voxFemaleRU, .voxMaleRU, .voxFemale, .voxMale,
                                   .fishFemaleRU, .fishMaleRU, .fishFemaleEN, .fishMaleEN,
                                   .kseniya, .xenia, .aidar, .eugene, .alex, .jamie, .emma, .ryan,
                                   .heart, .bella, .qwenRussian,
                                   .xttsFemaleRU, .xttsMaleRU, .f5FemaleRU, .f5MaleRU, .espeechFemaleRU, .espeechMaleRU]
}

enum VoiceSpeedProfile {
    case standard, gameQwen, voxcpm2, fish

    init(backend: VoiceBackend?, inGame: Bool) {
        if backend == .fish {
            self = .fish
        } else if backend == .voxcpm2 {
            self = .voxcpm2
        } else {
            self = inGame && (backend == .qwen || backend == .qwenDesign) ? .gameQwen : .standard
        }
    }

    var defaultSpeed: Double {
        switch self {
        case .standard: 1.12
        case .gameQwen: 1.25
        case .voxcpm2: 1.15
        case .fish: 1
        }
    }
}

struct VoiceSettings: Equatable {
    static let speedRange = 0.75...1.75
    static let volumeRange = 0.0...2.0
    static let backgroundVolumeRange = 0.0...1.0
    static let defaultVolume = 1.3
    static let defaultBackgroundVolume = 0.25
    private static let speedKey = "subtitleVoiceSpeed"
    private static let gameQwenSpeedKey = "subtitleGameQwenSpeed"
    private static let voxSpeedKey = "subtitleVoxCPM2Speed"
    private static let fishSpeedKey = "subtitleFishS2Speed"
    private static let volumeKey = "subtitleVoiceVolume"
    private static let backgroundVolumeKey = "subtitleBackgroundVoiceVolume"
    private static let russianSpeakerKey = "subtitleVoiceRussianSpeaker"
    private static let englishSpeakerKey = "subtitleVoiceEnglishSpeaker"
    private static let legacySpeakerKey = "subtitleVoiceSpeaker"

    private(set) var speed = VoiceSpeedProfile.standard.defaultSpeed
    private var gameQwenSpeed = VoiceSpeedProfile.gameQwen.defaultSpeed
    private var voxSpeed = VoiceSpeedProfile.voxcpm2.defaultSpeed
    private var fishSpeed = VoiceSpeedProfile.fish.defaultSpeed
    private(set) var volume = Self.defaultVolume
    private(set) var backgroundVolume = Self.defaultBackgroundVolume
    private(set) var russianSpeaker: SubtitleSpeaker = .teraF1
    private(set) var englishSpeaker: SubtitleSpeaker = .voxMale

    init(speed: Double = VoiceSpeedProfile.standard.defaultSpeed, volume: Double = VoiceSettings.defaultVolume,
         russianSpeaker: SubtitleSpeaker = .teraF1, englishSpeaker: SubtitleSpeaker = .voxMale) {
        setSpeed(speed)
        setVolume(volume)
        if russianSpeaker.language == .russian { select(russianSpeaker) }
        if englishSpeaker.language == .english { select(englishSpeaker) }
    }

    func speaker(for language: AppLanguage) -> SubtitleSpeaker {
        language == .russian ? russianSpeaker : englishSpeaker
    }

    func speaker(for language: AppLanguage, available: [SubtitleSpeaker]) -> SubtitleSpeaker? {
        let selected = speaker(for: language)
        if available.contains(selected) { return selected }
        let standard = VoiceSettings().speaker(for: language)
        if available.contains(standard) { return standard }
        if language == .russian {
            if let tera = available.first(where: { $0.backend == .terattsv2 }) { return tera }
            if available.contains(.voxFemaleRU) { return .voxFemaleRU }
        }
        let silero: SubtitleSpeaker = language == .russian ? .kseniya : .alex
        if available.contains(silero) { return silero }
        return available.first { $0.language == language }
    }

    mutating func select(_ speaker: SubtitleSpeaker) {
        if speaker.language == .russian {
            russianSpeaker = speaker
        } else {
            englishSpeaker = speaker
        }
    }

    func speed(for profile: VoiceSpeedProfile) -> Double {
        switch profile {
        case .standard: speed
        case .gameQwen: gameQwenSpeed
        case .voxcpm2: voxSpeed
        case .fish: fishSpeed
        }
    }

    mutating func setSpeed(_ speed: Double, for profile: VoiceSpeedProfile = .standard) {
        let value = speed.isFinite ? min(max(speed, Self.speedRange.lowerBound), Self.speedRange.upperBound) : profile.defaultSpeed
        switch profile {
        case .standard: self.speed = value
        case .gameQwen: gameQwenSpeed = value
        case .voxcpm2: voxSpeed = value
        case .fish: fishSpeed = value
        }
    }

    mutating func setVolume(_ volume: Double) {
        self.volume = volume.isFinite ? min(max(volume, Self.volumeRange.lowerBound), Self.volumeRange.upperBound) : Self.defaultVolume
    }

    mutating func setBackgroundVolume(_ volume: Double) {
        let range = Self.backgroundVolumeRange
        backgroundVolume = volume.isFinite ? min(max(volume, range.lowerBound), range.upperBound) : Self.defaultBackgroundVolume
    }

    func playbackVolume(background: Bool) -> Double {
        background ? volume * backgroundVolume : volume
    }

    func gainDecibels(background: Bool = false) -> Float {
        Float(20 * log10(max(playbackVolume(background: background), 0.001)))
    }

    static func load(from defaults: UserDefaults = .standard, importedSpeakers: [SubtitleSpeaker] = []) -> VoiceSettings {
        let voices = SubtitleSpeaker.allCases + importedSpeakers
        func voice(forKey key: String) -> SubtitleSpeaker? {
            guard let identifier = defaults.string(forKey: key) else { return nil }
            return voices.first { $0.rawValue == identifier }
        }
        let legacy = voice(forKey: legacySpeakerKey)
        func storedSpeaker(_ key: String, language: AppLanguage, defaultSpeaker: SubtitleSpeaker) -> SubtitleSpeaker {
            let selected = voice(forKey: key)
            return [selected, legacy].compactMap { $0 }.first { $0.language == language } ?? defaultSpeaker
        }
        var settings = VoiceSettings(speed: (defaults.object(forKey: speedKey) as? NSNumber)?.doubleValue ?? VoiceSpeedProfile.standard.defaultSpeed,
                                     volume: (defaults.object(forKey: volumeKey) as? NSNumber)?.doubleValue ?? Self.defaultVolume,
                                     russianSpeaker: storedSpeaker(russianSpeakerKey, language: .russian, defaultSpeaker: .teraF1),
                                     englishSpeaker: storedSpeaker(englishSpeakerKey, language: .english, defaultSpeaker: .voxMale))
        if let saved = defaults.object(forKey: gameQwenSpeedKey) as? NSNumber {
            settings.setSpeed(saved.doubleValue, for: .gameQwen)
        }
        if let saved = defaults.object(forKey: voxSpeedKey) as? NSNumber {
            settings.setSpeed(saved.doubleValue, for: .voxcpm2)
        }
        if let saved = defaults.object(forKey: fishSpeedKey) as? NSNumber {
            settings.setSpeed(saved.doubleValue, for: .fish)
        }
        if let saved = defaults.object(forKey: backgroundVolumeKey) as? NSNumber {
            settings.setBackgroundVolume(saved.doubleValue)
        }
        return settings
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(speed, forKey: Self.speedKey)
        defaults.set(gameQwenSpeed, forKey: Self.gameQwenSpeedKey)
        defaults.set(voxSpeed, forKey: Self.voxSpeedKey)
        defaults.set(fishSpeed, forKey: Self.fishSpeedKey)
        defaults.set(volume, forKey: Self.volumeKey)
        defaults.set(backgroundVolume, forKey: Self.backgroundVolumeKey)
        defaults.set(russianSpeaker.rawValue, forKey: Self.russianSpeakerKey)
        defaults.set(englishSpeaker.rawValue, forKey: Self.englishSpeakerKey)
    }
}
