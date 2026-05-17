import SwiftUI

/// Derived layout / capability flags used across the editor UI.
///
/// Today the view layer reads `horizontalSizeClass` and `verticalSizeClass`
/// directly and branches inline. Consolidating those derivations behind a
/// single environment value means feature components can express their layout
/// intent once (`capabilities.isCompactPortrait`) instead of re-deriving it,
/// and previews can inject any capability profile without a real host size.
struct PlatformCapabilities: Sendable, Equatable {
    /// Horizontal size class as observed by the root. `nil` means unknown
    /// (e.g. initial layout, or a host that does not report one).
    var horizontalSizeClass: UserInterfaceSizeClass?
    /// Vertical size class as observed by the root.
    var verticalSizeClass: UserInterfaceSizeClass?

    /// True when chrome should prefer compact affordances (menus over
    /// side-by-side buttons, drawers over inspectors).
    var isCompact: Bool {
        horizontalSizeClass == .compact
    }

    /// True when the current layout is narrow-tall (iPhone portrait).
    ///
    /// Used to select the bottom-drawer editor layout.
    var isCompactPortrait: Bool {
        horizontalSizeClass == .compact && verticalSizeClass == .regular
    }

    /// True when the current layout is short-wide (iPhone landscape).
    ///
    /// Used to select the side-drawer editor layout.
    var isCompactLandscape: Bool {
        horizontalSizeClass == .compact && verticalSizeClass == .compact
    }

    /// True when a full inspector sidebar is appropriate (iPad, Mac).
    var prefersInspectorSidebar: Bool {
        horizontalSizeClass == .regular || horizontalSizeClass == nil
    }

    /// Default value for bootstrapping.
    ///
    /// The root view overrides this from
    /// the live environment via `.trackPlatformCapabilities()`.
    static let unknown = PlatformCapabilities(horizontalSizeClass: nil, verticalSizeClass: nil)
}

extension EnvironmentValues {
    @Entry var platformCapabilities: PlatformCapabilities = .unknown
}

/// View modifier that reads live size classes from the environment and.
///
/// republishes them as a single `PlatformCapabilities` value. Apply once at
/// the root of the view hierarchy.
private struct TrackPlatformCapabilitiesModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content.environment(
            \.platformCapabilities,
            PlatformCapabilities(
                horizontalSizeClass: horizontalSizeClass,
                verticalSizeClass: verticalSizeClass
            )
        )
    }
}

extension View {
    /// Derives `PlatformCapabilities` from the live size-class environment and.
    ///
    /// publishes it downstream. Apply once at the root of the scene.
    func trackPlatformCapabilities() -> some View {
        modifier(TrackPlatformCapabilitiesModifier())
    }
}
