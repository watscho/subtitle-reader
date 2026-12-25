import Foundation

@main
struct SubtitleQueueTests {
    static func main() {
        checkGameDialogueDeadline()
        checkPriorityReplies()
        checkBacklogAndPace()
        checkShortReplies()
        checkSustainedExchange()
        checkRecentPlayback()
        var timed = SubtitleQueue(mode: .game)
        timed.append(SubtitleLine(text: "Джеки — это кто?")!, at: 51.8, observedAt: 51.6)
        let measured = timed.next(at: 52.0)!
        precondition(measured.observedAt == 51.6 && measured.enqueuedAt == 51.8)
        var label = SubtitleLine(text: "Мы уже туда едем.")!
        label.occurrenceID = UUID()
        label.speakerLabel = "Лусил"
        timed.append(label, at: 53.5, observedAt: 53.4)
        label.speakerLabel = "Лусия"
        label.detectedSpeakerLabel = "Лусия"
        timed.correctQueuedSpeaker(with: label)
        let corrected = timed.next(at: 54)!
        precondition(corrected.subtitle == label && corrected.observedAt == 53.4 && corrected.enqueuedAt == 53.5)
        precondition(!timed.hasPending)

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

    private static func checkShortReplies() {
        let now = 100.0
        let line = SubtitleLine(text: "Go!")!
        var game = SubtitleQueue(mode: .game)
        var pace = SubtitlePace()
        game.append(line, at: now)
        precondition(game.nextForPreparation?.subtitle == line)
        // A prepared recording replaces the estimate for the first waiting line.
        var pair = game
        pair.append(line, at: now)
        expectNear(pair.requiredRate(at: now, remainingSeconds: 0.7, startingWithin: 1.25, nextDuration: 1.8)!, 2.5 / 1.25)
        precondition(game.requiredRate(at: now, remainingSeconds: 2, startingWithin: 1.25, backgroundRole: { _ in true }) == nil)
        // A reply that will start in time leaves the current line alone.
        pace.advance(remainingSeconds: 1.2, queue: game, base: 1, elapsed: 0.1, at: now)
        expectNear(pace.speed(base: 1), 1)
        precondition(pace.replyWaiting)
        // Otherwise the line settles on the rate that the reply needs instead of jumping to the limit.
        var heard = 0.0
        for tick in 0..<200 where heard < 2 {
            let time = now + Double(tick) * 0.05
            pace.advance(remainingSeconds: 2 - heard, queue: game, base: 1.12, elapsed: 0.05, at: time)
            heard += 0.05 * pace.speed(base: 1.12)
            precondition(pace.speed(base: 1.12) < 1.75, "One waiting reply does not need the limit")
            precondition(heard < 2 || time - now < 1.35, "The reply starts late")
        }
        precondition(pace.speed(base: 1.12) > 1.5)
        var late = SubtitlePace()
        for tick in 0..<5 { late.advance(remainingSeconds: 2, queue: game, base: 1.12, elapsed: 0.05, at: now + 2 + Double(tick) * 0.05) }
        expectNear(late.speed(base: 1.12), 2)
        expectNear(late.speed(base: 1.5), 2)
        game.clearPending()
        game.append(line, at: now - 1.8)
        pace = SubtitlePace()
        pace.advance(remainingSeconds: 0.4, queue: game, base: 1, elapsed: 0.1, at: now, backgroundRole: { _ in true })
        expectNear(pace.speed(base: 1), 1)
        pace.advance(remainingSeconds: 0.4, queue: game, base: 1, elapsed: 0.1, at: now)
        precondition(pace.speed(base: 1) > 1, "A late reply should not lose priority because its text is short")
        // An objective waits without a deadline.
        var objective = SubtitleQueue(mode: .game)
        objective.append(SubtitleLine(text: "Доберитесь до причала.", isObjective: true)!, at: now - 5)
        var calm = SubtitlePace()
        calm.advance(remainingSeconds: 6, queue: objective, base: 1, elapsed: 0.1, at: now)
        expectNear(calm.speed(base: 1), 1)
    }

    private static func checkSustainedExchange() {
        // Junction at the default rate. Use measured Silero lengths, a 40 ms
        // warm start and 120 ms for the player to finish each scheduled take.
        let arrivals = [0.0, 0.55, 1.1, 1.65, 2.2, 2.75, 3.3, 4.0]
        let text = ["Смотри, мост закрывают!", "Направо!", "Здесь тупик!", "Вижу другой выезд.",
                    "Где именно?", "За синим автобусом!", "Вижу, держись!", "Проехали. Теперь прямо."]
        let duration = [1.95, 0.8875, 1.15, 1.5125, 1.05, 1.6, 1.3375, 2.1125]
        var queue = SubtitleQueue(mode: .game), pace = SubtitlePace()
        var offered = 0, started = 0
        var remaining = 0.0, ready = 0.0, drained = 0.0
        for tick in 0..<1000 {
            let now = Double(tick) / 100
            while offered < arrivals.count && now >= arrivals[offered] {
                queue.append(SubtitleLine(text: text[offered])!, at: arrivals[offered])
                offered += 1
            }
            if remaining <= 0, now >= drained, let item = queue.next(at: now) {
                precondition(item.subtitle.text == text[started], "A cast line expired during the burst")
                ready = now + (started == 0 ? 0.15 : 0.04)
                remaining = duration[started]
                started += 1
            }
            if tick >= 65, tick % 10 == 5 {
                pace.advance(remainingSeconds: max(0, remaining), queue: queue, base: 1.12, elapsed: 0.1, at: now)
            }
            let speed = pace.speed(base: 1.12)
            precondition(speed <= 2)
            if remaining > 0, now >= ready {
                remaining -= speed / 100
                if remaining <= 0 { drained = now + 0.12 }
            }
        }
        precondition(started == text.count, "The last reply missed its deadline")
    }

    private static func checkRecentPlayback() {
        var recent = RecentPlaybackIDs()
        let ids = (0..<250).map { _ in UUID() }
        for id in ids { recent.insert(id) }
        precondition(recent.count == RecentPlaybackIDs.capacity)
        precondition(ids.suffix(RecentPlaybackIDs.capacity).allSatisfy(recent.contains))
        precondition(!recent.contains(ids[0]))
    }

    private static func checkBacklogAndPace() {
        var movie = SubtitleQueue(mode: .movie)
        for i in 0..<5000 { movie.append(SubtitleLine(text: "Next ferry number \(i).")!, at: 0) }
        for i in 0..<5000 {
            precondition(movie.next(at: 20)?.subtitle.text == "Next ferry number \(i).")
        }
        precondition(movie.count == 0 && movie.pendingSeconds == 0)

        let line = SubtitleLine(text: "The ferry is almost here.")!
        var game = SubtitleQueue(mode: .game)
        game.append(line, at: 0)
        var pace = SubtitlePace()
        pace.advance(remainingSeconds: 2, queue: game, base: 1, elapsed: 0.1, backgroundRole: { _ in true })
        expectNear(pace.speed(base: 1), 1)
        precondition(!pace.replyWaiting)
        for _ in 0..<4 { pace.advance(remainingSeconds: 2, queue: game, base: 1, elapsed: 0.1) }
        precondition(pace.replyWaiting)
        var clearing = pace
        clearing.advance(remainingSeconds: 2, queue: SubtitleQueue(mode: .game), base: 1, elapsed: 0.05)
        precondition(clearing.boost > 0 && !clearing.replyWaiting)
        expectNear(pace.speed(base: 1), 1.80)
        expectNear(pace.speed(base: 1.5), 2)
        let background = SubtitleLine(text: "Over here!")!
        game.append(background, at: 0)
        for _ in 0..<4 {
            pace.advance(remainingSeconds: 2, queue: game, base: 1.12, elapsed: 0.1, at: 1,
                         backgroundRole: { $0 == background })
        }
        expectNear(pace.speed(base: 1.12), 2)
        for _ in 0..<4 { pace.advance(remainingSeconds: 2, queue: game, base: 1.12, elapsed: 0.1, at: 1) }
        expectNear(pace.speed(base: 1.12), 2)
        expectNear(pace.speed(base: 1.5), 2)
        game.clearPending()
        for _ in 0..<27 { pace.advance(remainingSeconds: 2, queue: game, base: 1, elapsed: 0.1) }
        expectNear(pace.speed(base: 1), 1)

        // Exercise both priority removal and silence expiry with a nonzero slice index.
        let reply = SubtitleLine(text: "Go.")!
        let short = SubtitleLine(text: "Yes.")!
        for cue in [line, short, reply] { game.append(cue, at: 1) }
        precondition(game.next(at: 1)?.subtitle == line)
        var cached = game
        precondition(cached.next(at: 3, priorityReply: { $0 == reply }, startup: { _ in 0.01 })?.subtitle == short)
        precondition(game.next(at: 3, priorityReply: { $0 == reply }, startup: { _ in 0.5 })?.subtitle == reply)
        game.append(short, at: 4)
        game.append(line, at: 4)
        game.append(reply, at: 4)
        _ = game.next(at: 4)
        game.observeDialogue(false, at: 4)
        game.expireSilentDialogue(at: 6)
        precondition(game.count == 1 && game.next(at: 6)?.subtitle == reply)
    }

    private static func checkGameDialogueDeadline() {
        let playing = SubtitleLine(text: "Продолжай, я тебя слушаю.")!
        let stale = SubtitleLine(text: "Да, ты замечательный малый. Молодец. Герой.")!
        let fresh = SubtitleLine(text: "Идём.")!
        let objective = SubtitleLine(text: "Следуйте за Эйбом.", isObjective: true)!
        func queued(_ mode: ReadingMode) -> SubtitleQueue {
            var queue = SubtitleQueue(mode: mode)
            queue.append(playing, at: 0)
            let current = queue.next(at: 0)!
            queue.append(stale, at: 0.2)
            queue.append(objective, at: 1)
            queue.append(fresh, at: 4.8)
            queue.didFinish(current)
            return queue
        }
        var game = queued(.game)
        var monitored = game
        precondition(monitored.dialogueDeadline == 3.2)
        precondition(monitored.discardExpiredDialogue(at: 3.19) == 0)
        precondition(monitored.discardExpiredDialogue(at: 3.2) == 1)
        precondition(monitored.dialogueDeadline == 7.8 && monitored.count == 2)
        expectNear(monitored.pendingSeconds,
                   SubtitleQueue.Item(subtitle: objective, isReplay: false, at: 1).estimatedSeconds +
                   SubtitleQueue.Item(subtitle: fresh, isReplay: false, at: 4.8).estimatedSeconds)
        precondition(game.requestReplay())
        precondition(game.next(at: 5.3)?.isReplay == true)
        precondition(game.next(at: 5.3)?.subtitle == objective,
                     "Do not start game dialogue after it has spent five seconds waiting")
        precondition(game.next(at: 5.3)?.subtitle == fresh)
        precondition(!game.hasPending && game.pendingSeconds == 0)
        var movie = queued(.movie)
        for expected in [stale, objective, fresh] {
            precondition(movie.next(at: 5.3)?.subtitle == expected)
        }
        var delayedCapture = SubtitleQueue(mode: .game)
        delayedCapture.append(fresh, at: 5, observedAt: 4.9)
        delayedCapture.append(stale, at: 5.1, observedAt: 2)
        precondition(delayedCapture.dialogueDeadline == 5)
        precondition(delayedCapture.discardExpiredDialogue(at: 5.2) == 1)
        precondition(delayedCapture.next(at: 5.2)?.subtitle == fresh && !delayedCapture.hasPending)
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
        precondition(older.next(at: 4.1, priorityReply: preferred)?.subtitle == recent)
        precondition(expired.next(at: 7, priorityReply: preferred) == nil)

        let chatter = SubtitleLine(text: "Осторожно, тележка!")!
        let firstReply = SubtitleLine(text: "Я уже здесь. Помаши мне рукой.")!
        let secondReply = SubtitleLine(text: "Вижу тебя!")!
        var exchange = SubtitleQueue(mode: .game)
        exchange.append(chatter, at: 3.4)
        exchange.append(firstReply, at: 3.6)
        exchange.append(secondReply, at: 3.9)
        let cast: (SubtitleLine) -> Bool = { $0 == firstReply || $0 == secondReply }
        precondition(exchange.next(at: 4.8, priorityReply: cast)?.subtitle == firstReply,
                     "Reserve time for both waiting replies before starting chatter")
        precondition(exchange.next(at: 6.8, priorityReply: cast)?.subtitle == secondReply)

        var mixed = SubtitleQueue(mode: .game)
        mixed.append(chatter, at: 1.0)
        mixed.append(firstReply, at: 1.5)
        precondition(mixed.next(at: 1.7, backgroundRole: { $0 == chatter }, priorityReply: cast)?.subtitle == firstReply,
                     "A waiting foreground reply takes precedence over background speech")
    }

    private static func expectNear(_ actual: Double, _ expected: Double) {
        precondition(abs(actual - expected) < 0.00001)
    }
}
