import Dependence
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
/// when the user-facing `AppSettings.hapticsEnabled` toggle is on. When
/// the user has muted haptics, every call no-ops so the editor stays
/// silent.
///
/// HIG `Playing haptics`: *"Make haptics optional. Let people turn off
/// or mute haptics, and make sure people can still enjoy your app or
/// game without them."*
///
/// Kept as a zero-sized struct so storing one in the environment costs
/// nothing and doesn't introduce reference semantics. The settings read
/// goes through Dependence so previews and tests resolve to the same
/// ephemeral `AppSettings` the rest of the editor sees.
struct SystemHaptics: Haptics {
    private var isEnabled: Bool {
        @Dependency(\.appSettings) var settings
        return settings.hapticsEnabled
    }

    func snap() { if isEnabled { HapticEngine.snap() } }
    func tick() { if isEnabled { HapticEngine.tick() } }
    func lightImpact() { if isEnabled { HapticEngine.lightImpact() } }
    func success() { if isEnabled { HapticEngine.success() } }
    func warning() { if isEnabled { HapticEngine.warning() } }
    func prepare() { if isEnabled { HapticEngine.prepare() } }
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
