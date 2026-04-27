import CoreGraphics
import Foundation
import ImageIO
import Synchronization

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
///
/// Read via `@Dependency(\.appSettings)` from `EditorPresenter` and
/// `EditorSession`. The class is `nonisolated Sendable`: stored state lives
/// behind a `Mutex` so reads and writes are safe from any actor (the
/// rendering pipeline performs reads off the main actor).
///
/// `@Observable` was removed in Phase 2 of the DI refactor — no view binds
/// to `AppSettings` today, and a future settings UI should wrap this store
/// in a `@MainActor @Observable` view-model rather than re-attach
/// observation here. See `Docs/ADR-001-DependencyInjection.md`.
nonisolated final class AppSettings: Sendable {

    private struct State: Sendable {
        var previewColorSpace: PreviewColorSpace
        var disableHDRRendering: Bool
    }

    private enum Keys {
        static let previewColorSpace = "settings.preview.colorSpace"
        static let disableHDRRendering = "settings.preview.disableHDR"
    }

    private let state: Mutex<State>

    /// `UserDefaults` is documented thread-safe but not formally
    /// `Sendable` in the SDK. `nonisolated(unsafe)` reflects the runtime
    /// guarantee without leaking `@unchecked Sendable` onto the whole
    /// class — every other member is genuinely Sendable through the
    /// `Mutex`.
    nonisolated(unsafe) private let defaults: UserDefaults

    var previewColorSpace: PreviewColorSpace {
        get { state.withLock { $0.previewColorSpace } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.previewColorSpace != newValue else { return false }
                current.previewColorSpace = newValue
                return true
            }
            if didChange {
                defaults.set(newValue.rawValue, forKey: Keys.previewColorSpace)
            }
        }
    }

    var disableHDRRendering: Bool {
        get { state.withLock { $0.disableHDRRendering } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.disableHDRRendering != newValue else { return false }
                current.disableHDRRendering = newValue
                return true
            }
            if didChange {
                defaults.set(newValue, forKey: Keys.disableHDRRendering)
            }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let initialColorSpace: PreviewColorSpace = {
            if let raw = defaults.string(forKey: Keys.previewColorSpace),
                let value = PreviewColorSpace(rawValue: raw)
            {
                return value
            }
            return .displayP3
        }()

        self.state = Mutex(
            State(
                previewColorSpace: initialColorSpace,
                disableHDRRendering: defaults.bool(forKey: Keys.disableHDRRendering)
            )
        )
    }
}
