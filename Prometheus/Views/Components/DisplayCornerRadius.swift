import SwiftUI

#if os(iOS)
import UIKit

/// Provides a context-aware corner radius estimate using only public APIs.
///
/// This keeps AemiSDR's scene-selection approach, but avoids the private
/// `_displayCornerRadius` lookup because Apple still does not expose the
/// physical display radius publicly.
enum DisplayCornerRadius {

    /// A public-API-only estimate in points.
    @MainActor
    static var current: CGFloat {
        estimatedCornerRadius(for: UIScreen.activeScreen)
    }

    private static func estimatedCornerRadius(for screen: UIScreen?) -> CGFloat {
        let idiom = screen?.traitCollection.userInterfaceIdiom ?? UIDevice.current.userInterfaceIdiom

        switch idiom {
        case .phone:
            return 42
        case .pad:
            return 20
        case .tv:
            return 0
        case .carPlay:
            return 8
        case .mac:
            return 0
        case .vision:
            return 16
        case .unspecified:
            return 0
        @unknown default:
            return 0
        }
    }
}

private extension UIScreen {
    @MainActor
    static var activeScreen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState != .unattached }
            .sorted { lhs, rhs in
                activationPriority(lhs.activationState) < activationPriority(rhs.activationState)
            }
            .first?
            .screen
    }

    private static func activationPriority(_ state: UIScene.ActivationState) -> Int {
        switch state {
        case .foregroundActive:
            0
        case .foregroundInactive:
            1
        case .background:
            2
        case .unattached:
            3
        @unknown default:
            4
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
            .onAppear(perform: refreshRadius)
            .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) { _ in
                refreshRadius()
            }
    }

    @MainActor
    private func refreshRadius() {
        radius = DisplayCornerRadius.current
    }
}

extension View {
    /// Injects the device display corner radius into the environment,
    /// updating when the active scene changes.
    func trackDisplayCornerRadius() -> some View {
        modifier(DisplayCornerRadiusModifier())
    }
}
#endif
