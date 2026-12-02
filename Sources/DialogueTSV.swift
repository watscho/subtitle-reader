import Foundation
import CryptoKit
import SQLite3

struct DialogueTSVMapping: Sendable {
    var text: Int
    var language: Int? = nil
    var fixedLanguage: AppLanguage = .english
    var rowID: Int? = nil
    var speaker: Int? = nil
    var category: Int? = nil
    var allowedCategories: Set<String> = []
}

struct DialogueTSVPreview: Sendable {
    let headers: [String]
    let rows: [[String]]
    let mapping: DialogueTSVMapping
}

enum DialogueTSV {
    static func preview(url: URL) throws -> DialogueTSVPreview {
        var sample: [[String]] = []
        try read(url) { row,_ in
            sample.append(row)
            return sample.count < 9
        }
        guard let headers = sample.first else { throw emptyFile }
        let rows = Array(sample.dropFirst())
        let keys = headers.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        func column(_ names: [String]) -> Int? { names.lazy.compactMap { keys.firstIndex(of: $0) }.first }
        let text = column(["text","subtitle","dialogue","line","translation","value","текст","реплика","субтитр","en","ru"]) ?? 0
        let lang = column(["language","lang","locale","язык"])
        let category = column(["category","type","kind","category_guess","категория","тип"])
        var categories = Set<String>()
        if let category {
            for row in rows where row.indices.contains(category) {
                let value = row[category].trimmingCharacters(in: .whitespacesAndNewlines)
                let canonical = value.lowercased()
                if canonical.hasPrefix("dialog") || canonical.hasPrefix("диалог") { categories.insert(value) }
            }
        }
        let fixed: AppLanguage = ["ru","russian","русский"].contains(keys[text]) ? .russian : .english
        return DialogueTSVPreview(headers: headers, rows: rows,
                                  mapping: DialogueTSVMapping(text: text, language: lang, fixedLanguage: fixed,
                                                              rowID: column(["id","row_id","string_id","key","hash","ид"]),
                                                              speaker: column(["speaker","character","name","говорящий","персонаж"]),
                                                              category: category, allowedCategories: categories))
    }

    static let emptyFile = BilingualText("No TSV header was found.", "В TSV отсутствует строка заголовков.")
    static func error(_ line: Int, _ en: String, _ ru: String) -> BilingualText {
        BilingualText("TSV row \(line): \(en)", "Строка TSV \(line): \(ru)")
    }

    /// UTF-8 TSV with a header, quoted fields, doubled quotes, CRLF and embedded tabs/newlines.
    /// Returning false stops before the next record, so preview never reads the entire file.
    static func read(_ url: URL, row body: ([String],Int) throws -> Bool) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var record = 1, bytes = 0
        var fields: [String] = [], field: [UInt8] = []
        var quoted = false, closedQuote = false, skipLF = false, firstBlock = true

        func finishField() throws {
            guard fields.count < 4096 else { throw error(record,"Too many columns.","Слишком много колонок.") }
            guard let string = String(bytes: field, encoding: .utf8) else {
                throw error(record,"Invalid UTF-8.","Недопустимая последовательность UTF-8.")
            }
            fields.append(string)
            field.removeAll(keepingCapacity: true)
            closedQuote = false
        }
        func finishRecord() throws -> Bool {
            try finishField()
            let blank = fields.count == 1 && fields[0].isEmpty
            let more = blank ? true : try body(fields,record)
            record += 1
            fields.removeAll(keepingCapacity: true)
            bytes = 0
            return more
        }
        while let block = try handle.read(upToCount: 65536), !block.isEmpty {
            let start = firstBlock && block.starts(with: [0xef,0xbb,0xbf]) ? 3 : 0
            firstBlock = false
            for byte in block.dropFirst(start) {
                if skipLF { skipLF = false; if byte == 10 { continue } }
                bytes += 1
                guard byte != 0, bytes <= 4 * 1024 * 1024 else {
                    throw error(record,"Invalid or oversized row.","Недопустимая или слишком длинная строка.")
                }
                if quoted {
                    if byte == 34 { quoted = false; closedQuote = true } else { field.append(byte) }
                } else if byte == 34 && (closedQuote || field.isEmpty) {
                    if closedQuote { field.append(34) }
                    closedQuote = false
                    quoted = true
                } else if byte == 9 {
                    try finishField()
                } else if byte == 10 || byte == 13 {
                    if try !finishRecord() { return }
                    skipLF = byte == 13
                } else {
                    guard !closedQuote else { throw error(record,"Unexpected text after a quote.","Лишний текст после кавычки.") }
                    field.append(byte)
                }
            }
        }
        guard !quoted else { throw error(record,"Unclosed quoted field.","Поле с незакрытой кавычкой.") }
        if bytes > 0 { _ = try finishRecord() }
    }

    static func language(_ raw: String) -> AppLanguage? {
        let key = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch key.split(whereSeparator: { $0 == "-" || $0 == "_" }).first {
        case "en","eng","english","английский": return .english
        case "ru","rus","russian","русский": return .russian
        default: return nil
        }
    }
}

extension DialogueStore {
    /// Stage privately before taking a live write transaction. Readers continue using an independent
    /// WAL snapshot throughout the final replacement. On any failure the old source remains intact.
    @discardableResult
    func importTSV(url: URL, source: String, mapping: DialogueTSVMapping,
                   additionalNames: [AppLanguage: Set<String>] = [:],
                   resolveSpeaker: (String,AppLanguage) throws -> String? = { _,_ in nil }) throws -> Int {
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { throw BilingualText("Enter a source name.", "Укажите название источника.") }
        guard !Self.isSpeakerOverlay(source) else {
            throw BilingualText("Choose another source name.", "Выберите другое название источника.")
        }
        let db = try DialogueDatabase(file.path)
        try db.execute("""
            PRAGMA temp_store=FILE;
            CREATE TEMP TABLE stage(
              row_id TEXT NOT NULL,language TEXT NOT NULL,text TEXT NOT NULL,norm TEXT NOT NULL,typography TEXT NOT NULL,
              head TEXT NOT NULL,tail TEXT NOT NULL,size INTEGER NOT NULL,speaker TEXT,raw_speaker TEXT,category TEXT,
              PRIMARY KEY(row_id,language)
            ) WITHOUT ROWID;
            CREATE TEMP TABLE fingerprints(hash TEXT PRIMARY KEY, repeats INTEGER NOT NULL) WITHOUT ROWID;
            """)
        let insert = try db.prepare("INSERT INTO stage VALUES(?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(row_id,language) DO NOTHING")
        let previous = try db.prepare("SELECT text,raw_speaker,category FROM stage WHERE row_id=? AND language=?")
        let fingerprint = try db.prepare("""
            INSERT INTO fingerprints VALUES(?,1) ON CONFLICT(hash) DO UPDATE SET repeats=repeats+1 RETURNING repeats
            """)
        let categories = Set(mapping.allowedCategories.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
        var columns: Int?, count = 0
        var speakers: [AppLanguage:[String:String]] = [:]
        var unresolved: [AppLanguage:Set<String>] = [:]
        func speakerID(_ label: String?, _ language: AppLanguage) throws -> String? {
            guard let label else { return nil }
            if let cached = speakers[language]?[label] { return cached }
            if unresolved[language]?.contains(label) == true { return nil }
            if let id = try resolveSpeaker(label,language), !id.isEmpty {
                guard try Self.characterLanguage(id) == language else { throw Self.wrongLanguage }
                speakers[language,default: [:]][label] = id
                return id
            }
            unresolved[language,default: []].insert(label)
            return nil
        }
        try db.transaction(write: false) {
            try DialogueTSV.read(url) { row,line in
                try Task.checkCancellation()
                if columns == nil {
                    let mapped = [mapping.text,mapping.language,mapping.rowID,mapping.speaker,mapping.category].compactMap { $0 }
                    guard mapped.allSatisfy(row.indices.contains), Set(mapped).count == mapped.count,
                          mapping.category != nil || categories.isEmpty else {
                        throw BilingualText("Choose a distinct column for each mapped field.", "Выберите отдельную колонку для каждого поля.")
                    }
                    columns = row.count
                    return true
                }
                guard row.count == columns else {
                    throw DialogueTSV.error(line,"Column count differs from the header.","Число колонок отличается от заголовка.")
                }
                func value(_ index: Int?) -> String? {
                    guard let index else { return nil }
                    let field = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
                    return field.isEmpty ? nil : field
                }
                let category = value(mapping.category)
                if !categories.isEmpty && !categories.contains(category?.lowercased() ?? "") { return true }
                guard let text = value(mapping.text) else { return true }
                let language: AppLanguage
                if let index = mapping.language {
                    guard let parsed = DialogueTSV.language(row[index]) else {
                        throw DialogueTSV.error(line,"Missing or unsupported language.","Неизвестный или пустой язык.")
                    }
                    language = parsed
                } else { language = mapping.fixedLanguage }
                let rowID: String
                if mapping.rowID != nil {
                    guard let id = value(mapping.rowID) else { throw DialogueTSV.error(line,"Empty source ID.","Пустой ID источника.") }
                    rowID = id
                } else {
                    // Independent of file order. Repeated identical rows keep separate source identities.
                    let data = Data(row.map { "\($0.utf8.count):\($0)" }.joined().utf8)
                    let hash = Data(SHA256.hash(data: data)).base64EncodedString()
                    try fingerprint.bind([.text(hash)])
                    guard try fingerprint.next() else { throw db.error() }
                    let serial = fingerprint.integer(0)
                    _ = try fingerprint.next()
                    rowID = hash + "-" + String(serial)
                }
                let label = value(mapping.speaker)
                let speaker = try speakerID(label,language)
                try insert.run([.text(rowID)] + Self.phraseValues(text,language) + [.optional(speaker), .optional(label), .optional(category)])
                if sqlite3_changes(db.db) == 1 { count += 1 }
                else {
                    try previous.bind([.text(rowID),.text(language.rawValue)])
                    guard try previous.next(), previous.string(0) == text, previous.optional(1) == label, previous.optional(2) == category else {
                        throw DialogueTSV.error(line,"Conflicting rows for the same ID and language.","Различающиеся строки с одинаковыми ID и языком.")
                    }
                    _ = try previous.next()
                }
                return true
            }
        }
        guard columns != nil else { throw DialogueTSV.emptyFile }
        guard count > 0 else {
            throw BilingualText("No subtitle rows matched these columns and categories.", "Нет реплик с выбранными колонками и категориями.")
        }
        for (language, names) in additionalNames {
            for name in names { _ = try speakerID(name, language) }
        }
        return try db.transaction {
            try Task.checkCancellation()
            try db.execute("""
                INSERT OR IGNORE INTO phrases(language,text,norm,typography,head,tail,size)
                SELECT language,text,norm,typography,head,tail,size FROM stage
                """)
            // A wide bilingual TSV is loaded once per text column. Updating one fixed language
            // leaves the other translation of the same source ID in place.
            let scope = mapping.language == nil ? "source=? AND language=?" : "source=?"
            var scopeValues: [DialogueSQLValue] = [.text(source)]
            if mapping.language == nil { scopeValues.append(.text(mapping.fixedLanguage.rawValue)) }
            try db.run("DELETE FROM source_rows WHERE " + scope, scopeValues)
            try db.run("""
                INSERT INTO source_rows(source,row_id,language,phrase,speaker,raw_speaker,category)
                SELECT ?,s.row_id,s.language,p.id,coalesce(r.target,s.speaker),s.raw_speaker,s.category
                FROM stage s JOIN phrases p ON p.language=s.language AND p.text=s.text
                LEFT JOIN character_redirects r ON r.source=s.speaker
                """, [.text(source)])
            try db.run("DELETE FROM catalogue_state WHERE visible=0 AND EXISTS (SELECT 1 FROM source_rows WHERE phrase=catalogue_state.phrase AND " + scope + ")",
                       scopeValues)
            try db.run("DELETE FROM pending_roster WHERE " + scope, scopeValues)
            let batch = UUID().uuidString
            try db.run("""
                INSERT INTO pending_roster(source,raw_speaker,language,speaker,batch)
                SELECT DISTINCT ?,s.raw_speaker,s.language,coalesce(r.target,s.speaker),?
                FROM stage s LEFT JOIN character_redirects r ON r.source=s.speaker WHERE s.speaker IS NOT NULL
                """, [.text(source), .text(batch)])
            if !additionalNames.isEmpty {
                let pending = try db.prepare("""
                    INSERT OR IGNORE INTO pending_roster(source,raw_speaker,language,speaker,batch)
                    VALUES(?,?,?,coalesce((SELECT target FROM character_redirects WHERE source=?),?),?)
                    """)
                for (language, names) in additionalNames {
                    for name in names {
                        guard let id = speakers[language]?[name] else { continue }
                        try pending.run([.text(source), .text(name), .text(language.rawValue), .text(id), .text(id), .text(batch)])
                    }
                }
            }
            try db.run("""
                UPDATE source_manual AS m SET phrase=s.phrase FROM source_rows AS s
                WHERE m.source=? AND s.source=m.source AND s.row_id=m.row_id AND s.language=m.language
                """, [.text(source)])
            try Self.removeOutdatedSpeakerOverlays(in: db)
            try db.execute("DELETE FROM phrases WHERE " + Self.orphanCondition)
            try Task.checkCancellation()
            return count
        }
    }
}
