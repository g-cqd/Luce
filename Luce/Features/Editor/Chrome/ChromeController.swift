import SwiftUI

/// Owns auto-hiding-chrome state for the fullscreen canvas.
///
/// Tracks visibility and a 2.2-second hide timer, and respects the caller's
/// `accessibilityReduceMotion` flag: when Reduce Motion is on, the timer is
/// skipped entirely so chrome stays put until the user toggles it manually.
///
/// Design note — animation ownership:
/// The controller owns state only (`isVisible` + the hide `Task`). The view
/// wraps mutations in `withAnimation` at the call site, because the appropriate
/// animation curve (`easeInOut(duration: 0.2)`) is a SwiftUI concern, and
/// animating from the controller would force it to import timing policy that
/// properly belongs to the presentation layer. The controller exposes plain
/// imperative methods; the caller decides whether to wrap each state write in
/// `withAnimation` based on Reduce Motion.
///
/// The stored timer `Task` is marked `@ObservationIgnored` so mutations to it
/// don't trigger spurious SwiftUI invalidations — only `isVisible` is observed.
@MainActor
@Observable
final class ChromeController {
    /// Whether the fullscreen chrome (exit button, etc.) is currently visible.
    ///
    /// The view reads this to drive its overlay and wraps writes in
    /// `withAnimation` when Reduce Motion is off.
    var isVisible: Bool = true

    /// The pending hide task, if one is scheduled.
    ///
    /// Kept out of the observation
    /// graph so cancelling / replacing it doesn't invalidate any views.
    @ObservationIgnored
    private var hideTask: Task<Void, Never>?

    /// The monotonically-increasing generation stamp for the active hide task.
    ///
    /// A task whose generation no longer matches the controller's current
    /// generation is stale and must bail out on wake.
    @ObservationIgnored
    private var generation: UInt = 0

    /// How long to wait before auto-hiding.
    ///
    /// Matches the original inline
    /// implementation in `EditorView.scheduleChromeHide`.
    private static let hideDelay: Duration = .seconds(2.2)

    /// Flip visibility.
    ///
    /// When flipping to visible and Reduce Motion is off,
    /// the caller should also animate the change; after the flip the hide
    /// timer is re-armed (or skipped under Reduce Motion).
    ///
    /// The caller is responsible for wrapping the state read-back in
    /// `withAnimation` if desired; this method mutates `isVisible` directly.
    func toggle(reduceMotion: Bool) {
        cancel()
        isVisible.toggle()
        if isVisible {
            scheduleHide(reduceMotion: reduceMotion)
        }
    }

    /// Schedule a hide after the 2.2s delay.
    ///
    /// Bails immediately under Reduce
    /// Motion so the chrome never disappears on its own.
    func scheduleHide(reduceMotion: Bool) {
        cancel()
        guard !reduceMotion else { return }
        generation &+= 1
        let stamp = generation
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.hideDelay)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            // Re-check generation: a later cancel / reset / reschedule must
            // invalidate us even if the sleep already completed.
            guard self.generation == stamp else { return }
            self.isVisible = false
            self.hideTask = nil
        }
    }

    /// Cancel any pending hide.
    ///
    /// Does not change `isVisible`.
    func cancel() {
        hideTask?.cancel()
        hideTask = nil
        generation &+= 1
    }

    /// Cancel any pending hide and force chrome back to visible.
    ///
    /// Used when
    /// exiting fullscreen so the next entry starts from a clean state.
    func reset() {
        cancel()
        isVisible = true
    }
}
