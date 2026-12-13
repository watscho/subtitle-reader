import Foundation
@testable import ReaderCore

/// Replay archived Vision observations through the current gate and Reader. Emits history as scorer-compatible JSONL.
@main
struct DialogueReplay {
    struct Frame: Decodable {
        let t: Double
        let fps: Double?
        let match: String
        let confidence: Float
        let objective: String
        let ms: Double
        let ready: Double?
    }

    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        guard args.count == 4 else {
            throw BilingualText("Usage: dialogue-replay observations.jsonl dictionary.tsv result.jsonl", "Нужны наблюдения, словарь и выходной файл.")
        }
        let fm = FileManager.default
        let suite = "DialogueReplay-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        let root = fm.temporaryDirectory.appendingPathComponent(suite)
        defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
        let reader = Reader(defaults: defaults, warmVoices: false, libraryRoot: root)
        let gameID = reader.activeGame.id
        let store = try reader.dialogueStore(for: gameID)
        let tsv = URL(fileURLWithPath: args[2])
        let mapping = DialogueTSVMapping(text: 0, fixedLanguage: .russian)
        _ = try await reader.importDialogueTSV(url: tsv, source: "Replay", mapping: mapping, profileID: gameID)
        let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
        let frames = try data.split(separator: 10).map { try JSONDecoder().decode(Frame.self, from: Data($0)) }
        var gate = SubtitleGate(characterAliases: reader.characters.speakerAliases())
        var seenAt: [UUID: Int] = [:]
        for (index, observation) in frames.enumerated() {
            let frame = gate.readFrame(observation.match, confidence: observation.confidence,
                                       highlightedObjective: observation.objective.isEmpty ? nil : observation.objective,
                                       detectSpeakers: true, remotePlay: true)
            for line in frame.subtitles where !line.isObjective {
                if let id = line.occurrenceID, seenAt[id] == nil { seenAt[id] = index }
                if let label = line.detectedSpeakerLabel {
                    let id = try reader.ensureDialogueCharacter(named: label, language: line.language, profileID: gameID)
                    if reader.characters.games[reader.activeGame.rosterKey]?[id]?.playback != .muted {
                        reader.setCharacterPlayback(.muted, id: id)
                    }
                }
            }
            reader.receive(frame, at: observation.t)
        }
        reader.stop(prepareForNextStart: false)
        reader.dialogueFiles.writes.sync {}
        let byFrame = try Dictionary(grouping: store.history(limit: 1000)) { seenAt[$0.id]! }
        var output = Data()
        for (index, observation) in frames.enumerated() {
            let events = (byFrame[index] ?? []).sorted { $0.order < $1.order }.map { event in
                let owner = event.characterID.flatMap { reader.characters.games[reader.activeGame.rosterKey]?[$0]?.label }
                return ["text": event.finalText, "raw": event.rawText, "name": owner ?? "",
                 "owner": event.characterID ?? ""]
            }
            let row: [String: Any] = ["t": observation.t, "fps": observation.fps ?? 5, "ms": observation.ms,
                                      "ready": observation.ready ?? observation.t + observation.ms / 1000,
                                      "events": events, "match": observation.match,
                                      "objective": observation.objective]
            output.append(try JSONSerialization.data(withJSONObject: row))
            output.append(10)
        }
        try output.write(to: URL(fileURLWithPath: args[3]), options: .atomic)
    }
}
