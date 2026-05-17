import Foundation
import Synchronization

/// Witness for the in-memory edit clipboard that backs Copy / Paste in the.
///
/// editor. Replaces the former `EditorPresenter.copiedEditTransfer` private
/// `static var`.
///
/// Read via `@Dependency(\.editClipboard)` from `EditorPresenter`. The live
/// implementation backs the storage with a `Mutex` so two presenter
/// instances (e.g. detail + thumbnail strip) share the same clipboard
/// without process-global mutation.
///
/// `nonisolated` because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. The witness is a `Sendable`
/// value type whose closures may be invoked from any actor.
nonisolated struct PhotoEditClipboard: Sendable {
    var copy: @Sendable (PhotoEditTransfer) -> Void
    var paste: @Sendable () -> PhotoEditTransfer?
    var hasContents: @Sendable () -> Bool
}

nonisolated extension PhotoEditClipboard {
    /// Production wiring: a process-shared `Mutex` backing store so every.
    ///
    /// `EditorPresenter` reads the same clipboard. Behavior matches the
    /// former `static var copiedEditTransfer` exactly.
    static let live: PhotoEditClipboard = .mutexBacked()

    /// Per-test isolated empty clipboard. `testValue` defaults to this so
    /// tests that don't care about clipboard state get a deterministic,
    /// isolated instance — avoiding cross-test bleed and ambient state.
    static func ephemeral() -> PhotoEditClipboard { .mutexBacked() }

    private static func mutexBacked() -> PhotoEditClipboard {
        let storage = Mutex<PhotoEditTransfer?>(nil)
        return PhotoEditClipboard(
            copy: { transfer in storage.withLock { $0 = transfer } },
            paste: { storage.withLock { $0 } },
            hasContents: { storage.withLock { $0 != nil } }
        )
    }
}
