import CoreGraphics

struct SubtitleRecognition {
    let line: SubtitleLine
    let confidence: Float
    let highlightedObjective: String?
    var corroborated = false

    let bounds: CGRect?

    init(line: SubtitleLine, confidence: Float, highlightedObjective: String? = nil, bounds: CGRect? = nil) {
        self.bounds = bounds
        self.line = line
        self.confidence = confidence
        self.highlightedObjective = highlightedObjective
    }

    private var letterCount: Int { line.text.filter(\.isLetter).count }
    var isReliable: Bool { confidence >= 0.8 && letterCount >= 4 }
    var score: Float { confidence + Float(min(letterCount, 30)) / 200 }
}

struct SubtitleOrientation {
    private(set) var mirrored = false
    private(set) var hasReliableDirection = false
    private var checkNextBlank = true
    private var pendingOpposite: SubtitleLine?

    mutating func shouldCheckOpposite(primary: SubtitleRecognition?) -> Bool {
        if let primary {
            checkNextBlank = true
            return !hasReliableDirection || !primary.isReliable
        }
        if pendingOpposite != nil { return true }
        defer { checkNextBlank.toggle() }
        return checkNextBlank
    }

    mutating func select(primary: SubtitleRecognition?, opposite: SubtitleRecognition?) -> SubtitleRecognition? {
        if let opposite, opposite.isReliable, opposite.score > (primary?.score ?? -.infinity) {
            // Once the direction is known, a single poor frame can make the reverse text score higher.
            if hasReliableDirection, pendingOpposite != opposite.line {
                pendingOpposite = opposite.line
                return primary
            }
            pendingOpposite = nil
            hasReliableDirection = true
            mirrored.toggle()
            checkNextBlank = true
            return opposite
        }

        pendingOpposite = nil
        if primary?.isReliable == true {
            hasReliableDirection = true
            checkNextBlank = true
        }
        return primary
    }
}
