import SwiftUI

/// Semantic inputs for any `MetadataRowStyle`.
///
/// Resolved strings only — the shell is responsible for any formatting
/// (unit suffixes, "Unknown" fallbacks, `String(format:)`). Styles see
/// finished text and decide typography, arrangement, and alignment.
struct MetadataRowStyleConfiguration {
    /// Label column ("Camera", "ISO", "Focal Length", …).
    let label: String
    /// Value column, already formatted.
    ///
    /// Use `monospacedDigit` in the
    /// default body so numeric rows align across the stack.
    let value: String
}
