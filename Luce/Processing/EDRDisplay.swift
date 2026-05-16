import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Live EDR (Extended Dynamic Range) headroom reading for the active
/// scene. Used to gate HDR rendering: when the display has no headroom
/// beyond SDR (`headroom <= 1.0`), HDR-flagged adjustments would be
/// invisible or actively misleading, so the pipeline forces them off
/// regardless of the user's `disableHDRRendering` preference.
///
/// Apple sample-code reference: *Determining support for EDR values*
/// (Metal). The HIG color article makes this case explicitly: *"Test
/// your app on different devices."*
///
/// `@MainActor` because every API path (`UIScreen.main`,
/// `connectedScenes`) requires it.
@MainActor
enum EDRDisplay {

    /// Current potential EDR headroom for the foreground scene. `1.0`
    /// means SDR; anything above means the display can drive brighter
    /// pixels than the SDR white point. Returns `1.0` on platforms
    /// where the API is unavailable (non-iOS hosts during unit tests).
    static var potentialHeadroom: CGFloat {
        #if canImport(UIKit)
            if let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first
            {
                return scene.screen.potentialEDRHeadroom
            }
            return UIScreen.main.potentialEDRHeadroom
        #else
            return 1.0
        #endif
    }

    /// `true` when the display has no usable EDR headroom and HDR
    /// rendering should be forced off, regardless of user preference.
    static var lacksHeadroom: Bool {
        potentialHeadroom <= 1.0 + 0.001
    }
}
