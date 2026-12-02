import AppKit

/// Writes retain the originating store, including when capture has already switched games.
final class ProfileDialogueFiles {
    let root: URL
    let writes = DispatchQueue(label: "local.subtitlesreader.dialogue-history", qos: .userInitiated)
    private var current: (id: UUID, store: DialogueStore)?
    private var terminationObserver: NSObjectProtocol?

    init(root: URL) {
        self.root = root
        let writes = self.writes
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { _ in writes.sync {} }
    }

    deinit {
        if let terminationObserver { NotificationCenter.default.removeObserver(terminationObserver) }
    }

    func directory(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func audio(for id: UUID) -> URL {
        directory(for: id).appendingPathComponent("audio", isDirectory: true)
    }

    @MainActor func store(for id: UUID) throws -> DialogueStore {
        if let current, current.id == id { return current.store }
        let store = try DialogueStore(directory: directory(for: id))
        current = (id, store)
        return store
    }
}

extension SubtitleLine {
    /// Keep a continuation's spoken boundary if a full-caption correction changes its spelling.
    func speechAfterCorrection(_ corrected: String) -> String {
        guard let precedingRow, let fullDialogue else { return corrected }
        let words = corrected.split(whereSeparator: \.isWhitespace)
        let prefix = precedingRow.split(whereSeparator: \.isWhitespace)
        guard !prefix.isEmpty, words.count > prefix.count else { return text }
        let previous = words.prefix(prefix.count).joined(separator: " ")
        if CharacterDialogue.key(previous) == CharacterDialogue.key(prefix.joined(separator: " "))
            || words.count == fullDialogue.split(whereSeparator: \.isWhitespace).count {
            return String(corrected[words[prefix.count].startIndex...])
        }
        // A changed word boundary could repeat an already spoken word.
        return text
    }
}
