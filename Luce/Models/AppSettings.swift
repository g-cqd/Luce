import CoreGraphics
import Foundation
import ImageIO
import Synchronization

/// Color space the on-screen preview is rendered into. The pipeline
/// always works in Extended Linear Display P3; this only affects the
/// final CGImage handed to SwiftUI.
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

/// User-facing app preferences, persisted via `UserDefaults`.
///
/// Read through `@Dependency(\.appSettings)` from `EditorPresenter` and
/// `EditorSession`. State lives behind a `Mutex` so reads/writes are
/// safe from any actor (the rendering pipeline reads off the main
/// actor).
///
/// Not `@Observable`: no view binds to this store directly today. A
/// future settings UI should wrap it in a `@MainActor @Observable`
/// view-model rather than re-attach observation here.
/// See `Docs/ADR-001-DependencyInjection.md`.
nonisolated final class AppSettings: Sendable {
    private struct State: Sendable {
        var previewColorSpace: PreviewColorSpace
        var disableHDRRendering: Bool
        var hapticsEnabled: Bool
        var showHistogram: Bool
        var hslImplementation: HSLImplementation
        var allowDepthAIFallback: Bool
        var forceNativeRAWEngine: Bool
    }

    private enum Keys {
        static let previewColorSpace = "settings.preview.colorSpace"
        static let disableHDRRendering = "settings.preview.disableHDR"
        static let hapticsEnabled = "settings.feedback.hapticsEnabled"
        static let showHistogram = "settings.canvas.showHistogram"
        static let hslImplementation = "settings.pipeline.hslImplementation"
        static let allowDepthAIFallback = "settings.depth.allowAIFallback"
        static let forceNativeRAWEngine = "settings.raw.forceNativeEngine"
    }

    private let state: Mutex<State>

    /// `UserDefaults` is documented thread-safe but lacks a `Sendable`
    /// annotation; `nonisolated(unsafe)` keeps the rest of the class
    /// genuinely `Sendable` through the `Mutex`.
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

    /// `false` makes `SystemHaptics` no-op every call (silent editor
    /// for libraries, classrooms, or users who find slider ticks
    /// distracting). Default `true`.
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

    /// Live RGB histogram overlay on the canvas. Off by default; power
    /// users toggle it from canvas chrome.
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

    /// HSL rendering strategy. Changes require re-enqueuing the
    /// current snapshot — `EditorPresenter` does this from the Pipeline
    /// Settings sheet's `onChange`. Default `.colorCube`.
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

    /// Synthesise a foreground mask via Vision on photos without
    /// captured depth. Adds ~100-300 ms first-use latency per photo;
    /// off by default.
    ///
    /// Resolved at install time in
    /// `EditorSession.loadDepthDataForCurrentDocument` — flipping the
    /// toggle does not retro-fit in-flight payloads. Re-opening the
    /// photo runs the resolver again.
    ///
    /// TODO: Surface a Toggle in Settings once a screen exists.
    /// Currently only reachable via UserDefaults
    /// (`settings.depth.allowAIFallback`).
    var allowDepthAIFallback: Bool {
        get { state.withLock { $0.allowDepthAIFallback } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.allowDepthAIFallback != newValue else { return false }
                current.allowDepthAIFallback = newValue
                return true
            }
            if didChange {
                defaults.set(newValue, forKey: Keys.allowDepthAIFallback)
            }
        }
    }

    /// Requires RAW preview and rendered export to use Luce's native DNG engine.
    /// Unsupported metadata, settings, or Metal failures become explicit errors
    /// instead of selecting the Core Image compatibility decoder.
    var forceNativeRAWEngine: Bool {
        get { state.withLock { $0.forceNativeRAWEngine } }
        set {
            let didChange = state.withLock { current -> Bool in
                guard current.forceNativeRAWEngine != newValue else { return false }
                current.forceNativeRAWEngine = newValue
                return true
            }
            if didChange {
                defaults.set(newValue, forKey: Keys.forceNativeRAWEngine)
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

        // `bool(forKey:)` returns `false` for absent keys, but haptics
        // default to `true` — branch on `object(forKey:)` to detect.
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
                hslImplementation: initialHSL,
                allowDepthAIFallback: defaults.bool(forKey: Keys.allowDepthAIFallback),
                forceNativeRAWEngine: defaults.bool(forKey: Keys.forceNativeRAWEngine)
            )
        )
    }
}
