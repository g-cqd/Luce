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
            case .displayP3: CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
            case .sRGB: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        }
    }
}

/// User-facing app preferences.
///
/// Persisted via `UserDefaults` so settings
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
        var hapticsEnabled: Bool
        var showHistogram: Bool
        var hslImplementation: HSLImplementation
    }

    private enum Keys {
        static let previewColorSpace = "settings.preview.colorSpace"
        static let disableHDRRendering = "settings.preview.disableHDR"
        static let hapticsEnabled = "settings.feedback.hapticsEnabled"
        static let showHistogram = "settings.canvas.showHistogram"
        static let hslImplementation = "settings.pipeline.hslImplementation"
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

    /// Master switch for tactile feedback.
    ///
    /// When `false`, the `SystemHaptics`
    /// implementation no-ops every call so the editor stays silent — useful
    /// in libraries, classrooms, and for users who find the per-frame
    /// slider ticks distracting. Default `true`, matching HIG's "feedback
    /// helps people know what's happening" guidance while still honoring
    /// the HIG's parallel "make haptics optional" rule.
    var hapticsEnabled: Bool {
        get { state.withLock { $0.hapticsEnabled } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.hapticsEnabled != newValue else { return false }
                current.hapticsEnabled = newValue
                return true
            }
            if didChange {
                defaults.set(newValue, forKey: Keys.hapticsEnabled)
            }
        }
    }

    /// Whether the canvas chrome shows the live RGB histogram overlay.
    ///
    /// Off by default — most users don't want a histogram on by default;
    /// power users toggle it via the canvas chrome.
    var showHistogram: Bool {
        get { state.withLock { $0.showHistogram } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.showHistogram != newValue else { return false }
                current.showHistogram = newValue
                return true
            }
            if didChange {
                defaults.set(newValue, forKey: Keys.showHistogram)
            }
        }
    }

    /// Which HSL rendering strategy `HSLEffect` dispatches to.
    ///
    /// Changing
    /// this requires re-enqueuing the current snapshot for the new
    /// implementation to take effect — `EditorPresenter` observes and
    /// re-enqueues via the Pipeline Settings sheet's `onChange`.
    /// Default `.colorCube`.
    var hslImplementation: HSLImplementation {
        get { state.withLock { $0.hslImplementation } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.hslImplementation != newValue else { return false }
                current.hslImplementation = newValue
                return true
            }
            if didChange {
                defaults.set(newValue.rawValue, forKey: Keys.hslImplementation)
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

        // `bool(forKey:)` returns `false` for absent keys; we want
        // haptics enabled by default, so flip the default when absent.
        let initialHaptics: Bool = {
            if defaults.object(forKey: Keys.hapticsEnabled) == nil { return true }
            return defaults.bool(forKey: Keys.hapticsEnabled)
        }()

        let initialHSL: HSLImplementation = {
            if let raw = defaults.string(forKey: Keys.hslImplementation),
                let value = HSLImplementation(rawValue: raw)
            {
                return value
            }
            return .colorCube
        }()

        self.state = Mutex(
            State(
                previewColorSpace: initialColorSpace,
                disableHDRRendering: defaults.bool(forKey: Keys.disableHDRRendering),
                hapticsEnabled: initialHaptics,
                showHistogram: defaults.bool(forKey: Keys.showHistogram),
                hslImplementation: initialHSL
            )
        )
    }
}
