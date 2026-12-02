import SwiftUI

struct ReaderAboutView: View {
    let language: AppLanguage

    var body: some View {
        let bundle = Bundle.main
        let minimum = bundle.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String ?? "15.0"
        VStack(alignment: .leading, spacing: 12) {
            Text("Subtitle Reader").font(.title.bold())
            if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
               let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                Text(language.text("Version \(version) (\(build))", "Версия \(version) (\(build))"))
                    .foregroundStyle(.secondary)
            }
            Divider()
            Text(language.text("Minimum system requirements", "Минимальные системные требования")).font(.headline)
            Text(language.text("Mac with Apple silicon (arm64), macOS \(minimum) or later.",
                               "Mac с чипом Apple (arm64) и macOS \(minimum) или новее."))
            Text(language.text("Allow Screen Recording to read subtitles. Install at least one voice for the subtitle language. Voice setup needs internet access. Reading works offline.",
                               "Разреши запись экрана для чтения субтитров. Установи хотя бы один голос для языка субтитров. Интернет нужен для установки голоса. Читалка работает офлайн."))
            Text(language.text("The app uses about 10 MB. With Silero and its runtime, allow about 1 GB after installation, plus temporary space during setup. Other packs and cached audio use additional space.",
                               "Приложение занимает около 10 МБ. Вместе с Silero и средой выполнения оно занимает около 1 ГБ. Во время установки нужно дополнительное временное место. Другие голоса и аудиокэш занимают место отдельно."))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(22)
        .frame(width: 430, alignment: .leading)
        .textSelection(.enabled)
    }
}
