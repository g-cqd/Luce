import Foundation
@preconcurrency import Metal

/// RAW controls that still require the compatibility decoder during the migration.
nonisolated enum RAWNativeUnsupportedFeature: String, Equatable, Sendable {
    case boostAmount
    case boostShadowAmount
    case shadowBias
    case extendedDynamicRange
    case whiteBalance
    case luminanceNoiseReduction
    case colorNoiseReduction
    case sharpness
    case detail
    case contrast
    case localToneMap
    case lensCorrection
    case moireReduction
    case gamutMapping
    case highlightRecovery
}

/// A deterministic settings decision shared by preview and full-resolution export.
nonisolated struct RAWNativeSettingsPlan: Equatable, Sendable {
    let metalSettings: MetalRAWDevelopSettings
    let unsupportedFeatures: [RAWNativeUnsupportedFeature]

    nonisolated var canRenderNatively: Bool { unsupportedFeatures.isEmpty }
}

/// Why a source must stay on the compatibility decoder.
nonisolated enum RAWCompatibilityReason: Equatable, Sendable {
    case metalUnavailable
    case unsupportedFile([DNGNativeBlocker])
    case invalidDNG
}

/// Immutable prepared source retained by the document and reused by preview/export.
nonisolated struct RAWNativeSource: Sendable {
    fileprivate let asset: MetalRAWAsset
    let dimensions: RAWDimensions

    fileprivate init(asset: MetalRAWAsset) {
        self.asset = asset
        let image = asset.image
        dimensions = MetalRAWEngine.orientedDimensions(
            width: CheckedFloatCast.toInt(image.cropWidth.rounded(), clampingTo: 1...100_000),
            height: CheckedFloatCast.toInt(image.cropHeight.rounded(), clampingTo: 1...100_000),
            orientation: image.orientation
        )
    }

    /// Whether this prepared source carries a `RAWWhiteBalanceModel`, i.e. a
    /// temperature/tint edit can be rendered natively (the router forwards it and
    /// `MetalRAWEngine` applies it from the model). Non-modelable sources fall back
    /// for a custom white balance. Live callers thread this into `plan(for:…)` so
    /// custom WB is not conservatively treated as unsupported.
    var supportsNativeWhiteBalance: Bool { asset.image.whiteBalanceModel != nil }
}

nonisolated enum RAWNativePreparation: Sendable {
    case native(RAWNativeSource)
    case compatibility(RAWCompatibilityReason)
}

nonisolated enum RAWRenderRouterError: Error, Equatable, Sendable {
    case metalUnavailable
    case unsupportedSettings([RAWNativeUnsupportedFeature])
}

/// Selects the from-scratch Metal RAW engine for supported files and settings.
///
/// The compatibility route stays explicit so
/// unsupported files never produce a subtly incorrect native render.
nonisolated final class RAWRenderRouter: Sendable {
    nonisolated static let shared = RAWRenderRouter()

    private let engine: MetalRAWEngine?

    nonisolated init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        engine = try? MetalRAWEngine(device: device)
    }

    /// Parses and uploads a supported DNG once.
    ///
    /// Successful files take one parser pass;
    /// capability inspection is only repeated after a failed parse to explain fallback.
    nonisolated func prepare(_ data: Data) -> RAWNativePreparation {
        guard let engine else { return .compatibility(.metalUnavailable) }

        do {
            return .native(RAWNativeSource(asset: try engine.prepare(data)))
        } catch {
            guard let report = try? DNGParser.inspect(data) else {
                return .compatibility(.invalidDNG)
            }
            guard !report.canRenderNatively else {
                return .compatibility(.invalidDNG)
            }
            return .compatibility(.unsupportedFile(report.nativeBlockers))
        }
    }

    nonisolated func renderPreview(
        _ source: RAWNativeSource,
        canvasWidth: Double,
        canvasHeight: Double,
        settings: RAWDevelopSettings
    ) async throws -> MTLTexture {
        let plan = Self.plan(
            for: settings,
            supportsNativeWhiteBalance: source.asset.image.whiteBalanceModel != nil
        )
        guard plan.canRenderNatively else {
            throw RAWRenderRouterError.unsupportedSettings(plan.unsupportedFeatures)
        }
        guard let engine else { throw RAWRenderRouterError.metalUnavailable }
        return try await engine.renderPreview(
            source.asset,
            canvasWidth: canvasWidth,
            canvasHeight: canvasHeight,
            settings: plan.metalSettings
        )
    }

    nonisolated func renderFullResolution(
        _ source: RAWNativeSource,
        settings: RAWDevelopSettings
    ) async throws -> MTLTexture {
        let plan = Self.plan(
            for: settings,
            supportsNativeWhiteBalance: source.asset.image.whiteBalanceModel != nil
        )
        guard plan.canRenderNatively else {
            throw RAWRenderRouterError.unsupportedSettings(plan.unsupportedFeatures)
        }
        guard let engine else { throw RAWRenderRouterError.metalUnavailable }
        return try await engine.renderFullResolution(
            source.asset,
            settings: plan.metalSettings
        )
    }

    /// Decides which controls force the compatibility decoder.
    ///
    /// `supportsNativeWhiteBalance` reflects whether the prepared source carries a
    /// `RAWWhiteBalanceModel`. When it does, a temperature/tint edit is rendered natively;
    /// otherwise (dual-illuminant / unmodelable files) white balance stays a blocker so
    /// those edits keep routing to `CIRAWFilter` rather than silently rendering as-shot.
    nonisolated static func plan(
        for settings: RAWDevelopSettings,
        supportsNativeWhiteBalance: Bool = false
    ) -> RAWNativeSettingsPlan {
        let baseline = RAWDevelopSettings()
        var unsupported: [RAWNativeUnsupportedFeature] = []

        // `boostAmount` (the semantic tone-curve strength) and `boostShadowAmount`
        // (Apple's extracted `_raw_boost_lut` shadow gain — a per-channel
        // smoothstep-masked lift of the tone curve's shadow leg) are both applied
        // natively in the develop kernel, so neither forces the compatibility decoder.
        // `shadowBias` (a black-point remap of the linear camera RGB, pivoting at the sensor
        // white) and `edrAmount` (a ratio-preserving soft-knee highlight rolloff on the
        // working RGB) are likewise native develop-kernel operators now, so neither forces the
        // compatibility decoder — both are forwarded to the recipe, clamped to their documented
        // ranges. Their 0 defaults map to the engine's identity anchors (the kernel gates each
        // block behind `!= 0`), so the as-shot recipe stays byte-identical.
        if !supportsNativeWhiteBalance,
            settings.temperature != baseline.temperature || settings.tint != baseline.tint
        {
            unsupported.append(.whiteBalance)
        }
        // `noiseReduction` (luminance NR) and `colorNoiseReduction` now drive Luce's native
        // hard-range-bilateral NR operators (Apple's reversed `_raw_nr_powerBlur` structure —
        // a bilateral on luminance for luma NR, on the opponent chroma residual for color
        // NR), so neither forces the compatibility decoder. Both are rebased around their 0.5
        // defaults so the as-shot recipe maps to the engine's identity anchor (amount 0) and
        // the default render stays byte-identical; above-default strength maps into the
        // engine's 0…1 range (below-default clamps to 0 — no over-smoothing on the native path).
        // `sharpness` and `detail` now drive Luce's native sharpen operator
        // (Apple's extracted `_raw_v9lnr_rawSharpen` — a single-scale
        // luminance-ratio unsharp, with `detail` a second finer band), so neither
        // forces the compatibility decoder. `sharpness`'s 0.5 default and
        // `detail`'s 0 default both map to the engine's identity anchor, so the
        // as-shot recipe skips the sharpen pass and stays byte-identical.
        // `rawContrast` now drives Luce's native multi-scale local-contrast
        // operator in the develop pipeline, so it no longer forces the
        // compatibility decoder. `nil` maps to the identity anchor (no-op).
        // `localToneMap` likewise now drives Luce's native local-tone-map operator
        // (Apple's reversed `_raw_localHighlightAndShadow` / `_raw_processControl`
        // structure — a blurred-surround-modulated shadow lift + highlight
        // compression), so it no longer forces the compatibility decoder either;
        // `nil` maps to the identity anchor (the pass is skipped).
        // Lens vignette (DNG FixVignetteRadial, opcode 3) is now corrected natively in
        // the develop pipeline, so `lensCorrectionEnabled` no longer forces the
        // compatibility decoder. `nil`/`true` apply the camera's correction by default;
        // `false` maps to `lensVignetteEnabled == false` (the uncorrected sensor
        // geometry). Geometric distortion / chromatic-aberration warp opcodes remain
        // unsupported and still surface as an `.opcodeList` file blocker upstream.
        // `moireReduction` now drives Luce's native moiré operator (the documented
        // HF-chroma-targeted opponent smoothing — the same machinery as color NR, per the
        // NR assessment), so it no longer forces the compatibility decoder. Its 0 default is
        // already the engine's identity anchor, so the as-shot recipe skips the pass and
        // stays byte-identical; a set value is clamped into the engine's 0…1 range.
        // Gamut mapping (Apple's extracted hue-preserving `_raw_gm_huePreserveGamutMap`) is
        // now a native develop pass, so it no longer forces the compatibility decoder — the
        // toggle is forwarded straight through. `true` (the default, matching
        // `CIRAWFilter.isGamutMappingEnabled`) enables the pass, which is still an identity
        // for every in-gamut pixel; `false` skips it for wide-gamut workflows and now also
        // renders natively instead of routing to `CIRAWFilter`.
        // Highlight recovery (Apple's extracted `_raw_RecoverHighlightsV2`) is likewise a
        // native develop pass now, so it no longer forces the compatibility decoder. Only an
        // explicit `true` enables the pass (`highlightRecoveryEnabled == true`); the as-shot
        // default (`nil`) and an explicit `false` leave it off — the identity anchor — and
        // both render natively rather than routing to `CIRAWFilter`.

        return RAWNativeSettingsPlan(
            metalSettings: MetalRAWDevelopSettings(
                exposureEV: settings.exposure,
                boostAmount: settings.boostAmount,
                boostShadowAmount: settings.boostShadowAmount,
                targetTemperatureK: settings.temperature,
                tint: settings.tint,
                contrastAmount: Self.contrastAmount(for: settings.rawContrast),
                localToneMapAmount: Self.localToneMapAmount(for: settings.localToneMap),
                sharpenAmount: Self.sharpenAmount(for: settings.sharpness),
                detailAmount: Self.detailAmount(for: settings.detail),
                lensVignetteEnabled: settings.lensCorrectionEnabled != false,
                gamutMappingEnabled: settings.gamutMappingEnabled,
                highlightRecoveryEnabled: settings.highlightRecoveryEnabled == true,
                shadowBias: Self.shadowBias(for: settings.shadowBias),
                edrAmount: Self.edrAmount(for: settings.edrAmount),
                luminanceNoiseReductionAmount: Self.luminanceNoiseReductionAmount(
                    for: settings.noiseReduction
                ),
                colorNoiseReductionAmount: Self.colorNoiseReductionAmount(
                    for: settings.colorNoiseReduction
                ),
                moireReductionAmount: Self.moireReductionAmount(for: settings.moireReduction)
            ),
            unsupportedFeatures: unsupported
        )
    }

    /// Maps the semantic `noiseReduction` control (0…1, default 0.5) to the develop engine's
    /// `luminanceNoiseReductionAmount`. The 0.5 default is the identity anchor → 0, so the
    /// default recipe skips the luma-NR pass and stays byte-identical; denoising grows as
    /// `noiseReduction` rises above 0.5, rescaled to the engine's 0…1 range. Below-default
    /// values map to 0 (no over-smoothing on the native path).
    nonisolated private static func luminanceNoiseReductionAmount(for value: Float) -> Float {
        min(max((value - 0.5) / 0.5, 0), 1)
    }

    /// Maps the semantic `colorNoiseReduction` control (0…1, default 0.5) to the develop
    /// engine's `colorNoiseReductionAmount`, rebased around its 0.5 default exactly like
    /// `noiseReduction`: 0.5 → 0 (identity anchor, byte-identical default), above-default
    /// rescaled into 0…1, below-default → 0.
    nonisolated private static func colorNoiseReductionAmount(for value: Float) -> Float {
        min(max((value - 0.5) / 0.5, 0), 1)
    }

    /// Maps the semantic `moireReduction` control (0…1, default 0) to the develop engine's
    /// `moireReductionAmount`, clamped to 0…1. The 0 default is the identity anchor → the
    /// engine skips the moiré pass and stays byte-identical.
    nonisolated private static func moireReductionAmount(for value: Float) -> Float {
        min(max(value, 0), 1)
    }

    /// Maps the semantic `shadowBias` control (CIRAWFilter.shadowBias, default 0) to the
    /// develop engine's `shadowBias`, clamped to the documented -1…1 range. The 0 default is
    /// the identity anchor → the engine skips the black-point remap and stays byte-identical.
    nonisolated private static func shadowBias(for value: Float) -> Float {
        min(max(value, -1), 1)
    }

    /// Maps the semantic `edrAmount` control (CIRAWFilter.extendedDynamicRangeAmount, default
    /// 0) to the develop engine's `edrAmount`, clamped to the documented 0…2 range. The 0
    /// default is the identity anchor → the engine skips the highlight rolloff and stays
    /// byte-identical.
    nonisolated private static func edrAmount(for value: Float) -> Float {
        min(max(value, 0), 2)
    }

    /// Maps the semantic `rawContrast` control (nil = as-shot) to the develop
    /// engine's `contrastAmount`. `nil` becomes the identity anchor so the
    /// default recipe skips the local-contrast passes entirely; a set value is
    /// clamped to the documented 0…1 strength range.
    nonisolated private static func contrastAmount(for rawContrast: Float?) -> Float {
        guard let rawContrast else { return MetalRAWDevelopSettings.contrastBaseline }
        return min(max(rawContrast, 0), 1)
    }

    /// Maps the semantic `localToneMap` control (nil = as-shot) to the develop
    /// engine's `localToneMapAmount`. `nil` becomes the identity anchor so the
    /// default recipe skips the local-tone-map passes entirely; a set value is
    /// clamped to the documented 0…1 strength range.
    nonisolated private static func localToneMapAmount(for localToneMap: Float?) -> Float {
        guard let localToneMap else { return MetalRAWDevelopSettings.localToneMapBaseline }
        return min(max(localToneMap, 0), 1)
    }

    /// Maps the semantic `sharpness` control (0…1, default 0.5) to the develop
    /// engine's `sharpenAmount`. The 0.5 default is the identity anchor → 0, so the
    /// default recipe skips the sharpen pass and stays byte-identical; sharpening
    /// grows as `sharpness` rises above 0.5, rescaled to the engine's 0…1 unsharp
    /// strength. (Below-default values map to 0 — softening is not modelled on the
    /// native path; `nil` is not possible since `sharpness` is non-optional.)
    nonisolated private static func sharpenAmount(for sharpness: Float) -> Float {
        min(max((sharpness - 0.5) / 0.5, 0), 1)
    }

    /// Maps the semantic `detail` control (-1…1, default 0) to the develop engine's
    /// `detailAmount` — the finer sharpen band. The 0 default is the identity anchor
    /// → 0 (pass skipped, byte-identical); positive detail sharpens the finer band,
    /// clamped to 0…1. (Negative "soften" is out of scope for the native path.)
    nonisolated private static func detailAmount(for detail: Float) -> Float {
        min(max(detail, 0), 1)
    }
}
