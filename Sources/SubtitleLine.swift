struct SubtitleLine: Equatable, Sendable {
    let text: String
    let language: AppLanguage
    var isObjective: Bool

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
