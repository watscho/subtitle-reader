import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct GTADialogueSourceView: View {
    @ObservedObject var reader: Reader
    let profileID: UUID
    @State private var importTask: Task<Void, Never>?
    @State private var importing = false
    @State private var cancelling = false
    @State private var message: BilingualText?
    @State private var error: String?

    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Link(ui.text("GTA VI subtitles on GitHub", "Субтитры GTA VI на GitHub"), destination: GTADialogueArchive.repository)
                Spacer()
                if importing {
                    ProgressView().controlSize(.small)
                    Text(ui.text("Importing both languages…", "Импортируются оба языка…")).foregroundStyle(.secondary)
                    Button(ui.text("Cancel import", "Отменить импорт")) {
                        cancelling = true
                        importTask?.cancel()
                    }
                    .disabled(cancelling)
                } else {
                    Button(ui.text("Import Russian and English…", "Импорт русского и английского…")) { selectArchive() }
                        .disabled(importTask != nil)
                }
            }
            Text(ui.text("Choose Code → Download ZIP on GitHub, then open the ZIP or extracted folder here.",
                         "На GitHub выбери Code → Download ZIP, затем открой здесь ZIP или распакованную папку."))
                .font(.caption).foregroundStyle(.secondary)
            if let message {
                Text(message.localized(in: ui)).font(.callout).foregroundStyle(.secondary)
            }
            if let error {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
        }
        .onDisappear { importTask?.cancel() }
    }

    private func selectArchive() {
        guard importTask == nil, reader.activeGame.id == profileID else { return }
        message = nil
        error = nil
        importTask = Task {
            defer { importTask = nil; importing = false; cancelling = false }
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.zip]
            panel.canChooseDirectories = true
            panel.prompt = ui.text("Import", "Импортировать")
            panel.message = ui.text("Choose the GTA VI ZIP or the folder with en-US.tsv and ru-RU.tsv.",
                                    "Выбери ZIP GTA VI или папку с en-US.tsv и ru-RU.tsv.")
            guard await panel.begin() == .OK, let url = panel.url, reader.activeGame.id == profileID,
                  !Task.isCancelled else { return }
            importing = true
            do {
                let result = try await reader.importGTADialogue(at: url, profileID: profileID)
                let english = (result.rows[.english] ?? 0).formatted()
                let russian = (result.rows[.russian] ?? 0).formatted()
                message = BilingualText("Imported lines • English \(english) · Russian \(russian)",
                                        "Импортированы реплики • русский \(russian) · английский \(english)")
            } catch is CancellationError {
                message = BilingualText("Import cancelled.", "Импорт отменён.")
            } catch {
                self.error = dialogueError(error, ui: ui)
            }
        }
    }
}
