import SwiftUI

struct ReadyProfilesView: View {
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    @State private var operation: Task<Void, Never>?
    @State private var downloading: ReadyGameProfile?
    @State private var received: Int64 = 0
    @State private var phase = Phase.download
    @State private var feedback: String?
    @State private var operationID: UUID?
    @State private var discardOnStop = false

    private enum Phase { case download, verify, install }
    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ui.text("Ready-made profiles", "Готовые профили")).font(.title2.bold())
            ForEach(ReadyGameProfile.catalogue) { profile in
                let archive = ReadyProfileDownload.archive(for: profile, in: reader.dialogueFiles.root)
                let partial = operation == nil ? ReadyProfileDownload.savedBytes(at: archive) : 0
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(profile.title.localized(in: ui)).font(.headline)
                        let count = profile.recordings.formatted(.number.locale(ui.locale))
                        Text(ui.text("Recordings", "Записей") + " · " + count + " · " + size(profile.bytes))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let installed = reader.gameProfiles.first(where: { $0.readyProfileID == profile.id }) {
                        Button(ui.text("Open", "Открыть")) {
                            reader.selectGame(installed.id)
                            dismiss()
                        }
                    } else {
                        VStack(alignment: .trailing, spacing: 6) {
                            Button(partial > 0 ? ui.text("Resume", "Продолжить") :
                                        ui.text("Download and install", "Скачать и установить")) { start(profile) }
                            if partial > 0 {
                                Text(size(partial) + " / " + size(profile.bytes)).foregroundStyle(.secondary)
                                Button(ui.text("Cancel download", "Отменить загрузку")) { discard(archive) }
                                    .buttonStyle(.link)
                            }
                        }
                    }
                }
                .disabled(operation != nil || reader.isPickingSource)
            }
            if let downloading {
                switch phase {
                case .download:
                    ProgressView(value: Double(received), total: Double(downloading.bytes)) {
                        Text(ui.text("Downloading profile…", "Скачиваю профиль…"))
                    } currentValueLabel: {
                        Text(size(received) + " / " + size(downloading.bytes))
                    }
                case .verify:
                    ProgressView(ui.text("Checking profile…", "Проверяю профиль…"))
                case .install:
                    ProgressView(ui.text("Installing profile…", "Устанавливаю профиль…"))
                }
            }
            if let feedback { Text(feedback).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                if let operation {
                    Button(ui.text("Cancel download", "Отменить загрузку")) {
                        discardOnStop = true
                        operation.cancel()
                    }
                    Button(ui.text("Pause", "Пауза")) { operation.cancel() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(ui.text("Close", "Закрыть")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(24)
        .frame(width: 530)
        .interactiveDismissDisabled(operation != nil)
        .onDisappear { operation?.cancel() }
    }

    private func size(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(ui.locale))
    }

    private func discard(_ archive: URL) {
        do {
            try ReadyProfileDownload.discard(at: archive)
            feedback = ui.text("Download canceled.", "Загрузка отменена.")
        } catch {
            feedback = dialogueError(error, ui: ui)
        }
    }

    private func start(_ profile: ReadyGameProfile) {
        let token = UUID()
        let destination = reader.activeGame.id
        let archive = ReadyProfileDownload.archive(for: profile, in: reader.dialogueFiles.root)
        operationID = token
        downloading = profile
        received = ReadyProfileDownload.savedBytes(at: archive)
        phase = .download
        feedback = nil
        discardOnStop = false
        ReadyProfileDownload.discardOutdated(in: reader.dialogueFiles.root)
        operation = Task {
            defer {
                if discardOnStop { discard(archive) }
                downloading = nil
                operation = nil
                operationID = nil
            }
            do {
                try await ReadyProfileDownload.download(profile, to: archive) { bytes in
                    Task { @MainActor in
                        guard operationID == token, phase == .download else { return }
                        received = bytes
                    }
                }
                phase = .verify
                let inspection = Task.detached(priority: .utility) { try ImportDocument(url: archive, destination: destination) }
                let document = try await withTaskCancellationHandler { try await inspection.value } onCancel: { inspection.cancel() }
                try Task.checkCancellation()
                guard let package = document.packageURL, case .fullProfile(let copy) = document.file,
                      document.counts?.recordings == profile.recordings else {
                    throw BilingualText("This file does not contain the expected profile.",
                                        "В файле нет ожидаемого профиля.")
                }
                phase = .install
                try await reader.importGamePackage(from: package, transfer: document.file, roster: copy.roster,
                                                   destination: destination, readyProfileID: profile.id)
                try? ReadyProfileDownload.discard(at: archive)
                feedback = ui.text("Installed as a new profile.", "Установлен как новый профиль.")
            } catch {
                feedback = Task.isCancelled
                    ? ui.text("Download paused.", "Загрузка приостановлена.")
                    : dialogueError(error, ui: ui)
            }
        }
    }
}
