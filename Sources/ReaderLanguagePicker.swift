import SwiftUI

struct ReaderLanguagePicker: View {
    @ObservedObject var reader: Reader

    var body: some View {
        let language = reader.interfaceLanguage
        let title = language.text("Interface and character language", "Язык интерфейса и персонажей")
        Picker(title, selection: Binding(get: { reader.interfaceLanguage }, set: reader.setInterfaceLanguage)) {
            ForEach(AppLanguage.allCases, id: \.self) { option in
                Text(option.rawValue.uppercased()).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help(title)
        .accessibilityLabel(title)
        .accessibilityValue(language.title)
        .disabled(reader.isBusy)
    }
}
