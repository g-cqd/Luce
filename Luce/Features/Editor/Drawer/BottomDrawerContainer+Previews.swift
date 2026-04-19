import SwiftUI

#Preview("Library closed") {
    PreviewSurface(.canvas) {
        BottomDrawerContainer(
            libraryOpen: false,
            actionBar: {
                Text("Action Bar")
                    .frame(maxWidth: .infinity)
                    .padding()
            },
            compactBar: {
                Text("Compact Bar")
                    .frame(maxWidth: .infinity)
                    .padding()
            },
            librarySection: { EmptyView() },
            panel: {
                ScrollView {
                    VStack {
                        ForEach(0..<8, id: \.self) { i in
                            Text("Slider \(i)")
                                .frame(maxWidth: .infinity)
                                .padding()
                        }
                    }
                }
            },
            canvas: {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .overlay(Text("Canvas").foregroundStyle(.white))
            }
        )
    }
}

#Preview("Library open") {
    PreviewSurface(.canvas) {
        BottomDrawerContainer(
            libraryOpen: true,
            actionBar: {
                Text("Action Bar")
                    .frame(maxWidth: .infinity)
                    .padding()
            },
            compactBar: {
                Text("Compact Bar")
                    .frame(maxWidth: .infinity)
                    .padding()
            },
            librarySection: {
                Rectangle()
                    .fill(Color.blue.opacity(0.3))
                    .frame(height: 80)
                    .overlay(Text("Library carousel").foregroundStyle(.white))
            },
            panel: {
                Text("Panel content")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            },
            canvas: {
                Rectangle()
                    .fill(Color.gray.opacity(0.3))
                    .overlay(Text("Canvas").foregroundStyle(.white))
            }
        )
    }
}
