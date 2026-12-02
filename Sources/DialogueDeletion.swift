import Foundation

enum DialogueHistoryRemoval: Sendable {
    case entries(session: UUID, ids: Set<UUID>)
    case session(UUID)

    var sessionID: UUID {
        switch self {
        case .entries(let session, _), .session(let session): session
        }
    }
}

extension DialogueStore {
    /// The catalogue owns imported rows and links. History still owns the text of its recorded occurrences.
    func removeCatalogue(_ phrase: DialoguePhrase? = nil) throws {
        let db = try DialogueDatabase(file.path)
        let scope = phrase == nil ? "" : " WHERE phrase=?"
        let values = phrase.map { [DialogueSQLValue.integer($0.id)] } ?? []
        try db.transaction {
            if let phrase {
                // SQLite may reuse a deleted row ID after the confirmation dialog opens.
                let found = try db.query("SELECT 1 FROM phrases p WHERE id=? AND language=? AND text=? AND " + Self.catalogueVisible,
                                         values + [.text(phrase.language.rawValue), .text(phrase.text)]) { $0.integer(0) }
                guard !found.isEmpty else {
                    throw BilingualText("The line has changed. Select it again.", "Реплика изменилась. Выбери её заново.")
                }
            }
            let trackFilter = phrase == nil ? "" : "t.language=? AND t.catalogue_text=? AND "
            let trackValues = phrase.map { [DialogueSQLValue.text($0.language.rawValue), .text($0.text)] } ?? []
            try db.run("DELETE FROM cached_tracks AS t WHERE " + trackFilter + """
                NOT EXISTS(SELECT 1 FROM phrases p JOIN events e ON e.phrase=p.id
                           WHERE p.language=t.language AND p.text=t.catalogue_text)
                """, trackValues)
            for table in ["source_rows", "source_manual", "manual", "catalogue_state"] {
                try db.run("DELETE FROM \(table)" + scope, values)
            }
            if phrase == nil { try db.execute("DELETE FROM pending_roster") }
            try db.run("INSERT INTO catalogue_state(phrase,visible) SELECT DISTINCT phrase,0 FROM events" + scope, values)
            let target = phrase == nil ? "" : "id=? AND "
            try db.run("DELETE FROM phrases WHERE " + target + Self.orphanCondition, values)
        }
    }

    /// Removing appearances keeps visible catalogue text, even when the session was its only source.
    @discardableResult
    func removeHistory(_ removal: DialogueHistoryRemoval) throws -> [UUID] {
        let db = try DialogueDatabase(file.path)
        let values: [DialogueSQLValue] = [.text(removal.sessionID.uuidString)]
        return try db.transaction {
            var filter = "session=?"
            if case .entries(_, let ids) = removal {
                guard !ids.isEmpty else { return [] }
                try db.execute("CREATE TEMP TABLE selected_events(id TEXT PRIMARY KEY) WITHOUT ROWID")
                let insert = try db.prepare("INSERT INTO selected_events(id) VALUES(?)")
                for id in ids { try insert.run([.text(id.uuidString)]) }
                filter += " AND id IN (SELECT id FROM selected_events)"
            }
            let deleted = try db.query("SELECT id FROM events WHERE " + filter, values) { UUID(uuidString: $0.string(0)) }
            try db.execute("CREATE TEMP TABLE affected_phrases(phrase INTEGER PRIMARY KEY)")
            try db.run("INSERT INTO affected_phrases SELECT DISTINCT phrase FROM events WHERE " + filter, values)
            try db.execute("INSERT OR IGNORE INTO catalogue_state(phrase,visible) SELECT phrase,1 FROM affected_phrases")
            try db.run("DELETE FROM events WHERE " + filter, values)
            // A history-only line loses its last owner when its final appearance is removed.
            try db.execute("""
                DELETE FROM cached_tracks WHERE (language,catalogue_text) IN (
                    SELECT language,text FROM phrases WHERE id IN (SELECT phrase FROM affected_phrases) AND \(Self.orphanCondition))
                """)
            try db.execute("DELETE FROM phrases WHERE id IN (SELECT phrase FROM affected_phrases) AND " + Self.orphanCondition)
            return deleted.compactMap { $0 }
        }
    }
}
