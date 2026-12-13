import Foundation

/// Feed confirmed OCR events to the game queue at their measured completion times.
/// Use a test app bundle containing the production Python worker and two installed RU VoiceDesign voices.
@main
@MainActor
struct RemotePlayAudioReplay {
    struct Frame: Decodable {
        struct Event: Decodable { let name: String; let text: String }
        let t: Double
        let fps: Double?
        let ready: Double
        let match: String
        let objective: String?
        let events: [Event]
    }

    static func main() async throws {
        let voice = SubtitleVoice()
        let settings = VoiceSettings(volume: 0)
        let speakers: [SubtitleSpeaker] = [.qwenDesignRussian, .qwenDesignMaleRussian]
        guard speakers.allSatisfy(voice.availableSpeakers.contains) else {
            throw BilingualText("Install both Russian VoiceDesign voices first.", "Установи русские голоса VoiceDesign.")
        }
        for speaker in speakers {
            let error: BilingualText? = await withCheckedContinuation { done in
                voice.speak("Всё готово.", speaker: speaker, settings: settings, speed: 1.25, compactPauses: true) {
                    done.resume(returning: $0)
                }
            }
            if let error { throw error }
        }
        for path in CommandLine.arguments.dropFirst() {
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            let frames = try data.split(separator: 10).map { try JSONDecoder().decode(Frame.self, from: $0) }
            try await replay(frames, source: URL(fileURLWithPath: path).lastPathComponent,
                             voice: voice, speakers: speakers, settings: settings)
        }
        voice.stop()
    }

    private static func replay(_ frames: [Frame], source: String, voice: SubtitleVoice,
                               speakers: [SubtitleSpeaker], settings: VoiceSettings) async throws {
        var queue = SubtitleQueue(mode: .game)
        var cast = CharacterLibrary()
        var scene = SubtitleScene()
        var failure: BilingualText?
        let clock = ProcessInfo.processInfo
        let start = clock.systemUptime
        let fps = frames.first?.fps ?? 5
        var i = 0
        while i < frames.count || queue.hasPending || voice.isSpeaking {
            if let failure { throw failure }
            let now = clock.systemUptime
            while i < frames.count, now >= start + frames[i].ready {
                let frame = frames[i]
                let at = start + frame.t
                queue.observeDialogue(!frame.match.isEmpty && frame.match != frame.objective, at: at,
                                      backgroundRole: cast.isBackgroundRole)
                for event in frame.events {
                    guard var line = SubtitleLine(text: event.text, isObjective: frame.objective == event.text) else { continue }
                    line.speakerLabel = event.name.isEmpty ? nil : event.name
                    cast.discover(line)
                    queue.append(scene.observe(line, at: at), at: now, observedAt: at)
                }
                i += 1
            }
            if !voice.isSpeaking, let item = queue.next(at: now, baseSpeed: 1.25, backgroundRole: cast.isBackgroundRole),
               let speaker = cast.voice(for: item.subtitle, available: speakers, fallback: speakers[0]) {
                let text = item.subtitle.text.replacingOccurrences(of: "\n", with: " ")
                voice.speak(text, speaker: speaker, settings: settings, speed: 1.25,
                            previousDialogue: item.subtitle.previousDialogue, compactPauses: true,
                            background: cast.isBackgroundRole(item.subtitle), onFirstBuffer: { received, scheduled in
                    let record: [String: Any] = ["source": source, "fps": fps, "frame": item.observedAt - start,
                                                 "enqueued": item.enqueuedAt - start, "requested": now - start,
                                                 "pcm": received - start, "scheduled": scheduled - start,
                                                 "name": item.subtitle.speakerLabel ?? "", "text": text]
                    if let data = try? JSONSerialization.data(withJSONObject: record) {
                        print(String(decoding: data, as: UTF8.self))
                        fflush(stdout)
                    }
                }) { error in failure = error; queue.didFinish(item) }
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        if let failure { throw failure }
    }
}
