import Foundation
import Synchronization

/// Witness for the in-memory edit clipboard that backs Copy / Paste
/// in the editor. The live implementation is `Mutex`-backed so two
/// presenter instances (e.g. detail + thumbnail strip) share one
/// clipboard without process-global mutation.
///
/// `nonisolated` because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`; the witness is a
/// `Sendable` value type whose closures may be invoked from any actor.
nonisolated struct PhotoEditClipboard: Sendable {
    var copy: @Sendable (PhotoEditTransfer) -> Void
    var paste: @Sendable () -> PhotoEditTransfer?
    var hasContents: @Sendable () -> Bool
}

nonisolated extension PhotoEditClipboard {
    /// Production wiring: a process-shared `Mutex` backing store so
    /// every `EditorPresenter` reads the same clipboard.
    static let live: PhotoEditClipboard = .mutexBacked()

    /// Per-call isolated empty clipboard. `testValue` defaults to this
    /// so tests get a deterministic instance and avoid cross-test bleed.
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
