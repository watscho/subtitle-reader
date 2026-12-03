import AVFoundation
import SwiftUI

extension VoiceBackend {
    var packVoices: [SubtitleSpeaker] { SubtitleSpeaker.allCases.filter { $0.backend == self } }
    var selectionKey: String { self == .silero ? "enabledSileroVoices" : "enabledVoices." + rawValue }
    var pendingKey: String { self == .silero ? "pendingSileroVoices" : "pendingVoices." + rawValue }
}

struct PackVoiceButton: View {
    let backend: VoiceBackend
    @ObservedObject var reader: Reader
    @State private var choosing = false
    var body: some View {
        let ui = reader.interfaceLanguage
        let installed = reader.isVoicePackInstalled(backend)
        let settings = ui.text("Voice settings", "Настройки голосов") + " · " + backend.title
        Button { choosing = true } label: {
            if installed {
                Image(systemName: "gearshape")
                    .frame(width: 18, height: 16)
                    .accessibilityLabel(settings)
                    .help(settings)
            } else {
                Text(ui.text("Download ", "Скачать ") + backend.title + "…")
            }
        }
        .controlSize(installed ? .small : .regular)
        .accessibilityIdentifier(backend.rawValue + "-picker")
        .disabled(reader.isChangingVoicePacks)
        .sheet(isPresented: $choosing) { PackVoicePicker(reader: reader, backend: backend) }
    }
}

struct PackVoicePicker: View {
    let backend: VoiceBackend
    @ObservedObject var reader: Reader
    @Environment(\.dismiss) private var dismiss
    @State private var language: AppLanguage
    @State private var selection: Set<String>
    @State private var player: AVAudioPlayer?
    @State private var playing: String?
    @State private var failed = false

    init(reader: Reader, backend: VoiceBackend) {
        self.backend = backend
        self.reader = reader
        _language = State(initialValue: backend.packVoices.contains { $0.language == reader.interfaceLanguage } ? reader.interfaceLanguage : backend.packVoices.first?.language ?? reader.interfaceLanguage)
        _selection = State(initialValue: reader.initialSelection(for: backend))
    }

    var body: some View {
        let ui = reader.interfaceLanguage
        let voices = backend.packVoices.filter { $0.language == language }
        let ids = Set(voices.map(\.rawValue))
        let all = ids.isSubset(of: selection)
        let missing = reader.missingLanguages(for: backend, selection: selection)
        VStack(alignment: .leading, spacing: 14) {
            Text(ui.text("Voices · ", "Голоса · ") + backend.title).font(.title2.bold())
            Text(ui.text("Listen before downloading. Selected voices are available in all profiles.",
                         "Прослушай примеры до загрузки. Выбранные голоса будут доступны во всех профилях."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if Set(backend.packVoices.map(\.language)).count > 1 {
                Picker(ui.text("Language", "Язык"), selection: $language) {
                    ForEach([AppLanguage.russian, .english], id: \.self) { lang in
                        let count = backend.packVoices.filter { $0.language == lang && selection.contains($0.rawValue) }.count
                        Text((lang == .russian ? ui.text("Russian", "Русский") : ui.text("English", "Английский")) + " · " + String(count)).tag(lang)
                    }
                }.pickerStyle(.segmented).labelsHidden()
            }
            ForEach(voices, id: \.rawValue) { voice in
                HStack {
                    Toggle(voice.title, isOn: Binding(get: { selection.contains(voice.rawValue) }, set: { on in
                        if on { selection.insert(voice.rawValue) } else { selection.remove(voice.rawValue) }
                    })).accessibilityIdentifier("pack-toggle-" + voice.rawValue)
                    Spacer()
                    let active = playing == voice.rawValue
                    Button { preview(voice) } label: {
                        Image(systemName: active ? "stop.fill" : "play.fill").frame(width: 20)
                    }
                    .accessibilityLabel((active ? ui.text("Stop", "Остановить") : ui.text("Listen", "Прослушать")) + " · " + voice.title)
                    .accessibilityIdentifier("pack-preview-" + voice.rawValue)
                }
            }
            Button(all ? ui.text("Deselect all", "Снять все") : ui.text("Select all", "Выбрать все")) {
                if all { selection.subtract(ids) } else { selection.formUnion(ids) }
            }.buttonStyle(.link)
            Divider()
            if backend.packVoices.count > 1 {
                Text(backend == .silero
                     ? ui.text("Each language uses one model. Unchecking a voice keeps the model on disk.",
                               "У голосов одного языка общая модель. Если снять галочку, модель останется на диске.")
                     : ui.text("All voices share one download. Only checked voices appear in menus.",
                               "У всех голосов пакета общая модель. В списках появятся только отмеченные голоса."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if failed { Text(ui.text("Couldn’t play the sample.", "Не удалось воспроизвести пример.")).foregroundStyle(.red) }
            if !missing.isEmpty, let size = backend.modelSize(in: ui, languages: missing) {
                let codes = missing.map { $0.rawValue.uppercased() }.sorted().joined(separator: " + ")
                let label = backend == .silero ? ui.text("Models to download · ", "Скачать модели · ") + codes
                                               : ui.text("Model size", "Размер модели")
                Text(label + " · " + size).font(.callout.bold())
            }
            HStack {
                Spacer()
                Button(ui.text("Cancel", "Отмена")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(missing.isEmpty ? ui.text("Save", "Сохранить") : ui.text("Install", "Установить")) {
                    reader.configurePack(backend, selection: selection)
                    dismiss()
                }.keyboardShortcut(.defaultAction).disabled(selection.isEmpty || reader.isChangingVoicePacks)
                .accessibilityIdentifier("pack-apply")
            }
        }
        .padding(22).frame(width: 430)
        .onChange(of: language) { stop() }
        .onDisappear { stop() }
        .task(id: playing) {
            guard let player, playing != nil else { return }
            while player.isPlaying { try? await Task.sleep(for: .milliseconds(100)); if Task.isCancelled { return } }
            if self.player === player { stop() }
        }
    }

    private func stop() {
        player?.stop()
        player = nil
        playing = nil
        failed = false
    }

    private func preview(_ voice: SubtitleSpeaker) {
        let wasPlaying = playing == voice.rawValue
        stop()
        guard !wasPlaying else { return }
        guard let url = Bundle.main.url(forResource: voice.rawValue, withExtension: "wav", subdirectory: "VoiceSamples"),
              let audio = try? AVAudioPlayer(contentsOf: url) else { failed = true; return }
        audio.volume = Float(min(reader.voiceSettings.volume, 1))
        guard audio.play() else { failed = true; return }
        player = audio
        playing = voice.rawValue
    }
}
