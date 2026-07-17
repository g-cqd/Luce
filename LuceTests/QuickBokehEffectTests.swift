import CoreImage
import Foundation
import Testing
import simd

@testable import Luce

/// Behavioural contract for `QuickBokehEffect`.
///
/// QuickBokeh wraps `CIDepthBlurEffect`, so pixel correctness is Apple's
/// problem — these tests stay above the filter graph and exercise only
/// what an effect can promise without a GPU round-trip:
///   - `isActive` snapshot matrix (the depth/runtime gate lives in
///     `apply`, not here, so these checks deliberately ignore depth).
///   - `makeParameters` mapping from snapshot → `QuickBokehParams`.
///   - `focusRect` math for the auto-focus rectangle handed to
///     `inputFocusRect`.
///   - `transform` short-circuiting when no usable depth or matte is
///     present.
///
/// Snapshot fields (`quickBokehEnabled`, `quickBokeh`,
/// `quickBokehAperture`, `quickBokehFocusPoint`, `quickBokehUseDepth`)
/// were introduced by the Wave 2 consolidation step. The per-effect
/// `quickBokehAllowAIFallback` toggle was removed in the Track A
/// depth-wiring pass — depth-aware effects now consult a captured or
/// Vision-synthesised matte from `context.depthData.matte` directly,
/// with synthesis gated by the app-wide
/// `AppSettings.allowDepthAIFallback` setting at install time.
@Suite("QuickBokehEffect")
struct QuickBokehEffectTests {
    // MARK: - isActive matrix

    @Test("Inactive for an identity snapshot")
    func inactiveAtIdentity() {
        let effect = QuickBokehEffect()
        #expect(!effect.isActive(for: .identity))
    }

    @Test("Inactive when disabled, even with full intensity")
    func inactiveWhenDisabled() {
        let effect = QuickBokehEffect()
        let snapshot = EditSnapshot(
            quickBokehEnabled: false,
            quickBokeh: 1.0,
            quickBokehUseDepth: true
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Inactive when enabled but intensity is zero")
    func inactiveAtZeroIntensity() {
        let effect = QuickBokehEffect()
        let snapshot = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: 0,
            quickBokehUseDepth: true
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Inactive when useDepth is false")
    func inactiveWhenUseDepthFalse() {
        // `useDepth = false` short-circuits regardless of the master
        // toggle / intensity — turning depth off is a hard kill switch.
        let effect = QuickBokehEffect()
        let snapshot = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: 0.6,
            quickBokehUseDepth: false
        )
        #expect(!effect.isActive(for: snapshot))
    }

    @Test("Active when enabled, intensity > 0, and useDepth is true")
    func activeWhenSnapshotComplete() {
        // `isActive` deliberately does **not** consult `depthData` —
        // that is runtime context, checked inside `apply`. So a
        // snapshot that has the depth gate flipped on is considered
        // active here even when no depth would be available at render
        // time.
        let effect = QuickBokehEffect()
        let snapshot = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: 0.4,
            quickBokehUseDepth: true
        )
        #expect(effect.isActive(for: snapshot))
    }

    // MARK: - Parameter mapping

    @Test("makeParameters mirrors the snapshot field-for-field")
    func parametersMirrorSnapshot() {
        let effect = QuickBokehEffect()
        let snapshot = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: 0.65,
            quickBokehAperture: 0.42,
            quickBokehFocusPoint: SIMD2<Float>(0.3, 0.7),
            quickBokehUseDepth: true
        )
        let params = effect.makeParameters(for: snapshot)
        #expect(params.intensity == 0.65)
        #expect(params.aperture == 0.42)
        #expect(params.focusPoint.x == 0.3)
        #expect(params.focusPoint.y == 0.7)
        #expect(params.useDepth)
    }

    @Test("makeParameters clamps intensity and aperture into [0, 1]")
    func parametersClampOutOfRange() {
        // Slider values can drift past their nominal range during
        // snap-to-default animations and via preset import — the effect
        // must clamp before passing them downstream, otherwise the
        // wet/dry blend math (which assumes [0, 1]) goes non-monotonic.
        let effect = QuickBokehEffect()
        let high = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: 1.7,
            quickBokehAperture: 1.4,
            quickBokehUseDepth: true
        )
        let highParams = effect.makeParameters(for: high)
        #expect(highParams.intensity == 1.0)
        #expect(highParams.aperture == 1.0)

        let low = EditSnapshot(
            quickBokehEnabled: true,
            quickBokeh: -0.2,
            quickBokehAperture: -0.5,
            quickBokehUseDepth: true
        )
        let lowParams = effect.makeParameters(for: low)
        #expect(lowParams.intensity == 0.0)
        #expect(lowParams.aperture == 0.0)
    }

    @Test("Default snapshot has quickBokeh disabled with neutral parameters")
    func defaultSnapshotIsInactive() {
        // The consolidation step installs `quickBokehEnabled = false`,
        // `quickBokeh = 0`, `quickBokehAperture = 0.5`,
        // `quickBokehFocusPoint = (0.5, 0.5)`, `quickBokehUseDepth =
        // true` as identity. This test pins those defaults so a future
        // reshuffle can't silently turn the effect on for every photo.
        let identity = EditSnapshot.identity
        let params = QuickBokehEffect().makeParameters(for: identity)
        #expect(params.intensity == 0)
        #expect(params.aperture == 0.5)
        #expect(params.focusPoint.x == 0.5)
        #expect(params.focusPoint.y == 0.5)
        #expect(params.useDepth)
    }

    // MARK: - Focus rect geometry

    @Test("focusRect centres on the focus point in pixel space")
    func focusRectCentersOnPoint() {
        // A focus point of (0.5, 0.5) should produce a rect centred at
        // (width/2, height/2). The half-extent depends on
        // `focusRectHalfFraction * min(w, h)`, so the rect on a 200×100
        // canvas is `focusRectHalfFraction * 100` half-side.
        let rect = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(0.5, 0.5),
            width: 200,
            height: 100
        )
        let halfExtent = CGFloat(
            QuickBokehEffect.focusRectHalfFraction * 100
        )
        #expect(abs(rect.midX - 100) < 1e-3)
        #expect(abs(rect.midY - 50) < 1e-3)
        #expect(abs(rect.width - 2 * halfExtent) < 1e-3)
        #expect(abs(rect.height - 2 * halfExtent) < 1e-3)
    }

    @Test("focusRect stays inside image bounds at the corners")
    func focusRectClampsAtCorners() {
        // A tap at (0, 0) or (1, 1) would naively place the rect's
        // corner outside the image. The implementation clamps the
        // origin to (0, 0) and shrinks the rect so it always fits
        // inside `[0, w] × [0, h]`.
        let bottomLeft = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(0, 0),
            width: 500,
            height: 500
        )
        #expect(bottomLeft.minX >= 0)
        #expect(bottomLeft.minY >= 0)
        #expect(bottomLeft.maxX <= 500)
        #expect(bottomLeft.maxY <= 500)

        let topRight = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(1, 1),
            width: 500,
            height: 500
        )
        #expect(topRight.minX >= 0)
        #expect(topRight.minY >= 0)
        #expect(topRight.maxX <= 500)
        #expect(topRight.maxY <= 500)
    }

    @Test("focusRect clamps out-of-range focus points into [0, 1]")
    func focusRectClampsOutOfRangePoint() {
        // A focus point past 1.0 in either axis (drag-and-release past
        // the canvas edge, malformed preset) must not produce a
        // negative-origin or zero-area rect — both crash
        // CIDepthBlurEffect at filter time. The clamp guarantees the
        // rect always lives inside the image.
        let rect = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(2.5, -1.0),
            width: 400,
            height: 400
        )
        #expect(rect.minX >= 0)
        #expect(rect.minY >= 0)
        #expect(rect.maxX <= 400)
        #expect(rect.maxY <= 400)
        #expect(rect.width > 0)
        #expect(rect.height > 0)
    }

    @Test("focusRect on a square image is itself square")
    func focusRectIsSquareOnSquareImage() {
        let rect = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(0.5, 0.5),
            width: 800,
            height: 800
        )
        #expect(abs(rect.width - rect.height) < 1e-3)
    }

    @Test("focusRect's half-extent is bounded by the shortest side")
    func focusRectHalfExtentUsesShortestSide() {
        // On a tall portrait (300 × 1200), the half-extent is 2.5% of
        // 300 = 7.5 px, not 2.5% of 1200. This keeps the focus square
        // square; using the longest side would let it overflow the
        // narrow dimension of an extreme aspect-ratio image.
        let rect = QuickBokehEffect.focusRect(
            from: SIMD2<Float>(0.5, 0.5),
            width: 300,
            height: 1200
        )
        let expectedHalfExtent = CGFloat(
            QuickBokehEffect.focusRectHalfFraction * 300
        )
        #expect(abs(rect.width - 2 * expectedHalfExtent) < 1e-3)
        #expect(abs(rect.height - 2 * expectedHalfExtent) < 1e-3)
    }

    // MARK: - Transform short-circuiting

    @Test("transform returns input unchanged when no depth or matte is present")
    func transformShortCircuitsWithoutDepth() {
        // The runtime path mirrors `apply`'s guard: a snapshot active
        // by `isActive` standards still produces identity output when
        // no depth or matte arrives on the context. The CIImage extent
        // round-trip is the cheapest assertion we can make without
        // spinning up a Metal device — pixel-level changes would
        // require a rendered comparison.
        let effect = QuickBokehEffect()
        let input = CIImage(color: CIColor(red: 0.5, green: 0.4, blue: 0.3))
            .cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        let params = QuickBokehParams(
            intensity: 0.8,
            aperture: 0.5,
            focusPoint: SIMD2<Float>(0.5, 0.5),
            useDepth: true
        )

        // `transform` is pure (no MetalContext dependency), so we can
        // call it directly with `depth: nil`. The early-return guard
        // fires before any CIFilter construction, so the output's
        // extent matches the input verbatim.
        let resolved = effect.transform(
            input,
            depth: nil,
            params: params,
            width: 16,
            height: 16
        )
        #expect(resolved.extent == input.extent)
    }

    @Test("transform returns input unchanged when depth payload is empty")
    func transformShortCircuitsWithEmptyDepth() {
        // Same fast-path as the `nil` case but with a non-nil
        // `DepthData` that carries no usable channel — e.g. a sky-only
        // payload from `DepthSource.depth(for:)`. The `hasUsable`
        // guard inside `transform` keys off disparity OR matte, so
        // a sky-mask-only payload still produces identity.
        let effect = QuickBokehEffect()
        let input = CIImage(color: CIColor(red: 0.2, green: 0.6, blue: 0.8))
            .cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8))
        let params = QuickBokehParams(
            intensity: 0.5,
            aperture: 0.7,
            focusPoint: SIMD2<Float>(0.5, 0.5),
            useDepth: true
        )
        let emptyDepth = DepthData(
            disparity: nil, matte: nil, hair: nil, glasses: nil, sky: nil
        )
        let resolved = effect.transform(
            input,
            depth: emptyDepth,
            params: params,
            width: 8,
            height: 8
        )
        #expect(resolved.extent == input.extent)
    }
}
