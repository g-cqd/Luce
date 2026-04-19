import SwiftUI

struct ContentView: View {

    @State private var presenter = EditorPresenter()

    var body: some View {
        NavigationStack {
            EditorScreen(presenter: presenter)
                .toolbarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}

#Preview {
    ContentView()
}
