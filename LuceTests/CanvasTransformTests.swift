import CoreGraphics
import Testing

@testable import Luce

@Suite("CanvasTransform Tests")
struct CanvasTransformTests {

    // MARK: - fittedSize

    @Test func fittedSizeReturnsZeroForZeroInputs() {
        #expect(
            CanvasTransform.fittedSize(content: .zero, in: CGSize(width: 100, height: 100)) == .zero
        )
        #expect(
            CanvasTransform.fittedSize(content: CGSize(width: 100, height: 100), in: .zero) == .zero
        )
    }

    @Test func fittedSizeLetterboxesUltraWideInSquareViewport() {
        let fitted = CanvasTransform.fittedSize(
            content: CGSize(width: 4000, height: 1000),
            in: CGSize(width: 800, height: 800)
        )
        // Width-bound: scale = 800/4000 = 0.2 → 800 × 200
        #expect(fitted.width == 800)
        #expect(fitted.height == 200)
    }

    @Test func fittedSizePillarsSquareInTallViewport() {
        let fitted = CanvasTransform.fittedSize(
            content: CGSize(width: 1000, height: 1000),
            in: CGSize(width: 400, height: 800)
        )
        // Width-bound (smaller): scale = 400/1000 = 0.4 → 400 × 400
        #expect(fitted.width == 400)
        #expect(fitted.height == 400)
    }

    @Test func fittedSizeFitsExactlyWhenAspectMatches() {
        let fitted = CanvasTransform.fittedSize(
            content: CGSize(width: 200, height: 100),
            in: CGSize(width: 800, height: 400)
        )
        #expect(fitted == CGSize(width: 800, height: 400))
    }

    // MARK: - maxOffset

    @Test func maxOffsetIsZeroAtUnityFit() {
        let viewport = CGSize(width: 800, height: 600)
        // Scaled content equals viewport on both axes
        let max = CanvasTransform.maxOffset(scaledContent: viewport, viewport: viewport)
        #expect(max == .zero)
    }

    @Test func maxOffsetReturnsHalfOverflowOnEachAxis() {
        let viewport = CGSize(width: 800, height: 600)
        let scaled = CGSize(width: 1200, height: 900)
        let max = CanvasTransform.maxOffset(scaledContent: scaled, viewport: viewport)
        #expect(max.width == 200)  // (1200 - 800) / 2
        #expect(max.height == 150)  // (900 - 600) / 2
    }

    @Test func maxOffsetClampsZeroWhenContentSmallerThanViewport() {
        // Wide content at zoom 1 fits horizontally but is shorter than viewport
        let viewport = CGSize(width: 800, height: 800)
        let scaled = CGSize(width: 800, height: 200)
        let max = CanvasTransform.maxOffset(scaledContent: scaled, viewport: viewport)
        #expect(max.width == 0)
        #expect(max.height == 0)
    }

    // MARK: - clampOffset

    @Test func clampOffsetCollapsesProposedBeyondLimit() {
        let viewport = CGSize(width: 800, height: 600)
        let scaled = CGSize(width: 1200, height: 900)
        // Limit is (200, 150). Push way past on each axis.
        let clamped = CanvasTransform.clampOffset(
            CGSize(width: 5000, height: -5000),
            scaledContent: scaled,
            viewport: viewport
        )
        #expect(clamped.width == 200)
        #expect(clamped.height == -150)
    }

    @Test func clampOffsetIsSymmetricAroundZero() {
        let viewport = CGSize(width: 400, height: 400)
        let scaled = CGSize(width: 600, height: 600)
        let positive = CanvasTransform.clampOffset(
            CGSize(width: 1000, height: 1000),
            scaledContent: scaled,
            viewport: viewport
        )
        let negative = CanvasTransform.clampOffset(
            CGSize(width: -1000, height: -1000),
            scaledContent: scaled,
            viewport: viewport
        )
        #expect(positive.width == -negative.width)
        #expect(positive.height == -negative.height)
    }

    @Test func clampOffsetIsStableAtUnityFit() {
        // When scaledContent == viewport exactly, the clamp must produce zero,
        // not NaN from a divide-by-zero in any internal scaling.
        let viewport = CGSize(width: 800, height: 600)
        let clamped = CanvasTransform.clampOffset(
            CGSize(width: 100, height: 100),
            scaledContent: viewport,
            viewport: viewport
        )
        #expect(clamped == .zero)
        #expect(!clamped.width.isNaN)
        #expect(!clamped.height.isNaN)
    }

    @Test func clampOffsetPassesThroughInRangeValues() {
        let viewport = CGSize(width: 800, height: 600)
        let scaled = CGSize(width: 1200, height: 900)
        let inRange = CGSize(width: 50, height: -75)
        let clamped = CanvasTransform.clampOffset(
            inRange,
            scaledContent: scaled,
            viewport: viewport
        )
        #expect(clamped == inRange)
    }

    // MARK: - anchoredOffset

    @Test func anchoredOffsetAtViewportCenterYieldsCurrentOffset() {
        let viewport = CGSize(width: 800, height: 600)
        let center = CGPoint(x: 400, y: 300)
        let result = CanvasTransform.anchoredOffset(
            previousZoom: 1.0,
            newZoom: 2.0,
            focal: center,
            currentOffset: CGSize(width: 50, height: 25),
            viewport: viewport
        )
        // focal at center → ratio*currentOffset, no focal compensation term
        #expect(result.width == 100)  // 50 * 2
        #expect(result.height == 50)  // 25 * 2
    }

    @Test func anchoredOffsetOffCenterFocalProducesAnchoredTranslation() {
        let viewport = CGSize(width: 800, height: 600)
        // Focal 100pt right of centre, zooming 1 → 2
        let result = CanvasTransform.anchoredOffset(
            previousZoom: 1.0,
            newZoom: 2.0,
            focal: CGPoint(x: 500, y: 300),
            currentOffset: .zero,
            viewport: viewport
        )
        // dx = 0 * 2 + 100 * (1 - 2) = -100
        #expect(result.width == -100)
        #expect(result.height == 0)
    }

    @Test func anchoredOffsetUnchangedWhenZoomDoesNotChange() {
        let result = CanvasTransform.anchoredOffset(
            previousZoom: 2.0,
            newZoom: 2.0,
            focal: CGPoint(x: 100, y: 200),
            currentOffset: CGSize(width: 30, height: -40),
            viewport: CGSize(width: 800, height: 600)
        )
        #expect(result.width == 30)
        #expect(result.height == -40)
    }

    @Test func anchoredOffsetReturnsCurrentOffsetForInvalidPreviousZoom() {
        let result = CanvasTransform.anchoredOffset(
            previousZoom: 0,
            newZoom: 2.0,
            focal: CGPoint(x: 100, y: 100),
            currentOffset: CGSize(width: 7, height: 11),
            viewport: CGSize(width: 800, height: 600)
        )
        #expect(result == CGSize(width: 7, height: 11))
    }
}
