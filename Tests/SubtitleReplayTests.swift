@main
struct SubtitleReplayTests {
    static func main() {
        var queue = SubtitleQueue()
        precondition(!queue.requestReplay())
        queue.append(SubtitleLine(text: "Ты где?")!)
        let first = queue.next()!
        precondition(!queue.requestReplay())
        queue.didFinish(first)
        precondition(queue.lastCompleted?.text == "Ты где?")

        queue.append(SubtitleLine(text: "At the entrance.")!)
        let second = queue.next()!
        queue.append(SubtitleLine(text: "Садись.")!)
        queue.append(SubtitleLine(text: "Let’s go.")!)
        precondition(queue.requestReplay())
        precondition(queue.requestReplay())
        queue.didFinish(second)

        let replay = queue.next()!
        precondition(replay.subtitle.text == "Ты где?" && replay.subtitle.language == .russian && replay.isReplay)
        queue.didFinish(replay)
        precondition(queue.lastCompleted?.text == "At the entrance." && queue.lastCompleted?.language == .english)
        precondition(queue.next()?.subtitle.text == "Садись.")
        precondition(queue.next()?.subtitle.text == "Let’s go.")
        precondition(queue.next() == nil)
        precondition(queue.requestReplay())
        queue.clearPending()
        precondition(queue.next() == nil)
        print("Replay snapshots the last completed subtitle, preserves queue order, and cancels on Stop.")
    }
}
