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

    private enum Phase { case download, verify, install }
    private var ui: AppLanguage { reader.interfaceLanguage }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ui.text("Ready-made profiles", "Готовые профили")).font(.title2.bold())
            ForEach(ReadyGameProfile.catalogue) { profile in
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
                        Button(ui.text("Download and install", "Скачать и установить")) { start(profile) }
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
                    Button(ui.text("Cancel", "Отмена")) { operation.cancel() }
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

    private func start(_ profile: ReadyGameProfile) {
        let token = UUID()
        let destination = reader.activeGame.id
        operationID = token
        downloading = profile
        received = 0
        phase = .download
        feedback = nil
        operation = Task {
            defer {
                downloading = nil
                operation = nil
                operationID = nil
            }
            let files = FileManager.default
            let directory = files.temporaryDirectory.appending(path: "ready-profile-" + token.uuidString)
            do {
                try files.createDirectory(at: directory, withIntermediateDirectories: false)
                defer { try? files.removeItem(at: directory) }
                let archive = directory.appending(path: "download.srpack")
                try await ReadyProfileDownload.download(profile, to: archive) { bytes in
                    Task { @MainActor in
                        guard operationID == token, phase == .download else { return }
                        received = max(received, bytes)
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
                try files.removeItem(at: archive)
                phase = .install
                try await reader.importGamePackage(from: package, transfer: document.file, roster: copy.roster,
                                                   destination: destination, readyProfileID: profile.id)
                feedback = ui.text("Installed as a new profile.", "Установлен как новый профиль.")
            } catch {
                if !Task.isCancelled { feedback = dialogueError(error, ui: ui) }
            }
        }
    }
}
