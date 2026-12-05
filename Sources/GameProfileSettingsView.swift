import SwiftUI

struct GameProfileSettingsView: View {
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    private let profileID: UUID
    private let savedName: String
    @State private var confirmingDelete = false
    @State private var deleteError: String?
    @State private var name: String
    @State private var remotePlay: Bool
    @State private var libraryOnly: Bool
    @State private var rule: SpeakerRule

    init(reader: Reader) {
        self.reader = reader
        profileID = reader.activeGame.id
        savedName = reader.activeGame.name
        _name = State(initialValue: reader.activeGame.name)
        _remotePlay = State(initialValue: reader.activeGame.remotePlay)
        _libraryOnly = State(initialValue: reader.activeGame.libraryOnly == true)
        _rule = State(initialValue: reader.activeGame.rule)
    }

    var body: some View {
        let language = reader.interfaceLanguage
        VStack(alignment: .leading, spacing: 16) {
            Text(language.text("Settings", "Настройки")).font(.title2.bold())
            TextField(language.text("Profile name", "Название профиля"), text: $name)
            Toggle(language.text("Library recordings only", "Только записи из библиотеки"), isOn: $libraryOnly)
                .help(language.text("During capture, play saved recordings and skip subtitles without audio.",
                                    "При захвате воспроизводятся сохранённые записи. Субтитры без записи пропускаются."))
            Toggle(language.text("PS Remote Play OCR", "Улучшать распознавание в PS Remote Play"), isOn: $remotePlay)
                .help(language.text("Experimental. Checks difficult captions again on compressed frames.",
                                    "Экспериментальный режим. Повторно проверяет трудные для чтения субтитры на сжатых кадрах."))
            SpeakerRuleEditor(rule: $rule, language: language)
            if let deleteError {
                Text(deleteError).foregroundStyle(.red).font(.callout)
            }
            HStack {
                Button(language.text("Delete profile…", "Удалить профиль…"), role: .destructive) {
                    confirmingDelete = true
                }
                .disabled(reader.gameProfiles.count < 2)
                .help(reader.gameProfiles.count < 2
                      ? language.text("Create another profile before deleting this one.", "Чтобы удалить этот профиль, сначала создай другой.")
                      : language.text("Delete the current profile", "Удалить текущий профиль"))
                Spacer()
                Button(language.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(language.text("Save", "Сохранить")) {
                    reader.renameGame(name)
                    reader.setLibraryOnly(libraryOnly)
                    reader.setCaptureOptions(rule: rule, remotePlay: remotePlay)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(GameWorkspace.name(name).isEmpty || !rule.isValid)
            }
        }
        .alert(language.text("Delete profile “\(savedName)”?", "Удалить профиль «\(savedName)»?"), isPresented: $confirmingDelete) {
            Button(language.text("Cancel", "Отмена"), role: .cancel) {}
            Button(language.text("Delete profile", "Удалить профиль"), role: .destructive) {
                do { try reader.deleteGame(profileID); dismiss() }
                catch { deleteError = dialogueError(error, ui: language) }
            }
        } message: {
            Text(language.text("Its settings and characters will be removed. Its dialogue library, history and recordings will move to the Trash. Other profiles and installed voices will stay.",
                               "Настройки и персонажи этого профиля будут удалены. Его библиотека реплик, история и записи переместятся в Корзину. Остальные профили и установленные голоса сохранятся."))
        }
        .padding(22)
        .frame(width: 520)
    }
}
