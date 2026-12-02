import SwiftUI

struct DialogueImportFile: Identifiable {
    let id = UUID()
    let url: URL
}

struct DialogueImportView: View {
    @ObservedObject var reader: Reader
    let file: DialogueImportFile
    let profileID: UUID
    let onImported: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preview: DialogueTSVPreview?
    @State private var textColumn = 0
    @State private var languageColumn: Int?
    @State private var language = AppLanguage.english
    @State private var idColumn: Int?
    @State private var speakerColumn: Int?
    @State private var categoryColumn: Int?
    @State private var categories = ""
    @State private var source = ""
    @State private var error = ""
    @State private var importing: Task<Void, Never>?
    @State private var stopping = false
    private var ui: AppLanguage { reader.interfaceLanguage }
    private var busy: Bool { importing != nil }

    private var validation: String? {
        guard !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ui.text("Enter a source name.", "Введите имя источника.")
        }
        let columns = [textColumn, languageColumn, idColumn, speakerColumn, categoryColumn].compactMap { $0 }
        if columns.count != Set(columns).count {
            return ui.text("Choose a different column for each field.", "Выберите отдельную колонку для каждого поля.")
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ui.text("Import TSV", "Импорт TSV")).font(.title2.bold())
            Text(file.url.lastPathComponent + " · " + reader.activeGame.name).foregroundStyle(.secondary)
            if let preview {
                VStack(alignment: .leading, spacing: 10) {
                    LabeledContent(ui.text("Source name", "Имя источника")) {
                        TextField(ui.text("Source name", "Имя источника"), text: $source).labelsHidden()
                    }
                    Text(languageColumn == nil
                         ? ui.text("Updates this language in the named source. Import other language columns separately using the same name.",
                                   "Обновится выбранный язык источника. Колонки других языков можно импортировать отдельно под тем же именем.")
                         : ui.text("Replaces all rows from this source. Use the same name when updating the file.",
                                   "Будут заменены все строки этого источника. Для обновления файла используйте то же имя."))
                        .font(.caption).foregroundStyle(.secondary)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 7) {
                        GridRow {
                            Picker(ui.text("Text", "Текст"), selection: $textColumn) {
                                ForEach(preview.headers.indices, id: \.self) { i in Text(column(i, preview)).tag(i) }
                            }
                            optionalColumn(ui.text("Language", "Язык"), selection: $languageColumn, in: preview,
                                           none: ui.text("Whole file", "Весь файл"))
                        }
                        GridRow {
                            optionalColumn(ui.text("Row ID", "ID строки"), selection: $idColumn, in: preview)
                            if languageColumn == nil {
                                Picker(ui.text("File language", "Язык файла"), selection: $language) {
                                    ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                                }
                            }
                        }
                        GridRow {
                            optionalColumn(ui.text("Speaker", "Говорящий"), selection: $speakerColumn, in: preview)
                            optionalColumn(ui.text("Category", "Категория"), selection: $categoryColumn, in: preview)
                        }
                    }
                    if categoryColumn != nil {
                        LabeledContent(ui.text("Include categories", "Включить категории")) {
                            TextField(ui.text("Comma-separated, empty for all", "Через запятую, пусто — все"), text: $categories)
                        }
                    }
                    Text(ui.text("File preview", "Предпросмотр файла")).font(.headline)
                    ScrollView([.horizontal, .vertical]) {
                        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 6) {
                            GridRow {
                                ForEach(preview.headers.indices, id: \.self) { i in
                                    Text(column(i, preview)).font(.caption.bold()).frame(width: 155, alignment: .leading)
                                }
                            }
                            Divider()
                            ForEach(preview.rows.indices, id: \.self) { index in
                                GridRow {
                                    ForEach(preview.headers.indices, id: \.self) { i in
                                        let row = preview.rows[index]
                                        Text(row.indices.contains(i) ? row[i] : "")
                                            .font(.callout).lineLimit(3).textSelection(.enabled)
                                            .frame(width: 155, alignment: .leading)
                                    }
                                }
                            }
                        }.padding(6)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    if let validation { Text(validation).foregroundStyle(.red) }
                }.disabled(busy)
            } else if error.isEmpty { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
            if !error.isEmpty { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            Spacer(minLength: 0)
            HStack {
                if busy { ProgressView().controlSize(.small); Text(ui.text("Importing…", "Идёт импорт…")) }
                Spacer()
                Button(ui.text("Cancel", "Отмена")) {
                    if let importing { stopping = true; importing.cancel() } else { dismiss() }
                }.keyboardShortcut(.cancelAction).disabled(stopping)
                Button(ui.text("Import", "Импортировать")) { importFile() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(preview == nil || validation != nil || busy || reader.activeGame.id != profileID)
            }
        }
        .padding(20).frame(width: 675, height: 465)
        .interactiveDismissDisabled(busy)
        .task { await loadPreview() }
        .onDisappear { importing?.cancel() }
    }

    private func column(_ i: Int, _ preview: DialogueTSVPreview) -> String {
        "\(i + 1) · " + preview.headers[i]
    }

    private func optionalColumn(_ label: String, selection: Binding<Int?>, in preview: DialogueTSVPreview,
                                none: String? = nil) -> some View {
        Picker(label, selection: selection) {
            Text(none ?? ui.text("None", "Нет")).tag(nil as Int?)
            ForEach(preview.headers.indices, id: \.self) { i in Text(column(i, preview)).tag(Optional(i)) }
        }
    }

    private func loadPreview() async {
        let url = file.url
        do {
            let result = try await Task.detached(priority: .userInitiated) { try DialogueTSV.preview(url: url) }.value
            try Task.checkCancellation()
            guard reader.activeGame.id == profileID else { return }
            let mapping = result.mapping
            textColumn = mapping.text
            languageColumn = mapping.language
            language = mapping.fixedLanguage
            idColumn = mapping.rowID
            speakerColumn = mapping.speaker
            categoryColumn = mapping.category
            categories = mapping.allowedCategories.sorted().joined(separator: ", ")
            source = url.lastPathComponent
            preview = result
        } catch {
            if !Task.isCancelled { self.error = dialogueError(error, ui: ui) }
        }
    }

    private func importFile() {
        guard !busy, validation == nil, reader.activeGame.id == profileID else { return }
        let included = Set(categories.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
        let mapping = DialogueTSVMapping(text: textColumn, language: languageColumn, fixedLanguage: language,
                                         rowID: idColumn, speaker: speakerColumn, category: categoryColumn,
                                         allowedCategories: categoryColumn == nil ? [] : included)
        let source = source.trimmingCharacters(in: .whitespacesAndNewlines)
        error = ""
        importing = Task {
            defer { importing = nil; stopping = false }
            do {
                let count = try await reader.importDialogueTSV(url: file.url, source: source, mapping: mapping, profileID: profileID)
                guard reader.activeGame.id == profileID else { return }
                onImported(count)
                dismiss()
            } catch {
                if Task.isCancelled { dismiss() }
                else { self.error = dialogueError(error, ui: ui) }
            }
        }
    }
}
