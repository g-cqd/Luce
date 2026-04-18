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
