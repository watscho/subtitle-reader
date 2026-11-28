@main
struct SubtitleQueueTests {
    static func main() {
        var queue = SubtitleQueue()
        let short = ["Да.", "Нет.", "Да."]
        for line in short { queue.append(SubtitleLine(text: line)!) }
        let shortSeconds = queue.pendingSeconds
        var pace = SubtitlePace()
        pace.advance(normalSeconds: shortSeconds, base: 1, elapsed: 0.1)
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

        for step in 1...25 {
            pace.advance(normalSeconds: total, base: 1, elapsed: 0.1)
            expectNear(pace.speed(base: 1), 1 + min(0.24, Double(step) * 0.012))
        }
        expectNear(pace.speed(base: 1.75), 2)
        for _ in 0..<25 { pace.advance(normalSeconds: 6, base: 1, elapsed: 0.1) }
        expectNear(pace.speed(base: 1), 1.12)
        pace.advance(normalSeconds: 0, base: 1, elapsed: 0.1)
        expectNear(pace.speed(base: 1), 1.108)
        for _ in 0..<25 { pace.advance(normalSeconds: 0, base: 1, elapsed: 0.1) }
        expectNear(pace.speed(base: 1.12), 1.12)
        for _ in 0..<25 { pace.advance(normalSeconds: 6, base: 1.5, elapsed: 0.1) }
        expectNear(pace.speed(base: 1.5), 1.5 * 1.06)
        print("Duration estimates, FIFO, replay, stop, smooth ramp, speed cap and recovery passed.")
    }

    private static func expectNear(_ actual: Double, _ expected: Double) {
        precondition(abs(actual - expected) < 0.00001)
    }
}
