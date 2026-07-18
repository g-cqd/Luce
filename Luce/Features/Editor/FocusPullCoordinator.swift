import AemiConcurrency
import Foundation
import SwiftUI
import simd

/// Bridges a canvas tap to `FocusPullResolver` and writes the resolved
/// disparity (plus the UV the user picked) back onto the active
/// document's `EditParameters`.
///
/// Lives as a coordinator (not a view-local closure) because the tap
/// site collides three concerns — depth-source acquisition, async
/// resolver dispatch with cancellation, and the transient focus
/// reticle — that would otherwise leak GPU-readback plumbing into the
/// canvas's `body`.
///
/// ## UV convention
///
/// `uv` is the top-left origin normalised point inside the *image*
/// content rect — already letterbox-corrected by the caller. This is
/// the coordinate space `FocusPullResolver` expects, so the coordinator
/// is agnostic to the canvas's zoom / pan / aspect-fit transform.
///
/// ## Concurrency
///
/// `@MainActor @Observable`. Each tap supersedes any in-flight resolve
/// (cancel-before-launch) so a rapid burst can't queue stale writes;
/// only the latest tap reaches `EditParameters`.
@MainActor
@Observable
final class FocusPullCoordinator {
    // MARK: - Reticle

    /// Transient reticle anchor for the most recent successful tap.
    /// `nil` whenever the reticle should be invisible. The `id` lets
    /// SwiftUI animate in / out of a new anchor on rapid taps instead
    /// of cross-fading in place.
    struct Reticle: Equatable, Identifiable {
        let id = UUID()
        let uv: SIMD2<Float>
    }

    private(set) var reticle: Reticle?

    // MARK: - Private

    /// Writes go through `adjustments` (not directly to `EditParameters`)
    /// so a tap triggers the same pipeline re-enqueue + history commit
    /// as a slider move.
    private weak var session: EditorSession?
    private weak var adjustments: AdjustmentPresenter?

    /// Shared `MetalContext` from the same DI key as the pipeline, so
    /// the resolver's `.private`-storage staging blit reuses the app's
    /// command queue.
    private let metal: MetalContext

    /// Documented entry point for any future non-Photos depth provider.
    /// The live witness today returns `nil`, so the gesture installs
    /// and silently no-ops until the import pipeline grows depth
    /// extraction.
    private let depthSource: DepthSource

    private var activeTask: Task<Void, Never>?
    private var reticleDismissTask: Task<Void, Never>?

    /// Clock driving the reticle-dismiss delay. Production passes
    /// `ContinuousClock()` (default); tests inject a `TestClock`.
    private let clock: any Clock<Duration>

    /// Spawn seam for the resolve and reticle-dismiss tasks.
    private let taskProvider: any TaskProvider

    /// Matches Photos.app's tap-to-focus indicator; short enough that a
    /// quick second tap supersedes the previous reticle before the user
    /// perceives an overlap.
    private static let reticleDuration: Duration = .milliseconds(500)

    // MARK: - Init

    init(
        session: EditorSession,
        adjustments: AdjustmentPresenter,
        metal: MetalContext,
        depthSource: DepthSource,
        clock: any Clock<Duration> = ContinuousClock(),
        taskProvider: any TaskProvider = DefaultTaskProvider()
    ) {
        self.session = session
        self.adjustments = adjustments
        self.metal = metal
        self.depthSource = depthSource
        self.clock = clock
        self.taskProvider = taskProvider
    }

    isolated deinit {
        activeTask?.cancel()
        reticleDismissTask?.cancel()
    }

    // MARK: - Tap entry

    /// Resolve → write → reticle for a single tap. Cancels any in-flight
    /// resolve so a rapid double-tap can't write the older disparity on
    /// top of the fresher one when readbacks complete out of order.
    ///
    /// - Parameter uv: Top-left origin normalised point inside the
    ///   *image* content rect, i.e. after the canvas's aspect-fit /
    ///   zoom / pan transform has been inverted.
    func handleTap(uv: SIMD2<Float>) {
        guard let session else { return }

        activeTask?.cancel()
        activeTask = taskProvider.task(role: .work) { [weak self] in
            guard let self else { return }
            await self.resolveAndWrite(uv: uv, session: session)
        }
    }

    // MARK: - Implementation

    private func resolveAndWrite(uv: SIMD2<Float>, session: EditorSession) async {
        // `currentDepthData` is loaded lazily on photo install; `nil`
        // here is the documented "no depth" silent no-op.
        let depthData = session.currentDepthData

        let disparity = await FocusPullResolver.resolveDisparity(
            at: uv,
            depthData: depthData,
            metal: metal
        )

        // Re-check cancellation after the await — a fresher tap may
        // have raced us to the readback.
        guard !Task.isCancelled else { return }
        guard let disparity else { return }

        // Both fields are unconditional writes — call-site gating
        // already decided at least one of Aperture / QuickBokeh wants
        // the focus pull, and the other effect's snapshot ignores its
        // focus field when its enable flag is off.
        //
        // `apertureFocusDisparity` rides the typed `updateRenderedParameter`
        // intent so it inherits the enqueue + history chain. The
        // `SIMD2<Float>` `quickBokehFocusPoint` has no typed intent —
        // mirror the `Bool` overload's body inline.
        adjustments?.updateRenderedParameter(\.apertureFocusDisparity, to: disparity)

        // `QuickBokehEffect.focusRect` uses Core Image's bottom-left
        // origin; flip Y once here so downstream effects see the
        // convention they document.
        session.document.parameters.quickBokehFocusPoint = SIMD2<Float>(uv.x, 1 - uv.y)
        session.scheduleSnapshotEnqueue()
        adjustments?.commitCurrentSnapshotToHistory()

        showReticle(at: uv)
    }

    // MARK: - Reticle lifecycle

    private func showReticle(at uv: SIMD2<Float>) {
        reticle = Reticle(uv: uv)
        reticleDismissTask?.cancel()
        // Capture the clock before the `[weak self]` closure — the
        // dismiss sleep must not depend on `self` surviving the wait.
        let clock = self.clock
        reticleDismissTask = taskProvider.task(role: .work) { [weak self] in
            try? await clock.sleep(for: Self.reticleDuration)
            guard !Task.isCancelled else { return }
            self?.reticle = nil
        }
    }

    /// Test-only hook. Drives the private reticle lifecycle directly
    /// so unit tests can exercise the clock-driven dismissal without
    /// a depth fixture — the public `handleTap` path only reaches
    /// `showReticle` after resolving real disparity. Mirrors
    /// `HQViewportController.setOverlayForTesting`.
    ///
    /// Not `#if DEBUG`-gated: the CI Release lane builds the whole test
    /// target in `-configuration Release` (DEBUG undefined), and this
    /// `internal` hook is referenced by `FocusPullCoordinatorTests`. It has
    /// no external surface and is dead-stripped from the shipping app.
    func showReticleForTesting(at uv: SIMD2<Float>) {
        showReticle(at: uv)
    }
}
