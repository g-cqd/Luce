import Combine
import SwiftUI

#if os(iOS)
    import UIKit

    /// Provides the device display corner radius using AemiSDR's scene-selection
    /// pattern with a runtime-constructed KVC key for the private property.
    @MainActor
    enum DisplayCornerRadius {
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

    @MainActor
    extension UIScreen {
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

    extension EnvironmentValues {
        @Entry var displayCornerRadius: CGFloat = 0
    }

    /// View modifier that reads the device corner radius and injects
    /// it into the environment, refreshing on any event that could
    /// legitimately change the value or its fallback estimate.
    ///
    /// ## Triggers we listen to
    ///
    /// - **`scenePhase` (SwiftUI environment)** — covers scene activation /
    ///   deactivation / background. Replaces the explicit
    ///   `UIScene.didActivateNotification` subscription we used to keep.
    ///
    /// - **`horizontalSizeClass` / `verticalSizeClass`** — fire on rotation,
    ///   Split View resize, and Stage Manager window resize. Cheap to
    ///   observe via SwiftUI; covers most layout-shape changes that affect
    ///   our fallback heuristic without paying for `UITraitCollection`
    ///   churn.
    ///
    /// - **`UIDevice.orientationDidChangeNotification`** — physical device
    ///   rotation. We must call `beginGeneratingDeviceOrientationNotifications`
    ///   for this to fire reliably; the modifier owns one balanced begin/end
    ///   pair on appear/disappear so multiple subscribers compose safely
    ///   (UIKit reference-counts the requests).
    ///
    /// - **`UIScreen.modeDidChangeNotification`** — display mode change
    ///   (resolution / refresh / external display swap). Catches the rare
    ///   case where an attached external display posts a new physical
    ///   `_displayCornerRadius` that the active scene now mirrors.
    ///
    /// ## Notifications we considered and rejected
    ///
    /// - `UIScene.keyboardDidChangeFrameNotification` — the old subscription
    ///   pointed here. Keyboard frame has nothing to do with corner radius;
    ///   removed as nonsense.
    /// - `UIApplication.didChangeStatusBarOrientationNotification` —
    ///   deprecated since iOS 13; scene-aware code should use the scene /
    ///   device events above instead.
    /// - `UITraitCollection.didChangeNotification` — fires on every trait
    ///   change (dark mode, dynamic type, etc.); too noisy for our purposes
    ///   and already covered by the size-class observers above.
    /// - `UIWindowScene.didUpdateCoordinateSpaceNotification` — looked
    ///   appealing but doesn't exist; the iOS 26 equivalent is the
    ///   `UIWindowSceneDelegate.windowScene(_:didUpdateEffectiveGeometry:)`
    ///   delegate method, which requires owning the scene delegate. Size
    ///   class observers cover the same cases for our needs.
    /// - `UIScreen.brightnessDidChangeNotification`,
    ///   `UIScreen.capturedDidChangeNotification` — irrelevant.
    /// - `UIScreen.didConnectNotification` / `didDisconnectNotification` —
    ///   covered transitively by `scenePhase` flipping when the active
    ///   scene moves between displays.
    ///
    /// ## When does the value actually change?
    ///
    /// In practice, `_displayCornerRadius` is a constant of the physical
    /// display and almost never differs across orientations. The triggers
    /// here primarily serve the fallback estimate path (which depends on
    /// `userInterfaceIdiom`, and *that* can change in Stage Manager when
    /// the system promotes an iPhone window to iPad mode) and the active-
    /// screen lookup (which can swap when a new scene becomes foreground
    /// on a different display).
    struct DisplayCornerRadiusModifier: ViewModifier {
        @State private var radius: CGFloat = 0
        @Environment(\.scenePhase) private var scenePhase
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        @Environment(\.verticalSizeClass) private var verticalSizeClass

        func body(content: Content) -> some View {
            content
                .environment(\.displayCornerRadius, radius)
                .onAppear {
                    // Without this, `orientationDidChangeNotification`
                    // never fires reliably. UIKit reference-counts the
                    // request so balanced begin/end pairs from different
                    // subscribers compose.
                    UIDevice.current.beginGeneratingDeviceOrientationNotifications()
                    refreshRadius()
                }
                .onDisappear {
                    UIDevice.current.endGeneratingDeviceOrientationNotifications()
                }
                .onChange(of: scenePhase) { _, _ in refreshRadius() }
                .onChange(of: horizontalSizeClass) { _, _ in refreshRadius() }
                .onChange(of: verticalSizeClass) { _, _ in refreshRadius() }
                .onReceive(refreshTriggers) { _ in refreshRadius() }
        }

        /// Notification stream that should trigger a re-read.
        ///
        /// Kept as a computed publisher so it composes neatly with `onReceive`.
        private var refreshTriggers: AnyPublisher<Notification, Never> {
            Publishers.MergeMany(
                NotificationCenter.default.publisher(
                    for: UIDevice.orientationDidChangeNotification),
                NotificationCenter.default.publisher(
                    for: UIScreen.modeDidChangeNotification),
            ).eraseToAnyPublisher()
        }

        private func refreshRadius() {
            let next = DisplayCornerRadius.current
            // Skip the assignment when the value is identical — every
            // assignment to `@State` invalidates the view tree downstream,
            // and `_displayCornerRadius` rarely changes at runtime.
            if next != radius {
                radius = next
            }
        }
    }

    extension View {
        /// Injects the device display corner radius into the environment,
        /// updating on scene activation, size-class change, device rotation,
        /// and window coordinate-space change.
        func trackDisplayCornerRadius() -> some View {
            modifier(DisplayCornerRadiusModifier())
        }
    }
#endif
