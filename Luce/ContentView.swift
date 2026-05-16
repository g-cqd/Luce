import SwiftUI

struct ContentView: View {

    @State private var presenter = EditorPresenter()
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            EditorScreen(presenter: presenter)
                .toolbarTitleDisplayMode(.inline)
                .toolbar(.hidden, for: .navigationBar)
            // NOTE: `.navigationDestination(for: Route.self)` is intentionally
            // omitted until `Route` gains its first case. With an empty
            // enum the destination closure is unreachable (no values of
            // `Route` can exist), and the compiler flags the closure body
            // as never-executed. Phase 5 of the navigation plan re-installs
            // the modifier alongside the first pushed case.
            // See `Luce/Navigation/Route.swift`.
        }
    }
}

#Preview {
    ContentView()
        .environment(Router())
}
