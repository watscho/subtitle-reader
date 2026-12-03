import SwiftUI

struct InfoPopoverButton: View {
    let title: String
    let paragraphs: [String]
    var width: CGFloat = 280

    @State private var isPresented = false
    @State private var isPinned = false

    var body: some View {
        Button {
            isPinned.toggle()
            isPresented = isPinned
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(paragraphs.joined(separator: " "))
        .onHover { inside in
            if !isPinned { isPresented = inside }
        }
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(paragraphs, id: \.self) { Text($0) }
            }
            .padding(14)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: isPresented) { _, shown in
            if !shown { isPinned = false }
        }
    }
}
