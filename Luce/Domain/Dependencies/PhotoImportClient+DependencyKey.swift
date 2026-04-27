import Dependencies

/// `DependencyKey` registration for `PhotoImportClient`.
///
/// `liveValue` is the production wiring used by `LuceApp`. `previewValue`
/// and `testValue` live alongside the `.preview` / `.unimplemented`
/// factories in `Luce/UI/Previews/Fixtures/FakeServices.swift` so the
/// non-shipping fixtures stay in the previews-only file.
///
/// `nonisolated` conformance — required because the project default is
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. The witness is a
/// `Sendable` value type and must be reachable from any actor.
nonisolated extension PhotoImportClient: DependencyKey {
    static let liveValue: PhotoImportClient = .live
    static let previewValue: PhotoImportClient = .preview
    static let testValue: PhotoImportClient = .unimplemented
}

extension DependencyValues {
    /// Read via `@Dependency(\.photoImport)` from `EditorPresenter`. See
    /// `Docs/ADR-001-DependencyInjection.md` for the conventions.
    ///
    /// `nonisolated` is required because the project default is
    /// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`. Without it, the
    /// keypath `\.photoImport` would be MainActor-bound and non-Sendable,
    /// which breaks `@Dependency`'s storage on `@MainActor` presenters.
    nonisolated var photoImport: PhotoImportClient {
        get { self[PhotoImportClient.self] }
        set { self[PhotoImportClient.self] = newValue }
    }
}
