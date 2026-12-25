import CryptoKit
import Foundation

/// A subtitle file can group its rows by scene: in `story/0567/4f2a90c1` everything before the last slash names the scene.
enum DialogueScene {
    static func name(ofRow id: String) -> String? {
        guard let slash = id.lastIndex(of: "/"), slash != id.startIndex else { return nil }
        return String(id[..<slash])
    }

    /// The route of a recording made for this line in one scene. It shares its leading zeros with the general imported recording.
    static func route(for scene: String) -> String {
        let hash = SHA256.hash(data: Data(scene.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return DialogueCachedTrack.importPrefix + hash
    }
}

/// Finds the current scene from the subtitles that have just been shown. It never looks at the picture.
struct DialogueSceneTracker {
    private static let memory: TimeInterval = 120
    private static let limit = 12
    private static let fade = 0.8
    private var recent: [(time: TimeInterval, text: String, scenes: [String])] = []

    /// Returns the scenes of this line that the preceding lines also belong to, the most likely first.
    mutating func observe(_ text: String, scenes: [String], at time: TimeInterval) -> [String] {
        recent.removeAll { time - $0.time > Self.memory }
        guard !scenes.isEmpty else { return [] }
        var scores = Dictionary(scenes.map { ($0, 0.0) }, uniquingKeysWith: { first, _ in first })
        var weight = 1.0
        for line in recent.reversed() {
            // A repeated line says nothing about which of its own scenes this is.
            if line.text != text {
                // A line from many scenes is weak evidence for each of them.
                for scene in line.scenes where scores[scene] != nil { scores[scene]! += weight / Double(line.scenes.count) }
            }
            weight *= Self.fade
        }
        if recent.last?.text == text { recent.removeLast() }
        recent.append((time, text, scenes))
        if recent.count > Self.limit { recent.removeFirst() }
        return scores.filter { $0.value > 0 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }
}
