import SwiftUI

struct SliderResetButton: View {
    let title: String
    let value: Binding<Double>
    let defaultValue: Double

    var body: some View {
        Button { value.wrappedValue = defaultValue } label: {
            Label(title, systemImage: "arrow.counterclockwise")
                .labelStyle(.iconOnly)
        }
        .help(title)
        .disabled(abs(value.wrappedValue - defaultValue) < 0.0001)
    }
}
