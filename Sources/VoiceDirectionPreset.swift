import Foundation

enum VoiceDirectionPreset: String, CaseIterable, Identifiable {
    case calm, frightened, stern, urgent, hushed, warm, angry, sad, surprised, sarcastic

    var id: String { rawValue }
    static let all = allCases
    var title: BilingualText { details.title }
    var prompt: String { details.prompt }

    private var details: (title: BilingualText, prompt: String, cues: [String]) {
        switch self {
        case .calm:
            (.init("Calm", "Спокойно"),
             "Speak in a relaxed, steady voice. Give each thought time to settle.",
             ["спокойно", "без паники", "не волнуйся", "успокойся", "не спеши", "скорее всего", "не беги", "calm down", "stay calm",
              "take it easy", "no rush", "no need to panic"])
        case .frightened:
            (.init("Frightened", "Испуганно"),
             "Let fear shake your voice slightly. Take a quick breath between short phrases.",
             ["мне страшно", "я боюсь", "боюсь до смерти", "нам конец", "они нас убьют", "я напуган",
              "я напугана", "мне жутко", "i am scared", "i'm scared", "i am afraid", "i'm afraid",
              "i'm terrified", "we're going to die", "they'll kill us"])
        case .stern:
            (.init("Stern", "Строго"),
             "Speak with quiet authority. Stress the key words and end each sentence firmly.",
             ["руки вверх", "с поднятыми руками", "руки за голову", "стоять", "не двигаться", "ни с места", "это приказ",
              "я сказал нет", "я сказала нет", "прекрати немедленно", "hands up", "hands where i can see them",
              "don't move", "do not move", "that's an order", "that is an order", "i said no", "stand down"])
        case .urgent:
            (.init("Urgent", "Срочно"),
             "Speak as if someone needs to act right now. Keep the pace brisk and the words clear.",
             ["беги", "бегите", "скорее", "быстрее", "поторопись", "срочно", "на помощь", "берегись", "ложись",
              "времени нет", "нам пора бежать", "hurry up", "hurry", "run for it", "run now", "watch out",
              "look out", "get down", "we have to go now", "there's no time", "help me"])
        case .hushed:
            (.init("Hushed", "Вполголоса"),
             "Lower your voice as if someone nearby might overhear. Keep each word clear.",
             ["тсс", "шепотом", "тише", "ни звука", "не шуми", "нас услышат", "говори тише", "shh", "shush",
              "keep your voice down", "not a sound", "don't make a sound", "they'll hear us", "whisper"])
        case .warm:
            (.init("Warm", "Тепло"),
             "Speak warmly to someone you care about. Let a gentle smile come through in your voice.",
             ["спасибо", "благодарю", "я рядом", "я с тобой", "я тебя люблю", "не бойся", "горжусь тобой",
              "рад тебя видеть", "рада тебя видеть", "thank you", "thanks", "i love you", "i'm here for you",
              "don't be afraid", "proud of you", "good to see you"])
        case .angry:
            (.init("Angry", "Сердито"),
             "Let anger tighten your voice. Use clipped phrases and sharp emphasis.",
             ["ненавижу", "как ты смеешь", "ты меня бесишь", "убирайся", "отвали", "хватит врать", "i hate you",
              "how dare you", "get lost", "get the hell out", "i'm furious", "stop lying"])
        case .sad:
            (.init("Sad", "Грустно"),
             "Speak softly and slowly. Let your pitch fall at the ends of phrases.",
             ["мне грустно", "мне жаль", "я скучаю", "скучаю по тебе", "его больше нет", "ее больше нет",
              "мы его потеряли", "мы ее потеряли", "i miss you", "i miss him", "i miss her", "i'm heartbroken",
              "we lost him", "we lost her", "she's gone", "he's gone", "i'm so sorry"])
        case .surprised:
            (.init("Surprised", "Удивлённо"),
             "Start with a sudden lift in pitch, then pause briefly as the news sinks in.",
             ["не может быть", "ничего себе", "вот это да", "быть не может", "неужели", "вот это сюрприз",
              "no way", "you're kidding", "are you serious", "what a surprise", "i can't believe it", "oh wow"])
        case .sarcastic:
            (.init("Sarcastic", "Саркастично"),
             "Use a dry, deadpan tone. Draw out one key word with understated irony.",
             ["ага конечно", "ну да конечно", "кто бы сомневался", "спасибо кэп", "вот уж помог",
              "большое спасибо гений", "yeah right", "thanks genius", "thanks a lot genius",
              "what could possibly go wrong", "oh great", "nice going genius"])
        }
    }

    // Long phrases take precedence over individual words, e.g. "don't be afraid".
    private static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    private static let cueIndex: [String: VoiceDirectionPreset] = {
        var index = [String: VoiceDirectionPreset]()
        for preset in all {
            for cue in preset.details.cues { index[words(cue).joined(separator: " ")] = preset }
        }
        return index
    }()
    private static let longestCue = all.flatMap { $0.details.cues }.map { words($0).count }.max() ?? 1

    static func inferred(from text: String) -> VoiceDirectionPreset {
        let tokens = words(text)
        if !tokens.isEmpty {
            for length in stride(from: min(tokens.count, longestCue), through: 1, by: -1) {
                for start in 0...(tokens.count - length) {
                    if let preset = cueIndex[tokens[start..<(start + length)].joined(separator: " ")] { return preset }
                }
            }
        }
        if tokens == ["run"], text.contains("!") { return .urgent }
        if text.contains("?!") || text.contains("!?") { return .surprised }
        return .calm
    }
}
