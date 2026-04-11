import SwiftUI

struct ContentView: View {

    @State private var viewModel = EditorViewModel()

    var body: some View {
        NavigationStack {
            EditorView(viewModel: viewModel)
                .toolbarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ContentView()
}
