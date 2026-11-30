import ScreenCaptureKit
import SwiftUI

struct WindowPicker: View {
    let language: AppLanguage
    let onSelect: (SCWindow) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var windows: [SCWindow] = []
    @State private var selectedID: CGWindowID?
    @State private var isLoading = true
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(language.text("Choose a window", "Выбери окно")).font(.headline)
            Group {
                if isLoading {
                    ProgressView()
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                } else if windows.isEmpty {
                    Text(language.text("Open the video or game window and try again.",
                                       "Открой окно с видео или игрой и попробуй снова."))
                        .foregroundStyle(.secondary)
                } else {
                    List(selection: $selectedID) {
                        ForEach(windows, id: \.windowID) { window in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(window.owningApplication?.applicationName ?? "")
                                Text(window.title.flatMap { $0.isEmpty ? nil : $0 }
                                     ?? language.text("Untitled window", "Окно без названия"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 2)
                            .tag(window.windowID)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack {
                Spacer()
                Button(language.text("Cancel", "Отмена")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(language.text("Choose", "Выбрать")) {
                    guard let window = windows.first(where: { $0.windowID == selectedID }) else { return }
                    dismiss()
                    onSelect(window)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedID == nil)
            }
        }
        .padding(20)
        .frame(width: 420, height: 350)
        .task {
            do {
                windows = try await CaptureSource.availableWindows()
            } catch {
                self.error = (error as? BilingualText)?.localized(in: language) ?? error.localizedDescription
            }
            isLoading = false
        }
    }
}
