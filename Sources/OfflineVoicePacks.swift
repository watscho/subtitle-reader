import SwiftUI

struct OfflineVoicePacks: View {
    @ObservedObject var reader: Reader
    @State private var hoveredVoicePack: VoiceBackend?
    @FocusState private var focusedVoicePack: VoiceBackend?

    var body: some View {
        let language = reader.interfaceLanguage
        let installed = reader.installedVoiceBackends
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
            ForEach(VoiceBackend.packOrder(installed: installed, language: language), id: \.self) { backend in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if installed.contains(backend) {
                            voicePackControl(backend, language: language)
                        }
                        PackVoiceButton(backend: backend, reader: reader)
                        if let tip = backend.packTip {
                            InfoPopoverButton(title: language.text("About ", "О модели ") + backend.title,
                                              paragraphs: [tip.localized(in: language)])
                                .accessibilityIdentifier("pack-help-" + backend.rawValue)
                        }
                    }.frame(minHeight: 24, alignment: .leading)
                    let languages = reader.installedPackLanguages(backend)
                    let count = installed.contains(backend) ? reader.packSelections[backend]?.count : nil
                    if let caption = backend.packCaption(in: language, installedLanguages: languages,
                                                         enabled: count, total: backend.packVoices.count) {
                        Text(caption)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder
    private func voicePackControl(_ backend: VoiceBackend, language: AppLanguage) -> some View {
        let installedTitle = backend.title
        if reader.canRemoveVoicePack(backend) {
            let removeTitle = language.text("Remove \(backend.title)", "Удалить \(backend.title)")
            let showRemove = hoveredVoicePack == backend || focusedVoicePack == backend
            HStack(spacing: 6) {
                Button { reader.removeVoicePack(backend) } label: {
                    Image(systemName: showRemove ? "xmark.circle" : "checkmark.circle")
                        .frame(width: 16, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(showRemove ? Color.primary : Color.secondary)
                .accessibilityLabel(removeTitle)
                .help(removeTitle)
                .focused($focusedVoicePack, equals: backend)
                .disabled(reader.isChangingVoicePacks)
                Text(installedTitle).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    hoveredVoicePack = backend
                } else if hoveredVoicePack == backend {
                    hoveredVoicePack = nil
                }
            }
        } else {
            Label(installedTitle, systemImage: "checkmark.circle")
                .foregroundStyle(.secondary)
        }
    }
}
