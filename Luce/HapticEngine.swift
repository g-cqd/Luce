#if canImport(UIKit)
    import UIKit
#endif

/// Lightweight wrapper around system haptic feedback generators.
///
/// Each method maps to a documented HIG haptic pattern. All calls
/// are no-ops on platforms without a Taptic Engine (macOS, Simulator).
///
/// Generators are created once and reused per Apple's guidance:
/// create early, call `prepare()` before triggering, reuse across events.
enum HapticEngine {
    #if canImport(UIKit)
        private static let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
        private static let lightImpactGen = UIImpactFeedbackGenerator(style: .light)
        private static let selectionGen = UISelectionFeedbackGenerator()
        private static let notificationGen = UINotificationFeedbackGenerator()
    #endif

    /// Impact snap — use when a view snaps into place (drawer detent, zoom reset).
    static func snap() {
        #if canImport(UIKit)
            mediumImpact.impactOccurred()
        #endif
    }

    /// Selection tick — use for subtle value feedback (slider crossing default value).
    static func tick() {
        #if canImport(UIKit)
            selectionGen.selectionChanged()
        #endif
    }

    /// Light impact — use for subtle confirmations (preset applied, zoom step).
    static func lightImpact() {
        #if canImport(UIKit)
            lightImpactGen.impactOccurred()
        #endif
    }

    /// Success notification — use when a significant task completes (export saved).
    static func success() {
        #if canImport(UIKit)
            notificationGen.notificationOccurred(.success)
        #endif
    }

    /// Warning notification — use before a destructive action (reset all edits).
    static func warning() {
        #if canImport(UIKit)
            notificationGen.notificationOccurred(.warning)
        #endif
    }

    /// Pre-warms the Taptic Engine for lower-latency feedback.
    ///
    /// Call during view setup or before a gesture sequence begins.
    static func prepare() {
        #if canImport(UIKit)
            mediumImpact.prepare()
            lightImpactGen.prepare()
            selectionGen.prepare()
            notificationGen.prepare()
        #endif
    }
}
