struct SubtitleQueue {
    struct Item {
        let subtitle: SubtitleLine
        let isReplay: Bool
        let estimatedSeconds: Double

        init(subtitle: SubtitleLine, isReplay: Bool) {
            self.subtitle = subtitle
            self.isReplay = isReplay
            // Approximate normal-speed speech until the synthesizer produces audio.
            var seconds = 0.0
            for character in subtitle.text {
                if character.isLetter { seconds += 1.0 / 14 }
                else if character.isNumber { seconds += 0.22 }
                else if ",;:—".contains(character) { seconds += 0.12 }
                else if ".!?…".contains(character) { seconds += 0.20 }
            }
            estimatedSeconds = max(0.35, seconds)
        }
    }

    private var lines: [Item] = []
    private var requestedReplay: SubtitleLine?
    private(set) var lastCompleted: SubtitleLine?
    private(set) var pendingSeconds = 0.0

    var count: Int { lines.count }
    var hasPending: Bool { !lines.isEmpty || requestedReplay != nil }

    mutating func append(_ line: SubtitleLine) {
        let item = Item(subtitle: line, isReplay: false)
        lines.append(item)
        pendingSeconds += item.estimatedSeconds
    }

    mutating func requestReplay() -> Bool {
        guard let lastCompleted else { return false }
        requestedReplay = lastCompleted
        return true
    }

    mutating func next(where canRead: (SubtitleLine) -> Bool = { _ in true }) -> Item? {
        if let requestedReplay {
            self.requestedReplay = nil
            if canRead(requestedReplay) { return Item(subtitle: requestedReplay, isReplay: true) }
        }
        while !lines.isEmpty {
            let item = lines.removeFirst()
            pendingSeconds = lines.isEmpty ? 0 : max(0, pendingSeconds - item.estimatedSeconds)
            if canRead(item.subtitle) { return item }
        }
        return nil
    }

    mutating func didFinish(_ item: Item) {
        if !item.isReplay { lastCompleted = item.subtitle }
    }

    mutating func clearPending() {
        lines.removeAll()
        pendingSeconds = 0
        requestedReplay = nil
    }
}

struct SubtitlePace {
    private(set) var boost = 0.0

    func speed(base: Double) -> Double {
        min(2, base * (1 + boost))
    }

    mutating func advance(normalSeconds: Double, base: Double, elapsed: Double) {
        // Allow two seconds of overlapping dialogue, reaching full boost at ten.
        let secondsAtBase = normalSeconds / base
        let target = min(0.24, max(0, (secondsAtBase - 2) * 0.03))
        let maxChange = min(0.25, max(0, elapsed)) * 0.12
        boost += min(maxChange, max(-maxChange, target - boost))
    }
}
