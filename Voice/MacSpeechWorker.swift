// Use the same bounded stdout pipe and cancellation path as the model workers.
// The synthesizer writes PCM without playing it through the system output.
import AVFoundation
import Foundation

struct Request: Decodable {
    let id: UUID
    let speaker: String
    let text: String
}

struct Response: Encodable {
    var id: UUID?
    var pcm: Data?
    var sampleRate: Double?
    var finished: Bool?
    var ready: Bool?
}

func send(_ response: Response) {
    do {
        var data = try JSONEncoder().encode(response)
        data.append(0x0A)
        try FileHandle.standardOutput.write(contentsOf: data)
    } catch { exit(1) }
}

let synthesizer = AVSpeechSynthesizer()
send(Response(ready: true))
DispatchQueue.global().async {
    while let line = readLine() {
        guard let request = try? JSONDecoder().decode(Request.self, from: Data(line.utf8)) else { exit(1) }
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async {
            let parts = request.speaker.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let voice = AVSpeechSynthesisVoice(identifier: String(parts[1])) else {
                send(Response(id: request.id, finished: false))
                done.signal()
                return
            }
            let utterance = AVSpeechUtterance(string: request.text)
            utterance.voice = voice
            var pending = Data()
            var rate = 0.0
            var converter: AVAudioConverter?
            var produced = false
            var finished = false
            func finish(_ success: Bool) {
                guard !finished else { return }
                finished = true
                if success && !pending.isEmpty { send(Response(id: request.id, pcm: pending, sampleRate: rate, finished: false)) }
                send(Response(id: request.id, finished: success))
                done.signal()
            }
            synthesizer.write(utterance) { buffer in
                guard !finished else { return }
                guard let input = buffer as? AVAudioPCMBuffer else { finish(false); return }
                guard input.frameLength > 0 else { finish(produced); return }
                if converter == nil {
                    rate = input.format.sampleRate
                    if let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: false) {
                        converter = AVAudioConverter(from: input.format, to: format)
                    }
                }
                guard let converter, converter.inputFormat == input.format,
                      let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: input.frameLength),
                      (try? converter.convert(to: output, from: input)) != nil,
                      let samples = output.int16ChannelData?[0] else { finish(false); return }
                if output.frameLength > 0 {
                    produced = true
                    pending.append(UnsafeRawPointer(samples).assumingMemoryBound(to: UInt8.self), count: Int(output.frameLength) * 2)
                    if pending.count >= 4096 {
                        send(Response(id: request.id, pcm: pending, sampleRate: rate, finished: false))
                        pending.removeAll(keepingCapacity: true)
                    }
                }
            }
        }
        done.wait()
    }
    exit(0)
}
RunLoop.main.run()
