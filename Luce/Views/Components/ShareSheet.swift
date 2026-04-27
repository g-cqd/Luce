#if canImport(UIKit)
    import SwiftUI
    import UIKit

    /// Thin `UIViewControllerRepresentable` wrapper around
    /// `UIActivityViewController` so SwiftUI code can present the system share
    /// sheet programmatically (as opposed to via `ShareLink`, which requires the
    /// items to exist up front — incompatible with an async-generated export).
    ///
    /// Available on iOS and Mac Catalyst; both platforms in the Luce
    /// target support UIKit, so no macOS branch is required.
    struct ShareSheet: UIViewControllerRepresentable {
        let items: [Any]
        var onComplete: (() -> Void)?

        func makeUIViewController(context: Context) -> UIActivityViewController {
            let controller = UIActivityViewController(
                activityItems: items,
                applicationActivities: nil
            )
            controller.completionWithItemsHandler = { _, _, _, _ in
                onComplete?()
            }
            return controller
        }

        func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context)
        {}
    }
#endif
