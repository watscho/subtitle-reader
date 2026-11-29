struct SubtitleRecognition {
    let line: SubtitleLine
    let confidence: Float

    private var letterCount: Int { line.text.filter(\.isLetter).count }
    var isReliable: Bool { confidence >= 0.8 && letterCount >= 4 }
    var score: Float { confidence + Float(min(letterCount, 30)) / 200 }
}

struct SubtitleOrientation {
    private(set) var mirrored = false
    private var hasReliableDirection = false
    private var checkNextBlank = true

    mutating func shouldCheckOpposite(primary: SubtitleRecognition?) -> Bool {
        if let primary {
            checkNextBlank = true
            return !hasReliableDirection || !primary.isReliable
        }
        defer { checkNextBlank.toggle() }
        return checkNextBlank
    }

    mutating func select(primary: SubtitleRecognition?, opposite: SubtitleRecognition?) -> SubtitleRecognition? {
        let useOpposite = opposite.map { $0.score > (primary?.score ?? -.infinity) } ?? false
        let selection = useOpposite ? opposite : primary
        if let selection, selection.isReliable {
            hasReliableDirection = true
            if useOpposite { mirrored.toggle() }
            checkNextBlank = true
        }
        return selection
    }
}
