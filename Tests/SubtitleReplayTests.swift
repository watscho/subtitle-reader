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

        queue.append(SubtitleLine(text: "Ты где?")!)
        queue.didFinish(queue.next()!)
        precondition(queue.requestReplay())
        queue.append(SubtitleLine(text: "Там никого.")!)
        queue.append(SubtitleLine(text: "Keep going.")!)
        let readable = queue.next(where: { $0.language == .english })
        precondition(readable?.subtitle.text == "Keep going." && readable?.isReplay == false)
        precondition(!queue.hasPending && queue.pendingSeconds == 0)
        print("Replay preserves queue order, cancels on Stop, and skips subtitles whose voice was removed.")
    }
}
