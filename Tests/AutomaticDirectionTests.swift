import Foundation

@main
struct AutomaticDirectionTests {
    static func main() throws {
        let examples: [(VoiceDirectionPreset, String, String)] = [
            (.calm, "До встречи у входа.", "I'll meet you outside."),
            (.frightened, "Мне страшно.", "I’m scared."),
            (.stern, "Это полиция! Живо выйти с поднятыми руками!", "Hands up!"),
            (.urgent, "Скорее! Времени нет!", "Run!"),
            (.hushed, "Тише, нас услышат.", "Shh, they'll hear us."),
            (.warm, "Не бойся. Я с тобой.", "Don't be afraid."),
            (.angry, "Как ты смеешь!", "Get the hell out!"),
            (.sad, "Мне жаль, мы её потеряли.", "We lost her."),
            (.surprised, "Не может быть!", "Are you serious?"),
            (.sarcastic, "Ага, конечно.", "Yeah, right.")
        ]
        var auto = VoiceTuning()
        precondition(auto.usesAutomaticDirection)
        for (tone, ru, en) in examples {
            for (text, speaker) in [(ru, SubtitleSpeaker.qwenDesignRussian), (en, .voxFemale)] {
                precondition(VoiceDirectionPreset.inferred(from: text) == tone)
                let request = DialogueAudioRequest(text: text, speaker: speaker, tuning: auto)
                precondition(request.voiceDirection == tone.prompt && request.text == text)
            }
        }
        for text in ["Скорее всего, завтра.", "Дорога огибает берег.", "We run a store.", "She thanked the runners."] {
            precondition(VoiceDirectionPreset.inferred(from: text) == .calm)
        }
        let data = try JSONEncoder().encode(auto)
        let restored = try JSONDecoder().decode(VoiceTuning.self, from: data)
        precondition(restored == auto)
        for oldDirection in ["", VoiceDirectionPreset.stern.prompt, "My own direction."] {
            let legacy = try JSONSerialization.data(withJSONObject: ["pitch": 1, "gain": -2, "tempo": 1.1, "direction": oldDirection])
            let saved = try JSONDecoder().decode(VoiceTuning.self, from: legacy)
            precondition(saved.usesAutomaticDirection == oldDirection.isEmpty && saved.direction == oldDirection)
            let request = DialogueAudioRequest(text: "Беги!", speaker: .qwenDesignRussian, tuning: saved)
            precondition(request.voiceDirection == (oldDirection.isEmpty ? VoiceDirectionPreset.urgent.prompt : oldDirection))
            precondition(saved.pitch == 1 && saved.gain == -2 && saved.tempo == 1.1)
        }
        let line = "Беги!"
        let urgent = DialogueAudioRequest(text: line, speaker: .voxMaleRU, tuning: auto)
        var manual = auto
        manual.setManualDirection(VoiceDirectionPreset.calm.prompt)
        let calm = DialogueAudioRequest(text: line, speaker: .voxMaleRU, tuning: manual)
        precondition(!manual.usesAutomaticDirection && calm.voiceDirection == VoiceDirectionPreset.calm.prompt)
        let autoKey = try DialogueAudioKeys.key(for: urgent, delivery: "", assetFields: [])
        let manualKey = try DialogueAudioKeys.key(for: calm, delivery: "", assetFields: [])
        precondition(autoKey != manualKey)
        manual.setManualDirection(VoiceDirectionPreset.urgent.prompt)
        let same = DialogueAudioRequest(text: line, speaker: .voxMaleRU, tuning: manual)
        precondition(same == urgent)
        precondition(DialogueAudioRequest(text: line, speaker: .aidar, tuning: auto).voiceDirection == nil)
        manual.setManualDirection("")
        let blank = try JSONDecoder().decode(VoiceTuning.self, from: JSONEncoder().encode(manual))
        precondition(blank != auto && !blank.usesAutomaticDirection && blank.direction.isEmpty)
        precondition(DialogueAudioRequest(text: line, speaker: .voxMaleRU, tuning: blank).voiceDirection == nil)
        manual.selectAutomaticDirection()
        precondition(manual == auto)
        auto.normalizeDirection(for: .silero)
        precondition(auto == VoiceTuning())
        print("PASS bilingual Auto delivery, manual overrides, compatibility and effective audio keys")
    }
}
