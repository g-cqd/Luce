import SwiftUI

#if os(iOS)
import UIKit

/// Provides the actual device display corner radius at runtime.
///
/// Uses the private `_displayCornerRadius` UIScreen property via KVC,
/// following the same approach as aemi-studio/AemiSDR.
enum DisplayCornerRadius {

    /// The current device display corner radius in points.
    /// Updates when called from different screens (e.g. after rotation).
    @MainActor
    static var current: CGFloat {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .first?
            .screen ?? UIScreen.main
        return screen.value(forKey: Self.key) as? CGFloat ?? estimated
    }

    // Obfuscated key for the private UIScreen property
    private static let key: String = ["_display", "Corner", "Radius"].joined()

    private static var estimated: CGFloat {
        switch UIDevice.current.userInterfaceIdiom {
        case .phone: 42
        case .pad: 20
        default: 0
        }
    }
}

/// SwiftUI environment key that provides the device display corner radius.
private struct DisplayCornerRadiusKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var displayCornerRadius: CGFloat {
        get { self[DisplayCornerRadiusKey.self] }
        set { self[DisplayCornerRadiusKey.self] = newValue }
    }
}

/// View modifier that reads the device corner radius and injects it into the environment.
struct DisplayCornerRadiusModifier: ViewModifier {
    @State private var radius: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .environment(\.displayCornerRadius, radius)
            .onAppear { radius = DisplayCornerRadius.current }
            .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
                // Small delay to let the screen settle after rotation
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    radius = DisplayCornerRadius.current
                }
            }
    }
}

extension View {
    /// Injects the device display corner radius into the environment,
    /// updating on orientation changes.
    func trackDisplayCornerRadius() -> some View {
        modifier(DisplayCornerRadiusModifier())
    }
}
#endif
