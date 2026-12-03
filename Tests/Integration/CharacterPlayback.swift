import Foundation
@testable import ReaderCore

private final class RecordedDefaults: UserDefaults {
    var workspaceWrites = 0

    override func set(_ value: Any?, forKey key: String) {
        if key == GameWorkspace.key { workspaceWrites += 1 }
        super.set(value, forKey: key)
    }
}

@main
struct CharacterPlaybackCheck {
    @MainActor static func main() {
        let suite = "BulkCharacterPlayback-" + UUID().uuidString
        let defaults = RecordedDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let reader = Reader(defaults: defaults, warmVoices: false)
        let jason = CharacterDialogue.parse("Джейсон: Пора!")!
        let lucia = CharacterDialogue.parse("Лусия: Беги!")!
        let jasonID = reader.characters.entry(for: jason)!.id
        let luciaID = reader.characters.entry(for: lucia)!.id
        reader.setCharacterDefault(.eugene, language: .russian, gender: .male)
        reader.assignCharacterVoice(.aidar, id: jasonID)
        reader.assignCharacterVoice(.xenia, id: luciaID)
        let ids: Set = [jasonID, luciaID]
        for mode: GameCharacter.Playback in [.foreground, .background, .muted, .automatic] {
            let before = defaults.workspaceWrites
            reader.setCharacterPlayback(mode, ids: ids)
            reader.setCharacterPlayback(mode, ids: ids)
            reader.setCharacterPlayback(mode, ids: [])
            precondition(defaults.workspaceWrites == before + 1)

            let restored = GameWorkspace.load(from: defaults).characters
            let stored: GameCharacter.Playback? = mode == .automatic ? nil : mode
            precondition(restored.entry(for: jason)?.playback == stored)
            precondition(restored.entry(for: lucia)?.playback == stored)
            precondition(restored.entry(for: jason)?.voiceID == SubtitleSpeaker.aidar.rawValue)
            precondition(restored.entry(for: lucia)?.voiceID == SubtitleSpeaker.xenia.rawValue)
            precondition(restored.defaultVoiceID(.male, language: .russian) == SubtitleSpeaker.eugene.rawValue)
        }
        reader.setCharacterStatus(.pending, ids: ids)
        let before = defaults.workspaceWrites
        reader.assignCharacterVoice(.aidar, ids: ids)
        reader.assignCharacterVoice(.aidar, ids: ids)
        precondition(defaults.workspaceWrites == before + 1)
        for id in ids {
            let entry = GameWorkspace.load(from: defaults).characters.games[reader.activeGame.rosterKey]?[id]
            precondition(entry?.voiceID == SubtitleSpeaker.aidar.rawValue && entry?.status == .approved)
        }
        reader.setCharacterStatus(.blocked, ids: ids)
        reader.setCharacterStatus(.blocked, ids: ids)
        reader.assignCharacterVoice(nil, ids: ids)
        precondition(defaults.workspaceWrites == before + 2)
        for id in ids {
            let entry = GameWorkspace.load(from: defaults).characters.games[reader.activeGame.rosterKey]?[id]
            precondition(entry?.voiceID == SubtitleSpeaker.aidar.rawValue && entry?.status == .blocked)
        }
        print("PASS Reader bulk playback and profile persistence")
    }
}
