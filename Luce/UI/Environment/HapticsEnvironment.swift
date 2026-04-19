import SwiftUI

/// Abstract haptic feedback interface so views can be rendered in previews and
/// tests with an injected no-op implementation instead of forcing the real
/// `UIImpactFeedbackGenerator` instances.
///
/// The production implementation (`SystemHaptics`) forwards directly to
/// `HapticEngine`, which remains the single owner of the underlying generator
/// instances per Apple's "create once, reuse" guidance.
protocol Haptics: Sendable {
    /// Impact snap — drawer detent, zoom reset.
    func snap()
    /// Selection tick — slider crossing the baseline value.
    func tick()
    /// Light impact — preset applied, zoom step.
    func lightImpact()
    /// Success notification — export saved.
    func success()
    /// Warning notification — before a destructive action.
    func warning()
    /// Pre-warm the Taptic Engine for low-latency feedback.
    func prepare()
}

/// Production implementation — forwards to the existing `HapticEngine`.
///
/// Kept as a zero-sized struct so storing one in the environment costs nothing
/// and doesn't introduce reference semantics.
struct SystemHaptics: Haptics {
    func snap() { HapticEngine.snap() }
    func tick() { HapticEngine.tick() }
    func lightImpact() { HapticEngine.lightImpact() }
    func success() { HapticEngine.success() }
    func warning() { HapticEngine.warning() }
    func prepare() { HapticEngine.prepare() }
}

/// No-op implementation for previews and unit tests.
struct NoopHaptics: Haptics {
    func snap() {}
    func tick() {}
    func lightImpact() {}
    func success() {}
    func warning() {}
    func prepare() {}
}

extension EnvironmentValues {
    @Entry var haptics: any Haptics = SystemHaptics()
}
