import SwiftUI

struct GameProfileSettingsView: View {
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var remotePlay: Bool
    @State private var rule: SpeakerRule

    init(reader: Reader) {
        self.reader = reader
        _name = State(initialValue: reader.activeGame.name)
        _remotePlay = State(initialValue: reader.activeGame.remotePlay)
        _rule = State(initialValue: reader.activeGame.rule)
    }

    var body: some View {
        let language = reader.interfaceLanguage
        VStack(alignment: .leading, spacing: 16) {
            Text(language.text("Settings", "Настройки")).font(.title2.bold())
            TextField(language.text("Profile name", "Название профиля"), text: $name)
            Toggle(language.text("PS Remote Play OCR", "Улучшать распознавание в PS Remote Play"), isOn: $remotePlay)
                .help(language.text("Experimental. Checks difficult captions again on compressed frames.",
                                    "Экспериментальный режим. Повторно проверяет трудные для чтения субтитры на сжатых кадрах."))
            SpeakerRuleEditor(rule: $rule, language: language)
            HStack {
                Spacer()
                Button(language.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(language.text("Save", "Сохранить")) {
                    reader.renameGame(name)
                    reader.setCaptureOptions(rule: rule, remotePlay: remotePlay)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(GameWorkspace.name(name).isEmpty || !rule.isValid)
            }
        }
        .padding(22)
        .frame(width: 520)
    }
}
