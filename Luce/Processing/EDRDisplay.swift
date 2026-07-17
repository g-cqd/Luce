import SwiftUI

#if canImport(UIKit)
    import UIKit
#endif

/// Live EDR headroom reading for the active scene. Gates HDR rendering:
/// when the display has no headroom beyond SDR (`headroom <= 1.0`), HDR
/// adjustments are invisible or misleading and the pipeline forces them
/// off regardless of `AppSettings.disableHDRRendering`.
///
/// Apple sample: *Determining support for EDR values* (Metal).
///
/// `@MainActor` because `UIApplication.connectedScenes` and the
/// `UIScreen` properties it reaches all require it.
@MainActor
enum EDRDisplay {
    /// `1.0` = SDR; anything above means the display can drive brighter
    /// pixels than the SDR white point. Returns `1.0` when no
    /// `UIWindowScene` is reachable (background, extension contexts,
    /// non-iOS unit tests) — the safe SDR fallback.
    ///
    /// Resolves through the active window scene rather than the
    /// discouraged `UIScreen.main` (multi-display / Catalyst correctness).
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

    /// Ceiling the renderer can drive *right now*. Lower than
    /// `potentialHeadroom` when the system is throttling (thermals,
    /// ambient brightness, content power). Read at render time as
    /// `CIFilter.toneMapHeadroom()`'s `targetHeadroom` so HDR output
    /// never overshoots what the display can show.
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
