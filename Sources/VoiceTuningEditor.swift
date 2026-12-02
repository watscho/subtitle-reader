import SwiftUI

private struct VoiceTuningTarget: Identifiable {
    let id = UUID()
    let profileID: UUID
    let speaker: SubtitleSpeaker
    let tuning: VoiceTuning
    let sample: String?
}

struct VoiceTuningButton: View {
    @ObservedObject var reader: Reader
    let speaker: SubtitleSpeaker?
    var sample: String? = nil
    @State private var target: VoiceTuningTarget?

    var body: some View {
        let title = reader.interfaceLanguage.text("Voice settings", "Настроить голос")
        Button {
            guard let speaker else { return }
            let profile = reader.activeGame
            target = VoiceTuningTarget(profileID: profile.id, speaker: speaker,
                                       tuning: profile.tuning(for: speaker), sample: sample)
        } label: {
            Label(title, systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
        }
        .help(title)
        .accessibilityLabel(title)
        .disabled(speaker == nil)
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
                Text(speaker.title + " · " + reader.activeGame.name).foregroundStyle(.secondary)
            }

            VoiceTuningControls(ui: ui, speaker: speaker, tuning: $tuning)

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
                }
                if reader.isRunning {
                    Text(ui.text("Stop reading to preview the voice.", "Останови чтение, чтобы послушать голос."))
                        .foregroundStyle(.secondary).font(.callout)
                }
            }

            HStack {
                Button(ui.text("Reset", "Сбросить")) { tuning = VoiceTuning() }
                    .disabled(tuning == VoiceTuning())
                if playing {
                    ProgressView().controlSize(.small).accessibilityHidden(true)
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
                    reader.setVoiceTuning(tuning, for: speaker, profileID: target.profileID)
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
                Text(ui.text("Voice direction", "Описание подачи")).font(.headline)
                TextField(ui.text("Example: softer, calm, clear consonants", "Например, мягче, спокойнее, с чёткими согласными"),
                          text: $tuning.direction, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...3)
                    .accessibilityLabel(ui.text("Voice direction", "Описание подачи"))
                    .onChange(of: tuning.direction) {
                        if tuning.direction.count > VoiceTuning.directionLimit {
                            tuning.direction = String(tuning.direction.prefix(VoiceTuning.directionLimit))
                        }
                    }
            }
        }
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
