import SwiftUI

struct SpeakerRuleEditor: View {
    @Binding var rule: SpeakerRule
    let language: AppLanguage
    @State private var sample = ""
    @State private var fieldWidth: CGFloat = 288

    private func example(for format: SpeakerRule.Format) -> String {
        let name = language.text("Jason", "Джейсон")
        let speech = language.text("Over here!", "Сюда!")
        switch format {
        case .colon: return "\(name): \(speech)"
        case .brackets: return "[\(name)] \(speech)"
        case .dash: return "\(name) — \(speech)"
        case .custom: return "\(name) | \(speech)"
        }
    }

    private func formatTitle(_ format: SpeakerRule.Format) -> String {
        format == .custom ? language.text("Custom regex", "Своё регулярное выражение") : example(for: format)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            fields
            if rule.format == .custom {
                Text(language.text("Match the whole row with named groups (?<speaker>…) and (?<text>…).",
                                   "Выделите имя и реплику группами (?<speaker>…) и (?<text>…). Выражение должно охватывать всю строку."))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if !rule.isValid {
                    Text(language.text("Check the expression and group names (maximum 256 characters).",
                                       "Проверьте выражение и имена групп (не более 256 знаков)."))
                        .font(.caption).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear { if sample.isEmpty { sample = example(for: rule.format) } }
        .onChange(of: rule.format) { old, new in
            if sample == example(for: old) { sample = example(for: new) }
        }
    }

    private var fields: some View {
        let formatLabel = language.text("Speaker format", "Формат имени")
        let sampleLabel = language.text("Test subtitle", "Пример субтитра")
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
            GridRow {
                Text(formatLabel).accessibilityHidden(true)
                VoiceSelectionMenu(title: formatLabel, selectedTitle: formatTitle(rule.format), selection: $rule.format) {
                    ForEach(SpeakerRule.Format.allCases, id: \.self) { format in
                        Text(formatTitle(format)).tag(format)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { fieldWidth = $0 }
            }

            if rule.format == .custom {
                let patternLabel = language.text("Regular expression", "Регулярное выражение")
                GridRow {
                    Text(patternLabel).accessibilityHidden(true)
                    TextField(patternLabel, text: $rule.pattern)
                        .font(.system(.body, design: .monospaced))
                        .textFieldStyle(.roundedBorder)
                        .frame(width: fieldWidth)
                }
            }

            GridRow {
                Text(sampleLabel).accessibilityHidden(true)
                TextField(sampleLabel, text: $sample, prompt: Text(example(for: rule.format)))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: fieldWidth)
            }
            if !sample.isEmpty {
                let line = CharacterDialogue.rows(sample, highlighted: nil, detectSpeakers: true, speakerRule: rule).first
                GridRow {
                    Text(language.text("Speaker", "Персонаж"))
                    Text(line?.speakerLabel ?? language.text("Unrecognized", "Не определён"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: fieldWidth, alignment: .leading)
                }
                GridRow {
                    Text(language.text("Spoken text", "Текст для озвучки"))
                    Text(line?.text ?? language.text("Silent", "Без озвучки"))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: fieldWidth, alignment: .leading)
                }
            }
        }
    }
}
