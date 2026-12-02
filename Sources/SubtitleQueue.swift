import Foundation

enum ReadingMode: String, Codable {
    case game, movie

    private static let preferenceKey = "subtitleReaderMode"

    static func load(from defaults: UserDefaults = .standard, fallback: Self = .movie) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? fallback
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
    }
}

struct SubtitleQueue {
    struct Item {
        let subtitle: SubtitleLine
        let isReplay: Bool
        let estimatedSeconds: Double
        let observedAt: TimeInterval
        let enqueuedAt: TimeInterval

        init(subtitle: SubtitleLine, isReplay: Bool, at time: TimeInterval, observedAt: TimeInterval? = nil) {
            self.subtitle = subtitle
            self.isReplay = isReplay
            self.observedAt = observedAt ?? time
            enqueuedAt = time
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
    private var dialogueAbsentSince: TimeInterval?
    private var dialogueAddedSinceTrim = false
    var mode: ReadingMode

    init(mode: ReadingMode = .movie) {
        self.mode = mode
    }

    var count: Int { lines.count }
    var hasPending: Bool { !lines.isEmpty || requestedReplay != nil }

    mutating func append(_ line: SubtitleLine, at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
                         observedAt: TimeInterval? = nil) {
        let item = Item(subtitle: line, isReplay: false, at: time, observedAt: observedAt)
        lines.append(item)
        if !line.isObjective { dialogueAddedSinceTrim = true }
        pendingSeconds += item.estimatedSeconds
    }

    mutating func observeDialogue(_ visible: Bool?, at time: TimeInterval, backgroundRole: ((SubtitleLine) -> Bool)? = nil) {
        expireSilentDialogue(at: time, backgroundRole: backgroundRole)
        dialogueAbsentSince = visible == false ? (dialogueAbsentSince ?? time) : nil
    }

    var silenceDeadline: TimeInterval? {
        mode == .game ? dialogueAbsentSince.map { $0 + 2 } : nil
    }

    mutating func expireSilentDialogue(at time: TimeInterval, backgroundRole: ((SubtitleLine) -> Bool)? = nil) {
        guard let deadline = silenceDeadline, time >= deadline else { return }
        if let backgroundRole {
            discardBackgroundIfForegroundIsWaiting(backgroundRole, canRead: { _ in true })
        }
        if let newest = lines.lastIndex(where: { !$0.subtitle.isObjective }) {
            discardDialogue(before: newest)
        }
        dialogueAbsentSince = nil
    }

    private mutating func discardDialogue(before end: Int) {
        let objectives = lines[..<end].filter { $0.subtitle.isObjective }
        guard objectives.count < end else { return }
        lines.replaceSubrange(..<end, with: objectives)
        pendingSeconds = lines.reduce(0) { $0 + $1.estimatedSeconds }
        dialogueAddedSinceTrim = false
    }

    mutating func requestReplay() -> Bool {
        guard let lastCompleted else { return false }
        requestedReplay = lastCompleted
        return true
    }

    mutating func discard(where shouldDiscard: (SubtitleLine) -> Bool) {
        if let requestedReplay, shouldDiscard(requestedReplay) { self.requestedReplay = nil }
        removeQueued(where: shouldDiscard)
    }

    private mutating func removeQueued(where shouldDiscard: (SubtitleLine) -> Bool) {
        let count = lines.count
        lines.removeAll { shouldDiscard($0.subtitle) }
        if count != lines.count { pendingSeconds = lines.reduce(0) { $0 + $1.estimatedSeconds } }
    }

    private mutating func discardBackgroundIfForegroundIsWaiting(_ backgroundRole: (SubtitleLine) -> Bool,
                                                                 canRead: (SubtitleLine) -> Bool) {
        guard lines.contains(where: {
            !$0.subtitle.isObjective && canRead($0.subtitle) && !backgroundRole($0.subtitle)
        }) else { return }
        removeQueued { !$0.isObjective && backgroundRole($0) }
    }

    mutating func next(at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
                       baseSpeed: Double = 1, backgroundRole: ((SubtitleLine) -> Bool)? = nil,
                       priorityReply: ((SubtitleLine) -> Bool)? = nil,
                       where canRead: (SubtitleLine) -> Bool = { _ in true }) -> Item? {
        expireSilentDialogue(at: time, backgroundRole: backgroundRole)
        if let requestedReplay {
            self.requestedReplay = nil
            if canRead(requestedReplay) { return Item(subtitle: requestedReplay, isReplay: true, at: time) }
        }
        if mode == .game,
           let oldest = lines.first(where: { !$0.subtitle.isObjective && canRead($0.subtitle) }),
           time - oldest.observedAt >= 3 {
            if let backgroundRole {
                discardBackgroundIfForegroundIsWaiting(backgroundRole, canRead: canRead)
            }
        }
        let replyReserved: Bool
        if mode == .game, let priorityReply {
            replyReserved = reserveReplyTime(at: time, baseSpeed: baseSpeed, isReply: priorityReply, canRead: canRead)
        } else {
            replyReserved = false
        }
        if mode == .game, !replyReserved, dialogueAddedSinceTrim,
           let oldest = lines.first(where: { !$0.subtitle.isObjective && canRead($0.subtitle) }),
           time - oldest.observedAt >= 3 {
            trimLateDialogue(baseSpeed: baseSpeed, canRead: canRead)
        }
        while !lines.isEmpty {
            let item = lines.removeFirst()
            pendingSeconds = lines.isEmpty ? 0 : max(0, pendingSeconds - item.estimatedSeconds)
            if canRead(item.subtitle) { return item }
        }
        return nil
    }

    private mutating func reserveReplyTime(at time: TimeInterval, baseSpeed: Double,
                                           isReply: (SubtitleLine) -> Bool, canRead: (SubtitleLine) -> Bool) -> Bool {
        guard let reply = lines.firstIndex(where: {
            !$0.subtitle.isObjective && canRead($0.subtitle) && isReply($0.subtitle) && time - $0.observedAt <= 6
        }) else { return false }
        // A warm VoiceDesign request needs about 130 ms before its first playable buffer.
        let startup = 0.13
        var remaining = 3 - (time - lines[reply].observedAt) - startup
        for item in lines[..<reply] where item.subtitle.isObjective && canRead(item.subtitle) {
            remaining -= item.estimatedSeconds / baseSpeed + startup
        }
        // Fit the most recent exchanges before the reply without reordering them.
        for index in lines[..<reply].indices.reversed() {
            let item = lines[index]
            guard !item.subtitle.isObjective, canRead(item.subtitle) else { continue }
            let cost = item.estimatedSeconds / baseSpeed + startup
            if cost <= remaining {
                remaining -= cost
            } else {
                pendingSeconds = max(0, pendingSeconds - lines.remove(at: index).estimatedSeconds)
            }
        }
        return true
    }

    private mutating func trimLateDialogue(baseSpeed: Double, canRead: (SubtitleLine) -> Bool) {
        let dialogue = lines.indices.filter { !lines[$0].subtitle.isObjective && canRead(lines[$0].subtitle) }
        guard let newest = dialogue.last else { return }
        // Keep a recent exchange. For a burst of four short lines keep three, for eight keep four.
        let limit = 2 + dialogue.count / 3
        var firstKept = newest
        var seconds = lines[newest].estimatedSeconds
        for index in dialogue.dropLast().reversed().prefix(limit - 1) {
            seconds += lines[index].estimatedSeconds
            guard seconds <= 6 * baseSpeed else { break }
            firstKept = index
        }
        discardDialogue(before: firstKept)
    }

    mutating func didFinish(_ item: Item) {
        if !item.isReplay { lastCompleted = item.subtitle }
    }

    mutating func clearPending() {
        lines.removeAll()
        pendingSeconds = 0
        requestedReplay = nil
        dialogueAbsentSince = nil
        dialogueAddedSinceTrim = false
    }
}

struct SubtitlePace {
    private(set) var boost = 0.0

    func speed(base: Double) -> Double {
        min(2, base * (1 + boost))
    }

    mutating func advance(remainingSeconds: Double, queue: SubtitleQueue, base: Double, elapsed: Double) {
        // Brief overlaps stay at the selected rate. Sustained overlap reaches full boost at six seconds.
        let secondsAtBase = queue.count > 0 ? (remainingSeconds + queue.pendingSeconds) / base : 0
        let target = min(0.50, max(0, (secondsAtBase - 1.5) / 9))
        let maxChange = min(0.25, max(0, elapsed)) * (target > boost ? 0.65 : 0.30)
        boost += min(maxChange, max(-maxChange, target - boost))
    }
}
