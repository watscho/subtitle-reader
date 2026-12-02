import Foundation

enum GTADialogueArchive {
    static let repository = URL(string: "https://github.com/psviethoa/gta6-text-lang")!
    private static let source = "gta6-text-lang"
    private static let files: [(AppLanguage, String)] = [(.english, "en-US.tsv"), (.russian, "ru-RU.tsv")]
    private static let fileLimit = 256 * 1024 * 1024
    private static let invalid = BilingualText("Choose the GTA VI ZIP or a folder containing en-US.tsv and ru-RU.tsv.",
                                               "Выбери ZIP GTA VI или папку с файлами en-US.tsv и ru-RU.tsv.")
    private static let oversized = BilingualText("The selected GTA VI archive or TSV is too large.",
                                                 "Выбранный архив GTA VI или TSV слишком большой.")
    private static let timing = try! NSRegularExpression(pattern: #"~sl:[^~]+~"#, options: .caseInsensitive)
    private static let decoration = try! NSRegularExpression(
        pattern: #"~(?:t|m|tone|rp|lr|s|b|COLOR_SUBTITLE_FOREIGN_DIALOGUE)~"#, options: .caseInsensitive)
    private static let unknownMarkup = try! NSRegularExpression(pattern: #"~[^~\r\n]+~"#)

    struct Result: Sendable {
        let rows: [AppLanguage: Int]
    }

    static func importPair(from selection: URL, into store: DialogueStore,
                           resolveSpeaker: (String, AppLanguage) throws -> String?) throws -> Result {
        let scoped = selection.startAccessingSecurityScopedResource()
        defer { if scoped { selection.stopAccessingSecurityScopedResource() } }
        let temp = URL.temporaryDirectory.appending(path: "subtitle-reader-gta-" + UUID().uuidString, directoryHint: .isDirectory)
        let manager = FileManager.default
        try manager.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: temp) }
        let folder: URL
        if try selection.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            folder = selection
        } else {
            try extractPair(from: selection.standardizedFileURL, into: temp)
            folder = temp
        }

        let input = try files.map { language, filename in
            let url = folder.appending(path: filename)
            let properties = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard properties?.isRegularFile == true, properties?.isSymbolicLink != true,
                  let size = properties?.fileSize, size > 0 else { throw invalid }
            guard size <= fileLimit else { throw oversized }
            return (language, url)
        }
        let combined = temp.appending(path: "dialogue.tsv")
        try Data("id\tlanguage\ttext\tcategory\n".utf8).write(to: combined)
        let output = try FileHandle(forWritingTo: combined)
        try output.seekToEnd()
        var buffer = Data()
        var names: [AppLanguage: Set<String>] = [:]
        var counts: [AppLanguage: Int] = [:]
        do {
            for (language, url) in input {
                let count = try read(url, onName: { names[language, default: []].insert($0) }) { id, text in
                    let escaped = text.contains("\"") ? "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : text
                    buffer.append(contentsOf: "\(id)\t\(language.rawValue)\t\(escaped)\tdialogue\n".utf8)
                    if buffer.count >= 128 * 1024 {
                        try output.write(contentsOf: buffer)
                        buffer.removeAll(keepingCapacity: true)
                    }
                }
                guard count > 0 else {
                    throw BilingualText("No dialogue was found in \(url.lastPathComponent).",
                                        "В файле \(url.lastPathComponent) не найдено реплик.")
                }
                counts[language] = count
            }
            try output.write(contentsOf: buffer)
            try output.close()
        } catch {
            try? output.close()
            throw error
        }
        // Stage both languages before replacing the existing catalogue in a single transaction.
        let mapping = DialogueTSVMapping(text: 2, language: 1, rowID: 0, category: 3)
        _ = try store.importTSV(url: combined, source: source, mapping: mapping, additionalNames: names,
                                resolveSpeaker: resolveSpeaker)
        return Result(rows: counts)
    }

    private static func extractPair(from archive: URL, into directory: URL) throws {
        guard archive.pathExtension.lowercased() == "zip",
              try archive.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw invalid }
        var listing = Data()
        try unzip(["-Z1", archive.path], limit: 4 * 1024 * 1024) { listing.append($0) }
        guard let lines = String(data: listing, encoding: .utf8) else { throw invalid }
        let members = lines.split(whereSeparator: \.isNewline)
        let prefixes = try files.map { _, filename in
            let matches = members.compactMap { member -> String? in
                let parts = member.split(separator: "/", omittingEmptySubsequences: false)
                guard let name = parts.last, name == filename else { return nil }
                if parts.count == 1 { return "" }
                guard parts.count == 2, let folder = parts.first, folder != ".", folder != "..",
                      !folder.isEmpty, folder.utf8.allSatisfy({
                          (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [45,46,95].contains($0)
                      }) else { return nil }
                return String(folder) + "/"
            }
            guard matches.count == 1, let prefix = matches.first else { throw invalid }
            return prefix
        }
        guard prefixes[0] == prefixes[1] else { throw invalid }
        for (_, filename) in files {
            let out = directory.appending(path: filename)
            try Data().write(to: out)
            let handle = try FileHandle(forWritingTo: out)
            defer { try? handle.close() }
            try unzip(["-p", archive.path, prefixes[0] + filename], limit: fileLimit) { try handle.write(contentsOf: $0) }
        }
    }

    private static func unzip(_ arguments: [String], limit: Int, consume: (Data) throws -> Void) throws {
        try Task.checkCancellation()
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()
        do {
            var size = 0
            while let block = try pipe.fileHandleForReading.read(upToCount: 64 * 1024), !block.isEmpty {
                try Task.checkCancellation()
                size += block.count
                guard size <= limit else { throw oversized }
                try consume(block)
            }
        } catch {
            if process.isRunning { process.terminate() }
            process.waitUntilExit()
            throw error
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw invalid }
    }

    private struct Columns {
        let count: Int
        let id: Int
        let category: Int
        let text: Int
    }

    private static func read(_ url: URL, onName: (String) -> Void,
                             onDialogue: (String, String) throws -> Void) throws -> Int {
        var columns: Columns?
        var count = 0
        try DialogueTSV.read(url) { row, line in
            try Task.checkCancellation()
            guard let header = columns else {
                guard let id = row.firstIndex(of: "id"), let category = row.firstIndex(of: "category"),
                      let text = row.firstIndex(of: "text") else {
                    throw BilingualText("Unexpected columns in \(url.lastPathComponent).",
                                        "Неожиданные колонки в файле \(url.lastPathComponent).")
                }
                columns = Columns(count: row.count, id: id, category: category, text: text)
                return true
            }
            guard row.count == header.count else {
                throw DialogueTSV.error(line, "Column count differs from the header.", "Число колонок отличается от заголовка.")
            }
            switch row[header.category] {
            case "speaker_name":
                if let name = cards(row[header.text]).first, name.count <= 64,
                   name.rangeOfCharacter(from: .controlCharacters) == nil { onName(name) }
            case "dialogue":
                let id = row[header.id]
                guard !id.isEmpty, id.count <= 200, id.rangeOfCharacter(from: .controlCharacters) == nil, !id.contains("\"") else {
                    throw DialogueTSV.error(line, "Invalid source ID.", "Недопустимый ID источника.")
                }
                for (index, text) in cards(row[header.text]).enumerated() {
                    let cardID = index == 0 ? id : id + "#card-" + String(index + 1)
                    try onDialogue(cardID, text)
                    count += 1
                }
            default: break
            }
            return true
        }
        return count
    }

    private static func cards(_ raw: String) -> [String] {
        guard !raw.isEmpty else { return [] }
        let pieces: [String.SubSequence]
        if raw.contains("~") {
            let marked = timing.stringByReplacingMatches(in: raw, range: NSRange(raw.startIndex..., in: raw),
                                                          withTemplate: "\u{1e}")
            let split = marked.split(separator: "\u{1e}", omittingEmptySubsequences: false)
            pieces = split.count > 1 ? Array(split.dropFirst()) : split
        } else { pieces = [raw[...]] }
        return pieces.compactMap { piece in
            var text = String(piece)
            if text.contains("~") {
                text = text.replacingOccurrences(of: "~n~", with: " ")
                text = decoration.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
                if unknownMarkup.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { return nil }
            }
            if text.contains("\\") { text = unescape(text) }
            let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return clean.isEmpty ? nil : clean
        }
    }

    private static func unescape(_ text: String) -> String {
        var output = ""
        var escaped = false
        for character in text {
            if escaped {
                switch character {
                case "n", "t", "r": output.append(" ")
                case "\\": output.append("\\")
                default: output.append("\\"); output.append(character)
                }
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else {
                output.append(character)
            }
        }
        if escaped { output.append("\\") }
        return output
    }
}
