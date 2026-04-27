import Foundation

/// Typed bag of callbacks for the Import action group.
///
/// Hosts construct one of these (typically inside
/// `EditorActionModelBuilder`) and hand it to `ImportGroup`. Splitting the
/// fields out as a struct keeps call sites checkable by name rather than
/// by argument position, and lets non-editor screens build a synthetic
/// model without depending on `EditorPresenter`.
struct ImportActions {
    /// Whether the surrounding bar is rendering in compact size class.
    /// `ImportGroup` uses this to switch between a single `Menu` and a
    /// pair of explicit buttons.
    let isCompact: Bool
    let onPhotoPicker: () -> Void
    let onFileImporter: () -> Void
}
