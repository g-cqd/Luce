import SwiftUI

/// Centralized design tokens referenced by primitives and feature components.
///
/// Values are hoisted verbatim from the existing hand-rolled literals across
/// the view layer (drawer paddings, corner radii, animation durations) so this
/// scaffolding introduces no visual change. A later design pass can normalize
/// the scale; for now the goal is a single source of truth.
///
/// Access through the environment:
///
/// ```swift
/// @Environment(\.designTokens) private var tokens
/// ```
struct DesignTokens: Sendable, Equatable {

    var spacing: Spacing
    var radius: Radius
    var duration: Duration
    var stroke: Stroke

    static let `default` = DesignTokens(
        spacing: .default,
        radius: .default,
        duration: .default,
        stroke: .default
    )

    struct Spacing: Sendable, Equatable {
        /// 2 — hairline internal gap (e.g. icon / label in a compact pill).
        var hairline: CGFloat
        /// 4 — image-to-drawer gap, inner list-row spacing.
        var xs: CGFloat
        /// 8 — tight stack spacing, icon padding.
        var s: CGFloat
        /// 12 — default row spacing.
        var m: CGFloat
        /// 16 — section spacing, horizontal insets.
        var l: CGFloat
        /// 24 — large section separation (inspector).
        var xl: CGFloat

        static let `default` = Spacing(hairline: 2, xs: 4, s: 8, m: 12, l: 16, xl: 24)
    }

    struct Radius: Sendable, Equatable {
        /// 5 — inline text-field background.
        var xs: CGFloat
        /// 10 — small chip / tag.
        var s: CGFloat
        /// 14 — thumbnail / card.
        var m: CGFloat
        /// 24 — drawer / sheet container.
        var l: CGFloat

        static let `default` = Radius(xs: 5, s: 10, m: 14, l: 24)
    }

    struct Duration: Sendable, Equatable {
        /// 0.15s — category tab content crossfade.
        var fast: TimeInterval
        /// 0.20s — fullscreen chrome fade, compact-bar swap.
        var medium: TimeInterval
        /// 0.25s — fullscreen toggle, canvas reset.
        var slow: TimeInterval
        /// 2.20s — fullscreen chrome auto-hide delay.
        var chromeAutoHide: TimeInterval

        static let `default` = Duration(fast: 0.15, medium: 0.20, slow: 0.25, chromeAutoHide: 2.20)
    }

    struct Stroke: Sendable, Equatable {
        /// 2pt — selection ring on thumbnails.
        var selection: CGFloat

        static let `default` = Stroke(selection: 2)
    }
}

extension EnvironmentValues {
    @Entry var designTokens: DesignTokens = .default
}
