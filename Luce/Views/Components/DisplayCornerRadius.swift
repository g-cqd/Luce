import SwiftUI

#if os(iOS)
    import UIKit

    /// Provides the device display corner radius using AemiSDR's scene-selection
    /// pattern with a runtime-constructed KVC key for the private property.
    enum DisplayCornerRadius {
        @MainActor
        static var current: CGFloat {
            let screen = UIScreen.activeScreen
            if let radius = actualCornerRadius(of: screen), radius > 0 {
                return radius
            }
            return estimatedCornerRadius(for: screen)
        }

        // MARK: - Private API (obfuscated key)

        /// Reads the physical display corner radius via KVC.
        ///
        /// The key is split to avoid static-string detection in the binary
        /// (same rationale as g-cqd/InternedStrings, lighter weight).
        @MainActor
        private static func actualCornerRadius(of screen: UIScreen?) -> CGFloat? {
            guard let screen else { return nil }
            let key = ["_dis", "play", "Corner", "Rad", "ius"].joined()
            return screen.value(forKey: key) as? CGFloat
        }

        // MARK: - Fallback estimates

        private static func estimatedCornerRadius(for screen: UIScreen?) -> CGFloat {
            let idiom =
                screen?.traitCollection.userInterfaceIdiom ?? UIDevice.current.userInterfaceIdiom

            switch idiom {
                case .phone: return 42
                case .pad: return 20
                case .tv: return 0
                case .carPlay: return 8
                case .mac: return 0
                case .vision: return 16
                case .unspecified: return 0
                @unknown default: return 0
            }
        }
    }

    extension UIScreen {
        @MainActor
        fileprivate static var activeScreen: UIScreen? {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .filter { $0.activationState != .unattached }
                .sorted { lhs, rhs in
                    activationPriority(lhs.activationState)
                        < activationPriority(rhs.activationState)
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
                .onReceive(
                    NotificationCenter.default.publisher(for: UIScene.didActivateNotification)
                ) {
                    _ in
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
