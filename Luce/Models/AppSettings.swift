import CoreGraphics
import Foundation
import ImageIO
import Observation

/// Color space the on-screen preview is rendered into.
///
/// The processing pipeline always works in Extended Linear Display P3 — this
/// only affects the final CGImage handed to SwiftUI for display.
enum PreviewColorSpace: String, CaseIterable, Identifiable, Sendable {
    case displayP3
    case sRGB

    var id: String { rawValue }

    var displayName: String {
        switch self {
            case .displayP3: "Display P3"
            case .sRGB: "sRGB"
        }
    }

    var cgColorSpace: CGColorSpace {
        switch self {
            case .displayP3: CGColorSpace(name: CGColorSpace.displayP3)!
            case .sRGB: CGColorSpace(name: CGColorSpace.sRGB)!
        }
    }
}

/// User-facing app preferences. Persisted via `UserDefaults` so settings
/// survive app launches.
///
/// Currently exposed:
/// - **Preview color space** — switch the on-screen render target between
///   Display P3 (default, wide-gamut) and sRGB (for users on legacy panels
///   or who explicitly want a constrained preview).
/// - **Disable HDR rendering** — force `hdrEnabled = false` for the render
///   pipeline regardless of the per-photo edit. The slider value is still
///   preserved in the edit so re-enabling brings it back.
@Observable
@MainActor
final class AppSettings {

    static let shared = AppSettings()

    private enum Keys {
        static let previewColorSpace = "settings.preview.colorSpace"
        static let disableHDRRendering = "settings.preview.disableHDR"
    }

    private let defaults: UserDefaults

    var previewColorSpace: PreviewColorSpace {
        didSet {
            guard previewColorSpace != oldValue else { return }
            defaults.set(previewColorSpace.rawValue, forKey: Keys.previewColorSpace)
        }
    }

    var disableHDRRendering: Bool {
        didSet {
            guard disableHDRRendering != oldValue else { return }
            defaults.set(disableHDRRendering, forKey: Keys.disableHDRRendering)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Keys.previewColorSpace),
            let value = PreviewColorSpace(rawValue: raw)
        {
            self.previewColorSpace = value
        } else {
            self.previewColorSpace = .displayP3
        }
        self.disableHDRRendering = defaults.bool(forKey: Keys.disableHDRRendering)
    }
}
