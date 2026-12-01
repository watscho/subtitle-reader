@main
struct SubtitleReplayTests {
    static func main() {
        var scene = SubtitleScene()
        let warning = SubtitleLine(text: "Нас заметили!")!
        let direction = SubtitleLine(text: "К машине.")!
        precondition(scene.observe(warning, at: 1).previousDialogue == nil)
        let followup = scene.observe(direction, at: 2)
        precondition(followup.previousDialogue == warning.text)
        precondition(scene.observe(direction, at: 3).previousDialogue == direction.text)
        precondition(scene.observe(direction, at: 8).previousDialogue == nil)
        _ = scene.observe(SubtitleLine(text: "Доберитесь до базы", isObjective: true)!, at: 9)
        precondition(scene.observe(direction, at: 10).previousDialogue == nil)
        _ = scene.observe(SubtitleLine(text: "Let's go.")!, at: 11)
        precondition(scene.observe(direction, at: 12).previousDialogue == nil)
        var replayScene = SubtitleQueue()
        replayScene.append(followup, at: 2)
        replayScene.didFinish(replayScene.next(at: 3)!)
        precondition(replayScene.requestReplay())
        precondition(replayScene.next(at: 30)?.subtitle.previousDialogue == warning.text)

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
