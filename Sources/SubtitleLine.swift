struct SubtitleLine: Equatable, Sendable {
    let text: String
    let language: AppLanguage
    var isObjective: Bool
    var previousDialogue: String?

    init?(text: String, isObjective: Bool = false) {
        var english = 0
        var russian = 0
        var first: AppLanguage?
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 65...90, 97...122:
                english += 1
                first = first ?? .english
            case 0x0410...0x044F, 0x0401, 0x0451:
                russian += 1
                first = first ?? .russian
            default:
                continue
            }
        }
        guard let first else { return nil }
        self.text = text
        self.isObjective = isObjective
        language = english == russian ? first : (english > russian ? .english : .russian)
    }
}

// Associate each subtitle with its on-screen predecessor before playback can fall behind.
struct SubtitleScene {
    private var previous: (text: String, time: Double)?

    mutating func observe(_ line: SubtitleLine, at time: Double) -> SubtitleLine {
        guard !line.isObjective, line.language == .russian else {
            previous = nil
            return line
        }
        var current = line
        if let previous, (0...4).contains(time - previous.time) {
            current.previousDialogue = previous.text
        }
        previous = (line.text, time)
        return current
    }
}
