import SwiftUI

private struct BottomDrawerPreviewHost: View {
    @State private var detent: CGFloat = 0.28
    var detents: [CGFloat] = [0.12, 0.28, 0.5, 0.68]

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(
                    colors: [.indigo, .purple],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                VStack(spacing: 4) {
                    Text("Canvas")
                        .font(.largeTitle.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(String(format: "detent = %.2f", detent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            BottomDrawer(
                detent: $detent,
                detents: detents
            ) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Drawer")
                        .font(.headline)
                    ForEach(detents, id: \.self) { d in
                        Button {
                            withAnimation(.smooth) { detent = d }
                        } label: {
                            Text("Snap to \(String(format: "%.2f", d))")
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Color(white: 0.08))
            }
        }
    }
}

#Preview("4-detent") {
    BottomDrawerPreviewHost()
        .environment(\.haptics, NoopHaptics())
}

#Preview("2-detent min/max") {
    BottomDrawerPreviewHost(detents: [0.15, 0.8])
        .environment(\.haptics, NoopHaptics())
}
