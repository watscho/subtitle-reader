import SwiftUI

struct VoiceStartupLabel: View {
    let activity: VoiceStartup?
    let language: AppLanguage
    var fallback: String? = nil
    var symbol = "checkmark.circle"
    var waiting = false

    var body: some View {
        let message = activity?.message.localized(in: language) ?? fallback ?? language.text("Ready", "Готово")
        HStack(spacing: 6) {
            Group {
                if activity != nil || waiting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol)
                }
            }
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
            Text(message).lineLimit(1)
        }
        .frame(height: 20, alignment: .leading)
        .font(.callout)
        .foregroundStyle(.secondary)
        .accessibilityIdentifier("voice-startup")
    }
}

private struct VoiceTuningTarget: Identifiable {
    let id = UUID()
    let profileID: UUID
    let speaker: SubtitleSpeaker
    let tuning: VoiceTuning
    let character: GameCharacter?
    let sample: String?
}

struct VoiceTuningButton: View {
    @ObservedObject var reader: Reader
    let speaker: SubtitleSpeaker?
    var sample: String? = nil
    var character: GameCharacter? = nil
    @State private var target: VoiceTuningTarget?

    var body: some View {
        let ui = reader.interfaceLanguage
        let title = ui.text("Voice settings", "Настроить голос")
        let scope = character.map { ui.text("Only for \($0.label)", "Только для персонажа «\($0.label)»") }
            ?? ui.text("Shared voice settings", "Общие настройки голоса")
        HStack(spacing: 2) {
            Button {
                guard let speaker else { return }
                let profile = reader.activeGame
                target = VoiceTuningTarget(profileID: profile.id, speaker: speaker,
                                           tuning: character?.tuning(for: speaker) ?? profile.tuning(for: speaker),
                                           character: character, sample: sample)
            } label: {
                Label(title, systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
            }
            .help(title + " · " + scope)
            .accessibilityLabel(character == nil ? title : title + " · " + (character?.label ?? ""))
            .disabled(speaker == nil)
            InfoPopoverButton(title: scope, paragraphs: [character.map { entry in
                ui.text("These sliders change this voice only for \(entry.label) in this profile. Choose Use profile settings and save to follow shared changes again.",
                        "Ползунки меняют этот голос только у персонажа «\(entry.label)» в этом профиле. Чтобы снова использовать общие настройки, нажми «Как в профиле» и сохрани.")
            } ?? ui.text("These sliders change this voice throughout the current profile. Characters with personal settings for this voice keep them.",
                         "Ползунки меняют этот голос во всём текущем профиле. Если у персонажа есть личные настройки этого голоса, они сохранятся.")], invertedExclamation: true)
        }
        .sheet(item: $target) { target in VoiceTuningEditor(reader: reader, target: target) }
        .onChange(of: reader.activeGame.id) { target = nil }
    }
}

private struct VoiceTuningEditor: View {
    @ObservedObject var reader: Reader
    let target: VoiceTuningTarget
    @Environment(\.dismiss) private var dismiss
    @State private var tuning: VoiceTuning
    @State private var sample: String

    private var ui: AppLanguage { reader.interfaceLanguage }
    private var speaker: SubtitleSpeaker { target.speaker }

    private enum Example: CaseIterable {
        case dialogue, question, urgent

        func title(_ language: AppLanguage) -> String {
            switch self {
            case .dialogue: language.text("Conversation", "Разговор")
            case .question: language.text("Question", "Вопрос")
            case .urgent: language.text("Urgent reply", "Срочная реплика")
            }
        }

        func text(_ language: AppLanguage) -> String {
            switch self {
            case .dialogue: language.text("I made it. I’ll wait at the entrance.", "Я уже на месте. Подожду тебя у входа.")
            case .question: language.text("Did you hear that? Who’s coming?", "Ты слышал? Кто там идёт?")
            case .urgent: language.text("Wait! Quick, over here!", "Стой! Быстрее, сюда!")
            }
        }
    }

    init(reader: Reader, target: VoiceTuningTarget) {
        self.reader = reader
        self.target = target
        _tuning = State(initialValue: target.tuning)
        let example = target.sample?.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = example.flatMap { $0.isEmpty ? nil : $0 } ?? Example.dialogue.text(target.speaker.language)
        _sample = State(initialValue: String(first.prefix(VoiceTuning.previewLimit)))
    }

    var body: some View {
        let audition = reader.voiceAudition.flatMap { $0.id == target.id ? $0 : nil }
        let playing = audition != nil && audition?.error == nil
        let text = sample.trimmingCharacters(in: .whitespacesAndNewlines)
        let available = reader.availableSpeakers(for: speaker.language).contains(speaker)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(ui.text("Voice settings", "Настройка голоса")).font(.title2.bold())
                Text([speaker.title, reader.activeGame.name, target.character?.label].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
            }

            VoiceTuningControls(ui: ui, speaker: speaker, line: sample, tuning: $tuning)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(ui.text("Test phrase", "Пробная реплика")).font(.headline)
                    Spacer()
                    Menu(ui.text("Examples", "Примеры")) {
                        ForEach(Example.allCases, id: \.self) { example in
                            Button(example.title(ui)) { sample = example.text(speaker.language) }
                        }
                    }
                    .fixedSize()
                }
                .padding(.bottom, 7)
                TextField(ui.text("Enter a phrase", "Введи реплику"), text: $sample, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...4)
                    .accessibilityLabel(ui.text("Test phrase", "Пробная реплика"))
                    .accessibilityIdentifier("voice-preview-text")
                    .onChange(of: sample) {
                        if sample.count > VoiceTuning.previewLimit { sample = String(sample.prefix(VoiceTuning.previewLimit)) }
                    }
                if let error = audition?.error {
                    Text(error.localized(in: ui)).foregroundStyle(.red).font(.callout).textSelection(.enabled)
                } else if reader.isRunning {
                    Text(ui.text("Stop reading to preview the voice.", "Останови чтение, чтобы послушать голос."))
                        .foregroundStyle(.secondary).font(.callout)
                } else {
                    VoiceStartupLabel(activity: playing ? reader.voiceStartup : nil, language: ui,
                                      fallback: playing ? ui.text("Playing preview", "Прослушивание") : nil,
                                      symbol: playing ? "speaker.wave.2" : "checkmark.circle")
                }
            }

            HStack {
                if target.character != nil {
                    let shared = reader.activeGame.tuning(for: speaker)
                    Button(ui.text("Use profile settings", "Как в профиле")) { tuning = shared }
                        .disabled(tuning == shared)
                } else {
                    Button(ui.text("Reset", "Сбросить")) { tuning = VoiceTuning() }
                        .disabled(tuning == VoiceTuning())
                }
                if playing {
                    Button(ui.text("Stop preview", "Остановить пробу")) { reader.stopVoiceAudition(target.id) }
                } else {
                    Button(ui.text("Play sample", "Озвучить")) {
                        reader.auditionVoice(speaker, sample: text, tuning: tuning, profileID: target.profileID, id: target.id)
                    }
                    .disabled(text.isEmpty || !available || reader.isBusy || reader.isRunning || !tuning.isValid)
                }
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(ui.text("Save", "Сохранить")) {
                    reader.setVoiceTuning(tuning, for: speaker, profileID: target.profileID, characterID: target.character?.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!tuning.isValid || reader.activeGame.id != target.profileID)
            }
        }
        .padding(22)
        .frame(width: 490)
        .environment(\.locale, ui.locale)
        .onDisappear { reader.stopVoiceAudition(target.id) }
    }
}

struct VoiceTuningControls: View {
    let ui: AppLanguage
    let speaker: SubtitleSpeaker
    let line: String
    @Binding var tuning: VoiceTuning

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            adjustment(ui.text("Pitch", "Высота"), value: $tuning.pitch, limits: VoiceTuning.pitchRange, step: 1,
                       display: signed(tuning.pitch) + ui.text(" st", " пт"))
            adjustment(ui.text("Speed", "Темп"), value: $tuning.tempo, limits: VoiceTuning.tempoRange, step: 0.05,
                       display: tuning.tempo.formatted(.percent.locale(ui.locale)))
            adjustment(ui.text("Volume", "Громкость"), value: $tuning.gain, limits: VoiceTuning.gainRange, step: 1,
                       display: signed(tuning.gain) + ui.text(" dB", " дБ"))
        }
        if speaker.backend.supportsVoiceDirection {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 2) {
                    Text(ui.text("Voice direction", "Описание подачи")).font(.headline)
                    InfoPopoverButton(title: ui.text("How to describe delivery", "Как описать подачу"),
                                      paragraphs: [
                                        ui.text("Describe how the line should sound. The app adds your words to the model’s instructions without translating them. The subtitle text and its language stay the same.",
                                                "Опиши, как должна прозвучать реплика. Приложение добавит твои слова к инструкции модели без перевода. Текст и язык субтитров останутся прежними."),
                                        ui.text("Auto is the default. It chooses a delivery for each Russian or English line using words and punctuation. Edit the prompt or pick a preset to override it. Choose Auto again to resume.",
                                                "По умолчанию «Авто» подбирает подачу каждой русской или английской реплики по словам и пунктуации. Свой текст или готовый вариант заменит автовыбор. Чтобы вернуть его, снова выбери «Авто»."),
                                        ui.text("Try a short instruction in English, even for Russian dialogue. For example, “Firm and urgent, with clear diction.” You can also try Russian. Leave this blank to use the built-in delivery.",
                                                "Начни с короткой фразы на английском, даже для русской реплики. Например, «Firm and urgent, with clear diction» — «Твёрдо и срочно, с чёткой дикцией». Можно попробовать и по-русски. Оставь поле пустым для встроенной подачи.")
                                      ], invertedExclamation: true)
                    Spacer()
                    directionPicker
                }
                if tuning.usesAutomaticDirection {
                    Text(automaticPreset.map { ui.text("For this line · ", "Для этой реплики · ") + $0.title.localized(in: ui) }
                            ?? ui.text("Enter a line to see its delivery.", "Введи реплику, чтобы увидеть её подачу."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                TextField(ui.text("Softer and calmer, with clear consonants", "Например, Softer and calmer"),
                          text: Binding(get: { displayedDirection },
                                        set: { if $0 != displayedDirection { tuning.setManualDirection($0) } }), axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...3)
                    .accessibilityLabel(ui.text("Voice direction", "Описание подачи"))
                    .accessibilityIdentifier("voice-direction-text")
            }
        }
    }

    private var automaticPreset: VoiceDirectionPreset? {
        line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .inferred(from: line)
    }

    private var displayedDirection: String { tuning.usesAutomaticDirection ? automaticPreset?.prompt ?? "" : tuning.direction }

    private var directionPicker: some View {
        let presets = VoiceDirectionPreset.all
        let selected = presets.first { $0.prompt == tuning.direction }
        let title = ui.text("Delivery presets", "Варианты подачи")
        return Picker(title, selection: Binding(get: { tuning.usesAutomaticDirection ? "auto" : selected?.id ?? (tuning.direction.isEmpty ? "none" : "custom") }, set: { id in
            if id == "auto" { tuning.selectAutomaticDirection() }
            else if id == "none" { tuning.setManualDirection("") }
            else if let preset = presets.first(where: { $0.id == id }) { tuning.setManualDirection(preset.prompt) }
        })) {
            Text(ui.text("Auto", "Авто")).tag("auto")
            Text(ui.text("No instruction", "Без инструкции")).tag("none")
            if !tuning.direction.isEmpty && selected == nil {
                Text(ui.text("Custom text", "Свой текст")).tag("custom").disabled(true)
            }
            Divider()
            ForEach(presets) { preset in Text(preset.title.localized(in: ui)).tag(preset.id) }
        }
        .pickerStyle(.menu).labelsHidden().fixedSize()
        .accessibilityLabel(title)
        .help(ui.text("Replace the field with an English instruction. You can edit it before saving.",
                      "Выбранный вариант заменит текст в поле английской инструкцией. Её можно отредактировать."))
    }

    private func signed(_ value: Double) -> String {
        let number = value.formatted(.number.locale(ui.locale).precision(.fractionLength(0)))
        return value > 0 ? "+" + number : number
    }

    private func adjustment(_ name: String, value: Binding<Double>, limits: ClosedRange<Double>, step: Double,
                            display: String) -> some View {
        GridRow {
            Text(name).accessibilityHidden(true)
            Slider(value: value, in: limits, step: step) { Text(name) }.labelsHidden()
                .accessibilityValue(display)
            Text(display).monospacedDigit().frame(minWidth: 62, alignment: .trailing).accessibilityHidden(true)
        }
    }
}
