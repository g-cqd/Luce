import SwiftUI

/// Outer scope that bundles `DesignTokens` (and, in later phases, style
/// selections) into a single swappable unit.
///
/// Theme and per-component styles layer independently:
///
/// * `AppTheme` controls *what the tokens resolve to* — spacing scale,
///   color palette, radii. A brand-A theme swaps the palette; style call
///   sites don't change.
/// * `<Component>Style` controls *how a component draws itself* with the
///   tokens the theme provides. Styles read `\.designTokens` directly (or,
///   equivalently, `\.theme.tokens`) so a theme swap propagates cleanly
///   without forcing every style to re-read `\.theme` itself.
///
/// Phase 0 only installs the environment axis; no component reads
/// `\.theme` yet. Future phases may refactor `\.designTokens` to forward
/// from `\.theme.tokens`; the default of `.default` keeps today's behavior.
struct AppTheme: Sendable, Equatable {
    var tokens: DesignTokens

    static let `default` = AppTheme(tokens: .default)
}

extension EnvironmentValues {
    @Entry var theme: AppTheme = .default
}

extension View {
    /// Apply a theme to this view's subtree.
    ///
    /// Equivalent to
    /// `.environment(\.theme, theme)` but named consistently with the
    /// style-family modifiers that follow in Phase 1+.
    func theme(_ theme: AppTheme) -> some View {
        environment(\.theme, theme)
    }
}
