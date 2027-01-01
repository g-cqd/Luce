import AemiRuntime
import AemiTestKit
import Testing

@testable import Luce

/// Deterministic tests for `ChromeController`'s auto-hide timer, driven
/// by an injected `TestClock` + `TaskProviderSpy` — no wall-clock waits
/// on the 2.2 s hide delay.
@Suite("ChromeController")
struct ChromeControllerTests {
    // MARK: - Hide after delay

    @MainActor
    @Test func scheduleHideHidesAfterDelay() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)
        #expect(controller.isVisible == true)

        controller.scheduleHide(reduceMotion: false)
        #expect(spy.spawnedCount == 1)

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .seconds(2.2))
        try await spy.waitForAllTasks()

        #expect(controller.isVisible == false)
    }

    // MARK: - Cancel between schedule and deadline

    @MainActor
    @Test func cancelBetweenScheduleAndDeadlineKeepsChromeVisible() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)

        controller.scheduleHide(reduceMotion: false)
        try await clock.waitForSleepers(atLeast: 1)
        controller.cancel()
        clock.advance(by: .seconds(2.2))
        try await spy.waitForAllTasks()

        #expect(controller.isVisible == true)
    }

    // MARK: - Reschedule replaces pending hide

    @MainActor
    @Test func rescheduleReplacesPendingHide() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)

        controller.scheduleHide(reduceMotion: false)
        try await clock.waitForSleepers(atLeast: 1)

        // Re-arming cancels the queued sleeper and spawns a fresh task;
        // only the replacement may hide the chrome.
        controller.scheduleHide(reduceMotion: false)
        #expect(spy.spawnedCount == 2)

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .seconds(2.2))
        try await spy.waitForAllTasks()

        #expect(controller.isVisible == false)
    }

    // MARK: - Reduce Motion

    @MainActor
    @Test func reduceMotionNeverSchedulesAHide() {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)

        controller.scheduleHide(reduceMotion: true)

        #expect(spy.spawnedCount == 0)
        #expect(controller.isVisible == true)
    }

    // MARK: - Toggle

    @MainActor
    @Test func toggleHidesImmediatelyAndRearmsOnShow() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)

        // Visible → hidden: immediate, no timer.
        controller.toggle(reduceMotion: false)
        #expect(controller.isVisible == false)
        #expect(spy.spawnedCount == 0)

        // Hidden → visible: re-arms the hide timer.
        controller.toggle(reduceMotion: false)
        #expect(controller.isVisible == true)
        #expect(spy.spawnedCount == 1)

        try await clock.waitForSleepers(atLeast: 1)
        clock.advance(by: .seconds(2.2))
        try await spy.waitForAllTasks()

        #expect(controller.isVisible == false)
    }

    // MARK: - Reset

    @MainActor
    @Test func resetCancelsPendingHideAndForcesVisible() async throws {
        let clock = TestClock()
        let spy = TaskProviderSpy(defaultTimeout: .seconds(5))
        let controller = ChromeController(clock: clock, taskProvider: spy)

        controller.toggle(reduceMotion: false)  // hidden
        controller.toggle(reduceMotion: false)  // visible + timer armed
        try await clock.waitForSleepers(atLeast: 1)

        controller.reset()
        clock.advance(by: .seconds(2.2))
        try await spy.waitForAllTasks()

        #expect(controller.isVisible == true)
    }
}
