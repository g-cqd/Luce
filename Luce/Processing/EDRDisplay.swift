import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Live EDR (Extended Dynamic Range) headroom reading for the active.
///
/// scene. Used to gate HDR rendering: when the display has no headroom
/// beyond SDR (`headroom <= 1.0`), HDR-flagged adjustments would be
/// invisible or actively misleading, so the pipeline forces them off
/// regardless of the user's `disableHDRRendering` preference.
///
/// Apple sample-code reference: *Determining support for EDR values*
/// (Metal). The HIG color article makes this case explicitly: *"Test
/// your app on different devices."*
///
/// `@MainActor` because `UIApplication.connectedScenes` and the
/// `UIScreen` properties it transitively reaches all require it.
@MainActor
enum EDRDisplay {
    /// Current potential EDR headroom for the foreground scene. `1.0`
    /// means SDR; anything above means the display can drive brighter
    /// pixels than the SDR white point.
    ///
    /// Returns `1.0` when no `UIWindowScene` is reachable (background,
    /// extension contexts, unit tests on non-iOS hosts) — the safe
    /// SDR fallback that gates `lacksHeadroom` to `true`.
    ///
    /// Apple explicitly discourages `UIScreen.main` (multi-display +
    /// Catalyst incorrectness), so we resolve the screen through the
    /// active window scene only.
    static var potentialHeadroom: CGFloat {
        #if canImport(UIKit)
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            let scene =
                scenes.first(where: { $0.activationState == .foregroundActive })
                ?? scenes.first
            return scene?.screen.potentialEDRHeadroom ?? 1.0
        #else
            return 1.0
        #endif
    }

    /// `true` when the display has no usable EDR headroom and HDR
    /// rendering should be forced off, regardless of user preference.
    static var lacksHeadroom: Bool {
        potentialHeadroom <= 1.0 + 0.001
    }

    /// Live EDR headroom for the foreground scene — the ceiling the.
    ///
    /// renderer can drive *right now*. Lower than `potentialHeadroom`
    /// when the system is throttling (thermals, ambient brightness,
    /// content power). Read at render time as the `targetHeadroom`
    /// argument to `CIFilter.toneMapHeadroom()` so HDR output never
    /// overshoots what the display can show.
    ///
    /// Returns `1.0` when no `UIWindowScene` is reachable.
    static var currentHeadroom: CGFloat {
        #if canImport(UIKit)
            let scenes = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
            let scene =
                scenes.first(where: { $0.activationState == .foregroundActive })
                ?? scenes.first
            return scene?.screen.currentEDRHeadroom ?? 1.0
        #else
            return 1.0
        #endif
    }
}
