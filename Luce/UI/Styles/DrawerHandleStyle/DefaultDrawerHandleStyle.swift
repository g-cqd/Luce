import SwiftUI

/// Capsule handle whose length/thickness scale with Dynamic Type as a
/// single design unit (no matching `spacing` token covers the 38/5
/// pair). Opacity is configuration-driven so a call site can nudge
/// visibility without authoring a full custom style.
struct DefaultDrawerHandleStyle: DrawerHandleStyle {
    @Environment(\.designTokens) private var tokens

    @ScaledMetric(relativeTo: .body) private var capsuleLength: CGFloat = 38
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
