import SwiftUI

/// Owns auto-hiding-chrome state for the fullscreen canvas. Tracks
/// `isVisible` and a 2.2-second hide timer; under Reduce Motion the
/// timer is skipped entirely so chrome stays put until the user
/// toggles it manually.
///
/// Animation policy lives at the call site: the controller exposes
/// plain imperative methods and the view wraps mutations in
/// `withAnimation` based on Reduce Motion. The hide `Task` is
/// `@ObservationIgnored` so cancel / replace doesn't invalidate views.
@MainActor
@Observable
final class ChromeController {
    var isVisible: Bool = true

    @ObservationIgnored
    private var hideTask: Task<Void, Never>?

    /// Monotonic stamp for the active hide task. A task whose generation
    /// no longer matches the current one is stale and bails on wake.
    @ObservationIgnored
    private var generation: UInt = 0

    private static let hideDelay: Duration = .seconds(2.2)

    /// Flip visibility, re-arming the hide timer when becoming visible
    /// (skipped under Reduce Motion). The caller wraps the state read-back
    /// in `withAnimation` if desired; this method mutates `isVisible`
    /// directly.
    func toggle(reduceMotion: Bool) {
        cancel()
        isVisible.toggle()
        if isVisible {
            scheduleHide(reduceMotion: reduceMotion)
        }
    }

    /// Schedule a hide after the 2.2s delay. Bails under Reduce Motion
    /// so the chrome never disappears on its own.
    func scheduleHide(reduceMotion: Bool) {
        cancel()
        guard !reduceMotion else { return }
        generation &+= 1
        let stamp = generation
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.hideDelay)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            // A later cancel / reset / reschedule must invalidate us
            // even if the sleep already completed.
            guard self.generation == stamp else { return }
            self.isVisible = false
            self.hideTask = nil
        }
    }

    /// Cancel any pending hide. Does not change `isVisible`.
    func cancel() {
        hideTask?.cancel()
        hideTask = nil
        generation &+= 1
    }

    /// Cancel any pending hide and force chrome back to visible — used
    /// when exiting fullscreen so the next entry starts clean.
    func reset() {
        cancel()
        isVisible = true
    }
}
