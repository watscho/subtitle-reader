import Foundation

extension DialogueStore {
    /// The incoming directory is a validated, disposable copy. Replace only explicitly reviewed lines.
    func mergeProfile(from incoming: URL, characterIDs: [String: String], replacing: [RecordingConflict] = []) throws -> Int {
        let files = FileManager.default
        let audio = file.deletingLastPathComponent().appending(path: "audio")
        let source = try DialogueStore(directory: incoming)
        let db = try DialogueDatabase(file.path)
        try db.run("ATTACH DATABASE ? AS incoming", [.text(source.file.path)])
        var created: [URL] = []
        var retired = Set<String>()
        do {
            let skipped = try db.transaction {
                // Do not let a missing file block recovery of the corresponding incoming line.
                let missing = try db.query("""
                    SELECT DISTINCT l.pcm_key FROM cached_tracks l WHERE EXISTS(
                        SELECT 1 FROM incoming.cached_tracks t WHERE t.language=l.language AND t.catalogue_text=l.catalogue_text)
                    """) { $0.string(0) }.filter { !files.fileExists(atPath: audio.appending(path: $0 + ".pcm").path) }
                for key in missing { try db.run("DELETE FROM cached_tracks WHERE pcm_key=?", [.text(key)]) }
                if !replacing.isEmpty {
                    let current = try Self.recordingConflicts(in: db, audio: audio)
                    let indexed = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
                    let remove = try db.prepare("DELETE FROM cached_tracks WHERE language=? AND catalogue_text=?")
                    for choice in replacing {
                        guard let live = indexed[choice.id], live.local == choice.local,
                              live.incoming.map(\.key) == choice.incoming.map(\.key),
                              live.incoming.map(\.routeKey) == choice.incoming.map(\.routeKey) else {
                            throw BilingualText("Recordings changed. Reopen the file to compare them again.",
                                                "Записи изменились. Открой файл заново и сравни их ещё раз.")
                        }
                        retired.formUnion(live.local.map(\.key))
                        try remove.run([.text(choice.id.language.rawValue), .text(choice.id.text)])
                    }
                }
                try db.execute("CREATE TEMP TABLE cast_ids(old TEXT PRIMARY KEY, local TEXT NOT NULL)")
                let map = try db.prepare("INSERT INTO cast_ids VALUES(?,?)")
                for (old, local) in characterIDs { try map.run([.text(old), .text(local)]) }
                try db.execute("""
                    CREATE TEMP TABLE ids(old INTEGER PRIMARY KEY, local INTEGER NOT NULL);
                    CREATE TEMP TABLE previous(id INTEGER PRIMARY KEY);
                    INSERT INTO previous SELECT id FROM phrases;
                    INSERT OR IGNORE INTO phrases(language,text,norm,typography,head,tail,size)
                        SELECT language,text,norm,typography,head,tail,size FROM incoming.phrases;
                    INSERT INTO ids SELECT i.id,p.id FROM incoming.phrases i
                        JOIN phrases p ON p.language=i.language AND p.text=i.text;
                    INSERT OR IGNORE INTO catalogue_state(phrase,visible)
                        SELECT ids.local,coalesce(s.visible,1) FROM ids
                        LEFT JOIN incoming.catalogue_state s ON s.phrase=ids.old
                        WHERE ids.local NOT IN (SELECT id FROM previous);
                    INSERT OR IGNORE INTO source_rows(source,row_id,language,phrase,speaker,raw_speaker,category)
                        SELECT s.source,s.row_id,s.language,ids.local,c.local,s.raw_speaker,s.category
                        FROM incoming.source_rows s JOIN ids ON ids.old=s.phrase LEFT JOIN cast_ids c ON c.old=s.speaker;
                    INSERT OR IGNORE INTO manual(phrase,speaker)
                        SELECT ids.local,c.local FROM incoming.speaker_links l
                        JOIN ids ON ids.old=l.phrase JOIN cast_ids c ON c.old=l.speaker
                        WHERE l.seen=0 AND NOT EXISTS(
                            SELECT 1 FROM source_rows s WHERE s.phrase=ids.local AND s.speaker=c.local);
                    INSERT OR IGNORE INTO events(id,session,ordinal,time,raw,raw_caption,phrase,speaker,raw_speaker,assigned)
                        SELECT e.id,e.session,e.ordinal,e.time,e.raw,e.raw_caption,ids.local,c.local,e.raw_speaker,e.assigned
                        FROM incoming.events e JOIN ids ON ids.old=e.phrase LEFT JOIN cast_ids c ON c.old=e.speaker;
                    CREATE TEMP TABLE accepted AS SELECT t.* FROM incoming.cached_tracks t
                        WHERE NOT EXISTS(SELECT 1 FROM cached_tracks l
                            WHERE l.language=t.language AND l.catalogue_text=t.catalogue_text);
                    """)
                let skipped = try db.query("SELECT (SELECT count(*) FROM incoming.cached_tracks) - (SELECT count(*) FROM accepted)") {
                    Int($0.integer(0))
                }.first ?? 0
                let keys = try db.query("SELECT DISTINCT pcm_key FROM accepted") { $0.string(0) }
                if !keys.isEmpty { try files.createDirectory(at: audio, withIntermediateDirectories: true) }
                try db.execute("CREATE TEMP TABLE pcm_ids(old TEXT PRIMARY KEY, local TEXT NOT NULL)")
                let mapPCM = try db.prepare("INSERT INTO pcm_ids VALUES(?,?)")
                for key in keys {
                    try Task.checkCancellation()
                    let original = incoming.appending(path: "audio").appending(path: key + ".pcm")
                    var local = key
                    let existing = audio.appending(path: key + ".pcm")
                    if files.fileExists(atPath: existing.path) {
                        if files.contentsEqual(atPath: original.path, andPath: existing.path) {
                            try mapPCM.run([.text(key), .text(key)])
                            continue
                        }
                        local = (UUID().uuidString + UUID().uuidString).replacingOccurrences(of: "-", with: "").lowercased()
                    }
                    let target = audio.appending(path: local + ".pcm")
                    if local == key {
                        try files.copyItem(at: original, to: target)
                    } else {
                        // The PCM header includes the file key. Re-key without resampling the payload.
                        let reader = try DialogueAudioFile.Reader(original)
                        let writer = try DialogueAudioFile.Writer(target)
                        while let packet = try reader.next() { try writer.append(packet.data, rate: packet.rate) }
                        try writer.finish(exclusive: true)
                    }
                    created.append(target)
                    try mapPCM.run([.text(key), .text(local)])
                }
                try db.execute("""
                    UPDATE catalogue_state SET visible=1 WHERE visible=0 AND phrase IN (
                        SELECT p.id FROM accepted t JOIN phrases p ON p.language=t.language AND p.text=t.catalogue_text);
                    INSERT INTO cached_tracks(language,catalogue_text,route_key,pcm_key,spoken_text,speaker,title,backend,
                                              previous_dialogue,compact_pauses,tuning,original_speaker)
                    SELECT t.language,t.catalogue_text,t.route_key,k.local,t.spoken_text,t.speaker,t.title,t.backend,
                           t.previous_dialogue,t.compact_pauses,
                           CASE WHEN c.local IS NULL THEN json_remove(t.tuning,'$.characterID')
                                ELSE json_set(t.tuning,'$.characterID',c.local) END,t.original_speaker
                    FROM accepted t JOIN pcm_ids k ON k.old=t.pcm_key
                    LEFT JOIN cast_ids c ON c.old=json_extract(t.tuning,'$.characterID');
                    """)
                return skipped
            }
            // A failed transaction still needs the old files. Retire unshared takes only after commit.
            for key in retired where (try? isTrackKeyReferenced(key)) == false {
                try? files.removeItem(at: audio.appending(path: key + ".pcm"))
            }
            return skipped
        } catch {
            for url in created { try? files.removeItem(at: url) }
            throw error
        }
    }
}
