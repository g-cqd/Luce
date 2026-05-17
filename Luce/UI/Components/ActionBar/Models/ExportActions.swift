import Foundation

/// Inputs for the Export action group.
///
/// A single primary-tinted button
/// today; modelled as a struct so future export-flavour variants (share,
/// print, copy-to-pasteboard) can land here without changing call sites.
struct ExportActions {
    let onExport: () -> Void
}
