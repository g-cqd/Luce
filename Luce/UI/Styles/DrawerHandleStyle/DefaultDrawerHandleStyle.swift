import SwiftUI

/// Phase-0 baseline — verbatim port of the pre-refactor `DrawerHandle`
/// body. Literals are kept as-is because the Phase-0 token scale does
/// not yet include these specific values:
///
/// * `38` / `5` — capsule length / thickness, Dynamic-Type-scaled.
///   No matching token; the pair is a single design unit.
/// * `6` — perpendicular padding bumping the hit area beyond the
///   visible capsule. Close to `spacing.xxs` (6) — migrated to that
///   token.
///
/// Opacity comes from the configuration so a single call site can
/// nudge visibility without authoring a whole custom style.
struct DefaultDrawerHandleStyle: DrawerHandleStyle {

    @Environment(\.designTokens) private var tokens

    /// Capsule long-axis length at default Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var capsuleLength: CGFloat = 38
    /// Capsule short-axis thickness.
    @ScaledMetric(relativeTo: .body) private var capsuleThickness: CGFloat = 5

    func makeBody(configuration: Configuration) -> some View {
        let isHorizontal = configuration.orientation == .horizontal

        return Capsule(style: .continuous)
            .fill(.primary.opacity(configuration.opacity))
            .frame(
                width: isHorizontal ? capsuleLength : capsuleThickness,
                height: isHorizontal ? capsuleThickness : capsuleLength
            )
            .frame(
                maxWidth: isHorizontal ? .infinity : nil,
                maxHeight: isHorizontal ? nil : .infinity
            )
            .padding(isHorizontal ? .vertical : .horizontal, tokens.spacing.xxs)
            .frame(
                minWidth: isHorizontal ? nil : configuration.hitAreaExtent,
                minHeight: isHorizontal ? configuration.hitAreaExtent : nil
            )
            .contentShape(Rectangle())
    }
}

#Preview("DrawerHandle · horizontal") {
    PreviewSurface {
        DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.35)
            .frame(height: 44)
    }
}

#Preview("DrawerHandle · vertical") {
    PreviewSurface {
        DrawerHandle(orientation: .vertical, hitAreaExtent: 44, opacity: 0.35)
            .frame(width: 44)
    }
}

#Preview("DrawerHandle · dark") {
    PreviewSurface {
        DrawerHandle(orientation: .horizontal, hitAreaExtent: 44, opacity: 0.5)
            .frame(height: 44)
    }
    .preferredColorScheme(.dark)
}
