import SwiftUI

/// A form-row primitive: a left-aligned label paired with a right-aligned.
///
/// trailing view. Both sides are fully `@ViewBuilder`-generic so the caller
/// composes arbitrary content — plain `Text`, icons + text, or interactive
/// controls.
///
/// This primitive is the generic scaffolding behind `KeyValueRow`,
/// metadata rows in the inspector, and any settings-style layout where a
/// label sits on the leading edge and a value / control sits on the trailing
/// edge.
///
/// Layout semantics
/// ----------------
/// * The label is `fixedSize(horizontal: true, vertical: false)` so long
///   labels don't wrap prematurely; extremely long labels wrap at their
///   maximum natural width.
/// * The trailing view is `.frame(maxWidth: .infinity, alignment: .trailing)`
///   so it fills the remaining horizontal space — callers can override
///   alignment by constraining their content.
/// * `alignment` controls vertical alignment (defaults to `.firstTextBaseline`
///   so wrapped labels align with the first line of the trailing value).
struct LabeledRow<Label: View, Trailing: View>: View {
    var alignment: VerticalAlignment
    var spacing: CGFloat
    @ViewBuilder var label: () -> Label
    @ViewBuilder var trailing: () -> Trailing

    init(
        alignment: VerticalAlignment = .firstTextBaseline,
        spacing: CGFloat = 12,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.alignment = alignment
        self.spacing = spacing
        self.label = label
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: alignment, spacing: spacing) {
            label()
                .fixedSize(horizontal: false, vertical: true)

            trailing()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

// MARK: - String convenience

extension LabeledRow where Label == Text {
    /// Shorthand for the common case where the leading side is a plain
    /// localized-key `Text`. `text` is inferred from `String.LocalizationValue`
    /// so callers can pass a literal and automatic localization applies.
    init(
        _ text: LocalizedStringKey,
        alignment: VerticalAlignment = .firstTextBaseline,
        spacing: CGFloat = 12,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.init(
            alignment: alignment,
            spacing: spacing,
            label: { Text(text) },
            trailing: trailing
        )
    }
}
