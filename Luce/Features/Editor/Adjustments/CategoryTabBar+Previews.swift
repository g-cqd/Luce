import SwiftUI

#Preview("All categories") {
    PreviewSurface(.plain) {
        StatefulPreview(initial: AdjustmentCategory.light) { selection in
            CategoryTabBar(
                categories: AdjustmentCategory.allCases,
                selection: selection
            )
        }
    }
}

#Preview("No RAW") {
    PreviewSurface(.plain) {
        StatefulPreview(initial: AdjustmentCategory.color) { selection in
            CategoryTabBar(
                categories: [.light, .color, .effects, .optics, .film],
                selection: selection
            )
        }
    }
}

// MARK: - Local preview helper

private struct StatefulPreview<Value, Content: View>: View {
    @State private var value: Value
    let content: (Binding<Value>) -> Content

    init(initial: Value, @ViewBuilder content: @escaping (Binding<Value>) -> Content) {
        self._value = State(initialValue: initial)
        self.content = content
    }

    var body: some View { content($value) }
}
