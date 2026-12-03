import SwiftUI

struct RecordingComparison: View {
    let ui: AppLanguage
    let settings: VoiceSettings
    let local: URL
    let incoming: URL
    let conflicts: [RecordingConflict]
    @Binding var replacements: Set<RecordingConflict.ID>
    @Environment(\.dismiss) private var dismiss
    @State private var player: SubtitleVoice?
    @State private var playing: URL?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ui.text("Compare recordings", "Сравнение озвучки")).font(.title2.bold())
            Text(ui.text("Choose which recordings to keep for each line. Changes take effect when you import.",
                         "Выбери, чьи дорожки оставить для каждой реплики. Изменения применятся при импорте."))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(ui.text("Keep mine for all", "Везде оставить мои")) { replacements.removeAll() }
                    .accessibilityIdentifier("recordings-all-local")
                Button(ui.text("Use file for all", "Везде взять из файла")) { replacements = Set(conflicts.map(\.id)) }
                    .accessibilityIdentifier("recordings-all-file")
            }
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(conflicts) { conflict in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(conflict.id.language.rawValue.uppercased() + " · " + conflict.id.text)
                                .font(.headline).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            HStack(alignment: .top, spacing: 14) {
                                column(conflict, fromFile: false)
                                column(conflict, fromFile: true)
                            }
                        }
                        Divider()
                    }
                }.padding(.trailing, 10)
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Text(ui.text("Mine · ", "Мои · ") + String(conflicts.count - replacements.count)
                    + ui.text("    From file · ", "    Из файла · ") + String(replacements.count))
                    .monospacedDigit()
                Spacer()
                Button(ui.text("Done", "Готово")) { dismiss() }.keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("recordings-done")
            }
        }
        .padding(20).frame(width: 600, height: 510)
        .onDisappear { player?.stop(); playing = nil }
    }

    private func column(_ conflict: RecordingConflict, fromFile: Bool) -> some View {
        let selected = replacements.contains(conflict.id) == fromFile
        let tracks = fromFile ? conflict.incoming : conflict.local
        let side = fromFile ? "file" : "local"
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if fromFile { replacements.insert(conflict.id) } else { replacements.remove(conflict.id) }
            } label: {
                Label(fromFile ? ui.text("From file", "Из файла") : ui.text("Mine", "Моя"),
                      systemImage: selected ? "checkmark.circle.fill" : "circle")
                    .font(.body.bold()).foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("recordings-choose-" + side)
            ForEach(tracks, id: \.routeKey) { track in
                let url = (fromFile ? incoming : local).appending(path: track.key + ".pcm")
                let active = playing == url
                HStack(spacing: 6) {
                    Button { play(track, url: url) } label: {
                        Image(systemName: active ? "stop.fill" : "play.fill").frame(width: 16)
                    }
                    .accessibilityLabel(active ? ui.text("Stop", "Остановить") : ui.text("Listen", "Прослушать"))
                    .accessibilityIdentifier("recordings-" + (active ? "stop-" : "play-") + side)
                    Text(track.importedFilename ?? track.speaker.title).font(.callout).lineLimit(2)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func play(_ track: DialogueCachedTrack, url: URL) {
        player?.stop()
        error = nil
        if playing == url { playing = nil; return }
        let voice = player ?? SubtitleVoice(processes: [:])
        player = voice
        playing = url
        let tuning = track.tuning ?? VoiceTuning()
        voice.playCachedAudio(at: url, speaker: track.speaker, settings: settings,
                              speed: tuning.playbackRate(base: 1), tuning: tuning) { failure in
            guard playing == url else { return }
            playing = nil
            error = failure?.localized(in: ui)
        }
    }
}
