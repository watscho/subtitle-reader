@main
struct SubtitleReplayTests {
    static func main() {
        var queue = SubtitleQueue()
        precondition(!queue.requestReplay())
        queue.append("Ты где?")
        let first = queue.next()!
        precondition(!queue.requestReplay())
        queue.didFinish(first)
        precondition(queue.lastCompleted == "Ты где?")

        queue.append("У входа.")
        let second = queue.next()!
        queue.append("Садись.")
        queue.append("Поехали.")
        precondition(queue.requestReplay())
        precondition(queue.requestReplay())
        queue.didFinish(second)

        let replay = queue.next()!
        precondition(replay.text == "Ты где?" && replay.isReplay)
        queue.didFinish(replay)
        precondition(queue.lastCompleted == "У входа.")
        precondition(queue.next()?.text == "Садись.")
        precondition(queue.next()?.text == "Поехали.")
        precondition(queue.next() == nil)
        precondition(queue.requestReplay())
        queue.clearPending()
        precondition(queue.next() == nil)
        print("Replay snapshots the last completed subtitle, preserves queue order, and cancels on Stop.")
    }
}
