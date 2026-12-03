import AVFoundation

enum MacSystemVoices {
    // The language in the saved ID lets imported recordings be validated on a
    // different Mac, even when that particular system voice is absent.
    static func identifier(_ id: String, language: AppLanguage) -> String? {
        let prefix = "macos." + language.rawValue + ":"
        guard id.hasPrefix(prefix), id.count > prefix.count, id.count <= 256,
              id.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return String(id.dropFirst(prefix.count))
    }

    private struct Entry {
        let speaker: SubtitleSpeaker
        let gender: CharacterGender?
        let name: String
        let locale: String
        let quality: Int
    }

    private static let catalogue: [Entry] = {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        let defaults = Set(["ru-RU", "en-US"].compactMap { AVSpeechSynthesisVoice(language: $0)?.identifier })
        var seen = Set<String>()
        return voices.sorted { lhs, rhs in
            if defaults.contains(lhs.identifier) != defaults.contains(rhs.identifier) { return defaults.contains(lhs.identifier) }
            return (lhs.name, lhs.language, lhs.identifier) < (rhs.name, rhs.language, rhs.identifier)
        }.compactMap { voice in
            guard let code = voice.language.split(separator: "-").first,
                  let language = AppLanguage(rawValue: String(code)),
                  !voice.voiceTraits.contains(.isNoveltyVoice), !voice.voiceTraits.contains(.isPersonalVoice)
            else { return nil }
            let quality = voice.quality == .premium ? " · Premium" : voice.quality == .enhanced ? " · Enhanced" : ""
            let speaker = SubtitleSpeaker(rawValue: "macos." + language.rawValue + ":" + voice.identifier,
                                          title: "macOS · " + voice.name + " (" + voice.language + ")" + quality,
                                          language: language, backend: .macos)
            guard seen.insert(speaker.title).inserted else { return nil }
            let gender: CharacterGender? = voice.gender == .female ? .female : voice.gender == .male ? .male : nil
            return Entry(speaker: speaker, gender: gender, name: voice.name.components(separatedBy: " (")[0],
                         locale: voice.language, quality: voice.quality.rawValue)
        }
    }()
    static let speakers = catalogue.map(\.speaker)
    static let genders = Dictionary(uniqueKeysWithValues: catalogue.compactMap { entry in
        entry.gender.map { (entry.speaker.rawValue, $0) }
    })

    private static let englishMenuIDs: Set<String> = {
        let english = catalogue.filter { $0.speaker.language == .english }
        let names = [("Samantha", "en-US"), ("Daniel", "en-GB"), ("Tessa", "en-ZA")]
        let picks = names.compactMap { name, locale in
            english.filter { $0.name == name && $0.locale == locale }.max { $0.quality < $1.quality }
        }
        // Some Macs have a different voice inventory. Keep an English option available.
        let result = picks.isEmpty ? Array(english.sorted { $0.quality > $1.quality }.prefix(1)) : picks
        return Set(result.map { $0.speaker.rawValue })
    }()

    // Limit new assignments in menus only. Playback and imports can still resolve every installed ID.
    static func menuChoices(_ available: [SubtitleSpeaker], keeping selectedID: String?) -> [SubtitleSpeaker] {
        available.filter { voice in
            voice.backend != .macos || voice.language != .english || voice.rawValue == selectedID
                || englishMenuIDs.contains(voice.rawValue)
        }
    }
}
