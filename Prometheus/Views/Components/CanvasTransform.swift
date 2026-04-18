import CoreGraphics

/// Pure transform math for `ImageCanvas`.
///
/// All functions are stateless and value-typed so they can be unit tested
/// without a SwiftUI harness, and reused across drag, pinch, button-zoom,
/// and reset paths to guarantee a single canonical clamp behaviour.
enum CanvasTransform {

    /// Aspect-fit a content size inside a viewport.
    ///
    /// Returns `.zero` if either input has a non-positive dimension. Result is
    /// always ≤ viewport on both axes; the smaller axis is letterboxed.
    static func fittedSize(content: CGSize, in viewport: CGSize) -> CGSize {
        guard content.width > 0, content.height > 0,
              viewport.width > 0, viewport.height > 0 else {
            return .zero
        }
        let scale = min(viewport.width / content.width, viewport.height / content.height)
        return CGSize(width: content.width * scale, height: content.height * scale)
    }

    /// Maximum allowed pan offset (per axis) for a given scaled content inside
    /// a viewport. Returned values are non-negative; the legal pan range on
    /// each axis is `[-max, +max]`.
    ///
    /// When the scaled content is ≤ viewport on an axis there is no slack to
    /// pan into and the corresponding component is `0`.
    static func maxOffset(scaledContent: CGSize, viewport: CGSize) -> CGSize {
        let dx = max(0, (scaledContent.width - viewport.width) / 2)
        let dy = max(0, (scaledContent.height - viewport.height) / 2)
        return CGSize(width: dx, height: dy)
    }

    /// Clamp a proposed offset against the legal pan range.
    ///
    /// Symmetric around zero. Numerically stable when `scaledContent` matches
    /// `viewport` on either axis (clamps to zero, not NaN).
    static func clampOffset(_ proposed: CGSize, scaledContent: CGSize, viewport: CGSize) -> CGSize {
        let limit = maxOffset(scaledContent: scaledContent, viewport: viewport)
        let cx = max(-limit.width, min(proposed.width, limit.width))
        let cy = max(-limit.height, min(proposed.height, limit.height))
        return CGSize(width: cx, height: cy)
    }

    /// Returns the portion of the displayed content that is currently visible
    /// in the viewport, as a rect in normalized top-left content coordinates
    /// (`[0, 1] × [0, 1]`).
    ///
    /// Inverts `fittedSize → scaleEffect(zoom) → offset` from SwiftUI's
    /// display path, then intersects the resulting rect with the viewport to
    /// clip areas that are letterboxed or panned out of view.
    ///
    /// The result feeds the HQ viewport renderer: multiply by the source
    /// image's pixel dimensions to get the region to render at full quality.
    ///
    /// Returns the unit rect `(0, 0, 1, 1)` for degenerate inputs.
    static func visibleNormalizedRect(
        contentSize: CGSize,
        viewport: CGSize,
        zoom: CGFloat,
        offset: CGSize
    ) -> CGRect {
        let fitted = fittedSize(content: contentSize, in: viewport)
        let scaledW = fitted.width * zoom
        let scaledH = fitted.height * zoom
        guard scaledW > 0, scaledH > 0,
              viewport.width > 0, viewport.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }

        // Content-rendered rect origin in viewport coords.
        let renderedX = (viewport.width - scaledW) / 2 + offset.width
        let renderedY = (viewport.height - scaledH) / 2 + offset.height

        // Intersect with the viewport to clip letterboxing / pan slack.
        let rendered = CGRect(x: renderedX, y: renderedY, width: scaledW, height: scaledH)
        let visible = rendered.intersection(CGRect(origin: .zero, size: viewport))
        guard !visible.isNull, visible.width > 0, visible.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }

        // Map the visible viewport-space rect back to normalized content coords.
        let nx = (visible.minX - renderedX) / scaledW
        let ny = (visible.minY - renderedY) / scaledH
        let nw = visible.width / scaledW
        let nh = visible.height / scaledH

        // Clamp to [0, 1] to absorb floating-point drift.
        let clamped = CGRect(x: max(0, nx), y: max(0, ny),
                             width: min(1 - max(0, nx), nw),
                             height: min(1 - max(0, ny), nh))
        return clamped
    }

    /// Compute the offset needed to keep a focal point visually fixed when
    /// zoom changes from `previousZoom` to `newZoom`.
    ///
    /// `focal` is in the viewport's coordinate space (origin top-left,
    /// equal to viewport dimensions on the lower-right). Returns the new
    /// offset *before* clamping; callers should pipe the result through
    /// `clampOffset` against the new scaled content size.
    static func anchoredOffset(
        previousZoom: CGFloat,
        newZoom: CGFloat,
        focal: CGPoint,
        currentOffset: CGSize,
        viewport: CGSize
    ) -> CGSize {
        guard previousZoom > 0 else { return currentOffset }
        let center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        // Vector from viewport centre to focal point, in pre-scale space.
        let fx = focal.x - center.x
        let fy = focal.y - center.y
        let ratio = newZoom / previousZoom
        // Solve for offset such that the world point under `focal` is unchanged.
        let dx = currentOffset.width * ratio + fx * (1 - ratio)
        let dy = currentOffset.height * ratio + fy * (1 - ratio)
        return CGSize(width: dx, height: dy)
    }
}
