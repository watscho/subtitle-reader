import Foundation

typealias CharacterAliases = [AppLanguage: [String: String]]

enum CharacterGender: String, CaseIterable, Codable {
    case male, female
}

struct SpeakerRule: Equatable, Codable, Sendable {
    enum Format: String, CaseIterable, Codable, Sendable {
        case colon, brackets, dash, custom
    }

    static let defaultPattern = #"(?<speaker>[^|]+)\s*\|\s*(?<text>.+)"#
    static let patternLimit = 256
    static let rowLimit = 512

    var format: Format
    var pattern: String {
        didSet {
            if pattern != oldValue { expression = Self.compile(pattern) }
        }
    }
    private var expression: NSRegularExpression?
    private enum CodingKeys: String, CodingKey { case format, pattern }

    init(format: Format = .colon, pattern: String = Self.defaultPattern) {
        self.format = format
        self.pattern = pattern
        expression = Self.compile(pattern)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(format: try values.decode(Format.self, forKey: .format),
                  pattern: try values.decodeIfPresent(String.self, forKey: .pattern) ?? Self.defaultPattern)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.format == rhs.format && lhs.pattern == rhs.pattern
    }

    var isValid: Bool { pattern.utf16.count <= Self.patternLimit && (format != .custom || expression != nil) }

    private static let defaultExpression = compilePattern(defaultPattern)

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        pattern == defaultPattern ? defaultExpression : compilePattern(pattern)
    }

    private static func compilePattern(_ pattern: String) -> NSRegularExpression? {
        guard pattern.utf16.count <= patternLimit, pattern.contains("(?<speaker>"),
              pattern.contains("(?<text>") else { return nil }
        // ICU checks named backreferences at compile time. The unreachable alternative
        // verifies both groups even when their names also occur in escaped literal text.
        return try? NSRegularExpression(pattern: #"\A(?:"# + pattern + #")\z|(?!)\k<speaker>\k<text>"#)
    }

    fileprivate func customFields(_ row: String) -> (String, String)? {
        guard let expression, row.utf16.count <= Self.rowLimit else { return nil }
        let range = NSRange(row.startIndex..., in: row)
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(5))
        var fields: (String, String)?
        expression.enumerateMatches(in: row, options: [.anchored, .reportProgress], range: range) { match, _, stop in
            if ContinuousClock.now >= deadline {
                stop.pointee = true
                return
            }
            guard let match, match.range == range,
                  let label = Range(match.range(withName: "speaker"), in: row),
                  let speech = Range(match.range(withName: "text"), in: row) else { return }
            fields = (String(row[label]), String(row[speech]))
            stop.pointee = true
        }
        return fields
    }
}

enum CharacterDialogue {
    private static let separators = CharacterSet(charactersIn: ":：")
    private static let quotes = CharacterSet(charactersIn: "«»“”\"")
    private static let nonSpeakers: Set<String> = [
        "цель", "задание", "миссия", "задача", "совет", "подсказка", "внимание", "награда", "время", "счёт", "счет",
        "примечание", "помни", "слушай", "смотри", "objective", "mission", "tip", "hint", "warning", "time",
        "score", "reward", "note", "remember", "listen", "look", "new objective", "новая цель"
    ]
    private static let soundCues: Set<String> = [
        "music", "applause", "laughter", "sighs", "sighing", "whispers", "screams",
        "музыка", "аплодисменты", "смех", "вздох", "шепот", "крик"
    ]
    private static let sentenceOpeners: Set<String> = [
        "я", "ты", "мы", "они", "он", "она", "вы", "это", "вот", "если", "когда",
        "i", "you", "we", "they", "he", "she", "it", "if", "when", "this", "that"
    ]
    private static let languageNote: NSRegularExpression = {
        let russian = #"по[\h\p{Pd}]*(?:испански|английски|французски|немецки|итальянски|русски)й?"#
        let english = #"(?:in|speaking)\h+(?:spanish|english|russian|french|german|italian)"#
        let note = "(?i:(?:" + russian + "|" + english + "))"
        // Vision can read the initial П as Л in the Spanish cue.
        let bracketedNote = "(?:" + note + #"|(?i:ло[\h\p{Pd}]+испански))"#
        let opening = #"[\[(]\h*"#
        let closing = #"\h*[\])]"#
        // Require at least one bracket. If Vision loses the closer, a capitalized
        // next word or the end of the row marks the end of the language cue.
        let intact = opening + bracketedNote + closing
        let missingCloser = opening + bracketedNote + #"(?=\h+\p{Lu}|\h*$)"#
        let beforeInterjection = note + #"(?=\h+(?:Эй|Hey)[,!])"#
        let damaged = [missingCloser, bracketedNote + closing, beforeInterjection].joined(separator: "|")
        let pattern = intact + #"\h*|(?:^|(?<=[:：]))(\h*)(?:"# + damaged + #")\h*"#
        return try! NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
    }()

    static func speechText(_ text: String) -> String {
        guard text.contains(where: { "[]()".contains($0) }) || text.contains("Эй") || text.contains("Hey") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        let result = languageNote.stringByReplacingMatches(in: text, range: range, withTemplate: "$1")
        guard result != text else { return text }
        return result.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func cleanForSpeech(_ line: SubtitleLine) -> SubtitleLine? {
        let text = speechText(line.text)
        if text == line.text { return line }
        guard !text.hasSuffix(":"), !text.hasSuffix("："),
              var clean = SubtitleLine(text: text, isObjective: line.isObjective) else { return nil }
        clean.speakerLabel = line.speakerLabel
        clean.originalCaption = line.caption
        return clean
    }

    static func key(_ label: String) -> String {
        label.trimmingCharacters(in: quotes).lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‑", with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func parse(_ row: String, speakerRule: SpeakerRule = SpeakerRule(),
                      recognitionPreset: String? = nil) -> SubtitleLine? {
        guard let fields = signedFields(row, recentLabels: [], speakerRule: speakerRule,
                                        recognitionPreset: recognitionPreset) else { return nil }
        return signedLine(fields.speech, label: fields.label, caption: row).flatMap(cleanForSpeech)
    }

    private static func colonFields(_ row: String) -> (String, String)? {
        let separator: Range<String.Index>
        if row.first == "«", let close = row.firstIndex(of: "»") {
            let end = row.index(after: close)
            let rest = row[end...].trimmingCharacters(in: .whitespaces)
            if let first = rest.first, "[(".contains(first), speechText(rest) != rest {
                separator = end..<end
            } else if let colon = row.rangeOfCharacter(from: separators) {
                separator = colon
            } else { return nil }
        } else if let colon = row.rangeOfCharacter(from: separators) {
            separator = colon
        } else { return nil }
        return (String(row[..<separator.lowerBound]), String(row[separator.upperBound...]))
    }

    private static func signedFields(_ row: String, recentLabels: [String], speakerRule: SpeakerRule,
                                     recognitionPreset: String?) -> (label: String, speech: String)? {
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        let fields: (String, String)?
        switch speakerRule.format {
        case .colon:
            fields = colonFields(trimmed)
        case .brackets:
            guard trimmed.first == "[", let end = trimmed.firstIndex(of: "]") else { return nil }
            let label = String(trimmed[trimmed.index(after: trimmed.startIndex)..<end])
            guard !soundCues.contains(key(label)), !speechText(String(trimmed[...end])).isEmpty else { return nil }
            fields = (label, String(trimmed[trimmed.index(after: end)...]))
        case .dash:
            guard let separator = trimmed.range(of: #"\h+[—–-]\h+"#, options: .regularExpression) else { return nil }
            fields = (String(trimmed[..<separator.lowerBound]), String(trimmed[separator.upperBound...]))
        case .custom:
            fields = speakerRule.customFields(trimmed)
        }
        guard let (rawLabel, rawSpeech) = fields else { return nil }
        var label = rawLabel.trimmingCharacters(in: .whitespaces)
        for suffix in [" (on radio)", " (по рации)"] where label.lowercased().hasSuffix(suffix) {
            label.removeLast(suffix.count)
        }
        if label.trimmingCharacters(in: quotes).first?.isLowercase == true {
            if let known = recentLabels.first(where: { key($0) == key(label) }) {
                label = known
            } else if recognitionPreset == "GTA VI", speakerRule.format == .colon {
                // Keep the original caption when Vision crops or lowercases a known label.
                switch label {
                case "усия": label = "Лусия"
                case "билли", "илли": label = "Билли"
                case "бак Уайлдер", "бак уайлдер": label = "Бак Уайлдер"
                default: break
                }
            }
        }
        var name = label.trimmingCharacters(in: quotes)
        if let quotedGroup = label.range(of: " «"), label.last == "»" {
            // Some GTA speaker labels name an affiliation, such as Член «Последнего чаптера».
            name = String(label[..<quotedGroup.lowerBound]) + " " + String(label[quotedGroup.upperBound...].dropLast())
        }
        guard (1...48).contains(name.count), name.first?.isUppercase == true,
              name.split(whereSeparator: \.isWhitespace).count <= 5,
              name.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || "-‑'’.".contains($0) }),
              !nonSpeakers.contains(key(name)) else { return nil }
        if let first = key(name).split(separator: " ").first, sentenceOpeners.contains(String(first)) { return nil }
        return (label, rawSpeech.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func signedLine(_ speech: String, label: String, caption: String) -> SubtitleLine? {
        guard var result = SubtitleLine(text: speech) else { return nil }
        result.speakerLabel = label
        result.originalCaption = caption
        return result
    }

    // Only join continuations visible beneath their signed row in the same frame.
    static func rows(_ text: String, highlighted: String?, detectSpeakers: Bool,
                     recentLabels: [String] = [], speakerRule: SpeakerRule = SpeakerRule(),
                     recognitionPreset: String? = nil) -> [SubtitleLine] {
        var lines: [SubtitleLine] = []
        var pendingSpeaker: (label: String, caption: String)?
        for raw in text.split(whereSeparator: \.isNewline).map(String.init) {
            let fields = detectSpeakers ? signedFields(raw, recentLabels: recentLabels, speakerRule: speakerRule,
                                                       recognitionPreset: recognitionPreset) : nil
            if let pending = pendingSpeaker {
                pendingSpeaker = nil
                if fields == nil, raw != highlighted,
                   let line = signedLine(raw, label: pending.label, caption: pending.caption + "\n" + raw) {
                    lines.append(line)
                    continue
                }
            }
            if let fields, fields.speech.isEmpty, raw != highlighted {
                pendingSpeaker = (fields.label, raw)
            } else if let fields, let signed = signedLine(fields.speech, label: fields.label, caption: raw) {
                lines.append(signed)
            } else if detectSpeakers, raw != highlighted, let previous = lines.last, let label = previous.speakerLabel,
                      var wrapped = SubtitleLine(text: previous.text + "\n" + raw) {
                wrapped.speakerLabel = label
                wrapped.originalCaption = previous.caption + "\n" + raw
                lines[lines.count - 1] = wrapped
            } else if let plain = SubtitleLine(text: raw, isObjective: raw == highlighted) {
                lines.append(plain)
            }
        }
        return lines.compactMap(cleanForSpeech)
    }
}

enum CharacterNames {
    // Match whole labels for roles. A plural or an unfamiliar name has no implicit voice.
    private static let roles: [String: CharacterGender] = [
        "местный житель": .male, "местная жительница": .female, "жительница": .female, "житель": .male,
        "мужчина": .male, "женщина": .female, "тусовщик": .male, "тусовщица": .female, "парень": .male, "девушка": .female,
        "man": .male, "woman": .female, "boy": .male, "girl": .female
    ]
    private static let gtaMen = Set("jason джейсон cal кэл кэлл boobie буби dre'quan дре'куан камаль raul рауль brian брайан".split(separator: " ").map(String.init))
    private static let gtaWomen = Set("lucia лусия люсия луисия roxy рокси bae-luxe бэйлюкс джеки".split(separator: " ").map(String.init))
    static func isGTACastMember(_ label: String) -> Bool {
        let key = CharacterDialogue.key(canonicalLabel(label, profile: "GTA VI"))
        guard let first = key.split(separator: " ").first.map(String.init) else { return false }
        return gtaWomen.contains(first) || gtaMen.contains(first) || key == "брат гуардиа" || key == "братья гуардиа"
    }
    // Only collapse spellings observed for the same character in this game.
    static func canonicalLabel(_ label: String, profile: String) -> String {
        guard profile == "GTA VI" else { return label }
        switch CharacterDialogue.key(label) {
        case "дрекуан", "дре куан", "дре'куан", "дрейкуан": return "Дре'куан"
        case "тусия": return "Лусия"
        case "зак уайлдер", "бак уайлдер": return "Бак Уайлдер"
        case "последний чалтер", "последний чаптер": return "Последний чаптер"
        default: return label
        }
    }

    static func infer(_ label: String, profile: String) -> CharacterGender? {
        let key = CharacterDialogue.key(canonicalLabel(label, profile: profile))
        if key == "брат гуардиа" || key == "братья гуардиа" { return profile == "GTA VI" ? .male : nil }
        if let role = roles[key] { return role }
        guard let first = key.split(separator: " ").first.map(String.init) else { return nil }
        if profile == "GTA VI" {
            if gtaWomen.contains(first) { return .female }
            if gtaMen.contains(first) { return .male }
        }
        if CharacterNameDictionary.women.contains(first) { return .female }
        if CharacterNameDictionary.men.contains(first) { return .male }
        return nil
    }
}
