#if canImport(UIKit)
import UIKit
#endif

/// Lightweight wrapper around system haptic feedback generators.
///
/// Each method maps to a documented HIG haptic pattern. All calls
/// are no-ops on platforms without a Taptic Engine (macOS, Simulator).
enum HapticEngine {

    /// Impact snap — use when a view snaps into place (drawer detent, zoom reset).
    static func snap() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    /// Light impact — use for subtle confirmations (preset applied, zoom step).
    static func lightImpact() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    /// Success notification — use when a significant task completes (export saved).
    static func success() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }

    /// Warning notification — use before a destructive action (reset all edits).
    static func warning() {
        #if canImport(UIKit)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}
