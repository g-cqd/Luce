import SwiftUI

/// Semantic inputs for any `StatusChipStyle`.
///
/// The chip's tint is **not** carried in the configuration — styles read
/// the ambient `.tint` `ShapeStyle` via `.foregroundStyle(.tint)` or
/// `.tint.opacity(...)`, matching the call-site idiom
/// `StatusChip("…").tint(.orange)`.
struct StatusChipStyleConfiguration {
    /// User-visible text.
    ///
    /// The default style uppercases this for display
    /// but callers pass it in natural case.
    let text: String
    /// Optional SF Symbol placed on the leading edge.
    let systemImage: String?
}
