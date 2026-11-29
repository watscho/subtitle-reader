import Foundation

struct PiperVoiceStore {
    struct Voice: Codable, Sendable {
        let id: UUID
        let name: String
        let language: AppLanguage

        var identifier: String { id.uuidString.lowercased() }
        var speaker: SubtitleSpeaker {
            SubtitleSpeaker(rawValue: identifier, title: name, language: language, backend: .piper)
        }
    }

    struct Source: Sendable {
        let model: URL
        let config: URL
        let voice: Voice
    }

    let runtime: URL
    var python: URL { runtime.appendingPathComponent("venv/bin/python") }
    var isRuntimeInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: python.path)
            && FileManager.default.fileExists(atPath: runtime.appendingPathComponent("runtime-ready").path)
    }
    private var library: URL { runtime.appendingPathComponent("voices") }

    var speakers: [SubtitleSpeaker] {
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: library, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        ) else { return [] }
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("voice.json")),
                  let voice = try? JSONDecoder().decode(Voice.self, from: data),
                  folder.lastPathComponent == voice.identifier,
                  FileManager.default.fileExists(atPath: folder.appendingPathComponent("model.onnx").path),
                  FileManager.default.fileExists(atPath: folder.appendingPathComponent("model.onnx.json").path)
            else { return nil }
            return voice.speaker
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func source(for model: URL, language: AppLanguage) throws -> Source {
        guard model.pathExtension.lowercased() == "onnx",
              (try? model.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            throw BilingualText("Choose a Piper .onnx voice model.", "Выбери модель голоса Piper в формате .onnx.")
        }
        let config = model.appendingPathExtension("json")
        guard FileManager.default.isReadableFile(atPath: config.path) else {
            throw BilingualText("Place the matching .onnx.json file next to the model and try again.",
                                "Положи файл .onnx.json с тем же именем рядом с моделью и попробуй ещё раз.")
        }
        guard let data = try? Data(contentsOf: config),
              let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let audio = document["audio"] as? [String: Any],
              let sampleRate = audio["sample_rate"] as? Int, (8_000...96_000).contains(sampleRate) else {
            throw BilingualText("The Piper voice configuration is invalid.", "Файл настроек голоса Piper повреждён или несовместим.")
        }
        let locale = (document["language"] as? [String: Any])?["code"] as? String
            ?? (document["espeak"] as? [String: Any])?["voice"] as? String
        if let code = locale?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first,
           code != language.rawValue {
            throw BilingualText("This model's language does not match the voice menu.",
                                "Язык модели не совпадает с языком выбранного списка голосов.")
        }
        let name = model.deletingPathExtension().lastPathComponent
        return Source(model: model, config: config, voice: Voice(id: UUID(), name: name, language: language))
    }

    @MainActor
    func add(_ source: Source, worker: URL) async throws {
        let staged = library.appendingPathComponent("." + source.voice.identifier)
        defer { try? FileManager.default.removeItem(at: staged) }
        try await Task.detached {
            let files = FileManager.default
            try files.createDirectory(at: staged, withIntermediateDirectories: true)
            try files.copyItem(at: source.model, to: staged.appendingPathComponent("model.onnx"))
            try files.copyItem(at: source.config, to: staged.appendingPathComponent("model.onnx.json"))
            try JSONEncoder().encode(source.voice).write(to: staged.appendingPathComponent("voice.json"))
        }.value
        let status = try await VoicePackInstaller.run(python, arguments: [
            "-I", "-B", worker.path, staged.path, "check-piper", source.voice.language.rawValue
        ])
        guard status == 0 else {
            throw BilingualText("Piper couldn't play this model. Check that the .onnx and .onnx.json files match.",
                                "Piper не смог озвучить эту модель. Проверь, что файлы .onnx и .onnx.json от одного голоса.")
        }
        try FileManager.default.moveItem(at: staged, to: library.appendingPathComponent(source.voice.identifier))
    }
}
