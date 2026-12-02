@main
struct SubtitleQueueTests {
    static func main() {
        checkPriorityReplies()
        var timed = SubtitleQueue(mode: .game)
        timed.append(SubtitleLine(text: "Джеки — это кто?")!, at: 51.8, observedAt: 51.6)
        let measured = timed.next(at: 52.0)!
        precondition(measured.observedAt == 51.6 && measured.enqueuedAt == 51.8)

        var queue = SubtitleQueue()
        let short = ["Да.", "Нет.", "Да."]
        for line in short { queue.append(SubtitleLine(text: line)!) }
        let shortSeconds = queue.pendingSeconds
        var pace = SubtitlePace()
        pace.advance(remainingSeconds: 0, queue: queue, base: 1, elapsed: 0.1)
        expectNear(pace.speed(base: 1), 1)
        for line in short { precondition(queue.next()?.subtitle.text == line) }
        expectNear(queue.pendingSeconds, 0)

        let long = Array(repeating: "Подожди здесь, пока я позвоню и узнаю, когда мы сможем уехать.", count: 3)
        for line in long { queue.append(SubtitleLine(text: line)!) }
        precondition(queue.pendingSeconds > shortSeconds && queue.pendingSeconds > 10)
        let total = queue.pendingSeconds
        let first = queue.next()!
        expectNear(queue.pendingSeconds, total - first.estimatedSeconds)
        queue.didFinish(first)
        precondition(queue.requestReplay())
        precondition(queue.next()?.isReplay == true)
        expectNear(queue.pendingSeconds, total - first.estimatedSeconds)
        queue.clearPending()
        precondition(!queue.hasPending && queue.pendingSeconds == 0)

        queue.append(SubtitleLine(text: "Да.")!)
        // Ordinary overlap should be audibly faster within half a second.
        for _ in 0..<5 { pace.advance(remainingSeconds: 3.5, queue: queue, base: 1, elapsed: 0.1) }
        precondition((1.22...1.45).contains(pace.speed(base: 1)))
        for _ in 0..<10 { pace.advance(remainingSeconds: 10, queue: queue, base: 1, elapsed: 0.1) }
        precondition((1.45...1.55).contains(pace.speed(base: 1)))
        expectNear(pace.speed(base: 1.75), 2)
        queue.clearPending()
        let peak = pace.speed(base: 1)
        pace.advance(remainingSeconds: 8, queue: queue, base: 1, elapsed: 0.1)
        precondition(pace.speed(base: 1) < peak && pace.speed(base: 1) > 1.35)
        for _ in 0..<30 { pace.advance(remainingSeconds: 8, queue: queue, base: 1, elapsed: 0.1) }
        expectNear(pace.speed(base: 1.12), 1.12)
        print("Duration estimates, FIFO, replay, stop, smooth ramp, speed cap and recovery passed.")
    }

    private static func checkPriorityReplies() {
        let earlier = SubtitleLine(text: "Первые друзья совершенно точно пока ещё ожидают ответа.")!
        let objective = SubtitleLine(text: "Открой дверь.", isObjective: true)!
        let recent = SubtitleLine(text: "Поздно.")!
        let reply = SubtitleLine(text: "Расслабься!")!
        let preferred: (SubtitleLine) -> Bool = { $0 == reply }
        func queued(_ mode: ReadingMode) -> SubtitleQueue {
            var queue = SubtitleQueue(mode: mode)
            queue.append(earlier, at: 0)
            queue.append(objective, at: 0.1)
            queue.append(recent, at: 0.4)
            queue.append(reply, at: 1.8)
            return queue
        }
        var busy = queued(.game)
        for expected in [objective, recent, reply] {
            precondition(busy.next(at: 2, baseSpeed: 1.25, priorityReply: preferred)?.subtitle == expected)
        }
        precondition(!busy.hasPending && busy.pendingSeconds == 0)
        var movie = queued(.movie)
        precondition(movie.next(at: 2, priorityReply: preferred)?.subtitle == earlier)
        var disabled = queued(.game)
        precondition(disabled.next(at: 2)?.subtitle == earlier)
        var modest = SubtitleQueue(mode: .game)
        modest.append(recent, at: 0.1)
        modest.append(reply, at: 0.2)
        precondition(modest.next(at: 0.5, priorityReply: preferred)?.subtitle == recent)
        var older = SubtitleQueue(mode: .game)
        older.append(reply, at: 0)
        for second in 1...4 { older.append(recent, at: Double(second)) }
        var expired = older
        precondition(older.next(at: 4.1, priorityReply: preferred)?.subtitle == reply)
        precondition(expired.next(at: 7, priorityReply: preferred)?.subtitle == recent)
    }

    private static func expectNear(_ actual: Double, _ expected: Double) {
        precondition(abs(actual - expected) < 0.00001)
    }
}
