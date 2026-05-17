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
    var opacity: Opacity
    var colors: ColorTokens

    static let `default` = DesignTokens(
        spacing: .default,
        radius: .default,
        duration: .default,
        stroke: .default,
        opacity: .default,
        colors: .default
    )

    struct Spacing: Sendable, Equatable {
        /// 2 — hairline internal gap (e.g. icon / label in a compact pill).
        var hairline: CGFloat
        /// 4 — image-to-drawer gap, inner list-row spacing.
        var xs: CGFloat
        /// 6 — compact internal gap between label and inline control.
        var xxs: CGFloat
        /// 8 — tight stack spacing, icon padding.
        var s: CGFloat
        /// 10 — chip pill horizontal inset, capsule padding.
        var sm: CGFloat
        /// 12 — default row spacing.
        var m: CGFloat
        /// 16 — section spacing, horizontal insets.
        var l: CGFloat
        /// 24 — large section separation (inspector).
        var xl: CGFloat

        static let `default` = Spacing(
            hairline: 2, xs: 4, xxs: 6, s: 8, sm: 10, m: 12, l: 16, xl: 24)
    }

    struct Radius: Sendable, Equatable {
        /// 5 — inline text-field background.
        var xs: CGFloat
        /// 5 — inline text-field and numeric-field pill.
        ///
        /// Explicit alias for
        /// `xs` so style authors can refer to the semantic use ("field") rather
        /// than the t-shirt-sized scale position.
        var field: CGFloat
        /// 10 — small chip / tag.
        var s: CGFloat
        /// 14 — thumbnail / card.
        var m: CGFloat
        /// 24 — drawer / sheet container.
        var l: CGFloat

        static let `default` = Radius(xs: 5, field: 5, s: 10, m: 14, l: 24)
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

    struct Opacity: Sendable, Equatable {
        /// 0.15 — tinted chip fill (StatusChip, CategoryTabBar selection pill).
        var chipFill: CGFloat
        /// 0.40 — muted chrome element (drawer handle, secondary glyph).
        var chipMuted: CGFloat

        static let `default` = Opacity(chipFill: 0.15, chipMuted: 0.4)
    }

    /// Semantic color palette.
    ///
    /// Defaults resolve to SwiftUI system colors so
    /// the Phase-0 baseline stays pixel-identical; a theme swap (Phase 5+)
    /// can replace these with brand hues without touching style call sites.
    struct ColorTokens: Sendable, Equatable {
        /// Primary container background.
        var surface: Color
        /// Raised container (cards, sheets) over the base surface.
        var surfaceElevated: Color
        /// Primary text.
        var textPrimary: Color
        /// Muted / supporting text.
        var textSecondary: Color
        /// Brand accent — selection, active control tint.
        var accent: Color
        /// Destructive action, error state.
        var danger: Color
        /// Non-blocking warning.
        var warning: Color
        /// Success confirmation.
        var success: Color

        static let `default` = ColorTokens(
            surface: Color(.systemBackground),
            surfaceElevated: Color(.secondarySystemBackground),
            textPrimary: .primary,
            textSecondary: .secondary,
            accent: .accentColor,
            danger: .red,
            warning: .orange,
            success: .green
        )
    }
}

extension EnvironmentValues {
    @Entry var designTokens: DesignTokens = .default
}
