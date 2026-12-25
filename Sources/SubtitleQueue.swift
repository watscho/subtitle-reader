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

/// Corrections and continuations refer to recent visible rows. Keep only a small
/// window of successful library admissions, independent of the length of play.
struct RecentPlaybackIDs {
    static let capacity = 64
    private var ids: [UUID] = []
    private var next = 0

    var count: Int { ids.count }
    func contains(_ id: UUID) -> Bool { ids.contains(id) }

    mutating func insert(_ id: UUID) {
        if ids.count < Self.capacity {
            ids.append(id)
        } else {
            ids[next] = id
            next = (next + 1) % Self.capacity
        }
    }
}

struct SubtitleQueue {
    private static let dialogueAgeLimit: TimeInterval = 3

    struct Item {
        var subtitle: SubtitleLine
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

    private var lines: ArraySlice<Item> = []
    private var requestedReplay: SubtitleLine?
    private(set) var lastCompleted: SubtitleLine?
    private(set) var pendingSeconds = 0.0
    private var dialogueAbsentSince: TimeInterval?
    var mode: ReadingMode

    init(mode: ReadingMode = .movie) {
        self.mode = mode
    }

    var count: Int { lines.count }
    var hasPending: Bool { !lines.isEmpty || requestedReplay != nil }
    var nextForPreparation: Item? {
        guard mode == .game, requestedReplay == nil, let first = lines.first,
              !first.subtitle.isObjective else { return nil }
        return first
    }

    /// The slowest playback rate at which every waiting foreground reply still starts within the limit
    /// after its subtitle appeared. Returns nil when no such reply is waiting.
    func requiredRate(at now: TimeInterval, remainingSeconds: Double, startingWithin limit: TimeInterval,
                      nextDuration: TimeInterval? = nil, backgroundRole: ((SubtitleLine) -> Bool)? = nil) -> Double? {
        var ahead = remainingSeconds
        var rate: Double?
        for index in lines.indices {
            let item = lines[index]
            // Crowd chatter and objectives never rush a line on their own.
            guard item.subtitle.isObjective || backgroundRole?(item.subtitle) != true else { continue }
            if !item.subtitle.isObjective {
                let left = limit - max(0, now - item.observedAt)
                let needed = ahead <= 0 ? 0 : (left > 0 ? ahead / left : .infinity)
                rate = max(rate ?? 0, needed)
            }
            ahead += index == lines.startIndex ? (nextDuration ?? item.estimatedSeconds) : item.estimatedSeconds
        }
        return rate
    }

    mutating func append(_ line: SubtitleLine, at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
                         observedAt: TimeInterval? = nil) {
        let item = Item(subtitle: line, isReplay: false, at: time, observedAt: observedAt)
        lines.append(item)
        pendingSeconds += item.estimatedSeconds
    }

    mutating func correctQueuedSpeaker(with correction: SubtitleLine) {
        guard let occurrenceID = correction.occurrenceID else { return }
        for index in lines.indices where lines[index].subtitle.occurrenceID == occurrenceID {
            lines[index].subtitle.speakerLabel = correction.speakerLabel
            lines[index].subtitle.detectedSpeakerLabel = correction.detectedSpeakerLabel
            lines[index].subtitle.characterProfile = correction.characterProfile
            lines[index].subtitle.originalCaption = correction.originalCaption
        }
    }

    mutating func observeDialogue(_ visible: Bool?, at time: TimeInterval, backgroundRole: ((SubtitleLine) -> Bool)? = nil) {
        expireSilentDialogue(at: time, backgroundRole: backgroundRole)
        dialogueAbsentSince = visible == false ? (dialogueAbsentSince ?? time) : nil
    }

    var silenceDeadline: TimeInterval? {
        mode == .game ? dialogueAbsentSince.map { $0 + 2 } : nil
    }

    var dialogueDeadline: TimeInterval? {
        guard mode == .game else { return nil }
        return lines.lazy.filter { !$0.subtitle.isObjective }.map(\.observedAt).min()
            .map { $0 + Self.dialogueAgeLimit }
    }

    @discardableResult
    mutating func discardExpiredDialogue(at time: TimeInterval) -> Int {
        guard mode == .game else { return 0 }
        let count = lines.count
        removeQueued { !$0.subtitle.isObjective && time >= $0.observedAt + Self.dialogueAgeLimit }
        return count - lines.count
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
        guard objectives.count < end - lines.startIndex else { return }
        lines.replaceSubrange(..<end, with: objectives)
        pendingSeconds = lines.reduce(0) { $0 + $1.estimatedSeconds }
    }

    mutating func requestReplay() -> Bool {
        guard let lastCompleted else { return false }
        requestedReplay = lastCompleted
        return true
    }

    mutating func discard(where shouldDiscard: (SubtitleLine) -> Bool) {
        if let requestedReplay, shouldDiscard(requestedReplay) { self.requestedReplay = nil }
        removeQueued { shouldDiscard($0.subtitle) }
    }

    private mutating func removeQueued(where shouldDiscard: (Item) -> Bool) {
        let count = lines.count
        lines.removeAll(where: shouldDiscard)
        if count != lines.count { pendingSeconds = lines.reduce(0) { $0 + $1.estimatedSeconds } }
    }

    private mutating func discardBackgroundIfForegroundIsWaiting(_ backgroundRole: (SubtitleLine) -> Bool,
                                                                 canRead: (SubtitleLine) -> Bool) {
        guard lines.contains(where: {
            !$0.subtitle.isObjective && canRead($0.subtitle) && !backgroundRole($0.subtitle)
        }) else { return }
        removeQueued { !$0.subtitle.isObjective && backgroundRole($0.subtitle) }
    }

    mutating func next(at time: TimeInterval = ProcessInfo.processInfo.systemUptime,
                       baseSpeed: Double = 1, backgroundRole: ((SubtitleLine) -> Bool)? = nil,
                       priorityReply: ((SubtitleLine) -> Bool)? = nil,
                       startup: (SubtitleLine) -> TimeInterval = { _ in 0.13 },
                       where canRead: (SubtitleLine) -> Bool = { _ in true }) -> Item? {
        discardExpiredDialogue(at: time)
        expireSilentDialogue(at: time, backgroundRole: backgroundRole)
        if let requestedReplay {
            self.requestedReplay = nil
            if canRead(requestedReplay) { return Item(subtitle: requestedReplay, isReplay: true, at: time) }
        }
        if mode == .game, lines.count > 1, let priorityReply {
            reserveReplyTime(at: time, baseSpeed: baseSpeed, isReply: priorityReply,
                             isBackground: backgroundRole, startup: startup, canRead: canRead)
        }
        while !lines.isEmpty {
            let item = lines.removeFirst()
            // Pop in constant time. Periodically release consumed captions and their backing storage.
            if lines.isEmpty { lines = [] }
            else if lines.startIndex >= 64 && lines.startIndex >= lines.count {
                lines = ArraySlice(Array(lines))
            }
            pendingSeconds = lines.isEmpty ? 0 : max(0, pendingSeconds - item.estimatedSeconds)
            if canRead(item.subtitle) { return item }
        }
        return nil
    }

    private mutating func reserveReplyTime(at time: TimeInterval, baseSpeed: Double,
                                           isReply: (SubtitleLine) -> Bool, isBackground: ((SubtitleLine) -> Bool)?,
                                           startup: (SubtitleLine) -> TimeInterval,
                                           canRead: (SubtitleLine) -> Bool) {
        var required = 0.0
        var replies: [(index: Int, spare: Double)] = []
        var optional: [(index: Int, duration: Double, background: Bool)] = []
        for index in lines.indices {
            let item = lines[index]
            guard canRead(item.subtitle) else { continue }
            let delay = startup(item.subtitle)
            let duration = item.estimatedSeconds / baseSpeed + delay
            if item.subtitle.isObjective {
                required += duration
            } else if isReply(item.subtitle) {
                let spare = Self.dialogueAgeLimit - (time - item.observedAt) - delay - required
                replies.append((index, spare))
                required += duration
            } else {
                optional.append((index, duration, isBackground?(item.subtitle) == true))
            }
        }

        guard let lastReply = replies.last else { return }
        // Prefer recent preceding exchanges while reserving time for every waiting reply.
        var remaining = Double.infinity
        for candidate in optional.reversed() where candidate.index < lastReply.index {
            while let reply = replies.last, reply.index > candidate.index {
                remaining = min(remaining, reply.spare)
                replies.removeLast()
            }
            if !candidate.background && candidate.duration <= remaining {
                remaining -= candidate.duration
            } else {
                pendingSeconds = max(0, pendingSeconds - lines.remove(at: candidate.index).estimatedSeconds)
            }
        }
    }

    mutating func didFinish(_ item: Item) {
        if !item.isReplay { lastCompleted = item.subtitle }
    }

    mutating func clearPending() {
        lines.removeAll()
        pendingSeconds = 0
        requestedReplay = nil
        dialogueAbsentSince = nil
    }
}

struct SubtitlePace {
    // A waiting reply may start this long after its subtitle before the current line speeds up.
    private static let replyLimit: TimeInterval = 1.25
    private(set) var boost = 0.0
    private(set) var replyWaiting = false

    func speed(base: Double) -> Double {
        min(2, base * (1 + boost))
    }

    mutating func advance(remainingSeconds: Double, queue: SubtitleQueue, base: Double, elapsed: Double,
                          at now: TimeInterval = ProcessInfo.processInfo.systemUptime,
                          nextDuration: TimeInterval? = nil,
                          backgroundRole: ((SubtitleLine) -> Bool)? = nil) {
        let target: Double, rise: Double, fall: Double
        if queue.mode == .game {
            // Speed up only as much as the waiting replies need, and settle on that rate.
            let required = queue.requiredRate(at: now, remainingSeconds: remainingSeconds, startingWithin: Self.replyLimit,
                                              nextDuration: nextDuration, backgroundRole: backgroundRole)
            replyWaiting = required != nil
            target = min(0.80, max(0, (required ?? 0) / base - 1))
            rise = 4
            fall = 0.80
        } else {
            replyWaiting = false
            let pending = queue.pendingSeconds
            let secondsAtBase = pending > 0 ? (remainingSeconds + pending) / base : 0
            target = min(0.50, max(0, (secondsAtBase - 1.5) / 9))
            rise = 0.65
            fall = 0.30
        }
        let maxChange = min(0.25, max(0, elapsed)) * (target > boost ? rise : fall)
        boost += min(maxChange, max(-maxChange, target - boost))
    }
}
