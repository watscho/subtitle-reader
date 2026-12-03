import AppKit

/// Writes retain the originating store, including when capture has already switched games.
final class ProfileDialogueFiles: @unchecked Sendable {
    let root: URL
    let writes = DispatchQueue(label: "local.subtitlesreader.dialogue-history", qos: .userInitiated)
    @MainActor private var current: (id: UUID, store: DialogueStore)?
    private var terminationObserver: NSObjectProtocol?
    // Accessed on writes, so an OCR continuation cannot recreate a just-deleted entry.
    private var removedOccurrences = Set<UUID>()

    func acceptsOccurrence(_ id: UUID) -> Bool {
        dispatchPrecondition(condition: .onQueue(writes))
        return !removedOccurrences.contains(id)
    }

    func beginCapture() {
        writes.async { self.removedOccurrences.removeAll() }
    }

    func perform<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            writes.async { done.resume(with: Result { try operation() }) }
        }
    }

    @MainActor func removeHistory(_ removal: DialogueHistoryRemoval, from store: DialogueStore, duringCapture: Bool) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            writes.async {
                done.resume(with: Result {
                    let ids = try store.removeHistory(removal)
                    if duringCapture { self.removedOccurrences.formUnion(ids) }
                })
            }
        }
    }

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

    @MainActor func trashLibrary(for id: UUID) throws {
        let url = directory(for: id)
        // Finish writes queued by the last capture before moving its directory.
        try writes.sync {
            do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
                // A profile may never have opened its dialogue library.
                if FileManager.default.fileExists(atPath: url.path) { throw error }
            }
        }
        if current?.id == id { current = nil }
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
