import Dependencies

/// `DependencyKey` registration for `PhotoEditClipboard`.
///
/// `testValue` defaults to a fresh `ephemeral()` clipboard rather than
/// `.unimplemented`. The clipboard is stateful and intentionally read by
/// `canPasteEdits` on every UI tick — defaulting to unimplemented would
/// force every presenter test to override `\.editClipboard`. Tests that
/// care about copy/paste semantics can still inject their own instance via
/// `withDependencies`.
nonisolated extension PhotoEditClipboard: DependencyKey {
    static let liveValue: PhotoEditClipboard = .live
    static var previewValue: PhotoEditClipboard { .ephemeral() }
    static var testValue: PhotoEditClipboard { .ephemeral() }
}

extension DependencyValues {
    /// Read via `@Dependency(\.editClipboard)` from `EditorPresenter`. See
    /// `Docs/ADR-001-DependencyInjection.md` for the conventions.
    nonisolated var editClipboard: PhotoEditClipboard {
        get { self[PhotoEditClipboard.self] }
        set { self[PhotoEditClipboard.self] = newValue }
    }
}
