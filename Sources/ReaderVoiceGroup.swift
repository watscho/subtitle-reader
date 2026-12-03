import SwiftUI

struct VoiceGroup<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        GroupBox(title) {
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8, content: rows)
                .padding(6)
        }
    }
}

struct ReaderVoiceGroup: View {
    @ObservedObject var reader: Reader

    var body: some View {
        let language = reader.interfaceLanguage
        VoiceGroup(title: language.text("Subtitle voices", "Голоса субтитров")) {
            voiceRow(.russian, language: language)
            voiceRow(.english, language: language)
        }
    }

    private func voiceRow(_ voiceLanguage: AppLanguage, language: AppLanguage) -> some View {
        let russian = voiceLanguage == .russian
        let title = russian ? language.text("Russian voice", "Русский голос") : language.text("English voice", "Английский голос")
        let testTitle = russian ? language.text("Test Russian voice", "Проверить русский голос")
                                : language.text("Test English voice", "Проверить английский голос")
        let importTitle = russian ? language.text("Import Russian voice", "Добавить русский голос")
                                  : language.text("Import English voice", "Добавить английский голос")
        let speakers = reader.availableSpeakers(for: voiceLanguage)
        let selected = reader.selectedSpeaker(for: voiceLanguage)
        let desired = russian ? reader.activeGame.settings.russianVoiceID : reader.activeGame.settings.englishVoiceID
        let savedVoiceAvailable = speakers.contains { $0.rawValue == desired }
        let selectedTitle = selected.map {
            savedVoiceAvailable ? $0.title : language.text("Fallback", "Временный голос") + " · " + $0.title
        } ?? language.text("Unavailable", "Недоступен")
        return GridRow {
            Text(title)
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityHidden(true)
            VoiceSelectionMenu(title: title, selectedTitle: selectedTitle,
                               selection: Binding(get: { desired }, set: { id in
                    if let speaker = speakers.first(where: { $0.rawValue == id }) { reader.setSpeaker(speaker) }
                })) {
                if !savedVoiceAvailable {
                    Text(selectedTitle).tag(desired)
                }
                ForEach(MacSystemVoices.menuChoices(speakers, keeping: desired), id: \.self) { Text($0.title).tag($0.rawValue) }
            }
            .disabled(selected == nil || reader.isBusy)
            Button { reader.previewVoice(voiceLanguage) } label: {
                Label(testTitle, systemImage: "speaker.wave.2").labelStyle(.iconOnly)
            }
            .help(testTitle)
            .disabled(selected == nil || reader.isBusy || reader.isRunning)
            VoiceTuningButton(reader: reader, speaker: selected)
            Button { reader.importVoice(voiceLanguage) } label: {
                Label(importTitle, systemImage: "plus").labelStyle(.iconOnly)
            }
            .help(importTitle + " · Piper .onnx + .onnx.json")
            .disabled(reader.isBusy || reader.isChangingVoicePacks)
        }
    }
}

struct ReaderVoiceStatus: View {
    @ObservedObject var reader: Reader

    var body: some View {
        let ui = reader.interfaceLanguage
        let warming = !reader.isRunning && !reader.isBusy && reader.warmupState == .warming
        let unavailable = !reader.isRunning && !reader.isBusy && reader.warmupState == .unavailable
        VStack(alignment: .leading, spacing: 16) {
            VoiceStartupLabel(activity: reader.voiceStartup, language: ui,
                              fallback: warming ? ui.text("Warming up…", "Идёт прогрев…")
                                  : unavailable ? ui.text("Warm-up incomplete", "Прогрев не завершён") : nil,
                              symbol: unavailable ? "exclamationmark.circle" : "checkmark.circle", waiting: warming)
            HStack(alignment: .firstTextBaseline) {
                Text(reader.status.localized(in: ui)).textSelection(.enabled)
                Spacer(minLength: 0)
                if let rate = reader.acceleratedRate {
                    Text(ui.text("Auto", "Авто") + " " + rate.formatted(.number.precision(.fractionLength(2)).locale(ui.locale)) + "×")
                        .monospacedDigit()
                }
                if reader.queue.count > 0 {
                    Text(ui.text("Queued: \(reader.queue.count)", "В очереди: \(reader.queue.count)")).monospacedDigit()
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
    }
}
