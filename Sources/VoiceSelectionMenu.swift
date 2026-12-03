import SwiftUI

struct VoiceSelectionMenu<Value: Hashable, Choices: View>: View {
    let title: String
    let selectedTitle: String
    let selection: Binding<Value>
    var labelWidth: CGFloat? = 240
    @ViewBuilder let choices: () -> Choices

    var body: some View {
        Menu {
            Picker(title, selection: selection, content: choices)
                .pickerStyle(.inline)
        } label: {
            Text(selectedTitle)
                .lineLimit(1)
                .frame(minWidth: labelWidth ?? 46, maxWidth: labelWidth ?? .infinity, alignment: .leading)
        }
        .accessibilityLabel(title)
        .accessibilityValue(selectedTitle)
        .help(selectedTitle)
    }
}
