import SwiftUI

/// Semantic inputs for any `PresetFieldGroupStyle`.
///
/// The shell derives every row's binding, summary text, and include-all
/// binding from its `EditSnapshot.ParameterMask` storage; the style
/// authors only the layout, the disclosure chrome, the summary badge,
/// and the "Include all" row treatment.
struct PresetFieldGroupStyleConfiguration {
    /// A single toggle row in the group's disclosure body.
    struct Entry: Identifiable, Equatable {
        /// Stable identity — typically the raw value of the mask bits
        /// this entry covers, so re-ordering the catalog never collides.
        let id: UInt64
        /// User-facing label for the toggle row.
        let title: String
        /// Visual indent in "levels". `0` is top-level; `1` is a
        /// subgroup row (e.g. `• Intensity` under Vignette).
        let indent: CGFloat
        /// Two-way binding driven by the shell — writes flip the
        /// group's underlying `ParameterMask` bits atomically.
        let isOn: Binding<Bool>

        static func == (lhs: Entry, rhs: Entry) -> Bool {
            lhs.id == rhs.id && lhs.title == rhs.title && lhs.indent == rhs.indent
        }
    }

    /// Section title — for instance `"Light"`, `"RAW"`, `"Effects"`.
    let title: String

    /// Precomputed summary badge — typically `"All"`, `"None"`, or.
    ///
    /// `"3 of 7"`. Styles are free to restyle or drop it.
    let summary: String

    /// Binding that toggles every entry in this group in lockstep.
    /// `true` iff every one of `entries[i].isOn.wrappedValue` is true.
    let includeAll: Binding<Bool>

    /// Ordered collection of rows rendered inside the disclosure body.
    let entries: [Entry]
}
